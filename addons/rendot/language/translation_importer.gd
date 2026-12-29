@tool
extends RefCounted
## Convert text, dialogue and language-specific data without running source code.
const Document = preload("res://addons/rendot/language/source_document.gd")
const Expr = preload("res://addons/rendot/language/expression_parser.gd")
const TranslatedStyle = preload("res://addons/rendot/language/translated_style.gd")
var catalogs := {}
var issues: Array = []
# An identical clear is already performed by the native story. Match it
# against the source program before consuming it in a translated block.
static func source_clears(program: Dictionary, aliases: Dictionary) -> Dictionary:
	var result := {}
	var label := ""
	var ops: Array = program.get("instructions", [])
	var ids: Dictionary = program.get("dialogue_ids", {})
	for index in ops.size():
		var op: Dictionary = ops[index]
		if op.op == "label": label = op.name.replace(".", "_") + "_"
		if op.op != "statement" or op.get("command") != "nvl clear" or not op.get("window", {}).is_empty(): continue
		var following: Dictionary = ops[index + 1] if index + 1 < ops.size() else {}
		if following.get("op") == "say" and following.file == op.file:
			result[following.identifier] = "prefix"
			# Older translation IDs included the leading clear in the digest.
			if ids.get(following.identifier, {}).get("explicit", true): continue
			var spelling := preload("res://addons/rendot/language/dialogue_code.gd").statement(following, false)
			var base := label + ("nvl clear\r\n" + spelling + "\r\n").md5_text().left(8)
			var key := base
			var suffix := 0
			while aliases.has(key):
				suffix += 1
				key = base + "_" + str(suffix)
			if not ids.has(key):
				aliases[key] = following.identifier
				result[key] = "prefix"
		else:
			# Older say-only digests used an empty input for a block without dialogue.
			for spelling in ["nvl clear\r\n", ""]:
				var base := label + str(spelling).md5_text().left(8)
				var key := base
				var suffix := 0
				while result.has(key) or ids.has(key):
					suffix += 1
					key = base + "_" + str(suffix)
				result[key] = "standalone"
	return result

func compile(sources: Dictionary, program: Dictionary = {}) -> Dictionary:
	var aliases := {}
	var clears := source_clears(program, aliases) if not sources.is_empty() else {}
	var dialogue_blocks := {}
	catalogs = {}
	issues = []
	for file in sources:
		var language := ""
		var identifier := ""
		var old
		var old_line := 1
		var active := false
		var voice := ""
		var voice_line := 1
		var first := false
		var standalone_clear := false
		var assignments := []
		var style_values := {}
		var style_indent := 0
		var commands := []
		for row in Document.rows(sources[file]):
			if row.indent == 0:
				finish_commands(file, commands)
				commands = []
				if not assignments.is_empty():
					collect_assignments(file, language, assignments)
					assignments = []
				if not voice.is_empty(): issue(file, voice_line, "Translation has a recording without a following dialogue line.")
				voice = ""
				if old != null:
					issue(file, old_line, "Translation has no matching new string before the next block.")
					old = null
				var style := TranslatedStyle.header.search(row.text)
				if style != null:
					language = "" if style.get_string(1) == "None" else style.get_string(1)
					identifier = "style"
					active = style.get_string(4) == ":"
					style_indent = 0
					var catalog: Dictionary = catalogs.get_or_add(language, {"strings": {}, "dialogue": {}})
					style_values = catalog.get_or_add("styles", {}).get_or_add(style.get_string(2), {})
					var inline := style.get_string(3).strip_edges()
					if not inline.is_empty(): TranslatedStyle.collect(inline, style_values, file, row.line, issues)
					elif not active: issue(file, row.line, "Expected translated style properties.")
					continue
				var header := RegEx.create_from_string("^translate\\s+(\\w+)\\s+([\\w.]+)\\s*:$").search(row.text)
				active = header != null
				if not active:
					issue(file, row.line, "Unsupported translation block: " + row.text.get_slice("\n", 0))
					continue
				language = "" if header.get_string(1) == "None" else header.get_string(1)
				identifier = header.get_string(2)
				first = true
				standalone_clear = false
				if identifier == "style":
					active = false
					issue(file, row.line, "Executable translation requires native adaptation: " + identifier)
					continue
				if identifier not in ["python", "strings"]:
					var blocks: Dictionary = dialogue_blocks.get_or_add(language, {})
					var key: String = aliases.get(identifier, identifier)
					if blocks.has(key):
						active = false
						issue(file, row.line, "Duplicate dialogue translation for %s. First declared at %s." % [identifier, blocks[key]])
						continue
					blocks[key] = "%s:%d" % [file, row.line]
				catalogs.get_or_add(language, {"strings": {}, "dialogue": {}})
				old = null
				continue
			if identifier == "style":
				if style_indent == 0: style_indent = row.indent
				if not active or row.indent != style_indent: issue(file, row.line, "Unexpected translated style indentation.")
				else: TranslatedStyle.collect(row.text, style_values, file, row.line, issues)
				continue
			if not active: continue
			if identifier == "python":
				assignments.append(row)
				continue
			if identifier == "strings":
				var command: String = row.text.get_slice(" ", 0)
				var parser := Expr.new()
				# Ren'Py old/new strings use Python literal escaping, which preserves unknown escapes.
				parser.preserve_unknown_string_escapes = true
				var value: Dictionary = parser.parse(row.text.substr(command.length()).strip_edges())
				if command not in ["old", "new"] or not parser.error.is_empty() or value.type != "Constant" or not value.value is String:
					issue(file, row.line, "Expected a literal old/new translation pair.")
					continue
				if command == "old":
					if old != null: issue(file, old_line, "Translation has no matching new string before the next old string.")
					old = value.value
					old_line = row.line
				elif old != null:
					if catalogs[language].strings.has(old) and catalogs[language].strings[old] != value.value:
						issue(file, row.line, "Conflicting translations for the same source string.")
					else: catalogs[language].strings[old] = value.value
					old = null
				else: issue(file, row.line, "Translation has no matching old string.")
			else:
				if first and row.text == "nvl clear" and clears.has(identifier):
					first = false
					standalone_clear = clears[identifier] == "standalone"
					continue
				first = false
				if standalone_clear:
					issue(file, row.line, "A standalone NVL clear translation cannot add dialogue or logic.")
					continue
				if row.text.begins_with("voice "):
					var parser := Expr.new()
					var value: Dictionary = parser.parse(row.text.trim_prefix("voice "))
					if not parser.error.is_empty() or value.get("type") != "Constant" or not value.get("value") is String or value.value.is_empty():
						issue(file, row.line, "Translated voice requires a literal audio filename.")
					else:
						voice = value.value
						voice_line = row.line
					continue
				var tokens: Array = Expr.new().lex(row.text)
				if row.text == "pass": continue
				var command := media_command(row.text)
				if not command.is_empty():
					command.line = row.line
					commands.append(command)
					continue
				var invalid_id := false
				for i in range(1, tokens.size() - 1):
					if tokens[i].kind != "name" or tokens[i].text != "id" or tokens[i - 1].kind != "literal" and tokens[i - 1].text not in ["nointeract", ")"]: continue
					if tokens[i + 1].kind != "name" or tokens[i + 1].text != identifier:
						issue(file, row.line, "Dialogue id does not match the translation block " + identifier + ".")
						invalid_id = true
					else:
						tokens.remove_at(i + 1)
						tokens.remove_at(i)
					break
				if invalid_id: continue
				for i in tokens.size():
					var multiple := Document.say_multiple(tokens, i)
					if multiple.is_empty(): continue
					if multiple.get("end", -1) == tokens.size(): tokens.resize(i)
					break
				var interacts := true
				if not tokens.is_empty() and tokens[-1].text == "nointeract":
					interacts = false
					tokens.pop_back()
				var forbidden := ["scene", "show", "hide", "play", "queue", "stop", "jump", "call", "return", "pause", "with", "window", "nvl", "python", "if", "elif", "else", "menu", "define", "default", "image", "voice"]
				var named: bool = tokens.size() == 2 and tokens[0].kind == "literal" and tokens[0].value is String
				if tokens.is_empty() or tokens[-1].kind != "literal" or not tokens[-1].value is String or tokens[0].text in forbidden or (tokens.size() > 1 and (tokens.size() != 2 or tokens[0].kind != "name" and not named)):
					issue(file, row.line, "Dialogue translation contains logic requiring adaptation.")
					continue
				var dialogue: Array = catalogs[language].dialogue.get_or_add(identifier, [])
				var entry := {"who": tokens[0].text if tokens[0].kind == "name" else "", "text": tokens[-1].value}
				if named: entry["name"] = tokens[0].value
				if not commands.is_empty():
					if not program.get("dialogue_ids", {}).has(aliases.get(identifier, identifier)):
						issue(file, commands[0].line, "Translated media requires a matching source dialogue ID.")
					else:
						entry["commands"] = commands
						entry["commands_file"] = file
					commands = []
				if not interacts: entry["interact"] = false
				if not voice.is_empty():
					entry["voice"] = voice
					entry["voice_location"] = [file, voice_line]
					voice = ""
				dialogue.append(entry)
		finish_commands(file, commands)
		if not assignments.is_empty(): collect_assignments(file, language, assignments)
		if old != null: issue(file, old_line, "Translation ends without a new string.")
		if not voice.is_empty(): issue(file, voice_line, "Translation has a recording without a following dialogue line.")
	for language in catalogs:
		var readings: Dictionary = catalogs[language].dialogue
		for key in aliases:
			if not readings.has(key) or readings.has(aliases[key]): continue
			readings[aliases[key]] = readings[key]
			readings.erase(key)
	return {"catalogs": catalogs, "issues": issues}

func finish_commands(file: String, commands: Array) -> void:
	if not commands.is_empty(): issue(file, commands[0].line, "Translated media requires a following dialogue line.")

static var stage_pattern := RegEx.create_from_string("^(scene|show|hide)(?:\\s+([\\w-]+(?:\\s+[\\w-]+)*))?$")
static var audio_pattern := RegEx.create_from_string("^(play|queue|stop)\\s+(music|sound)(?:\\s+(.+))?$")

static func media_command(text: String) -> Dictionary:
	var stage := stage_pattern.search(text)
	if stage:
		var image := stage.get_string(2)
		if image.is_empty() and stage.get_string(1) != "scene": return {}
		for word in image.split(" "):
			if word in ["at", "as", "behind", "onlayer", "zorder", "with", "screen", "expression", "layer"]: return {}
		return {"op": stage.get_string(1), "image": image}
	var audio := audio_pattern.search(text)
	if not audio: return {}
	var op := audio.get_string(1)
	var path := audio.get_string(3)
	if op == "stop":
		if not path.is_empty(): return {}
		return {"op": op, "channel": audio.get_string(2)}
	var parser := Expr.new()
	var value := parser.parse(path)
	if not parser.error.is_empty() or value.get("type") != "Constant" or not value.get("value") is String or value.value.is_empty(): return {}
	return {"op": op, "channel": audio.get_string(2), "asset": value.value}

# Reuse source expression and conditional parsing, then restrict the catalog
# to ordinary data. Keep literal interface profiles editable as before.
func collect_assignments(file: String, language: String, rows: Array) -> void:
	var reader := preload("res://addons/rendot/language/native_compiler.gd").new()
	reader.file = file
	reader.rows = rows
	reader.program = {"expressions": {}, "transforms": {}, "definitions": {}}
	var commands := reader.python_children(0)
	if reader.cursor < rows.size(): issue(file, rows[reader.cursor].line, "Unexpected translation indentation.")
	for problem in reader.issues: issue(file, problem.line, problem.message)
	if not reader.issues.is_empty(): return
	var catalog: Dictionary = catalogs[language]
	var names := preload("res://addons/rendot/language/expressions.gd").new()
	var first := 0
	for command in commands:
		if first >= rows.size():
			issue(file, rows.back().line, "Unexpected translation statement.")
			return
		var line: int = rows[first].line
		first += 1
		while first < rows.size() and (rows[first].indent > rows[0].indent or rows[first].text.begins_with("elif ") or rows[first].text == "else:"): first += 1
		if command.type == "Assign" and command.value.type == "Constant" and command.value.value is String:
			var targets: Array = command.targets.map(func(target): return names.call_name(target))
			if targets == ["config.window_title"]:
				catalog["window_title"] = command.value.value
				continue
			if targets.all(func(name): return name.begins_with("gui.") and name.count(".") == 1 and name.ends_with("font")):
				for target in targets: catalog.get_or_add("gui", {})[target.trim_prefix("gui.")] = command.value.value
				continue
		if not supported_assignment(command):
			issue(file, line, "Use ordinary state or GUI assignments and data expressions in a language block.")
			continue
		catalog.get_or_add("assignments", []).append(command)

static func supported_assignment(command: Dictionary) -> bool:
	if command.type == "If":
		return not command.body.is_empty() and data_expression(command.test) and command.body.all(supported_assignment) and command.orelse.all(supported_assignment)
	if command.type == "Expr": return command.value == {"type": "Name", "id": "pass"}
	if command.type not in ["Assign", "AugAssign"] or not data_expression(command.value): return false
	for target in command.targets if command.type == "Assign" else [command.target]:
		if target.type == "Attribute" and target.value.type == "Name" and target.value.id == "gui": continue
		if target.type != "Name" or target.id.begins_with("_") or target.id in ["config", "preferences", "persistent", "store", "gui", "audio", "build", "bubble", "renpy", "style"]: return false
	return true

static func data_expression(node) -> bool:
	if node is Array: return node.all(data_expression)
	if not node is Dictionary: return true
	if node.get("type") == "Call":
		if node.func.type != "Name" or node.func.id not in preload("res://addons/rendot/language/value_operations.gd").BUILTIN_ARITIES: return false
	return node.values().all(data_expression)

func issue(file: String, line: int, message: String) -> void:
	issues.append({"file": file, "line": line, "code": "translation", "severity": "error", "message": message})
