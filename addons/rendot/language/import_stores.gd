@tool
extends RefCounted
## Named Ren'Py stores become ordinary dictionaries before native conversion.
const Document = preload("res://addons/rendot/language/source_document.gd")
const Expr = preload("res://addons/rendot/language/expression_parser.gd")
const SPECIAL := ["persistent", "preferences", "config", "gui", "audio", "build", "bubble", "renpy", "store", "style", "director", "achievement", "iap", "steam", "ui", "im"]
var header := RegEx.create_from_string("^((?:init\\s+(?:-?\\d+\\s+)?)?python)\\s+in\\s+([a-zA-Z_]\\w*(?:\\.\\w+)*)\\s*:$")
var binding := RegEx.create_from_string("^([a-zA-Z_]\\w*)\\s*(?:(?:[+*/%|-]|//|\\*\\*)?=)(?!=)")
var imported := RegEx.create_from_string("^from\\s+store(?:\\.([a-zA-Z_]\\w*(?:\\.\\w+)*))?\\s+import\\s+([a-zA-Z_]\\w*)(?:\\s+as\\s+([a-zA-Z_]\\w*))?$")
var scopes := {}
var roots := {}
var explicit := {}
var statements := {}

func collect(path: String, source: String) -> void:
	if path.begins_with("tl/") or path.get_extension() != "rpy": return
	if "python" not in source and "define" not in source and "default" not in source and "from store" not in source: return
	var scope := ""
	var depth := -1
	for row in Document.rows(source):
		if row.indent <= depth:
			depth = -1
			scope = ""
		var text: String = row.text
		if row.indent == 0 and (text.begins_with("define ") or text.begins_with("default ")):
			var key: String = Document.declaration_header(text).get("name", "")
			if not key.contains("."): explicit[key] = true
			else:
				var store_path := key.left(key.rfind("."))
				if register(store_path): scopes[store_path][key.get_slice(".", key.count("."))] = true
		var found := header.search(text)
		if found and register(found.get_string(2)):
			scope = found.get_string(2)
			depth = row.indent
			record(path, row, "", found.get_string(1) + ":")
			continue
		if scope.is_empty() and not text.begins_with("from store"): continue
		var reference := imported.search(text)
		if reference:
			var name := reference.get_string(2)
			var alias := reference.get_string(3) if not reference.get_string(3).is_empty() else name
			var source_scope := reference.get_string(1)
			var origin := name if source_scope.is_empty() else source_scope + "." + name
			if not scope.is_empty(): scopes[scope][alias] = true
			if scope.is_empty() and alias == origin: record(path, row, "", "pass")
			else: record(path, row, "", (scope + "." if not scope.is_empty() else "") + alias + " = " + origin)
			continue
		if scope.is_empty(): continue
		var target := binding.search(text)
		if target: scopes[scope][target.get_string(1)] = true
		if text == "import store": text = "pass"
		record(path, row, scope, text)

func register(path: String) -> bool:
	if path.get_slice(".", 0) in SPECIAL or not Array(path.split(".")).all(func(key): return key.is_valid_ascii_identifier()): return false
	var cursor := roots
	var parent := ""
	for key in path.split("."):
		if not parent.is_empty(): scopes[parent][key] = true
		parent = key if parent.is_empty() else parent + "." + key
		scopes.get_or_add(parent, {})
		cursor = cursor.get_or_add(key, {})
	return true

func record(path: String, row: Dictionary, scope: String, text: String) -> void:
	statements.get_or_add(path, []).append({"row": row, "scope": scope, "text": text})

func expand(path: String, source: String) -> String:
	if not statements.has(path): return source
	var lines := source.split("\n")
	for item in statements[path]:
		var row: Dictionary = item.row
		var text: String = item.text
		if not item.scope.is_empty(): text = qualify(text, item.scope)
		var replacement := text.split("\n")
		for index in range(row.line - 1, row.end):
			var offset: int = index - row.line + 1
			lines[index] = replacement[offset] if offset < replacement.size() else ""
			if offset == 0: lines[index] = " ".repeat(row.indent) + lines[index]
	return "\n".join(lines)

func qualify(text: String, scope: String) -> String:
	var lexer := Expr.new()
	var tokens := lexer.lex(text)
	if not lexer.error.is_empty(): return text
	var result := ""
	var last := 0
	for index in tokens.size():
		var token: Dictionary = tokens[index]
		if token.start < last or token.kind != "name" or index > 0 and tokens[index - 1].text == ".": continue
		var outer := 0
		if token.text == "store" and index + 2 < tokens.size() and tokens[index + 1].text == ".": outer = 2
		if token.text == "renpy" and index + 4 < tokens.size() and tokens[index + 1].text == "." and tokens[index + 2].text == "store" and tokens[index + 3].text == ".": outer = 4
		if outer:
			result += text.substr(last, token.start - last)
			last = tokens[index + outer].start
		elif scopes[scope].has(token.text) and not (index > 0 and index + 1 < tokens.size() and tokens[index + 1].text == "="):
			result += text.substr(last, token.start - last) + scope + "."
			last = token.start
	return result + text.substr(last)

func declarations() -> String:
	var definitions := ""
	for key in roots:
		if not explicit.has(key): definitions += "define -1000 " + key + " = " + JSON.stringify(roots[key]) + "\n"
	return definitions
