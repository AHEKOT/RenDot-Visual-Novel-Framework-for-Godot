@tool
extends RefCounted
## Shared screen argument validation; values remain unevaluated until binding.
static func error(parameters: Array, arguments: Array) -> String:
	var supplied := {}
	var position := 0
	for argument in arguments:
		if not argument is Array or argument.size() != 2: return "Screen arguments require name/value pairs."
		var key = argument[0]
		if key == null:
			if position >= parameters.size(): return "Too many positional screen arguments."
			key = parameters[position].name
			position += 1
		if not parameters.any(func(parameter): return parameter.name == key): return "Unknown screen argument: " + str(key)
		if supplied.has(key): return "Duplicate screen argument: " + str(key)
		supplied[key] = true
	for parameter in parameters:
		if parameter.get("required", false) and not supplied.has(parameter.name): return "Missing screen argument: " + str(parameter.name)
	return ""
