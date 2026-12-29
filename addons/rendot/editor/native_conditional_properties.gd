@tool
extends RefCounted
## Folds conditional properties into native expressions, retaining child branches.
const DEFAULTS := {"sensitive": true, "substitute": true, "selected": null, "transpose": false, "box_reverse": false, "key_events": false, "hover_key_events": true}
static func fold(children: Array, properties: Dictionary, inherited: Dictionary = {}) -> Array:
	var retained := []
	for node in children:
		if node.get("type") == "SLIf":
			node = node.duplicate(true)
			var outer := inherited.duplicate()
			outer.merge(properties, true)
			for entry in node.entries: entry[1].children = fold(entry[1].children, entry[1].properties, outer)
		if node.get("type") != "SLIf":
			retained.append(node); continue
		var names := {}
		for entry in node.entries:
			for name in entry[1].get("properties", {}): names[name] = true
		if names.is_empty(): retained.append(node); continue
		for name in names:
			var fallback: Dictionary = properties.get(name, inherited.get(name, {"type": "Constant", "value": DEFAULTS.get(name)}))
			var selected := fallback
			for index in range(node.entries.size() - 1, -1, -1):
				var entry: Array = node.entries[index]
				var value: Dictionary = entry[1].properties.get(name, fallback)
				selected = value if entry[0] == null else {"type": "IfExp", "test": entry[0], "body": value, "orelse": selected}
			properties[name] = selected
		if node.entries.any(func(entry): return not entry[1].children.is_empty()):
			for entry in node.entries: entry[1].properties = {}
			retained.append(node)
	return retained
