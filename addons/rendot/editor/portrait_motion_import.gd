@tool
extends RefCounted
## Convert dedicated two-child portrait transforms to editable native clips.
const Document = preload("res://addons/rendot/language/source_document.gd")
const Compiler = preload("res://addons/rendot/language/native_compiler.gd")
const Motion = preload("res://addons/rendot/editor/native_motion_import.gd")
const ATL = preload("res://addons/rendot/presentation/atl.gd")
const SETTINGS := {"config.side_image_same_transform": "same", "config.side_image_change_transform": "change"}

static func convert(sources: Dictionary) -> AnimationLibrary:
	if not sources.values().any(func(text): return "side_image_same_transform" in text or "side_image_change_transform" in text): return null
	var settings := {}
	var definitions := {}
	for path in sources:
		for block in Document.blocks(sources[path]):
			var header := Document.declaration_header(block.header)
			if header.get("kind") == "transform":
				definitions.get_or_add(header.name, []).append({"path": path, "block": block, "parameters": header.parameters})
			elif header.get("kind") == "define" and header.name in SETTINGS:
				settings.get_or_add(header.name, []).append({"path": path, "block": block, "name": header.expression.strip_edges()})
	var library := AnimationLibrary.new()
	for key in settings:
		if settings[key].size() != 1: continue
		var setting: Dictionary = settings[key][0]
		if Document.rows(setting.block.text).size() != 1: continue
		var name: String = setting.name
		if not name.is_valid_identifier() or references(sources, key.replace(".", "\\.")) != 1: continue
		if name == "None":
			erase_block(sources, setting)
			continue
		var candidates: Array = definitions.get(name, [])
		if candidates.size() != 1: continue
		# Keep shared transforms intact. Other consumers still need their declaration.
		var bindings := []
		for option in settings:
			if settings[option].size() == 1 and settings[option][0].name == name and Document.rows(settings[option][0].block.text).size() == 1 and references(sources, option.replace(".", "\\.")) == 1:
				bindings.append(option)
		if references(sources, name) != 1 + bindings.size(): continue
		var clips := compile(candidates[0])
		if clips.is_empty(): continue # The normal importer reports the unsupported setting.
		for option in bindings:
			for suffix in clips:
				library.add_animation(SETTINGS[option] + suffix, clips[suffix])
			erase_block(sources, settings[option][0])
		erase_block(sources, candidates[0])
	return null if library.get_animation_list().is_empty() else library

static func references(sources: Dictionary, pattern: String) -> int:
	var token := RegEx.create_from_string("\\b" + pattern + "\\b")
	var count := 0
	for source in sources.values(): count += token.search_all(source).size()
	return count

static func erase_block(sources: Dictionary, record: Dictionary) -> void:
	var lines: PackedStringArray = sources[record.path].split("\n")
	for row in Document.rows(record.block.text):
		for index in range(row.line - 1, row.end): lines[record.block.line - 1 + index] = ""
	sources[record.path] = "\n".join(lines)

static func compile(record: Dictionary) -> Dictionary:
	var names: PackedStringArray = record.parameters.split(",")
	if names.size() != 2: return {}
	for index in names.size():
		names[index] = names[index].strip_edges()
		if not names[index].is_valid_identifier(): return {}
	if names[0] == names[1]: return {}
	var rows := Document.rows(record.block.text).slice(1)
	if rows.size() < 2: return {}
	if rows.size() == 2 and rows[0].text == names[0] and rows[0].indent == rows[1].indent:
		var clause := Compiler.split_clause(rows[1].text, "with")
		if clause.size() == 2 and clause[0] == names[1]: return dissolve(clause[1])
	var clips := {}
	var cursor := 0
	var level: int = rows[0].indent
	for index in 2:
		if cursor + 1 >= rows.size() or rows[cursor].text != "contains:" or rows[cursor].indent != level: return {}
		var child: Dictionary = rows[cursor + 1]
		if child.text != names[index] or child.indent <= level: return {}
		cursor += 2
		var start := cursor
		while cursor < rows.size() and rows[cursor].indent > level:
			if rows[cursor].indent < child.indent: return {}
			cursor += 1
		if cursor == start: continue
		var compiler := Compiler.new()
		compiler.program = {"expressions": {}}
		compiler.rows = rows.slice(start, cursor)
		var block := compiler.atl_block(level)
		if not compiler.issues.is_empty() or not compiler.property_conflicts.is_empty(): return {}
		var motion := Motion.new()
		motion.program = compiler.program
		var lanes := motion.compile_clips(block, {})
		if not motion.errors.is_empty() or lanes.size() != 1 or lanes[0].loop_start >= 0: return {}
		clips["_old" if index == 0 else "_new"] = Motion.native_animation(names[index], lanes[0])
	return clips if cursor == rows.size() else {}

static func dissolve(text: String) -> Dictionary:
	var parser := Compiler.Expr.new()
	var node := parser.parse(text)
	if not parser.error.is_empty(): return {}
	var seconds := 0.5
	var options := {}
	if node.type == "Call" and node.func.get("id") == "Dissolve" and node.args.size() == 1:
		var duration = node.args[0].get("value")
		if node.args[0].type != "Constant" or not (duration is int or duration is float) or not is_finite(duration) or duration <= 0: return {}
		seconds = duration
		for keyword in node.keywords:
			if keyword.arg not in ["alpha", "time_warp", "mipmap"] or options.has(keyword.arg): return {}
			var value: Dictionary = keyword.value
			if value.type == "Constant": options[keyword.arg] = value.value
			elif keyword.arg == "time_warp" and value.type == "Attribute" and value.value.get("id") == "_warper":
				options.time_warp = value.attr
			else: return {}
		if not Compiler.CallContracts.transition_options_error(options).is_empty(): return {}
	elif node.get("id") != "dissolve": return {}
	var clip := Animation.new()
	clip.length = seconds
	# Ren'Py 8.6 forces alpha preservation by default, including bare dissolve.
	var track := clip.add_track(Animation.TYPE_VALUE)
	clip.track_set_path(track, NodePath(".:modulate:a"))
	var curve = options.get("time_warp")
	var steps := 1 if curve == null or curve == "linear" else Motion.Reader.CURVE_SAMPLES
	for i in steps + 1:
		var t := float(i) / steps
		clip.track_insert_key(track, seconds * t, ATL.warp(t, curve))
	if clip.track_get_key_count(track) != steps + 1: return {}
	return {"": clip}
