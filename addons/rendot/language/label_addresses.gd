@tool
extends RefCounted
## A label override performs one lookup, including named return addresses.
static func address(labels: Dictionary, overrides: Dictionary, name) -> int:
	if not name is String: return -1
	return int(labels.get(overrides.get(name, name), -1))

static func map_error(value, labels: Dictionary) -> String:
	if not value is Dictionary: return "Label overrides require a dictionary of label names."
	for key in value:
		if not key is String or key.is_empty() or not value[key] is String or value[key].is_empty(): return "Label overrides require nonempty string names."
		if not labels.has(value[key]): return "Unknown override destination: " + value[key]
	return ""

static func literal(node: Dictionary) -> Dictionary:
	if node.get("type") == "Constant" and node.get("value") is Dictionary: return {"value": node.value}
	if node.get("type") == "Dict":
		var result := {}
		for index in node.keys.size():
			if node.keys[index] == null or node.keys[index].get("type") != "Constant" or node.values[index].get("type") != "Constant": return {"error": "Label overrides require a literal dictionary; computed entries require native adaptation."}
			result[node.keys[index].value] = node.values[index].value
		return {"value": result}
	return {"error": "Label overrides require a literal dictionary; computed entries require native adaptation."}
