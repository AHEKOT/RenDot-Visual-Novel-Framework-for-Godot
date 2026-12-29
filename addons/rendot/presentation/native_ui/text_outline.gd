@tool
extends RefCounted
## Converts resolved text layers to native font outline and shadow properties.
static func resolve(value, rich: bool) -> Dictionary:
	if not value is Array: return {"error": "Text outlines require a list of (size, color, xoffset, yoffset) tuples."}
	var constants := {"outline_size": 0}
	var colors := {"font_outline_color": Color.TRANSPARENT}
	if rich:
		constants.merge({"shadow_outline_size": 0, "shadow_offset_x": 0, "shadow_offset_y": 0})
		colors.font_shadow_color = Color.TRANSPARENT
	var outline := false
	var shadow := false
	for layer in value:
		if not layer is Array or layer.size() != 4 or not layer[0] is int or layer[0] < 0 or not layer[2] is int or not layer[3] is int:
			return {"error": "Text outlines require a non-negative integer size and integer pixel offsets."}
		if not (layer[1] is Color or layer[1] is String and Color.html_is_valid(layer[1])):
			return {"error": "Text outline colors must be HTML colors or native Color values."}
		var color: Color = layer[1] if layer[1] is Color else Color.html(layer[1])
		if layer[2] == 0 and layer[3] == 0:
			if outline: return {"error": "Multiple centered text outlines require a native layered text control."}
			outline = true
			constants.outline_size = layer[0]
			colors.font_outline_color = color
		else:
			if not rich: return {"error": "Offset text outlines require a native RichTextLabel child instead of built-in button or input text."}
			if shadow or outline: return {"error": "Native text supports one offset shadow behind one centered outline; other layer orders require a layered text control."}
			shadow = true
			constants.shadow_outline_size = layer[0]
			constants.shadow_offset_x = layer[2]
			constants.shadow_offset_y = layer[3]
			colors.font_shadow_color = color
	return {"constants": constants, "colors": colors}

static func text_box(base: StyleBox, resolved: Dictionary) -> StyleBox:
	var box: StyleBox = base.duplicate()
	var values: Dictionary = resolved.constants
	var radius: int = values.outline_size
	var shadow: int = values.get("shadow_outline_size", 0)
	var x: int = values.get("shadow_offset_x", 0)
	var y: int = values.get("shadow_offset_y", 0)
	var padding := [maxi(radius, shadow - x), maxi(radius, shadow - y), maxi(radius, shadow + x), maxi(radius, shadow + y)]
	var previous: Array = base.get_meta("rendot_text_effect_insets", [0, 0, 0, 0])
	for axis in 4:
		var side: int = [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM][axis]
		box.set_content_margin(side, base.get_margin(side) - previous[axis] + padding[axis])
	box.set_meta("rendot_text_effect_insets", padding)
	return box
