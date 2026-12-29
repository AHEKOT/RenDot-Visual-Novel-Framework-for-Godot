@tool
extends Button
## Restrict pointer hits while retaining native Button navigation and activation.
const Boxes = preload("res://addons/rendot/presentation/native_ui/box_style.gd")
const Pixels = preload("res://addons/rendot/presentation/native_ui/focus_pixels.gd")

@export var focus_boxes: Dictionary[String, StyleBox] = {}
var _regions := {}
var _values := {}
var _pixels: Pixels

static func option(key: String) -> String:
	if not key.ends_with("focus_mask") and not key.ends_with("focus_rect"): return ""
	var field := "focus_mask" if key.ends_with("focus_mask") else "focus_rect"
	return field if key.trim_suffix(field) in ["", "idle_", "hover_", "selected_", "selected_idle_", "selected_hover_", "insensitive_", "selected_insensitive_"] else ""

static func option_error(key: String, value) -> String:
	if value == null: return ""
	if option(key) == "focus_rect":
		if value is Array and value.size() == 4 and value.all(func(item): return item is int): return ""
		return "focus_rect requires four pixel coordinates (x, y, width, height) or None."
	if value is bool or value is String or value is Texture2D or value is StyleBox or value is Callable: return ""
	if value is Dictionary and value.get("constructor") in ["Image", "Frame", "Solid", "RoundRect"]: return ""
	return "focus_mask requires a Boolean, image, Frame, Solid, RoundRect, native callable or None."

func configure_focus_regions(values: Dictionary, host) -> void:
	if host.player == null or _values == values: return
	var resolved := {}
	for key in values:
		var issue := option_error(key, values[key])
		if not issue.is_empty(): host.binding_failure(issue); return
	for state in Boxes.PREFIXES:
		if state == "panel": continue
		var region := {}
		for field in ["focus_rect", "focus_mask"]:
			for prefix in Boxes.PREFIXES[state]:
				if not values.has(prefix + field): continue
				var value = values[prefix + field]
				if field == "focus_rect":
					if value != null: region.rect = Rect2(value[0], value[1], value[2], value[3])
				elif value == null or value is bool or value is Callable or value is StyleBox:
					region.mask = value
				else:
					if value is Dictionary and value.constructor == "Image":
						if value.args.size() != 1 or not value.kwargs.is_empty():
							host.binding_failure("An Image focus mask requires one image name.")
							return
						value = value.args[0]
					region.mask = Boxes.make_box(value, state, host)
					if region.mask == null: return
				break
		resolved[state] = region
	_values = values.duplicate(true)
	_regions = resolved
	_pixels = Pixels.new()

func _has_point(point: Vector2) -> bool:
	if not Rect2(Vector2.ZERO, size).has_point(point): return false
	if _regions.is_empty(): return true
	var state := "normal"
	match get_draw_mode():
		DRAW_PRESSED: state = "pressed"
		DRAW_HOVER: state = "hover"
		DRAW_HOVER_PRESSED: state = "hover_pressed"
		DRAW_DISABLED: state = "rendot_selected_disabled" if button_pressed else "disabled"
	var region: Dictionary = _regions[state]
	if region.has("rect") and not region.rect.has_point(point): return false
	var mask = region.get("mask")
	if mask == null: return true
	if mask is Callable: return mask.is_valid() and bool(mask.call(point.x, point.y))
	if mask is StyleBox: return _pixels.box_hit(mask, size, point)
	if not mask: return true
	if modulate.a == 0: return false
	if self_modulate.a != 0:
		var box := get_theme_stylebox("disabled" if disabled else state)
		if _pixels.box_hit(box, size, point): return true
		if not text.is_empty() and _pixels.caption_hit(self, box, state, point): return true
	return _pixels.children_hit(self, point)
