@tool
extends RefCounted
## Bracket fields shared by source auditing and runtime text substitution.
const Operations = preload("res://addons/rendot/language/value_operations.gd")
const Format = preload("res://addons/rendot/language/format_spec.gd")
var error := ""
var nested_fields := 0

static func field_bounds(source: String, cursor: int) -> Vector2i:
	var expression_end := -1
	var quote := ""
	var escaped := false
	var nesting := 0
	while cursor < source.length():
		var c := source[cursor]
		if escaped: escaped = false
		elif not quote.is_empty():
			if c == "\\": escaped = true
			elif c == quote: quote = ""
		elif c in ["'", '"']: quote = c
		elif c in ["[", "(", "{"]: nesting += 1
		elif c == "]" and nesting == 0: break
		elif c in ["]", ")", "}"]: nesting -= 1
		elif nesting == 0 and expression_end < 0 and (c == ":" or c == "!" and source.substr(cursor + 1, 1) != "="): expression_end = cursor
		cursor += 1
	return Vector2i(expression_end, cursor)

func fields(source: String) -> Array:
	error = ""
	var result := []
	var cursor := 0
	while cursor < source.length():
		if source[cursor] != "[": cursor += 1; continue
		if cursor + 1 < source.length() and source[cursor + 1] == "[": cursor += 2; continue
		var start := cursor
		cursor += 1
		var bounds := field_bounds(source, cursor)
		cursor = bounds.y
		var expression_end := bounds.x
		if cursor >= source.length(): error = "Unclosed text substitution; use [[ for a literal bracket."; return []
		if expression_end < 0: expression_end = cursor
		var raw := source.substr(start + 1, expression_end - start - 1)
		var expression := raw.strip_edges()
		var suffix := source.substr(expression_end, cursor - expression_end)
		var conversions := ""
		var spec := ""
		if suffix.begins_with("!"):
			conversions = suffix.get_slice(":", 0).replace("!", "")
			if conversions.is_empty(): error = "Empty text substitution conversion."; return []
			if suffix.contains(":"): spec = suffix.substr(suffix.find(":") + 1)
		elif suffix.begins_with(":"):
			spec = suffix.substr(1)
			var mark := spec.find("!")
			if mark > 0:
				conversions = spec.substr(mark + 1)
				spec = spec.left(mark)
				if conversions.is_empty(): error = "Empty text substitution conversion."; return []
		var debug := expression.ends_with("=")
		if debug:
			expression = expression.trim_suffix("=").strip_edges()
			if suffix.is_empty(): conversions = "r"
		if expression.is_empty(): error = "Empty text substitution."; return []
		var formatter := Format.new()
		formatter.parse(spec)
		if not formatter.error.is_empty(): error = formatter.error; return []
		for conversion in conversions:
			if conversion not in ["s", "r", "i", "t", "q", "u", "l", "c"]: error = "Unsupported text substitution conversion: " + conversion; return []
		var field := {"start": start, "end": cursor + 1, "expression": expression, "conversions": conversions, "format": spec}
		if debug: field["prefix"] = raw
		result.append(field)
		cursor += 1
	return result

static func representation(value, depth := 0) -> String:
	if depth >= 32: return "..."
	if value is String or value is StringName:
		var quote := '"' if "'" in value and not '"' in value else "'"
		var escaped := str(value).replace("\\", "\\\\").replace(quote, "\\" + quote)
		return quote + escaped.replace("\n", "\\n").replace("\r", "\\r").replace("\t", "\\t") + quote
	if value is Array or value is Dictionary:
		var items := PackedStringArray()
		for item in value:
			var label := representation(item, depth + 1)
			if value is Dictionary: label += ": " + representation(value[item], depth + 1)
			items.append(label)
		return "[" + ", ".join(items) + "]" if value is Array else "{" + ", ".join(items) + "}"
	return Operations.py_string(value)

func substitute(args: Array, kwargs: Dictionary, variables: Dictionary, evaluator, compiled: Dictionary, translator := Callable()) -> String:
	var text := Operations.py_string(args[0] if not args.is_empty() else kwargs.s)
	var scope = args[1] if args.size() > 1 else kwargs.get("scope")
	var translate = args[2] if args.size() > 2 else kwargs.get("translate", true)
	if translate and translator.is_valid(): text = translator.call(text)
	var context := variables
	if variables.get("interpolate") is Dictionary: context = context.merged(variables.interpolate, true)
	if scope != null: context = context.merged(scope, true)
	return render(text, context, evaluator, compiled, translator)

func render(text: String, context: Dictionary, evaluator, compiled: Dictionary, translator: Callable, captures = null, part := "", depth := 0) -> String:
	if not text.contains("["): return text
	if depth > 16: error = "Recursive text substitution exceeds 16 levels."; return ""
	var parsed := fields(text)
	if not error.is_empty(): return ""
	if depth > 0:
		nested_fields += parsed.size()
		if nested_fields > 4096: error = "Too many nested text substitutions."; return ""
	var output := ""
	var cursor := 0
	var occurrences := {}
	for field in parsed:
		output += text.substr(cursor, field.start - cursor).replace("[[", "[") + field.get("prefix", "")
		var name: String = field.expression
		var key := ""
		if captures != null:
			var occurrence: int = occurrences.get(name, 0)
			occurrences[name] = occurrence + 1
			key = JSON.stringify([part, name, occurrence])
		var resolved
		if captures != null and captures.has(key):
			resolved = captures[key]
		else:
			if context.has(name): resolved = context[name]
			else:
				var node: Dictionary = compiled.get(name, {})
				if node.is_empty():
					var parser := preload("res://addons/rendot/language/expression_parser.gd").new()
					node = parser.parse(name)
					if not parser.error.is_empty(): error = parser.error; return ""
				resolved = evaluator.eval_node(node, context)
				if not evaluator.error.is_empty(): error = evaluator.error; return ""
			if captures != null:
				if not preload("res://addons/rendot/language/native_api.gd").state_value_valid(resolved): resolved = Operations.py_string(resolved)
				captures[key] = resolved.duplicate(true) if resolved is Array or resolved is Dictionary else resolved
		var flags: String = field.conversions
		if not flags.is_empty():
			var converted := representation(resolved) if "r" in flags else Operations.py_string(resolved)
			if "t" in flags and translator.is_valid(): converted = translator.call(converted)
			if "i" in flags:
				converted = render(converted, context, evaluator, compiled, translator, captures, key.sha256_text(), depth + 1)
				if not error.is_empty(): return ""
			if "q" in flags: converted = converted.replace("{", "{{")
			if "u" in flags: converted = converted.to_upper()
			if "l" in flags: converted = converted.to_lower()
			if "c" in flags: converted = converted.left(1).to_upper() + converted.substr(1)
			resolved = converted
		if not field.format.is_empty():
			var formatter := Format.new()
			resolved = formatter.render(resolved, field.format)
			if not formatter.error.is_empty(): error = formatter.error; return ""
		output += Operations.py_string(resolved)
		cursor = field.end
	return output + text.substr(cursor).replace("[[", "[")
