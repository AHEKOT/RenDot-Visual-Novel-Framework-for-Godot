@tool
extends RefCounted

static func read(node: Dictionary, values, kind: String, positional: Array, options: Array, arity_error: String) -> Dictionary:
	var supplied := {}
	var geometry := {}
	if node.args.size() > positional.size(): return {"error": arity_error}
	for index in node.args.size(): supplied[positional[index]] = node.args[index]
	for keyword in node.keywords:
		var name = keyword.arg
		if name in positional or name in options:
			if supplied.has(name): return {"error": "Duplicate " + kind + " argument: " + str(name)}
			supplied[name] = keyword.value
		else:
			if geometry.has(name): return {"error": "Duplicate " + kind + " property: " + str(name)}
			geometry[name] = values.pure(keyword.value)
	return {"supplied": supplied, "geometry": geometry}
