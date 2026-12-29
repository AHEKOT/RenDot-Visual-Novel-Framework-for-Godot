@tool
extends RefCounted
## Converts parsed source operations. It never executes source code.
const Compiler = preload("res://addons/rendot/language/native_compiler.gd")
const Document = preload("res://addons/rendot/language/source_document.gd")
const Writer = preload("res://addons/rendot/language/native_writer.gd")
const Expr = preload("res://addons/rendot/language/expression_parser.gd")
const Names = preload("res://addons/rendot/language/expressions.gd")
const API = preload("res://addons/rendot/language/native_api.gd")
var issues: Array = []
var uses_platform_request := false
var settings := {}
var provenance: Array = []
var resource_reads: Dictionary = {}
var input_origins: Dictionary = {}
var output_origins: Dictionary = {}
var channel_registrations: Dictionary = {}
var style_records: Array = []
var text_styles := {}
var scene_style_properties := {}
var custom_dialogue_prefixes := false
var canvas_reads_after_init := false
var replaced_images: Dictionary = {}
var image_assets := {}
var asset_root := ""
var image_commands := {}
var native_transform_names: Array = []
var transform_expressions := {}
var persistent_helpers := {}
var math_imports := {}
var call_aliases := {"renpy.ParameterizedText": "ParameterizedText", "im.Image": "Image"}
var unsupported := {}
var context_labels := {}
var reserved_labels := {}
var stage_additions := {}

# Work in sorted init order, even when the files are emitted in a different order.
func register_stage_layers(records: Array) -> void:
	const Stage = preload("res://addons/rendot/runtime/stage_state.gd")
	stage_additions.clear()
	if not records.any(func(record): return record.kind == "add_layer"): return
	var layers := ["master"] + Stage.INTERFACE_LAYERS
	for record in records:
		if record.kind == "define" and record.name == "config.layers":
			if not stage_additions.is_empty():
				problem(record.file, record.line, "Declare config.layers before adding individual layers.")
				return
			var value = Names.new().eval_node(record.value, {})
			if Stage.stage_list(value).is_empty(): return
			layers = value.duplicate()
		if record.kind != "add_layer": continue
		var options: Dictionary = record.options
		var additions: Array = stage_additions.get_or_add(record.file, {}).get_or_add(record.line, [])
		if options.layer in layers: continue
		var above: bool = options.get("above") != null
		var anchor: String = options.above if above else options.below
		if anchor not in layers:
			problem(record.file, record.line, "Unknown reference layer: " + anchor)
			continue
		layers.insert(layers.find(anchor) + (1 if above else 0), options.layer)
		if Stage.stage_list(layers).is_empty():
			problem(record.file, record.line, "Place custom stage layers below the native interface.")
			return
		var literal := JSON.stringify([options.layer])
		if options.get("menu_clear", true): additions.append("set config.menu_clear_layers += " + literal)
		if options.get("sticky") == null: additions.append("set config.sticky_layers += " + literal + " if config.sticky_layers else []")
		elif options.sticky: additions.append("set config.sticky_layers += " + literal)
	settings.stage_layers = PackedStringArray(Stage.stage_list(layers))

func convert(sources: Dictionary, compiled: Dictionary, origins := {}, published_gui_transforms: Array = [], published_image_transforms: Dictionary = {}, helpers: Dictionary = {}, authored_images: Array = []) -> Dictionary:
	issues = []
	uses_platform_request = false
	settings = {"side_image_only_not_showing": false, "audio_channel_mixers": compiled.get("audio_channels", {}).duplicate()}
	if compiled.has("source_achievements"):
		var catalog := preload("res://addons/rendot/extensions/achievements/catalog.gd").new()
		for registration in compiled.source_achievements:
			var entry := catalog.Entry.new()
			entry.id = registration.name
			entry.title = entry.id
			entry.target = registration.get("stat_max", 1)
			entry.steam_achievement = registration.get("steam", entry.id)
			entry.steam_stat = registration.get("steam_stat", "")
			catalog.entries.append(entry)
		settings["achievements"] = catalog
		call_aliases.merge({"achievement.has": "achievement.is_unlocked", "achievement.get_progress": "achievement.progress",
			"achievement.progress": "achievement.set_progress", "achievement.grant_progress": "achievement.set_progress"})
	if compiled.has("audio_channel_loops"): settings["audio_channel_loops"] = compiled.audio_channel_loops
	provenance = []
	resource_reads = {}
	input_origins = origins
	output_origins = {}
	channel_registrations = {}
	persistent_helpers = helpers
	math_imports = compiled.get("math_imports", {})
	replaced_images = {}
	for name in compiled.get("images", {}):
		var image: Dictionary = compiled.images[name]
		if image.has("native_ready") and (name in authored_images or not image.native_ready):
			replaced_images[name] = ""
			if name not in authored_images: continue
			var kinds := {"proxy": "native-layered-proxy", "appearance": "native-layered-appearance", "frame_animation": "native-frame-animation", "movie": "native-movie", "embedded_image": "native-image-data", "composition": "native-composition"}
			for field in kinds:
				if image.has(field):
					replaced_images[name] = kinds[field]
					break
	transform_expressions = compiled.get("expressions", {})
	var published := published_gui_transforms.duplicate()
	for refs in published_image_transforms.values():
		for name in refs:
			if name not in published: published.append(name)
	var retained := {}
	collect_transform_reads(compiled.get("instructions", []), published, retained)
	collect_transform_reads(compiled.get("native_defaults", []), published, retained)
	var records: Array = compiled.get("native_initialization", [])
	register_stage_layers(records)
	image_commands = compiled.get("image_loops", {}).duplicate()
	for path in image_commands: image_commands[path] = image_commands[path].duplicate()
	for record in records:
		if record.kind == "copy_images" or record.has("registered_image") or record.has("layered_declaration"):
			image_commands.get_or_add(record.file, {})[record.line] = record
	for record in records:
		if record.kind == "screen" or record.kind == "transform" and record.name in published or record.kind == "image" and published_image_transforms.has(record.name): continue
		collect_transform_reads(record, published, retained)
	# Retaining a declaration also retains every published dependency it reads.
	var changed := true
	while changed:
		var before := retained.size()
		for record in records:
			if record.kind == "transform" and retained.has(record.name): collect_transform_reads(record.value, published, retained)
		changed = before != retained.size()
	native_transform_names = published.filter(func(name): return not retained.has(name))
	style_records = compiled.get("native_initialization", []).filter(func(record): return record.kind == "style").duplicate(true)
	style_records.sort_custom(func(a, b): return a.line < b.line)
	# Stage text has no generated screen scene to carry its static font and placement.
	text_styles.clear()
	for op in compiled.get("instructions", []):
		if not op.has("text_image"): continue
		var style_name := "default"
		for keyword in compiled.images.get(op.text_image, {}).get("text_template", op.image_expression.keywords):
			if keyword.arg == "style" and keyword.value.get("value") is String: style_name = keyword.value.value
		while not text_styles.has(style_name):
			text_styles[style_name] = true
			if style_name == "default": break
			var parent = compiled.styles.get(style_name, {}).get("parent")
			style_name = parent if parent != null else style_name.substr(style_name.find("_") + 1) if style_name.contains("_") else "default"
	var writes := {}
	custom_dialogue_prefixes = false
	for record in compiled.get("native_initialization", []):
		if record.get("name") == "config.character_id_prefixes" or record.kind in ["set", "augment"] and record.get("target") is Dictionary and not record.target.is_empty() and Names.new().call_name(record.target) == "config.character_id_prefixes":
			custom_dialogue_prefixes = true
		if record.has("value"): collect_reads(record.value)
		if record.get("kind") == "define": writes[record.name] = int(writes.get(record.name, 0)) + 1
		elif record.get("kind") == "augment":
			collect_reads(record.target)
			var name := Names.new().call_name(record.target)
			writes[name] = int(writes.get(name, 0)) + 1
	for name in writes:
		if writes[name] > 1: resource_reads[name] = true
	for record in compiled.get("native_defaults", []): collect_reads(record.value)
	canvas_reads_after_init = canvas_order_safe(compiled.get("native_initialization", []))
	var files := {}
	context_labels.clear()
	reserved_labels = compiled.get("labels", {}).duplicate()
	for path in sources:
		files[path] = convert_file(path, sources[path])
	if not context_labels.is_empty():
		var file := "story/context_calls.rds"
		var paths := sources.keys().map(func(path): return str(path).get_basename().to_lower())
		while file.get_basename() in paths: file = file.get_basename() + "_imported.rds"
		var lines := PackedStringArray()
		output_origins[file] = {}
		for record in context_labels.values():
			for line in record.lines:
				lines.append(line)
				output_origins[file][lines.size()] = record.origin
		files[file] = "\n".join(lines) + "\n"
	return {"files": files, "settings": settings, "issues": issues, "provenance": provenance, "origins": output_origins}

func collect_transform_reads(value, names: Array, result: Dictionary) -> void:
	if value is Dictionary:
		for child in value.values(): collect_transform_reads(child, names, result)
	elif value is Array:
		for child in value: collect_transform_reads(child, names, result)
	elif value is String:
		if value.begins_with("@native:") and transform_expressions.has(value):
			collect_transform_reads(transform_expressions[value], names, result); return
		# Conservative: retain declarations used by stage/init expressions or
		# literal native-extension references, even when a GUI clip also exists.
		if value in names: result[value] = true; return
		if not names.any(func(name): return value.contains(name)): return
		for token in Expr.new().lex(value):
			if token.kind == "name" and token.text in names: result[token.text] = true

func canvas_order_safe(records: Array) -> bool:
	var initialized := {}
	for record in records:
		var dimensions := ["config.screen_width", "config.screen_height"]
		var reads := resource_reads
		resource_reads = {}
		if record.has("value"): collect_reads(record.value)
		if record.get("kind") == "augment": collect_reads(record.target)
		var safe := true
		for dimension in dimensions:
			if resource_reads.has(dimension) and not initialized.has(dimension): safe = false
		resource_reads = reads
		if not safe: return false
		var name = Names.new().call_name(record.target) if record.get("kind") == "augment" else record.get("name")
		if name in dimensions:
			if initialized.has(name): return false
			initialized[name] = true
	return initialized.size() == 2

func collect_reads(node) -> void:
	if node is Dictionary:
		if node.get("type") == "Attribute": resource_reads[Names.new().call_name(node)] = true
		for child in node.values(): collect_reads(child)
	elif node is Array:
		for child in node: collect_reads(child)

func problem(path: String, line: int, message: String) -> void:
	issues.append({"file": path, "line": line, "severity": "error", "code": "native-conversion", "message": message})

func image_commands_for(record: Dictionary) -> Array:
	var lines := []
	if record.has("registrations"):
		for registration in record.registrations: lines.append_array(image_commands_for(registration))
		var writer := Writer.new()
		for name in record.bindings:
			lines.append("set " + name + " = " + writer.expression(Expr.constant(record.bindings[name])))
	elif record.has("layered_declaration"):
		if not replaced_images.has(record.name): lines.append_array(record.layered_declaration)
	elif record.has("registered_image"):
		if replaced_images.has(record.name): return lines
		var writer := Writer.new()
		writer.call_aliases = call_aliases
		var expression := writer.expression(record.registered_image)
		for error in writer.errors: problem(record.file, record.line, error)
		lines.append("image " + record.name + " = " + expression)
	else:
		for copy in record.copies:
			if not preload("res://addons/rendot/language/import_initializers.gd").valid_image_name(copy.name):
				problem(record.file, record.line, "Cannot emit an image declaration for " + copy.name)
				continue
			var expression := "ImageCopy(" + JSON.stringify(copy.source) + ")"
			if copy.automatic:
				var asset: String = image_assets.get(copy.source, "")
				if asset.is_empty():
					problem(record.file, record.line, "Missing automatic image: " + copy.source)
					continue
				expression = JSON.stringify(asset.trim_prefix(asset_root + "/"))
			lines.append("image " + copy.name + " = " + expression)
	return lines

func convert_file(path: String, source: String) -> String:
	var rows := Document.rows(preload("res://addons/rendot/language/import_initializers.gd").variants(source))
	var chunks := PackedStringArray()
	var chunk := ""
	var emitted_lines := 0
	var skip_indent := -1
	var python_indent := -1
	var python_body_indent := -1
	var conditional_indents: Array = []
	var offset := 0
	for index in rows.size():
		if not chunk.is_empty():
			chunks.append(chunk)
			emitted_lines += chunk.count("\n")
			chunk = ""
		var row: Dictionary = rows[index]
		while not conditional_indents.is_empty() and row.indent <= conditional_indents[-1]: conditional_indents.pop_back()
		if skip_indent >= 0:
			if row.indent > skip_indent: continue
			skip_indent = -1
		if python_indent >= 0 and row.indent <= python_indent: python_indent = -1
		var text: String = row.text
		var indent: int = row.indent
		var prefix := " ".repeat(indent)
		var origin: Dictionary = input_origins.get(path, {}).get(row.line, {"file": path, "line": row.line, "offset": offset})
		output_origins.get_or_add(path, {})[emitted_lines + 1] = origin.duplicate()
		if unsupported.get(path, {}).has(row.line):
			var location := JSON.stringify("%s:%d" % [origin.file, origin.line])
			if indent == 0:
				chunk += "initialize %d:\n    invoke migration.pending(%s)\n" % [int(origin.get("offset", offset)), location]
			else:
				chunk += prefix + "invoke migration.pending(" + location + ")\n"
			if text.ends_with(":"): skip_indent = indent
			continue
		var transform_header := RegEx.create_from_string("^transform\\s+(\\w+)").search(text)
		if transform_header and transform_header.get_string(1) in native_transform_names:
			chunk += prefix + ("pass " if indent > 0 else "") + "# Motion is authored in the registered native scene.\n"
			provenance.append({"file": path, "line": row.line, "target_line": emitted_lines + chunk.count("\n"), "kind": "native-motion", "transform": transform_header.get_string(1)})
			skip_indent = indent
			continue
		var image_header := RegEx.create_from_string("^image\\s+([^=:]+?)\\s*[=:]|^layeredimage\\s+([^:]+):").search(text)
		if image_header:
			if image_commands.get(path, {}).has(row.line):
				for declaration in image_commands_for(image_commands[path][row.line]): chunk += prefix + declaration + "\n"
				continue
			var name := (image_header.get_string(1) + image_header.get_string(2)).strip_edges()
			if replaced_images.has(name):
				chunk += prefix + ("pass " if indent > 0 else "") + "# Image is handled by its migration decision.\n"
				if not str(replaced_images[name]).is_empty(): provenance.append({"file": path, "line": row.line, "target_line": emitted_lines + chunk.count("\n"), "kind": replaced_images[name], "image": name})
				skip_indent = indent
				continue
		if text.begins_with("style "):
			var style_name := text.trim_suffix(":").get_slice(" ", 1)
			var records := style_records.filter(func(record): return record.file == path and record.name == style_name)
			if not records.is_empty():
				var record: Dictionary = records[0]
				style_records.erase(record)
				var writer := Writer.new()
				writer.call_aliases = call_aliases
				var properties: Array[String] = []
				var variant = record.value.get("variant")
				var stage_style := text_styles.has(style_name) and variant == null
				for key in record.value.properties:
					if stage_style and preload("res://addons/rendot/presentation/stage_text.gd").supports(key):
						properties.append(JSON.stringify(key) + ": " + writer.expression(record.value.properties[key]))
						continue
					if scene_style_properties.get(path, {}).get(int(record.line), {}).has(key): continue
					if variant != null or key == "properties" or preload("res://addons/rendot/editor/style_capture.gd").computed(record.value.properties[key]):
						var captured_key := preload("res://addons/rendot/editor/style_property_bags.gd").slot(record) if key == "properties" and variant == null else str(key)
						properties.append(JSON.stringify(captured_key) + ": " + writer.expression(preload("res://addons/rendot/editor/style_capture.gd").snapshot(record.value.properties[key])))
				var parent := ", " + JSON.stringify(record.value.parent) if stage_style and record.value.parent != null else ""
				if not properties.is_empty() or not parent.is_empty():
					var output_indent := Document.INDENT_SIZE if indent == 0 else indent
					if indent == 0: chunk += "initialize %d:\n" % record.priority
					if variant != null:
						chunk += " ".repeat(output_indent) + "if platform.variant(" + writer.expression(variant) + "):\n"
						chunk += " ".repeat(output_indent + Document.INDENT_SIZE) + "invoke ui.capture_style_block(" + JSON.stringify(style_name) + ", " + JSON.stringify(preload("res://addons/rendot/editor/style_property_bags.gd").slot(record)) + ", {" + ", ".join(properties) + "})\n"
					else: chunk += " ".repeat(output_indent) + "invoke ui.capture_style(" + JSON.stringify(style_name) + ", {" + ", ".join(properties) + "}" + parent + ")\n"
					provenance.append({"file": path, "line": row.line, "target_line": emitted_lines + chunk.count("\n") - 1, "kind": "style-initialization", "style": style_name})
				for error in writer.errors: problem(path, row.line, error)
			skip_indent = indent
			continue
		if text.begins_with("screen "):
			skip_indent = indent
			continue
		if text.begins_with("init offset"):
			var parser := Expr.new()
			var literal := parser.parse(text.get_slice("=", 1))
			if literal.type == "UnaryOp" and literal.op.type == "USub" and literal.operand.get("type") == "Constant" and literal.operand.value is int: literal = Expr.constant(-literal.operand.value)
			if not parser.error.is_empty() or literal.type != "Constant" or not literal.value is int: problem(path, row.line, "Initialization offset requires an integer.")
			else: offset = literal.value
			continue
		if text.begins_with("init ") or text == "init:" or text == "python:":
			var tokens := Expr.new().lex(text)
			var priority: int = int(origin.get("offset", offset))
			var is_python: bool = text.contains("python")
			var body_indent := indent + Document.INDENT_SIZE
			if index + 1 < rows.size() and rows[index + 1].indent > indent:
				body_indent = rows[index + 1].indent
			if tokens.size() > 1 and tokens[1].kind == "literal" and tokens[1].value is int: priority += tokens[1].value
			elif tokens.size() > 2 and tokens[1].text == "-" and tokens[2].kind == "literal": priority -= int(tokens[2].value)
			if indent == 0:
				chunk += "initialize %d:\n%spass\n" % [priority, " ".repeat(body_indent)]
			if is_python:
				python_indent = indent
				python_body_indent = body_indent
			continue
		var command := text.substr(2) if text.begins_with("$ ") else text
		var in_python: bool = python_indent >= 0
		if text.begins_with("$ ") or in_python:
			if in_python and indent < python_body_indent:
				problem(path, row.line, "Unexpected indentation in Python block.")
				continue
			if python_indent > 0:
				indent -= python_body_indent - python_indent
				prefix = " ".repeat(indent)
			if image_commands.get(path, {}).has(row.line):
				if image_commands[path][row.line].has("registrations"): skip_indent = row.indent
				var declarations := image_commands_for(image_commands[path][row.line])
				if indent == 0:
					chunk += "initialize %d:\n" % int(origin.get("offset", offset))
					prefix = "    "
				if declarations.is_empty(): declarations.append("pass")
				for declaration in declarations:
					output_origins[path][emitted_lines + chunk.count("\n") + 1] = origin.duplicate()
					chunk += prefix + declaration + "\n"
				continue
			if math_imports.get(path, {}).has(row.line):
				for assignment in math_imports[path][row.line]: chunk += prefix + "set " + assignment + "\n"
				continue
			if command == "import base64" and conditional_indents.is_empty():
				chunk += prefix + "pass # Embedded image bytes use the native image decoder.\n"
				provenance.append({"file": path, "line": row.line, "target_line": emitted_lines + chunk.count("\n"), "kind": "native-image-decoder"})
				continue
			if command == "pass": chunk += prefix + "pass\n"; continue
			if command.begins_with("def ") or command.begins_with("class "):
				var helper: String = persistent_helpers.get(path, {}).get(row.line, "")
				if helper.is_empty(): problem(path, row.line, "Register a GDScript implementation for " + command)
				else:
					var kind := "persistent-helper"
					if helper.begins_with("drag:"): kind = "drag-callback"
					elif helper.begins_with("button:"): kind = "button-action"
					elif helper.begins_with("record:"): kind = "record-factory"
					elif helper.begins_with("function:"): kind = "native-function"
					provenance.append({"file": path, "line": row.line, "kind": kind, "pattern": helper.trim_prefix("button:").trim_prefix("drag:").trim_prefix("record:").trim_prefix("function:")})
					output_origins[path].erase(emitted_lines + 1)
				skip_indent = row.indent
				continue
			if command.ends_with(":"):
				if not (command.begins_with("if ") or command.begins_with("elif ") or command == "else:" or python_indent == 0 and command.begins_with("for ")):
					problem(path, row.line, "Control flow requires a native initializer: " + command)
					skip_indent = row.indent
				else:
					conditional_indents.append(row.indent)
					chunk += prefix + native_references(command, path, row.line) + "\n"
				continue
			if command.begins_with('"""') or command.begins_with("'''"): continue
			if python_indent == 0 and conditional_indents.is_empty() and command.contains("move_transitions"):
				var parser := Expr.new()
				var call := parser.parse(command)
				if parser.error.is_empty() and call.type == "Call" and Names.new().call_name(call.func) in ["define.move_transitions", "_define.move_transitions"]:
					var family := preload("res://addons/rendot/language/import_initializers.gd").movement_family(call)
					if family.has("error"): problem(path, row.line, family.error)
					else:
						for declaration in family.declarations: chunk += prefix + declaration + "\n"
						provenance.append({"file": path, "line": row.line, "target_line": emitted_lines + 1, "kind": "movement-family"})
					continue
			if stage_additions.get(path, {}).has(row.line):
				var additions: Array = stage_additions[path][row.line]
				if indent == 0 and not additions.is_empty():
					chunk += "initialize %d:\n" % int(origin.get("offset", offset))
					prefix = "    "
				for update in additions: chunk += prefix + update + "\n"
				continue
			if conditional_indents.is_empty() and (python_indent == 0 or row.indent == 0):
				var canvas := {}
				if configuration(command, path, row.line, canvas):
					if canvas.has("planes"):
						if indent == 0:
							chunk += "initialize %d:\n" % int(origin.get("offset", offset))
							prefix = "    "
						chunk += prefix + "set config.perspective = " + JSON.stringify(canvas.planes, "", true, true) + "\n"
					continue
			var reader := Compiler.new()
			reader.program = {"expressions": {}, "transforms": {}, "definitions": {}}
			var statement := reader.python_statement(command)
			var writer := Writer.new()
			writer.call_aliases = call_aliases
			var converted := ""
			if statement.type in ["Assign", "Expr"] and statement.value.get("type") == "Call" and Names.new().call_name(statement.value.func) in ["renpy.get_clipboard_text", "renpy.fetch"]:
				if indent == 0 or python_indent == 0: writer.errors.append("Platform access requires a live scenario.")
				else: converted = prefix + platform_invocation(statement, writer) + "\n"
			elif statement.type == "ContextCall":
				var invocation := context_invocation(statement, origin, writer) if indent > 0 else ""
				if invocation.is_empty(): writer.errors.append("Use a supported direct interaction in renpy.invoke_in_new_context or a native label.")
				else: converted = prefix + invocation + "\n"
			else:
				converted = writer.statements([statement], 4 if indent == 0 else indent)
			for issue in reader.issues: problem(path, row.line, issue.message)
			for error in writer.errors: problem(path, row.line, error)
			provenance.append({"file": path, "line": row.line, "target_line": emitted_lines + 1, "kind": "native-command"})
			# An unresolved operation must remain visible to the native compiler.
			if indent == 0:
				chunk += "initialize %d:\n" % int(origin.get("offset", offset))
				prefix = "    "
			chunk += converted if reader.issues.is_empty() and writer.errors.is_empty() else prefix + "invoke migration.pending(" + JSON.stringify("%s:%d" % [origin.file, origin.line]) + ")\n"
		else:
			if row.indent == 0 and command.begins_with("define ") and RegEx.create_from_string("^define\\s+config\\.defer_tl_scripts\\s*=\\s*(True|False)$").search(command):
				if settings.has("defer_translation_loading"):
					problem(path, row.line, "Choose one deferred translation loading policy.")
				settings.defer_translation_loading = command.ends_with("True")
				continue
			if row.indent == 0 and configuration(command.trim_prefix("define "), path, row.line): continue
			chunk += prefix + native_references(text, path, row.line) + "\n"
	chunks.append(chunk)
	return "".join(chunks)

# Lower direct platform calls to resumable Godot interactions, never to
# evaluable expressions in initializers, preview bindings or conditions.
func platform_invocation(statement: Dictionary, writer: Writer) -> String:
	var call: Dictionary = statement.value
	var name := Names.new().call_name(call.func)
	var clipboard := name == "renpy.get_clipboard_text"
	var fields := [] if clipboard else ["url", "method", "data", "json", "content_type", "timeout", "result", "params", "headers"]
	var values := {}
	if call.args.size() > fields.size() or statement.get("targets", []).size() > 1:
		writer.errors.append("Invalid arguments or assignment for " + name)
		return ""
	for i in call.args.size(): values[fields[i]] = call.args[i]
	for item in call.keywords:
		if item.arg not in fields or values.has(item.arg):
			writer.errors.append("Invalid or repeated argument for " + name + ": " + str(item.arg))
			return ""
		values[item.arg] = item.value
	if not clipboard and not values.has("url") or values.has("json") and values.has("data") and [values.json, values.data].all(func(v): return v.type == "Constant" and v.value != null):
		writer.errors.append("HTTP requests require a URL and at most one body.")
		return ""
	var args := PackedStringArray(['"operation": "clipboard_text"' if clipboard else '"operation": "fetch"'])
	for key in values: args.append(JSON.stringify(key) + ": " + writer.expression(values[key]))
	var target := "" if statement.type == "Expr" else " -> " + writer.expression(statement.targets[0])
	uses_platform_request = true
	return 'invoke story.interact("platform_request", {' + ", ".join(args) + '})' + target

# Capture arguments in the caller. The generated label uses the same native
# context, parameter scope and return path as an authored conversation.
func context_invocation(statement: Dictionary, origin: Dictionary, writer: Writer) -> String:
	var call: Dictionary = statement.value
	if call.args.is_empty() or statement.targets.size() > 1: return ""
	var function := Names.new().call_name(call.args[0])
	var command := function in ["renpy.pause", "renpy.say", "renpy.call_screen", "renpy.with_statement"]
	if not command and function not in ["renpy.input", "renpy.display_menu", "renpy.movie_cutscene", "renpy.context_nesting_level", "renpy.notify"]: return ""
	if function in ["renpy.pause", "renpy.with_statement"] and not statement.targets.is_empty(): command = false
	if command and function != "renpy.call_screen" and not statement.targets.is_empty(): return ""
	var inner := {"type": "Call", "func": call.args[0], "args": [], "keywords": []}
	var parameters := PackedStringArray()
	var arguments := PackedStringArray()
	var capture := func(node: Dictionary) -> Dictionary:
		if node.type == "Constant": return node
		var key := "context_arg_" + str(parameters.size() + 1)
		parameters.append(key)
		arguments.append(writer.expression(node))
		return {"type": "Name", "id": key}
	for index in range(1, call.args.size()):
		var argument: Dictionary = call.args[index]
		if function == "renpy.say" and index == 1 and argument.type == "Name": inner.args.append(argument)
		else: inner.args.append(capture.call(argument))
	var clear := ""
	var supplied := {}
	for keyword in call.keywords:
		if supplied.has(keyword.arg): return ""
		supplied[keyword.arg] = true
		if keyword.arg == "_clear_layers": clear = "_clear_layers=" + writer.expression(keyword.value)
		else: inner.keywords.append({"arg": keyword.arg, "value": capture.call(keyword.value)})
	var body := PackedStringArray()
	if command:
		body = writer.scenario_statement(inner, [])
		if body.is_empty(): return ""
		body.append("return _return" if function == "renpy.call_screen" else "return")
	else:
		parameters.append("context_result=None")
		body.append("invoke " + writer.expression(inner) + " -> context_result")
		body.append("return context_result")
	if not writer.errors.is_empty(): return ""
	var label := "context_" + function.get_slice(".", 1) + "_" + str(origin.line)
	while reserved_labels.has(label): label += "_call"
	reserved_labels[label] = true
	var lines := PackedStringArray(["label " + label + "(" + ", ".join(parameters) + "):"])
	for line in body: lines.append("    " + line)
	context_labels[label] = {"lines": lines, "origin": origin}
	arguments.insert(0, JSON.stringify(label))
	if not clear.is_empty(): arguments.append(clear)
	var target := " -> " + writer.expression(statement.targets[0]) if not statement.targets.is_empty() else ""
	return "invoke story.call_in_new_context(" + ", ".join(arguments) + ")" + target

func native_references(source: String, path: String, line: int) -> String:
	# Rewrite complete qualified API tokens in otherwise retained scenario
	# syntax. Literal text, asset paths and longer object names remain verbatim.
	# Source compilation and the native preflight validate their call semantics.
	var parser := Expr.new()
	var tokens := parser.lex(source)
	if not parser.error.is_empty(): return source
	var result := ""
	var copied := 0
	var index := 0
	var stage_clause := ""
	while index < tokens.size():
		if tokens[index].kind != "name": index += 1; continue
		if tokens[0].text in ["show", "scene", "hide", "image"] and tokens[index].text in ["expression", "at", "with", "zorder", "as", "onlayer", "behind"]: stage_clause = tokens[index].text
		var end := index
		var name: String = tokens[index].text
		while end + 2 < tokens.size() and tokens[end + 1].text == "." and tokens[end + 2].kind == "name":
			end += 2
			name += "." + str(tokens[end].text)
		var named_header: bool = index == 1 and tokens[0].text in ["define", "default", "label", "menu", "image", "jump", "call", "play", "queue", "stop", "show", "hide", "scene"]
		var voice_statement: bool = name == "voice" and index == 0 and (end + 1 >= tokens.size() or tokens[end + 1].text != "(")
		var set_statement: bool = name == "set" and index == 0 and (end + 1 >= tokens.size() or tokens[end + 1].text != "(")
		var keyword_name: bool = end + 1 < tokens.size() and tokens[end + 1].text == "="
		var stage_name: bool = (name == "set" or name in preload("res://addons/rendot/runtime/dialogue_voice.gd").SOURCE_FUNCTIONS) and tokens[0].text in ["show", "scene", "hide", "image"] and stage_clause in ["", "as", "onlayer", "behind"]
		var mapped: String = API.SOURCE_NAMES.get(name, "")
		if name.begins_with("_warper.") and name.trim_prefix("_warper.") in preload("res://addons/rendot/presentation/atl.gd").CURVES: mapped = JSON.stringify(name.trim_prefix("_warper."))
		if end + 1 < tokens.size() and tokens[end + 1].text == "(": mapped = call_aliases.get(name, mapped)
		if not mapped.is_empty() and not named_header and not voice_statement and not set_statement and not keyword_name and not stage_name:
			result += source.substr(copied, tokens[index].start - copied) + mapped
			copied = tokens[end].end
		elif API.SOURCE_PLATFORMS.has(name):
			result += source.substr(copied, tokens[index].start - copied) + "platform.is_target(" + JSON.stringify(API.SOURCE_PLATFORMS[name]) + ")"
			copied = tokens[end].end
		elif not named_header and (name == "renpy" or name.begins_with("renpy.")):
			problem(path, line, "Provide a native replacement for " + name + ".")
			var pending := "migration.pending"
			if end + 1 >= tokens.size() or tokens[end + 1].text != "(":
				pending += "(" + JSON.stringify("%s:%d" % [path, line]) + ")"
			result += source.substr(copied, tokens[index].start - copied) + pending
			copied = tokens[end].end
		index = end + 1
	if copied == 0: return source
	provenance.append({"file": path, "line": line, "kind": "native-api-reference"})
	return result + source.substr(copied)

func configuration(source: String, path: String, line: int, canvas := {}) -> bool:
	if preload("res://addons/rendot/language/import_initializers.gd").console_setting(source):
		provenance.append({"file": path, "line": line, "kind": "development-setting", "replacement": "Godot debugger and RenDot debug launch"})
		return true
	var parser := Expr.new()
	var node := parser.parse(source)
	if parser.error.is_empty() and node.type == "Call":
		var name := Names.new().call_name(node.func)
		if not custom_dialogue_prefixes and not resource_reads.has("config.character_id_prefixes") and name == "config.character_id_prefixes.append" and node.args.size() == 1 and node.args[0].get("value") == "namebox" and node.keywords.is_empty():
			return true
		var search_directory := preload("res://addons/rendot/language/import_initializers.gd").search_directory(node)
		if not search_directory.is_empty():
			provenance.append({"file": path, "line": line, "kind": "asset-search", "directory": search_directory, "replacement": "Imported asset aliases"})
			return true
		if preload("res://addons/rendot/language/import_initializers.gd").export_call(node):
			provenance.append({"file": path, "line": line, "kind": "export-rule", "source": source, "replacement": "Godot export presets"})
			return true
		if name == "achievement.register" and settings.has("achievements") and not preload("res://addons/rendot/language/import_initializers.gd").achievement(node).is_empty():
			provenance.append({"file": path, "line": line, "kind": "resource", "property": "achievements"})
			return true
		if name == "renpy.music.set_mixer":
			provenance.append({"file": path, "line": line, "kind": "resource", "property": "audio_channel_mixers"})
			return true
		if name == "renpy.music.register_channel":
			# The import compiler already validates argument constancy and mixer names.
			var channel: String = str(node.args[0].get("value", "")) if not node.args.is_empty() else ""
			for item in node.keywords:
				if item.arg == "name": channel = str(item.value.get("value", ""))
			if channel_registrations.has(channel): problem(path, line, "Repeated channel registration requires an explicit ordered native configuration decision: " + channel)
			channel_registrations[channel] = {"file": path, "line": line}
			provenance.append({"file": path, "line": line, "kind": "resource", "property": "audio_channel_mixers"})
			return true
		if name == "gui.init" and node.args.size() in [2, 3] and node.args.slice(0, 2).all(func(arg): return arg.type == "Constant"):
			var fov := preload("res://addons/rendot/language/import_initializers.gd").canvas_fov(node)
			if fov <= 0:
				problem(path, line, "gui.init requires a literal field of view between 0 and 180 degrees.")
				return true
			if (resource_reads.has("config.screen_width") or resource_reads.has("config.screen_height")) and not canvas_reads_after_init or settings.has("design_size"):
				problem(path, line, "Canvas dimensions are read or assigned during initialization; resolve ordering before extracting the native canvas.")
				return true
			if not node.args.slice(0, 2).all(func(arg): return (arg.value is int or arg.value is float) and is_finite(float(arg.value)) and arg.value > 0):
				problem(path, line, "Canvas dimensions must be finite positive numbers.")
				return true
			settings.design_size = [node.args[0].value, node.args[1].value]
			if fov != 75.0 or resource_reads.has("config.perspective"):
				canvas.planes = preload("res://addons/rendot/presentation/stage_plane.gd").defaults(node.args[0].value, fov)
			provenance.append({"file": path, "line": line, "kind": "resource", "property": "design_size"})
			return true
	var tokens := Expr.new()
	tokens.tokens = tokens.lex(source)
	if tokens.tokens.is_empty(): return false
	var target := tokens.expression(0)
	if not tokens.accept("="): return false
	var assigned := tokens.expression(0)
	if not tokens.error.is_empty() or tokens.cursor != tokens.tokens.size(): return false
	if Names.new().call_name(target) == "config.auto_voice" and not resource_reads.has("config.auto_voice") and assigned.type == "Constant" and assigned.value is String:
		settings.automatic_voice_pattern = assigned.value
		provenance.append({"file": path, "line": line, "kind": "resource", "property": "automatic_voice_pattern"})
		return true
	if Names.new().call_name(target) == "config.afm_voice_delay" and not resource_reads.has("config.afm_voice_delay") and assigned.type == "Constant" and (assigned.value is int or assigned.value is float) and is_finite(float(assigned.value)) and assigned.value >= 0:
		settings.auto_forward_voice_delay = assigned.value
		provenance.append({"file": path, "line": line, "kind": "resource", "property": "auto_forward_voice_delay"})
		return true
	return false
