@tool
extends RefCounted
## Preserve the source release in native literals. Never load an SDK module.
const Parser = preload("res://addons/rendot/language/expression_parser.gd")
const Substitution = preload("res://addons/rendot/language/text_substitution.gd")
const COMPONENTS := ["major", "minor", "patch", "commit"]

static func read_release(game: String, include_notice := false) -> Dictionary:
	if game.trim_suffix("/").get_file() != "game": return {}
	var project := game.trim_suffix("/").get_base_dir()
	var engine := project.path_join("renpy")
	if not DirAccess.dir_exists_absolute(engine):
		var sdk := project.get_base_dir()
		if not sdk.get_file().begins_with("renpy-") or not sdk.ends_with("-sdk"): return {}
		engine = sdk.path_join("renpy")
	var metadata := version_metadata(engine.path_join("vc_version.py"))
	if include_notice:
		var notice := license_notice(engine.path_join("common/00library.rpy"))
		if not notice.is_empty(): metadata["license"] = notice
	return metadata

static func license_notice(path: String) -> String:
	if not FileAccess.file_exists(path): return ""
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > 1048576: return ""
	var result := ""
	while not file.eof_reached():
		var line := file.get_line().strip_edges()
		if not line.begins_with("renpy.license = "): continue
		var parser := Parser.new()
		var node := parser.parse(line.trim_prefix("renpy.license = "))
		if not result.is_empty() or not parser.error.is_empty(): return ""
		if node.type == "Call" and node.func.get("id") == "_" and node.args.size() == 1 and node.keywords.is_empty():
			node = node.args[0]
		if node.type != "Constant" or not node.value is String: return ""
		result = node.value
	return result

static func version_metadata(path: String) -> Dictionary:
	if not FileAccess.file_exists(path): return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > 8192: return {}
	var release := {}
	while not file.eof_reached():
		var line := file.get_line().strip_edges()
		if line.is_empty() or line.begins_with("#"): continue
		var parts := line.split("=", true, 1)
		if parts.size() != 2: return {}
		var key := parts[0].strip_edges()
		if key not in ["branch", "official", "nightly", "dirty", "version", "version_name"] or release.has(key): return {}
		var parser := Parser.new()
		var literal := parser.parse(parts[1])
		if not parser.error.is_empty() or literal.type != "Constant": return {}
		release[key] = literal.value
	if release.get("official") != true or release.get("nightly") != false or release.get("dirty", false) != false: return {}
	if not release.get("version") is String or not release.get("version_name") is String: return {}
	if not RegEx.create_from_string("^[0-9]{1,3}\\.[0-9]{1,3}\\.[0-9]{1,3}\\.[0-9]{8}$").search(release.version): return {}
	var parts := []
	for part in release.version.split("."): parts.append(int(part))
	return {"version_string": "Ren'Py " + release.version, "version_only": release.version,
		"version_name": release.version_name, "version_tuple": parts}

static func expand(source: String, release: Dictionary, substitute := true) -> String:
	if release.is_empty() or ("renpy.version" not in source and "renpy.license" not in source): return source
	var parser := Parser.new()
	parser.preserve_unknown_string_escapes = true
	var tokens := parser.lex(source)
	if not parser.error.is_empty(): return source
	var result := ""
	var start := 0
	for index in tokens.size():
		var token: Dictionary = tokens[index]
		if token.start < start: continue
		if substitute and token.kind == "literal" and token.value is String and ("[renpy.version" in token.value or "[renpy.license" in token.value):
			var text := expand_fields(token.value, release)
			if text != token.value and not source.substr(token.start, token.end - token.start).contains("\n"):
				result += source.substr(start, token.start - start) + JSON.stringify(text)
				start = token.end
			continue
		if token.text != "renpy" or index + 2 >= tokens.size() or tokens[index + 1].text != ".": continue
		if index > 0 and tokens[index - 1].text == ".": continue
		var end := index + 2
		var key: String = tokens[end].text
		if key == "version" and end + 2 < tokens.size() and tokens[end + 1].text == "(":
			var arg := end + 2
			if arg + 2 < tokens.size() and tokens[arg].text == "tuple" and tokens[arg + 1].text == "=": arg += 2
			if tokens[arg].text == ")" and arg == end + 2:
				key = "version_string"
				end = arg
			elif arg + 1 < tokens.size() and tokens[arg].text in ["True", "False"] and tokens[arg + 1].text == ")":
				key = "version_tuple" if tokens[arg].text == "True" else "version_string"
				end = arg + 1
		if not release.has(key): continue
		var value = release[key]
		if key == "version_tuple" and end + 2 < tokens.size() and tokens[end + 1].text == "." and tokens[end + 2].text in COMPONENTS:
			value = value[COMPONENTS.find(tokens[end + 2].text)]
			end += 2
		if end + 1 < tokens.size() and tokens[end + 1].text in ["=", "+=", "-=", "("]: continue
		if source.substr(token.start, tokens[end].end - token.start).contains("\n"): continue
		result += source.substr(start, token.start - start) + JSON.stringify(value)
		start = tokens[end].end
	return result + source.substr(start)

static func expand_fields(text: String, release: Dictionary) -> String:
	var fields := Substitution.new().fields(text)
	fields.reverse()
	for field in fields:
		if field.has("prefix") or not (field.expression.begins_with("renpy.version") or field.expression == "renpy.license"): continue
		var expression := expand(field.expression, release, false)
		if expression == field.expression: continue
		var original := text.substr(field.start, field.end - field.start)
		text = text.left(field.start) + original.replace(field.expression, "(" + expression + ")") + text.substr(field.end)
	return text
