@tool
extends RefCounted
## Portable positional/named string fields; unsupported Python format syntax is explicit.
var error := ""
func format(source: String, args: Array, kwargs: Dictionary, limit: int) -> String:
	error = ""
	var result := ""
	var cursor := 0
	var automatic := 0
	var mode := ""
	while cursor < source.length():
		var c := source[cursor]
		var part := c
		cursor += 1
		if c in ["{", "}"] and cursor < source.length() and source[cursor] == c:
			cursor += 1
		elif c == "{":
			var end := source.find("}", cursor)
			if end < 0: error = "Unclosed string format field."; return ""
			var name := source.substr(cursor, end - cursor)
			cursor = end + 1
			var value
			if name.is_empty():
				if mode == "manual": error = "Cannot mix automatic and manual format indexes."; return ""
				mode = "automatic"
				if automatic >= args.size(): error = "Missing string format argument."; return ""
				value = args[automatic]
				automatic += 1
			elif name.is_valid_int() and int(name) >= 0:
				if mode == "automatic": error = "Cannot mix automatic and manual format indexes."; return ""
				mode = "manual"
				if int(name) >= args.size(): error = "Missing string format argument."; return ""
				value = args[int(name)]
			elif name.is_valid_identifier() and kwargs.has(name): value = kwargs[name]
			else: error = "Unsupported or missing string format field: " + name; return ""
			part = "None" if value == null else ("True" if value else "False") if value is bool else str(value)
		elif c == "}": error = "Unmatched string format brace."; return ""
		if result.length() + part.length() > limit:
			error = "Formatted text exceeds the native size limit."
			return ""
		result += part
	return result
