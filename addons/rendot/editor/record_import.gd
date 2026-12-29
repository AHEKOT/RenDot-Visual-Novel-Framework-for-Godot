@tool
extends RefCounted
## Convert complete data-only classes and recognized button actions.
const Document = preload("res://addons/rendot/language/source_document.gd")
const Parser = preload("res://addons/rendot/language/expression_parser.gd")
const Names = preload("res://addons/rendot/language/expressions.gd")
const Helpers = preload("res://addons/rendot/editor/persistent_helper_import.gd")
const API = preload("res://addons/rendot/language/native_api.gd")
const RESERVED := ["self", "object", "store", "persistent", "preferences", "renpy", "config", "gui", "audio", "build", "style", "ui", "_", "__", "_p", "True", "False", "None"]
static var header := RegEx.create_from_string("^class +(" + Helpers.IDENTIFIER + ")\\s*(?:\\(\\s*(?:(?:object|renpy\\.(?:python|revertable)\\.RevertableObject)\\s*)?\\))?\\s*:$")
static var action_header := RegEx.create_from_string("^class +(" + Helpers.IDENTIFIER + ")\\s*\\(\\s*Action\\s*\\)\\s*:$")
static var action_init := RegEx.create_from_string("^def +__init__\\s*\\(\\s*self\\s*,\\s*(" + Helpers.IDENTIFIER + ")\\s*\\)\\s*:$")
static var action_call := RegEx.create_from_string("^def +__call__\\s*\\(\\s*self\\s*\\)\\s*:$")
static var initializer := RegEx.create_from_string("^def +__init__\\s*(\\([\\s\\S]*\\))\\s*:$")
static var member := RegEx.create_from_string("^self\\.(" + Helpers.IDENTIFIER + ")\\s*=(?!=)\\s*([\\s\\S]+)$")
static var registration := RegEx.create_from_string("^(" + Helpers.IDENTIFIER + ")\\.append\\s*\\(\\s*self\\s*\\)$")

static func scan(sources: Dictionary, native_calls: PackedStringArray) -> Dictionary:
	var result := {"schemas": {}, "locations": {}, "buttons": {}, "button_locations": {}}
	if not sources.values().any(func(source): return "class " in source): return result
	var candidates := {}
	var bindings := {}
	for path in sources:
		var rows := Document.rows(sources[path])
		var depth := -1
		for index in rows.size():
			var row: Dictionary = rows[index]
			if row.indent == 0:
				depth = rows[index+1].indent if Helpers.initializer.search(row.text) and index + 1 < rows.size() and rows[index+1].indent > 0 else -1
			var declared := Helpers.definition.search(row.text)
			if declared == null: declared = Helpers.binding.search(row.text)
			if declared:
				var key := declared.get_string(1)
				bindings[key] = int(bindings.get(key, 0)) + 1
			if row.indent != depth or row.get("incomplete", false): continue
			var found := header.search(row.text)
			var button := found == null
			if button: found = action_header.search(row.text)
			if not found or rows[index-1].indent == depth and rows[index-1].text.begins_with("@"): continue
			var name := found.get_string(1)
			if name in native_calls or name in RESERVED or name in Names.BUILTIN_ARITIES or name in Names.CONSTRUCTORS or name in API.SOURCE_NAMES: continue
			var end := index + 1
			while end < rows.size() and rows[end].indent > depth: end += 1
			if button:
				var actions := clipboard_actions(rows.slice(index + 1, end))
				if not actions.is_empty(): candidates[name] = {"file": path, "line": row.line, "actions": actions}
				continue
			var schema := recognize(rows.slice(index + 1, end))
			if not schema.is_empty(): candidates[name] = {"file": path, "line": row.line, "schema": schema}
	for name in candidates:
		if bindings.get(name) != 1: continue
		var entry: Dictionary = candidates[name]
		if entry.has("actions"):
			if bindings.has("Action"): continue
			result.buttons[name] = entry.actions
			result.button_locations.get_or_add(entry.file, {})[entry.line] = "button:" + name
			continue
		result.schemas[name] = entry.schema
		result.locations.get_or_add(entry.file, {})[entry.line] = "record:" + name
	return result

# A single captured value may be copied on activation, then a literal notice shown.
# Reject extra methods, side effects, encodings or indirect payloads.
static func clipboard_actions(rows: Array) -> Dictionary:
	if rows.size() < 4 or rows.size() > 6 or rows.any(func(row): return row.get("incomplete", false)): return {}
	var parameter := action_init.search(rows[0].text)
	var field := member.search(rows[1].text)
	if not parameter or not field or parameter.get_string(1) in RESERVED or field.get_string(2) != parameter.get_string(1): return {}
	if rows[1].indent <= rows[0].indent or rows[2].indent != rows[0].indent or not action_call.search(rows[2].text): return {}
	for row in rows.slice(3):
		if row.indent <= rows[2].indent or row.indent != rows[3].indent: return {}
	var parser := Parser.new()
	var index := 3
	var payload := "self." + field.get_string(1)
	var expected := "renpy.put_clipboard_text(" + payload + ")"
	if rows[index].text == "import pygame.scrap":
		index += 1
		expected = 'pygame.scrap.put(pygame.SCRAP_TEXT, ' + payload + '.encode("utf-8"))'
	if index >= rows.size() or parser.parse(rows[index].text) != parser.parse(expected): return {}
	var actions := parser.parse("[CopyToClipboard(None)]")
	index += 1
	if index == rows.size(): return actions
	if index + 1 != rows.size(): return {}
	var notice := parser.parse(rows[index].text)
	if notice.get("type") != "Call" or Names.new().call_name(notice.func) != "renpy.notify" or notice.args.size() != 1 or not notice.keywords.is_empty(): return {}
	var message: Dictionary = notice.args[0]
	if message.get("type") == "Call" and message.func.get("id") == "_" and message.args.size() == 1 and message.keywords.is_empty():
		message = message.args[0]
	if message.get("type") != "Constant" or not message.value is String: return {}
	var notify := parser.parse("Notify(None)")
	notify.args[0] = message
	actions.elts.append(notify)
	return actions

static func docstring(row: Dictionary) -> bool:
	if not Document.is_docstring(row): return false
	var parser := Parser.new()
	var node := parser.parse(row.text)
	return parser.error.is_empty() and node.type == "Constant" and node.value is String

static func signature(arguments: String, constructor := false) -> Dictionary:
	var schema := {"parameters": [], "defaults": {}}
	var parser := Parser.new()
	var signature := parser.parse("create" + arguments)
	if not parser.error.is_empty() or signature.type != "Call" or signature.func.get("id") != "create": return {}
	if constructor and (signature.args.is_empty() or signature.args[0].get("id") != "self"): return {}
	for arg in signature.args.slice(1 if constructor else 0):
		if arg.type != "Name" or arg.id in RESERVED or arg.id in schema.parameters: return {}
		schema.parameters.append(arg.id)
	for keyword in signature.keywords:
		if keyword.arg in RESERVED or keyword.arg in schema.parameters: return {}
		var literal: Dictionary = keyword.value
		if literal.type == "UnaryOp" and literal.op.type == "USub" and literal.operand.type == "Constant" and Names.Operations.numeric(literal.operand.value):
			literal = Parser.constant(-literal.operand.value)
		if literal.type != "Constant": return {}
		schema.parameters.append(keyword.arg)
		schema.defaults[keyword.arg] = literal.value
	return schema

static func recognize(rows: Array) -> Dictionary:
	if rows.is_empty() or rows.any(func(row): return row.get("incomplete", false)): return {}
	var schema := {"parameters": [], "defaults": {}, "fields": [], "registry": ""}
	var indent: int = rows[0].indent
	if docstring(rows[0]): rows.pop_front()
	if rows.is_empty() or rows.size() == 1 and rows[0].text == "pass": return schema
	var method := initializer.search(rows[0].text)
	if not method or rows[0].indent != indent: return {}
	var parser := Parser.new()
	var parameters := signature(method.get_string(1), true)
	if parameters.is_empty(): return {}
	schema.merge(parameters, true)
	rows.pop_front()
	if rows.is_empty() or rows.any(func(row): return row.indent <= indent): return {}
	var depth: int = rows[0].indent
	if docstring(rows[0]): rows.pop_front()
	var known := {}
	var index := 0
	while index < rows.size():
		var row: Dictionary = rows[index]
		if row.indent != depth: return {}
		index += 1
		if row.text == "pass": continue
		var append := registration.search(row.text)
		if append:
			var target := append.get_string(1)
			if index != rows.size() or target in RESERVED or target in schema.parameters: return {}
			schema.registry = target
			break
		var field := assignment(row.text, schema.parameters, known)
		if row.text.begins_with("if ") and row.text.ends_with(":"):
			if index + 2 >= rows.size() or rows[index].indent <= depth or rows[index+1].indent != depth or rows[index+1].text != "else:" or rows[index+2].indent <= depth: return {}
			var test := parser.parse(row.text.substr(3).trim_suffix(":"))
			if not parser.error.is_empty() or not data_expression(test, schema.parameters, known): return {}
			field = assignment(rows[index].text, schema.parameters, known)
			var other := assignment(rows[index+2].text, schema.parameters, known)
			if field.is_empty() or field.name != other.get("name"): return {}
			field.value = {"type": "IfExp", "test": test, "body": field.value, "orelse": other.value}
			index += 3
		if field.is_empty(): return {}
		schema.fields.append(field)
		known[field.name] = true
	return schema

static func assignment(text: String, parameters: Array, known: Dictionary) -> Dictionary:
	var found := member.search(text)
	if not found: return {}
	var name := found.get_string(1)
	if name.begins_with("__") or name in ["native_function", "constructor", "native_store_reference"]: return {}
	var parser := Parser.new()
	var value := parser.parse(found.get_string(2))
	if not parser.error.is_empty() or not data_expression(value, parameters, known): return {}
	return {"name": name, "value": value}

static func data_expression(node, parameters: Array, known: Dictionary) -> bool:
	if node is Array:
		for element in node:
			if not data_expression(element, parameters, known): return false
		return true
	if not node is Dictionary: return true
	match node.get("type"):
		"Constant": return true
		"Name": return node.id in parameters
		"Attribute":
			if node.value.get("id") == "self": return known.has(node.attr)
			return false
		"List", "Tuple", "Set": return data_expression(node.elts, parameters, known)
		"Dict": return data_expression(node.keys, parameters, known) and data_expression(node.values, parameters, known)
		"UnaryOp": return data_expression(node.operand, parameters, known)
		"BinOp": return data_expression([node.left, node.right], parameters, known)
		"BoolOp": return data_expression(node.values, parameters, known)
		"Compare": return data_expression(node.left, parameters, known) and data_expression(node.comparators, parameters, known)
		"IfExp": return data_expression([node.test, node.body, node.orelse], parameters, known)
		"Subscript": return data_expression([node.value, node.slice], parameters, known)
		"Slice": return data_expression([node.lower, node.upper, node.step], parameters, known)
	return false

static func extension(schemas: Dictionary) -> GDScript:
	var script := GDScript.new()
	script.source_code = '@tool\nextends "res://addons/rendot/runtime/record_factory.gd"\n\nconst RECORDS := ' + var_to_str(schemas) + '\n\nfunc schemas() -> Dictionary:\n\treturn RECORDS\n\nfunc call_names() -> PackedStringArray:\n\treturn PackedStringArray(' + JSON.stringify(schemas.keys()) + ')\n'
	return script if script.reload() == OK and script.can_instantiate() else null
