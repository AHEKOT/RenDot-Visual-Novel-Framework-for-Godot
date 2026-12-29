@tool
extends RefCounted
## Native parser for the safe expression profile consumed by Expressions.
## This produces data; it never executes source through Python or GDScript.

var error := ""
var tokens: Array = []
var cursor := 0
var parse_depth := 0
var preserve_unknown_string_escapes := false
const MAX_DEPTH := 128
# Godot counts arrays and dictionaries toward its recursion limit when copying a program.
const MAX_STORAGE_DEPTH := 96
const SIMPLE_ESCAPES := {"\\": "\\", "'": "'", '"': '"', "n": "\n", "r": "\r", "t": "\t", "b": "\b", "f": "\f", "a": "\u0007", "v": "\u000b", "\n": ""}
# Match at the supplied offset without slicing the remaining source.
static var number_pattern := RegEx.create_from_string("\\G(?:0[xX][0-9a-fA-F]+|(?:[0-9]+(?:\\.[0-9]*)?|\\.[0-9]+)(?:[eE][+-]?[0-9]+)?)")
static var name_pattern := RegEx.create_from_string("\\G[A-Za-z_][A-Za-z_0-9]*")

func parse(source: String) -> Dictionary:
	error = ""
	tokens = lex(source)
	cursor = 0
	if tokens.is_empty() or not error.is_empty(): return constant(null)
	var result := expression(0)
	if cursor < tokens.size(): fail("Unexpected token: " + peek())
	return result if error.is_empty() else constant(null)

func check_depth(node: Variant, depth: int) -> void:
	if not error.is_empty(): return
	if (node is Dictionary or node is Array) and depth > MAX_STORAGE_DEPTH:
		fail("Compiled expression nesting exceeds the storage limit of %d." % MAX_STORAGE_DEPTH)
		return
	if node is Dictionary:
		if node.get("type") == "Comprehension" and node.kind == "generator":
			fail("A generator must be consumed directly by a supported collection function.")
			return
		for value in node.values(): check_depth(value, depth + 1)
	elif node is Array:
		for value in node: check_depth(value, depth + 1)

static func constant(value) -> Dictionary:
	var result := {"type": "Constant", "value": value}
	if value is int:
		result["number_type"] = "int"
		var limit = preload("res://addons/rendot/runtime/json_numbers.gd").MAX_EXACT_FLOAT_INTEGER
		if value > limit or value < -limit: result["integer_text"] = str(value)
	return result

func fail(message: String) -> void:
	if error.is_empty(): error = message

func string_escape(source: String, start: int, raw: bool) -> Dictionary:
	var code := source[start + 1]
	var end := start + 2
	var literal := source.substr(start, 2)
	if raw: return {"text": literal, "end": end}
	if SIMPLE_ESCAPES.has(code): return {"text": SIMPLE_ESCAPES[code], "end": end}
	if code == "\r" and source.substr(end, 1) == "\n": return {"text": "", "end": end + 1}
	var value := -1
	if code in ["x", "u", "U"]:
		var width: int = {"x": 2, "u": 4, "U": 8}[code]
		var digits := source.substr(end, width)
		if digits.length() == width and digits.is_valid_hex_number(false) and digits[0] not in ["+", "-"]:
			value = digits.hex_to_int()
			end += width
	elif code in "01234567":
		value = code.to_int()
		while end < mini(source.length(), start + 4) and source[end] in "01234567":
			value = value * 8 + source[end].to_int()
			end += 1
	elif preserve_unknown_string_escapes and code != "N":
		return {"text": literal, "end": end}
	if value <= 0 or value > 0x10ffff or (value >= 0xd800 and value <= 0xdfff):
		fail("Invalid or unsupported string escape: " + literal)
		return {"text": source.substr(start, end - start), "end": end}
	return {"text": String.chr(value), "end": end}

func lex(source: String) -> Array:
	var result := []
	var i := 0
	while i < source.length():
		var token_start := i
		var c := source[i]
		if c in [" ", "\t", "\r", "\n"]:
			i += 1
			continue
		if c == "#":
			while i < source.length() and source[i] != "\n": i += 1
			continue
		var prefix := ""
		if source.substr(i, 2).to_lower() in ["fr", "rf"]: prefix = source.substr(i, 2)
		elif c in ["f", "F"]: prefix = c
		if not prefix.is_empty() and i + prefix.length() < source.length() and source[i + prefix.length()] in ['"', "'"]:
			var formatted := formatted_string(source, i + prefix.length(), prefix.to_lower().contains("r"))
			i = formatted.end
			result.append({"text": "<formatted string>", "value": formatted.node, "kind": "expression", "start": token_start, "end": i})
			continue
		var raw_string := c in ["r", "R"] and i + 1 < source.length() and source[i + 1] in ['"', "'"]
		if c in ["u", "U"] and i + 1 < source.length() and source[i + 1] in ['"', "'"]:
			i += 1
			c = source[i]
		if raw_string:
			i += 1
			c = source[i]
		if c in ['"', "'"]:
			var quote := c.repeat(3) if source.substr(i, 3) == c.repeat(3) else c
			i += quote.length()
			var text := ""
			var closed := false
			while i < source.length():
				if source.substr(i, quote.length()) == quote:
					i += quote.length()
					closed = true
					break
				if source[i] == "\\" and i + 1 < source.length():
					var escaped := string_escape(source, i, raw_string)
					text += escaped.text
					i = escaped.end
					continue
				text += source[i]
				i += 1
			if not closed: fail("Unterminated string.")
			result.append({"text": "<string>", "value": text, "kind": "literal", "start": token_start, "end": i})
			continue
		var number := number_pattern.search(source, i)
		if number:
			var value := number.get_string()
			var hex := value.to_lower().begins_with("0x")
			var integer := hex or not (value.contains(".") or value.to_lower().contains("e"))
			var kind := "literal"
			var decoded = value.to_float()
			if integer:
				var digits := value.substr(2).to_lower() if hex else value
				while digits.length() > 1 and digits.begins_with("0"): digits = digits.substr(1)
				var edge := "8000000000000000" if hex else "9223372036854775808"
				if digits.length() > edge.length() or digits.length() == edge.length() and digits > edge: fail("Integer literal exceeds the native signed 64-bit range.")
				elif digits == edge: kind = "integer_edge"
				else: decoded = value.hex_to_int() if hex else value.to_int()
			elif not is_finite(decoded):
				fail("Floating-point literal must be finite.")
			result.append({"text": value, "value": decoded, "kind": kind, "start": i, "end": i + value.length()})
			i += value.length()
			continue
		var name := name_pattern.search(source, i)
		if name:
			result.append({"text": name.get_string(), "kind": "name", "start": i, "end": i + name.get_string().length()})
			i += name.get_string().length()
			continue
		var triple := source.substr(i, 3)
		if triple in ["//=", "**="]:
			result.append({"text": triple, "kind": "symbol", "start": i, "end": i + 3})
			i += 3
			continue
		var pair := source.substr(i, 2)
		if pair in ["==", "!=", "<=", ">=", "//", "**", "|=", "+=", "-=", "*=", "/=", "%=", "->"]:
			result.append({"text": pair, "kind": "symbol", "start": i, "end": i + 2})
			i += 2
		else:
			result.append({"text": c, "kind": "symbol", "start": i, "end": i + 1})
			i += 1
	return result

func formatted_string(source: String, start: int, raw: bool) -> Dictionary:
	var quote := source[start].repeat(3) if source.substr(start, 3) == source[start].repeat(3) else source[start]
	var index := start + quote.length()
	var template := ""
	var arguments := []
	var closed := false
	while index < source.length() and error.is_empty():
		if source.substr(index, quote.length()) == quote:
			index += quote.length()
			closed = true
			break
		var c := source[index]
		if c in ["{", "}"] and source.substr(index, 2) == c.repeat(2):
			template += c.repeat(2)
			index += 2
			continue
		if c == "}": fail("Unmatched closing brace in formatted string."); break
		if c == "{":
			var field_start := index + 1
			index = formatted_field_end(source, field_start)
			if not error.is_empty(): break
			var field := source.substr(field_start, index - field_start)
			if arguments.size() >= 128: fail("Formatted string exceeds the native limit of 128 fields."); break
			arguments.append(formatted_field(field))
			template += "{" + str(arguments.size() - 1) + "}"
			index += 1
			continue
		if c == "\\" and index + 1 < source.length():
			# Braces remain structural even immediately after a backslash.
			if source[index + 1] in ["{", "}"]: template += "\\"; index += 1; continue
			var escaped := string_escape(source, index, raw)
			template += str(escaped.text).replace("{", "{{").replace("}", "}}")
			index = escaped.end
			continue
		template += c
		index += 1
	if not closed: fail("Unterminated formatted string.")
	var node := constant(template.replace("{{", "{").replace("}}", "}")) if arguments.is_empty() else {"type": "Call", "func": {"type": "Attribute", "value": constant(template), "attr": "format"}, "args": arguments, "keywords": []}
	return {"node": node, "end": index}

func formatted_field_end(source: String, start: int) -> int:
	var index := start
	var brackets: Array[String] = []
	var quote := ""
	while index < source.length():
		var c := source[index]
		if not quote.is_empty():
			if c == "\\": index += 2; continue
			if source.substr(index, quote.length()) == quote:
				index += quote.length()
				quote = ""
				continue
		elif c in ['"', "'"]:
			quote = c.repeat(3) if source.substr(index, 3) == c.repeat(3) else c
			index += quote.length()
			continue
		elif c in ["(", "[", "{"]:
			brackets.append({"(": ")", "[": "]", "{": "}"}[c])
		elif c in [")", "]", "}"]:
			if c == "}" and brackets.is_empty(): return index
			if brackets.is_empty() or brackets.pop_back() != c: fail("Mismatched bracket in formatted string field."); return index
		index += 1
	fail("Unclosed formatted string field.")
	return index

func formatted_field(source: String) -> Dictionary:
	if parse_depth >= MAX_DEPTH: fail("Expression nesting exceeds the native limit of %d." % MAX_DEPTH); return constant(null)
	var nested = get_script().new()
	# Share the nesting budget across expression parsers created by f-strings.
	nested.parse_depth = parse_depth + 1
	nested.tokens = nested.lex(source)
	var depth := 0
	var field_end: int = nested.tokens.size()
	for index in nested.tokens.size():
		var token: Dictionary = nested.tokens[index]
		if token.kind != "symbol": continue
		if token.text in ["(", "[", "{"]: depth += 1
		elif token.text in [")", "]", "}"]: depth -= 1
		elif depth == 0 and token.text in [":", "!", "="]:
			if token.text == "!" and index + 2 == nested.tokens.size() and nested.tokens[index + 1].text == "s": field_end = index; break
			fail("Formatted string conversion, format specification or debug field requires native adaptation; plain fields and !s are supported.")
			return constant(null)
	nested.tokens.resize(field_end)
	if nested.tokens.is_empty(): fail("Formatted string field requires an expression."); return constant(null)
	var node: Dictionary = nested.expression(0)
	if nested.cursor < nested.tokens.size(): nested.fail("Unexpected token in formatted string field: " + nested.peek())
	if not nested.error.is_empty(): fail(nested.error)
	return node

func peek(offset := 0) -> String:
	return str(tokens[cursor + offset].text) if cursor + offset < tokens.size() else ""

func take() -> String:
	var result := peek()
	cursor += 1
	return result

func accept(value: String) -> bool:
	if peek() != value: return false
	cursor += 1
	return true

func expect(value: String) -> void:
	if not accept(value): fail("Expected '" + value + "', found '" + peek() + "'.")

func expression(minimum: int) -> Dictionary:
	if not error.is_empty(): return constant(null)
	parse_depth += 1
	if parse_depth > MAX_DEPTH:
		fail("Expression nesting exceeds the native limit of %d." % MAX_DEPTH)
		parse_depth -= 1
		return constant(null)
	var result := parse_expression(minimum)
	parse_depth -= 1
	if parse_depth == 0 and error.is_empty(): check_depth(result, 1)
	return result if error.is_empty() else constant(null)

func parse_expression(minimum: int) -> Dictionary:
	if cursor >= tokens.size():
		fail("Expected an expression.")
		return constant(null)
	var left: Dictionary
	var comparison_chain: Dictionary = {}
	if peek() in ["not", "-", "+", "~"]:
		var operator := take()
		if operator == "-" and cursor < tokens.size() and tokens[cursor].kind == "integer_edge" and peek(1) not in ["**", ".", "(", "["]:
			take()
			left = constant("-9223372036854775808".to_int())
		else: left = {"type": "UnaryOp", "op": {"type": {"not": "Not", "-": "USub", "+": "UAdd", "~": "Invert"}[operator]}, "operand": expression(30 if operator == "not" else 65)}
	else: left = atom()
	while cursor < tokens.size() and error.is_empty():
		var op := peek()
		if op == ".":
			take()
			if cursor >= tokens.size() or tokens[cursor].kind != "name":
				fail("Expected an attribute name after '.'.")
				break
			left = {"type": "Attribute", "value": left, "attr": take()}
			continue
		if op == "(":
			take()
			var args := []
			var keywords := []
			while peek() != ")" and cursor < tokens.size() and error.is_empty():
				if peek(1) == "=":
					if tokens[cursor].kind != "name":
						fail("Expected a keyword argument name.")
						break
					var key := take()
					take()
					keywords.append({"type": "keyword", "arg": key, "value": expression(0)})
				elif not keywords.is_empty():
					fail("Positional arguments must come before named arguments.")
				else:
					var argument := expression(0)
					if peek() == "for":
						if not args.is_empty(): fail("Parenthesize a generator used with other arguments.")
						args.append(comprehension("generator", argument))
						break
					args.append(argument)
				if not accept(","): break
			expect(")")
			left = collection_call(left, args, keywords)
			continue
		if op == "[":
			take()
			var index := constant(null) if peek() == ":" else expression(0)
			if accept(":"):
				var upper := constant(null) if peek() in [":", "]"] else expression(0)
				var step := constant(null)
				if accept(":") and peek() != "]": step = expression(0)
				index = {"type": "Slice", "lower": index, "upper": upper, "step": step}
			expect("]")
			left = {"type": "Subscript", "value": left, "slice": index}
			continue
		if op == "if" and minimum == 0:
			take()
			var test := expression(1)
			expect("else")
			left = {"type": "IfExp", "test": test, "body": left, "orelse": expression(0)}
			continue
		var priority: int = {"or": 10, "and": 20, "in": 40, "not": 40, "is": 40, "==": 40, "!=": 40, "<": 40, ">": 40, "<=": 40, ">=": 40, "+": 50, "-": 50, "*": 60, "/": 60, "//": 60, "%": 60, "**": 70}.get(op, -1)
		if priority < minimum: break
		take()
		if op == "not": expect("in"); op = "not in"
		elif op == "is" and accept("not"): op = "is not"
		var right := expression(priority if op == "**" else priority + 1)
		if priority == 40:
			var kind: String = {"in": "In", "not in": "NotIn", "is": "Is", "is not": "IsNot", "==": "Eq", "!=": "NotEq", "<": "Lt", ">": "Gt", "<=": "LtE", ">=": "GtE"}[op]
			if not is_same(left, comparison_chain):
				comparison_chain = {"type": "Compare", "left": left, "ops": [], "comparators": []}
				left = comparison_chain
			left.ops.append({"type": kind})
			left.comparators.append(right)
		elif op in ["and", "or"]:
			left = {"type": "BoolOp", "op": {"type": "And" if op == "and" else "Or"}, "values": [left, right]}
		else:
			left = {"type": "BinOp", "left": left, "op": {"type": {"+": "Add", "-": "Sub", "*": "Mult", "/": "Div", "//": "FloorDiv", "%": "Mod", "**": "Pow"}[op]}, "right": right}
	return left

func atom() -> Dictionary:
	var token: Dictionary = tokens[cursor]
	cursor += 1
	if token.kind == "literal": return constant(token.value)
	if token.kind == "integer_edge": fail("Integer literal exceeds the native signed 64-bit range; its negative form is supported."); return constant(null)
	if token.kind == "expression": return token.value
	if token.text in ["True", "False", "None"]: return constant({"True": true, "False": false, "None": null}[token.text])
	if token.text in ["(", "["]:
		var close := ")" if token.text == "(" else "]"
		var items := []
		var comma := false
		while peek() != close and cursor < tokens.size() and error.is_empty():
			items.append(expression(0))
			if items.size() == 1 and peek() == "for":
				var result := comprehension("list" if close == "]" else "generator", items[0])
				expect(close)
				return result
			if not accept(","): break
			comma = true
		expect(close)
		if token.text == "(" and items.size() == 1 and not comma: return items[0]
		return {"type": "Tuple" if token.text == "(" else "List", "elts": items}
	if token.text == "{":
		var keys := []
		var values := []
		var set_literal := false
		while peek() != "}" and cursor < tokens.size() and error.is_empty():
			keys.append(expression(0))
			if keys.size() == 1: set_literal = peek() != ":"
			if not set_literal:
				expect(":")
				values.append(expression(0))
			if keys.size() == 1 and peek() == "for":
				var element: Dictionary = keys[0] if set_literal else {"type": "Tuple", "elts": [keys[0], values[0]]}
				var result := comprehension("set" if set_literal else "dict", element)
				expect("}")
				return result
			if not accept(","): break
		expect("}")
		if set_literal: return {"type": "Set", "elts": keys}
		return {"type": "Dict", "keys": keys, "values": values}
	if token.kind == "name": return {"type": "Name", "id": token.text}
	fail("Unsupported expression token: " + str(token.text))
	return constant(null)

func pattern(node: Dictionary) -> Variant:
	if node.type == "Name" and node.id not in ["in", "for", "if", "else"]: return node.id
	if node.type in ["Tuple", "List"] and not node.elts.is_empty(): return node.elts.map(pattern)
	fail("A comprehension target must be a name or unpacking pattern.")
	return ""

func comprehension(kind: String, element: Dictionary) -> Dictionary:
	var clauses := []
	while error.is_empty() and accept("for"):
		if clauses.size() >= 16:
			fail("A comprehension accepts at most 16 for clauses.")
			break
		# Stop before the membership operator that separates target and source.
		var target = pattern(expression(41))
		if accept(","):
			target = [target]
			while error.is_empty() and peek() != "in":
				target.append(pattern(expression(41)))
				if not accept(","): break
		expect("in")
		var source := expression(1)
		var filters := []
		while error.is_empty() and accept("if"): filters.append(expression(1))
		clauses.append({"target": target, "source": source, "filters": filters})
	return {"type": "Comprehension", "kind": kind, "element": element, "clauses": clauses}

func collection_call(callee: Dictionary, args: Array, keywords: Array) -> Dictionary:
	var call := {"type": "Call", "func": callee, "args": args, "keywords": keywords}
	if args.is_empty() or args[0].get("type") != "Comprehension" or args[0].kind != "generator": return call
	var query: Dictionary = args[0]
	var name: String = callee.get("id", "")
	var unique: bool = callee.get("attr") == "unique" and callee.value.get("id") == "collections"
	if name in ["list", "tuple", "dict", "set", "sorted"] or callee.get("attr") == "join" or unique:
		query.kind = "list"
		return call
	if name not in ["sum", "any", "all", "min", "max"]: return call
	if args.size() == 2 and keywords.is_empty() and name == "sum": query.option = args[1]
	elif args.size() == 1 and keywords.size() == 1 and name in ["sum", "min", "max"] and keywords[0].arg == ("start" if name == "sum" else "default"):
		query.option = keywords[0].value
	elif args.size() != 1 or not keywords.is_empty():
		fail("Unsupported generator arguments for " + name + ".")
	query.kind = name
	return query
