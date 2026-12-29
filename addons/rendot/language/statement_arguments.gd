@tool
extends RefCounted
## Compile lexer reads and token-consuming option groups. Only the resulting data is emitted
## into native statements. The imported function is never invoked.
const Values = preload("res://addons/rendot/language/value_operations.gd")
const Parser = preload("res://addons/rendot/language/expression_parser.gd")
const Dialogue = preload("res://addons/rendot/language/import_dialogue.gd")
const RESERVED := ["as", "if", "in", "return", "with", "while"]
const READS := ["string", "integer", "float", "word", "name", "simple_expression", "label_name", "rest", "raw_rest", "rest_statement"]
const PUNCTUATION := [":", ",", "=", "->"]
static var identifier := RegEx.create_from_string("^\\w+")
static var integer := RegEx.create_from_string("^[+-]?[0-9]+")
static var decimal := RegEx.create_from_string("^[+-]?(?:[0-9]+\\.?[0-9]*|\\.[0-9]+)(?:[eE][-+]?[0-9]+)?")
static var quoted := RegEx.create_from_string("^r?(?:\"(?:[^\"\\\\]|\\\\.)*\"|'(?:[^'\\\\]|\\\\.)*'|`(?:[^`\\\\]|\\\\.)*`)")
static var binding := RegEx.create_from_string("^([A-Za-z_]\\w*)\\s*=(?!=)\\s*")
static var label := RegEx.create_from_string("^\\.?(?:[A-Za-z_]\\w*)(?:\\.[A-Za-z_]\\w*)?")
var lexer := ""
var reads := []
var fields := {}
var remaining := ""
var scope := ""
var error := ""
var child_name := ""
var child_rows := []
var child_index := -1
var child_remaining := ""
var filename := ""
var number := 0

func compile(parameter: String, rows: Array) -> bool:
	lexer = parameter
	return compile_group(rows, reads, 0, false)

func compile_group(rows: Array, output: Array, depth: int, in_loop: bool) -> bool:
	if rows.is_empty() or depth > 32: return false
	var base: int = rows[0].indent
	var i := 0
	while i < rows.size():
		var text: String = rows[i].text
		if rows[i].indent != base: return false
		i += 1
		var start := i
		while i < rows.size() and rows[i].indent > base: i += 1
		if i > start:
			if not text.ends_with(":"): return false
			var children := []
			var loop := text in ["while not " + lexer + ".eol():", "while True:"]
			if loop:
				if in_loop: return false
				output.append({"loop": children, "to_end": text != "while True:"})
			else:
				var test := {}
				if text.begins_with("if "):
					output.append({"branches": []})
				elif text.begins_with("elif ") or text == "else:":
					if output.is_empty() or not output[-1].has("branches") or output[-1].branches[-1].test.is_empty(): return false
				else: return false
				if text != "else:":
					var condition := text.trim_prefix("elif ").trim_prefix("if ").trim_suffix(":")
					var parser := Parser.new()
					test = parser.parse(condition)
					if not parser.error.is_empty() or not supported(test, false): return false
				output[-1].branches.append({"test": test, "body": children})
			if not compile_group(rows.slice(start, i), children, depth + 1, loop or in_loop): return false
			continue
		if text == "pass": continue
		if text == "break":
			if not in_loop or i != rows.size(): return false
			output.append({"stop": true})
			continue
		var returning := text == "return" or text.begins_with("return ")
		var assign := binding.search(text)
		var key := ""
		if returning:
			if depth or i != rows.size(): return false
			if text == "return": break
			text = "(" + text.trim_prefix("return ") + ")"
		elif assign:
			key = assign.get_string(1)
			if key == lexer: return false
			text = text.substr(assign.get_end())
		var parser := Parser.new()
		var expr := parser.parse(text)
		if not parser.error.is_empty(): return false
		if expr.type == "Call" and expr.func.get("attr") == "subblock_lexer" and lexer_method(expr.func):
			if depth or key.is_empty() or not child_name.is_empty() or fields.has(key) or not expr.args.is_empty() or not expr.keywords.is_empty(): return false
			child_name = key
			continue
		if not key.is_empty() and key == child_name: return false
		if not returning and key.is_empty():
			if expr.type != "Call": return false
			var method: Dictionary = expr.func
			if method.type == "Attribute" and method.attr == "append" and fields.has(method.value.get("id")):
				if expr.args.size() != 1 or not expr.keywords.is_empty() or not supported(expr.args[0], false): return false
				output.append({"append": method.value.id, "expr": expr.args[0]})
				continue
			if lexer_method(method) and method.attr == "error":
				if not expr.keywords.is_empty() or expr.args.size() != 1 or expr.args[0].type != "Constant" or not expr.args[0].value is String or expr.args[0].value.is_empty(): return false
				output.append({"error": expr.args[0].value})
				continue
		if not supported(expr, returning or expr.type == "List" and expr.elts.is_empty()): return false
		output.append({"expr": expr, "key": key, "returns": returning})
		if not key.is_empty(): fields[key] = null
	return true

func supported(node: Dictionary, aggregate: bool) -> bool:
	match node.type:
		"Name": return fields.has(node.id)
		"Attribute": return lexer_method(node) and node.attr in ["filename", "number"]
		"Compare":
			return node.ops.size() == 1 and node.ops[0].type in ["Is", "IsNot", "Eq", "NotEq"] and supported(node.left, false) and supported(node.comparators[0], false)
		"UnaryOp": return node.op.type == "Not" and supported(node.operand, false)
		"Constant": return true
		"Tuple", "List": return aggregate and node.elts.all(func(item): return supported(item, true))
		"Dict":
			if not aggregate: return false
			for key in node.keys:
				if key.type != "Constant" or not key.value is String: return false
			return node.values.all(func(item): return supported(item, true))
		"Call":
			if not node.keywords.is_empty(): return false
			var method: Dictionary = node.func
			var args: Array = node.args
			if method.type == "Name" and method.id in ["int", "float", "bool"]:
				return args.size() == 1 and supported(args[0], false)
			if method.type == "Attribute" and method.attr == "format" and method.value.type == "Constant" and method.value.value is String:
				return args.all(func(arg): return supported(arg, false))
			if not lexer_method(method): return false
			if method.attr == "advance": return method.value.id == child_name and args.is_empty()
			if method.attr in READS or method.attr in ["eol", "expect_eol"]: return args.is_empty()
			if args.size() != 1: return false
			var arg: Dictionary = args[0]
			if method.attr == "require" and lexer_method(arg): return arg.value.id == method.value.id and arg.attr in READS
			if arg.type != "Constant" or not arg.value is String: return false
			if method.attr == "keyword": return arg.value.is_valid_identifier()
			return method.attr in ["match", "require"] and arg.value in PUNCTUATION
	return false

func lexer_method(node: Dictionary) -> bool:
	return node.type == "Attribute" and node.value.type == "Name" and node.value.id in [lexer, child_name]

func parse(text: String, global_label: String, location := {}) -> Dictionary:
	filename = location.get("filename", "")
	number = location.get("number", 0)
	child_rows = location.get("children", [])
	child_index = -1
	child_remaining = ""
	fields.clear()
	remaining = text.strip_edges()
	scope = global_label
	error = ""
	var result := {}
	read_group(reads, result)
	if not error.is_empty(): return {"error": error}
	if not remaining.is_empty(): return {"error": "Unexpected trailing input."}
	return {"value": result.get("value")}

# A true result ends only the enclosing option list. Never repeat a read
# at the same input position, even for a malformed source grammar.
func read_group(group: Array, result: Dictionary) -> bool:
	for entry in group:
		if not error.is_empty(): return true
		if entry.has("stop"): return true
		if entry.has("error"):
			error = entry.error
			return true
		if entry.has("loop"):
			while not entry.to_end or not remaining.is_empty():
				var before := remaining.length()
				if read_group(entry.loop, result) or not error.is_empty(): break
				if before == remaining.length():
					error = "Expected another option or the end of the statement."
					return true
		elif entry.has("branches"):
			for arm in entry.branches:
				if arm.test.is_empty() or preload("res://addons/rendot/language/value_operations.gd").truth(capture(arm.test)):
					if read_group(arm.body, result): return true
					break
				if not error.is_empty(): return true
		else:
			var value = capture(entry.expr)
			if not error.is_empty(): return true
			if entry.has("append"):
				if not fields.get(entry.append) is Array or value is Array or value is Dictionary:
					error = "Expected a list of individual arguments."
					return true
				fields[entry.append].append(value)
			elif entry.returns: result.value = value
			elif not entry.key.is_empty(): fields[entry.key] = value
	return false

func capture(node: Dictionary):
	if not error.is_empty(): return null
	match node.type:
		"Constant": return node.value
		"Attribute":
			if node.value.id == lexer: return filename if node.attr == "filename" else number
			if child_index < 0 or child_index >= child_rows.size():
				error = "Expected an active subblock line."
				return null
			return filename if node.attr == "filename" else child_rows[child_index].line
		"Compare":
			var left = capture(node.left)
			var right = capture(node.comparators[0])
			return Values.comparison(node.ops[0].type, left, right).value
		"Name":
			if not fields.has(node.id): error = "Missing parser field: " + node.id
			return fields.get(node.id)
		"UnaryOp": return not preload("res://addons/rendot/language/value_operations.gd").truth(capture(node.operand))
		"Tuple", "List":
			var parts := []
			for item in node.elts: parts.append(capture(item))
			return parts
		"Dict":
			var result := {}
			for i in node.keys.size(): result[node.keys[i].value] = capture(node.values[i])
			return result
	var method: Dictionary = node.func
	if method.type == "Name":
		var value = capture(node.args[0])
		if method.id == "bool": return preload("res://addons/rendot/language/value_operations.gd").truth(value)
		if value is String:
			if method.id == "int" and value.is_valid_int():
				var number: String = value.trim_prefix("+").trim_prefix("-").lstrip("0")
				if number.is_empty(): return 0
				var normalized := ("-" if value.begins_with("-") else "") + number
				if str(normalized.to_int()) == normalized: return normalized.to_int()
			if method.id == "float" and value.is_valid_float() and is_finite(value.to_float()): return value.to_float()
		error = "Invalid " + method.id + " argument."
		return null
	if method.attr == "format":
		var args := []
		for arg in node.args: args.append(capture(arg))
		var formatted := Values.value_method(method.value.value, "format", args, {})
		if formatted.has("error"): error = formatted.error
		return formatted.get("value")
	if method.value.id == child_name:
		if method.attr == "advance":
			child_index += 1
			if child_index >= child_rows.size(): return false
			child_remaining = child_rows[child_index].text
			return true
		if child_index < 0 or child_index >= child_rows.size():
			error = "Expected an active subblock line."
			return null
		var outer := remaining
		remaining = child_remaining
		var value = capture_token(node)
		child_remaining = remaining
		remaining = outer
		return value
	return capture_token(node)

func capture_token(node: Dictionary):
	var method: Dictionary = node.func
	if method.attr == "require":
		var arg: Dictionary = node.args[0]
		var result = read_token(arg.attr) if arg.type == "Attribute" else read_token("match", arg.value)
		if result == null: error = "Expected " + str(arg.get("attr", arg.get("value"))) + "."
		return result
	return read_token(method.attr, node.args[0].value if not node.args.is_empty() else "")

func read_token(method: String, word := ""):
	var found: RegExMatch
	match method:
		"eol": return remaining.is_empty()
		"expect_eol":
			if not remaining.is_empty(): error = "Expected end of statement."
			return null
		"rest", "raw_rest", "rest_statement":
			var tail := remaining
			remaining = ""
			return tail
		"match":
			if not remaining.begins_with(word): return null
			remaining = remaining.substr(word.length()).strip_edges()
			return word
		"keyword", "name", "word", "simple_expression":
			found = identifier.search(remaining)
			if method == "keyword" and (not found or found.get_string() != word): return ""
			if found and not found.get_string().is_valid_identifier(): return null
			if method == "name" and found and found.get_string() in RESERVED: return null
			if method == "simple_expression" and found:
				var suffix := remaining.substr(found.get_end()).strip_edges()
				if not suffix.is_empty() and suffix[0] in ".([+-*/%<>=!&|^@": error = "Only simple identifier expressions are supported."; return null
		"label_name":
			found = label.search(remaining)
			if found and found.get_string().begins_with(".") and scope.is_empty(): return null
		"integer": found = integer.search(remaining)
		"float": found = decimal.search(remaining)
		"string": found = quoted.search(remaining)
	if not found: return null
	var token := found.get_string()
	remaining = remaining.substr(found.get_end()).strip_edges()
	if method == "label_name" and token.begins_with("."): return scope.get_slice(".", 0) + token
	if method != "string": return token
	if token.begins_with("r"): return token.substr(2, token.length() - 3)
	return Dialogue.unescape(Dialogue.wrapped.sub(token.substr(1, token.length() - 2), " ", true))

static func literal(value) -> String:
	if value == null: return "None"
	if value is bool: return "True" if value else "False"
	if value is Dictionary or value is Array:
		var items := PackedStringArray()
		if value is Dictionary:
			for key in value: items.append(JSON.stringify(key) + ": " + literal(value[key]))
			return "{" + ", ".join(items) + "}"
		for item in value: items.append(literal(item))
		return "[" + ", ".join(items) + "]"
	return JSON.stringify(value, "", true, true)
