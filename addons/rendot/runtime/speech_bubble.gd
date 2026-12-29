@tool
extends RefCounted
## Per-tag placement is story state. The imported line table remains read-only.
const AREAS := "bubble.line_placements"

static func valid_area(rect) -> bool:
	return rect is Array and rect.size() == 4 and rect.all(func(n): return (n is int or n is float) and is_finite(n)) and rect[2] > 0 and rect[3] > 0

static func valid_padding(value) -> bool:
	return value is Array and value.size() == 4 and value.all(func(n): return n is int or n is float and is_finite(n))

static func valid_record(record) -> bool:
	if not record is Dictionary or not valid_area(record.get("area")) or not valid_padding(record.get("padding")): return false
	var grid = record.get("grid")
	return record.get("properties") is Dictionary and grid is Array and (grid.is_empty() or grid.size() == 2 and grid.all(func(n): return n is int and n > 0))

static func line_error(row) -> String:
	if not row is Dictionary: return "Expected an object of bubble properties."
	if row.has("area") and not valid_area(row.area): return "Expected a positive-width and positive-height bubble area."
	if row.has("properties") and not row.properties is String: return "Expected a bubble property group name."
	if row.get("clear_retain", false): return "Retained bubble layers need a native scene."
	return ""

static func prepare(speech: Dictionary, character: Dictionary, context: Dictionary) -> String:
	var tag = character.properties.get("image")
	if not tag is String or tag.is_empty(): return "A speech bubble requires a character image tag."
	var groups = context.get("properties", {})
	if not groups is Dictionary or groups.is_empty(): return "Define at least one group in bubble.properties."
	var order = context.get("properties_order", [])
	if not order is Array: return "bubble.properties_order requires a list."
	var names: Array = groups.keys()
	if not names.all(func(name): return name is String): return "Bubble property groups require string names."
	names.sort()
	var active = context.get_or_add("tag_properties", {})
	if not active is Dictionary: return "bubble.tag_properties requires a dictionary."
	var settings = active.get(tag, {"properties": order.front() if not order.is_empty() else names.front()})
	var lines = context.get("line_placements", {})
	if not settings is Dictionary or not lines is Dictionary: return "Invalid bubble placement table."
	var row = lines.get(speech.get("identifier"), {})
	var issue := line_error(row)
	if not issue.is_empty(): return issue
	settings = settings.merged(row, true)
	var key = settings.get("properties")
	if not groups.get(key) is Dictionary: return "Unknown bubble property group: " + str(key)
	var overrides: Dictionary = groups[key].duplicate(true)
	var area = settings.get("area", overrides.get("window_area", character.properties.get("window_area")))
	var grid := area == null
	if grid:
		area = context.get("default_area", [15, 1, 8, 5])
		for field in ["cols", "rows"]:
			if not context.get(field, 24) is int or context.get(field, 24) <= 0: return "Bubble grid dimensions must be positive integers."
	if not valid_area(area): return "Invalid bubble area."
	var expand = context.get("expand_area", {})
	if not expand is Dictionary: return "bubble.expand_area requires a dictionary."
	var padding = expand.get(key, [0, 0, 0, 0])
	if not valid_padding(padding):
		return "Bubble expansion requires four pixel distances."
	active[tag] = settings
	speech["bubble"] = {"area": area.duplicate(), "properties": overrides, "padding": padding.duplicate(),
		"grid": [context.get("cols", 24), context.get("rows", 24)] if grid else []}
	return ""

static func properties(record: Dictionary, size: Vector2) -> Dictionary:
	var area: Array = record.area.duplicate()
	for axis in 4:
		var scale: float = 1.0 if record.grid.is_empty() else size[axis % 2] / record.grid[axis % 2]
		area[axis] = int(area[axis] * scale)
	var extra: Array = record.padding
	var values: Dictionary = record.properties.duplicate()
	values.erase("window_area")
	values.window_xpos = area[0] - int(extra[0])
	values.window_ypos = area[1] - int(extra[1])
	values.window_xsize = area[2] + int(extra[0] + extra[2])
	values.window_ysize = area[3] + int(extra[1] + extra[3])
	values.window_xanchor = 0
	values.window_yanchor = 0
	return values
