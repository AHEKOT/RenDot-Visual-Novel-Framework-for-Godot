@tool
extends RefCounted
## Convert data-only imports at their original initialization position.
## No module is loaded by an interpreter or copied into the game.
const Document = preload("res://addons/rendot/language/source_document.gd")
const Parser = preload("res://addons/rendot/language/expression_parser.gd")
const Expressions = preload("res://addons/rendot/language/expressions.gd")
const Headers = preload("res://addons/rendot/editor/persistent_helper_import.gd")
static var module_import := RegEx.create_from_string("^import +([a-zA-Z_]\\w*)(?: +as +([a-zA-Z_]\\w*))?$")
static var assignment := RegEx.create_from_string("^([a-zA-Z_]\\w*)\\s*=\\s*([\\s\\S]+)$")
var modules := {}
var converted := {}
var tables := {}
var sources := {}
var blocked := {}
static var clock_reference := RegEx.create_from_string("\\btime\\b")
static var atl_time := RegEx.create_from_string("^time +[0-9.]+$")
static var os_reference := RegEx.create_from_string("\\bos\\b")

func collect(root: String, files: Array, scripts: Dictionary) -> void:
	for path: String in files:
		if path.get_extension() == "py" and path.get_base_dir() == root.trim_suffix("/"):
			modules[path.get_file().get_basename()] = path
	sources = scripts
	var seen := {}
	for path in scripts:
		if path.begins_with("tl/") or path.get_extension() != "rpy": continue
		var source: String = scripts[path]
		if "import " not in source and not clock_reference.search(source) and not os_reference.search(source): continue
		var test := false
		var private_scope := false
		var imports_os := false
		for row in Document.rows(source):
			if row.indent == 0:
				test = row.text.begins_with("testcase ") or row.text.begins_with("testsuite ")
				private_scope = row.text in ["init python hide:", "python early hide:"]
			if test: continue
			if row.text != "import time" and clock_reference.search(row.text) and not atl_time.search(row.text) and uses_name(row.text, "time"):
				blocked["time"] = true
			if not private_scope and os_reference.search(row.text) and uses_name(row.text, "os"):
				if row.text == "import os": imports_os = true
				elif not imports_os or environment_flag(row.text).is_empty(): blocked["os"] = true
			var found := module_import.search(row.text)
			if not found: continue
			var name := found.get_string(1)
			# Repeated module imports can share mutable objects.
			if seen.has(name): blocked[name] = true
			seen[name] = true

static func uses_name(text: String, name: String) -> bool:
	return Parser.new().lex(text).any(func(token): return token.kind == "name" and token.text == name)

static func environment_flag(text: String) -> String:
	var flag := assignment.search(text)
	if not flag: return ""
	var parser := Parser.new()
	var node := parser.parse(flag.get_string(2))
	if not parser.error.is_empty() or node.type != "Compare" or node.ops.size() != 1 or node.ops[0].type not in ["In", "NotIn"]: return ""
	if node.left.get("type") != "Constant" or not node.left.value is String: return ""
	if node.comparators[0] != {"type":"Attribute", "value":{"type":"Name", "id":"os"}, "attr":"environ"}: return ""
	return flag.get_string(1) + " = " + ("not " if node.ops[0].type == "NotIn" else "") + "OS.has_environment(" + JSON.stringify(node.left.value) + ")"

static func literal(node: Dictionary) -> bool:
	match node.get("type"):
		"Constant": return true
		"UnaryOp": return node.op.type in ["USub", "UAdd"] and node.operand.type == "Constant" and (node.operand.value is int or node.operand.value is float)
		"List", "Tuple": return node.elts.all(literal)
		"Dict": return node.keys.all(func(key): return key.type == "Constant" and key.value is String) and node.values.all(literal)
	return false

static func joined(node: Dictionary, fields: Dictionary) -> Dictionary:
	# Generated word tables often derive a search string from a previous list.
	if node.type != "Call" or not node.keywords.is_empty() or node.args.size() != 1: return {}
	var method: Dictionary = node.func
	if method.type != "Attribute" or method.attr != "join" or method.value.type != "Constant" or not method.value.value is String: return {}
	var items: Dictionary = fields.get(node.args[0].get("id", ""), {})
	if items.get("type") not in ["List", "Tuple"]: return {}
	var words := PackedStringArray()
	for item in items.elts:
		if item.get("type") != "Constant" or not item.value is String: return {}
		words.append(item.value)
	return Parser.constant(method.value.value.join(words))

static func data(source: String) -> Dictionary:
	var fields := {}
	var parser := Parser.new()
	for row in Document.rows(source):
		if row.indent != 0 or row.get("incomplete", false): return {}
		if fields.is_empty() and Document.is_docstring(row): continue
		var match_value := assignment.search(row.text)
		if not match_value: return {}
		var key := match_value.get_string(1)
		if key.begins_with("__"): return {}
		var value := parser.parse(match_value.get_string(2))
		if not parser.error.is_empty(): return {}
		if not literal(value): value = joined(value, fields)
		if value.is_empty(): return {}
		fields[key] = value
	var evaluator := Expressions.new()
	var result := {}
	for key in fields:
		result[key] = evaluator.eval_node(fields[key], {})
		if not evaluator.error.is_empty(): return {}
	return result if Expressions.NativeAPI.state_value_valid(result) else {}

# Keep large literal tables in the Godot state resource. Only the original
# binding is visible at the import's position in initialization order.
func table_name(name: String) -> String:
	var key := "_rendot_table_" + name
	while tables.has(key) or sources.values().any(func(script): return key in script): key += "_"
	return key

func expand(source: String) -> String:
	if "import " not in source: return source
	var rows := Document.rows(source)
	var lines := source.split("\n")
	var depth := -1
	var tests_only := true
	var tests := false
	var clock_imports := []
	var environment := {}
	var os_import := -1
	var os_supported := not modules.has("os") and not blocked.has("os")
	var private_scope := false
	for i in rows.size():
		var row: Dictionary = rows[i]
		if row.indent == 0:
			private_scope = row.text in ["init python hide:", "python early hide:"]
			depth = -1
			if Headers.initializer.search(row.text) and i + 1 < rows.size(): depth = rows[i + 1].indent
			elif row.text.begins_with("testcase ") or row.text.begins_with("testsuite "): tests = true
			elif not Document.is_docstring(row): tests_only = false
			continue
		if not private_scope and os_reference.search(row.text) and uses_name(row.text, "os"):
			if depth > 0 and depth == row.indent and row.line == row.end and row.text == "import os":
				os_import = row.line - 1
				environment[os_import] = " ".repeat(depth) + "pass"
			else:
				var flag := environment_flag(row.text)
				if os_import < 0 or depth != row.indent or row.line != row.end or flag.is_empty(): os_supported = false
				else: environment[row.line - 1] = " ".repeat(depth) + flag
		if depth <= 0: continue
		if row.indent != depth or row.end != row.line or row.get("incomplete", false):
			tests_only = false
			continue
		if row.text == "import time" and not modules.has("time") and not blocked.has("time"):
			clock_imports.append(row)
			continue
		tests_only = false
		var found := module_import.search(row.text)
		if not found: continue
		var name := found.get_string(1)
		if not modules.has(name) or blocked.has(name): continue
		var target := name if found.get_string(2).is_empty() else found.get_string(2)
		if not preload("res://addons/rendot/editor/function_import.gd").available(target): continue
		var path: String = modules[name]
		if not converted.has(path):
			var decoded := Document.decode_source(FileAccess.get_file_as_bytes(path))
			var result := data(decoded.get("text", ""))
			if result.is_empty(): continue
			converted[path] = table_name(name)
			tables[converted[path]] = result
		lines[row.line - 1] = " ".repeat(depth) + target + " = " + converted[path]
	if os_supported and environment.size() > 1:
		for index in environment: lines[index] = environment[index]
	if tests and tests_only:
		for row in clock_imports: lines[row.line - 1] = " ".repeat(row.indent) + "pass"
	return "\n".join(lines)
