@tool
extends RefCounted
## Convert literal font selections before the normal story, theme and screen
## importers resolve font names. Story values remain serializable asset paths.
const Group = preload("res://addons/rendot/presentation/font_group.gd")
const Parser = preload("res://addons/rendot/language/expression_parser.gd")
const Document = preload("res://addons/rendot/language/source_document.gd")
const INITIALIZERS = preload("res://addons/rendot/editor/persistent_helper_import.gd")
const PARAMETERS := {"add": ["font", "start", "end", "target", "target_increment"], "remap": ["cha", "target"]}
var resolver := preload("res://addons/rendot/editor/native_theme_import.gd").new()
var issues := []
var error := ""
var published := {}

func convert(sources: Dictionary, assets: Dictionary, root: String) -> void:
	resolver.assets = assets
	for path in sources:
		if "FontGroup" not in sources[path]: continue
		var lines: PackedStringArray = sources[path].split("\n")
		var rows := Document.rows(sources[path])
		var init_indent := -1
		for index in rows.size():
			var row: Dictionary = rows[index]
			if row.indent == 0:
				init_indent = rows[index + 1].indent if INITIALIZERS.initializer.search(row.text) and index + 1 < rows.size() else -1
			if "FontGroup" not in row.text or row.get("incomplete", false): continue
			var parser := Parser.new()
			parser.tokens = parser.lex(row.text)
			if not parser.error.is_empty(): continue
			var text: String = row.text
			var end: int = row.end
			# Work right-to-left to keep the original token offsets.
			for pos in range(parser.tokens.size() - 2, -1, -1):
				var token: Dictionary = parser.tokens[pos]
				if token.kind != "name" or token.text != "FontGroup" or parser.tokens[pos + 1].text != "(": continue
				if pos > 0 and parser.tokens[pos - 1].text in [".", "def", "class"]: continue
				parser.cursor = pos
				var node := parser.expression(100)
				if not parser.error.is_empty(): break
				var finish: int = parser.tokens[parser.cursor - 1].end
				var operations := []
				error = ""
				collect(node, operations)
				# Consecutive mutations in a top-level init block belong to this
				# declaration. Never fold a call across a branch or another read.
				if row.indent == init_indent and pos == 2 and parser.tokens[1].text == "=" and parser.cursor == parser.tokens.size():
					var name: String = parser.tokens[0].text
					for following in range(index + 1, rows.size()):
						var extra: Dictionary = rows[following]
						if extra.indent != init_indent or not extra.text.begins_with(name + "."): break
						var other := Parser.new()
						var call := other.parse(extra.text)
						if not other.error.is_empty() or call.get("type") != "Call" or not PARAMETERS.has(call.func.get("attr")): break
						collect(call, operations, name)
						end = extra.end
				var asset := publish(operations, root) if error.is_empty() else ""
				if not error.is_empty():
					issues.append({"severity": "error", "code": "font-group", "file": path, "line": row.line, "message": error})
					continue
				text = text.left(token.start) + JSON.stringify(asset) + text.substr(finish)
			if text == row.text: continue
			for line in range(row.line - 1, end): lines[line] = ""
			lines[row.line - 1] = " ".repeat(row.indent) + text
		sources[path] = "\n".join(lines)

func collect(node: Dictionary, operations: Array, receiver := "") -> void:
	if not error.is_empty(): return
	if not receiver.is_empty() and node.get("id") == receiver: return
	if node.get("type") != "Call":
		error = "A font group needs a literal FontGroup() constructor."
		return
	if receiver.is_empty() and node.func.get("id") == "FontGroup" and node.args.is_empty() and node.keywords.is_empty(): return
	var method: String = node.func.get("attr", "")
	if not PARAMETERS.has(method):
		error = "Only FontGroup().add(...) and .remap(...) are supported."
		return
	collect(node.func.value, operations, receiver)
	if not error.is_empty(): return
	var fields: Array = PARAMETERS[method]
	if node.args.size() > fields.size(): error = "Too many arguments for FontGroup." + method; return
	var arguments := {}
	for i in node.args.size(): arguments[fields[i]] = literal(node.args[i])
	for keyword in node.keywords:
		if keyword.arg not in fields or arguments.has(keyword.arg):
			error = "Unknown or repeated FontGroup argument " + keyword.arg + "."
			return
		arguments[keyword.arg] = literal(keyword.value)
	if not error.is_empty(): return
	for i in (3 if method == "add" else 2):
		if not arguments.has(fields[i]): error = "FontGroup." + method + " requires " + fields[i] + "."; return
	if method == "remap":
		var chars = arguments.cha
		if chars is String: chars = Array(chars.split(""))
		operations.append({"characters": chars if chars is Array else [chars], "target": arguments.target})
	else:
		if not arguments.font is String: error = "FontGroup.add requires a literal font path."; return
		if arguments.start == null: arguments = {"font": arguments.font}
		elif arguments.get("target") == null: arguments.erase("target")
		operations.append(arguments)

func literal(node: Dictionary):
	if node.get("type") == "Constant": return node.value
	if node.get("type") in ["Tuple", "List"]: return node.elts.map(literal)
	error = "FontGroup requires literal font names, Unicode values and options."
	return null

func publish(operations: Array, root: String) -> String:
	var key := JSON.stringify(operations).sha256_text().left(16)
	if published.has(key): return published[key]
	var rules: Array[Dictionary] = []
	for operation in operations:
		var rule: Dictionary = operation.duplicate()
		if rule.has("font"):
			resolver.errors.clear()
			rule.font = resolver.resource(Parser.constant(operation.font), "font")
			if rule.font == null: error = "FontGroup: " + " ".join(resolver.errors); return ""
		rules.append(rule)
	var group := Group.new()
	group.rules = rules
	if not group.error.is_empty(): error = group.error; return ""
	var name := "fonts/" + key + ".fontgroup.tres"
	var target := root.path_join(name)
	if DirAccess.make_dir_recursive_absolute(target.get_base_dir()) != OK or FileAccess.file_exists(target) or ResourceSaver.save(group, target) != OK:
		error = "Cannot publish font group at " + target + "."
		return ""
	group.take_over_path(target)
	resolver.assets[name] = target
	published[key] = name
	return name
