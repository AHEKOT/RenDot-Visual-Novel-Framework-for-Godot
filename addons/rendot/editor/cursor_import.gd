@tool
extends RefCounted
## Convert one default cursor table, optionally enabled on a recurring local date.
const Document = preload("res://addons/rendot/language/source_document.gd")
const Parser = preload("res://addons/rendot/language/expression_parser.gd")
const Expressions = preload("res://addons/rendot/language/expressions.gd")
const Cursors = preload("res://addons/rendot/runtime/mouse_cursors.gd")
const Textures = preload("res://addons/rendot/editor/native_theme_import.gd")
var issues := []
var textures := Textures.new()

static func literal(node: Dictionary) -> bool:
	match node.get("type"):
		"Constant": return true
		"List", "Tuple": return node.elts.all(literal)
		"Dict": return node.keys.all(literal) and node.values.all(literal)
		"BinOp": return node.op.type in ["Add", "Mult"] and literal(node.left) and literal(node.right)
	return false

static func calendar(rows: Array) -> Dictionary:
	if rows.size() != 5 or rows[1].text != "import datetime": return {}
	if rows[1].indent != rows[2].indent or rows[2].indent != rows[3].indent or rows[4].indent <= rows[3].indent: return {}
	var found := RegEx.create_from_string("^([A-Za-z_][A-Za-z_0-9]*)\\s*=\\s*datetime\\.date\\.today\\(\\)$").search(rows[2].text)
	if not found or found.get_string(1) in ["datetime", "config", "renpy"]: return {}
	var header: String = rows[3].text
	if not header.begins_with("if ") or not header.ends_with(":"): return {}
	var test := Parser.new().parse(header.substr(3).trim_suffix(":"))
	if test.type != "BoolOp" or test.op.type != "And" or test.values.size() != 2: return {}
	var date := {}
	for part in test.values:
		if part.type != "Compare" or part.ops.size() != 1 or part.ops[0].type != "Eq": return {}
		var field: Dictionary = part.left
		var value: Dictionary = part.comparators[0]
		if field.type != "Attribute" or field.value.get("id") != found.get_string(1) or field.attr not in ["month", "day"]: return {}
		if value.type != "Constant" or not value.value is int or value.value < 1: return {}
		date[field.attr] = value.value
	return date if date.size() == 2 else {}

func convert(sources: Dictionary, assets: Dictionary) -> Cursors:
	var candidates := []
	var assignment := RegEx.create_from_string("^config\\s*\\.\\s*mouse\\s*=(?!=)\\s*")
	var initializer := preload("res://addons/rendot/editor/persistent_helper_import.gd").initializer
	for path: String in sources:
		if "mouse" not in sources[path]: continue
		for block in Document.blocks(sources[path]):
			if "mouse" not in block.text: continue
			var header := Document.declaration_header(block.header)
			var rows := Document.rows(block.text)
			for row in rows:
				row.line += block.line - 1
				row.end += block.line - 1
			if header.get("kind") == "define" and header.name == "config.mouse":
				candidates.append({"path":path, "row":rows[0], "expr":header.expression, "date":{}})
			elif block.header == "init python hide:":
				var date := calendar(rows)
				if date.is_empty(): continue
				var found := assignment.search(rows[4].text)
				if found:
					var region: Dictionary = rows[0].duplicate()
					region.end = rows[4].end
					candidates.append({"path":path, "row":region, "expr":rows[4].text.substr(found.get_end()), "date":date})
			elif initializer.search(block.header):
				for row in rows.slice(1):
					var found := assignment.search(row.text)
					if not found or row.indent != rows[1].indent: continue
					candidates.append({"path":path, "row":row, "expr":row.text.substr(found.get_end()), "date":{}})
	if candidates.is_empty(): return null
	if candidates.size() != 1:
		for item in candidates: reject(item, "Multiple cursor tables require native selection.")
		return null
	var entry: Dictionary = candidates[0]
	textures.assets = assets
	var node := Parser.new().parse(entry.expr)
	var result: Cursors
	if entry.expr != "None":
		if node.type != "Dict" or not literal(node): return reject(entry, "A cursor table requires literal names and frames.")
		var evaluator := Expressions.new()
		var table = evaluator.eval_node(node, {})
		if not evaluator.error.is_empty(): return reject(entry, evaluator.error)
		if table.size() != node.keys.size(): return reject(entry, "Duplicate cursor name.")
		result = Cursors.new()
		result.month = entry.date.get("month", 0)
		result.day = entry.date.get("day", 0)
		result.frames = SpriteFrames.new()
		result.frames.remove_animation(&"default")
		for key in table:
			var track = "default" if key == null else key
			if not track is String or not track.is_valid_identifier() or result.frames.has_animation(track):
				return reject(entry, "Cursor names must be distinct identifiers.")
			var error := add_track(result, track, table[key])
			if not error.is_empty(): return reject(entry, error)
		var problem := result.problem()
		if not problem.is_empty(): return reject(entry, problem)
	var lines: PackedStringArray = sources[entry.path].split("\n")
	for i in range(entry.row.line-1, entry.row.end): lines[i] = ""
	if entry.row.indent: lines[entry.row.line-1] = " ".repeat(entry.row.indent) + "pass"
	sources[entry.path] = "\n".join(lines)
	return result

func reject(entry: Dictionary, message: String) -> Cursors:
	issues.append({"file":entry.path, "line":entry.row.line, "severity":"error", "code":"cursor", "message":message})
	return null

func add_track(resource: Cursors, key: String, frames) -> String:
	if not frames is Array or frames.is_empty(): return "Expected a nonempty cursor frame list for " + key
	var clips := resource.frames
	clips.add_animation(key)
	clips.set_animation_speed(key, 20.0)
	clips.set_animation_loop(key, true)
	var points := PackedVector2Array()
	var i := 0
	while i < frames.size():
		var frame = frames[i]
		if not frame is Array or frame.size() != 3 or not frame[0] is String or not frame[1] is int or not frame[2] is int:
			return "Expected a cursor image name and two integer hotspot coordinates."
		var texture := textures.resource(Parser.constant(frame[0]), "texture") as Texture2D
		if texture == null: return "Cursor " + key + ": " + " ".join(textures.errors)
		var end := i+1
		while end < frames.size() and frames[end] == frame: end += 1
		clips.add_frame(key, texture, end-i)
		points.append(Vector2(frame[1], frame[2]))
		i = end
	resource.hotspots[key] = points
	return ""
