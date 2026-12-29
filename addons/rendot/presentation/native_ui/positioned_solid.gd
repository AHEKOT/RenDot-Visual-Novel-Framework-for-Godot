@tool
extends StyleBox
## The decoration is placed inside the window independently of its content margins.
const Layout = preload("res://addons/rendot/presentation/native_ui/layout.gd")
const Geometry = preload("res://addons/rendot/presentation/stage_placement.gd")
const FIELDS := ["xsize", "ysize", "xysize", "xpos", "ypos", "pos", "xanchor", "yanchor", "anchor", "xalign", "yalign", "align", "xcenter", "ycenter", "xycenter", "xoffset", "yoffset", "offset"]
@export var color := Color.WHITE:
	set(value):
		color = value
		emit_changed()
@export var placement: Dictionary = {}:
	set(value):
		placement = value
		emit_changed()

func _init() -> void:
	set_content_margin_all(0)

func configure(fill, properties: Dictionary) -> String:
	if not fill is String or not Color.html_is_valid(fill): return "Solid requires an HTML color."
	for key in properties:
		if key not in FIELDS: return "Unsupported Solid property: " + str(key)
	var error := Geometry.properties_error(properties, true)
	if not error.is_empty(): return error
	color = Color.html(fill)
	placement = properties.duplicate(true)
	return ""

func bounds(rect: Rect2) -> Rect2:
	var result := rect
	for axis in 2:
		var dimension = Layout.dimension(placement, axis)
		if dimension != null: result.size[axis] = maxf(0.0, Layout.coordinate(dimension, rect.size[axis]))
		var point := Layout.placement(placement, axis, rect.size[axis], result.size[axis])
		var offset = placement.get("xoffset" if axis == 0 else "yoffset", placement.get("offset", [0, 0])[axis])
		result.position[axis] += point.x - point.y + float(offset)
	return result

func _draw(to_canvas_item: RID, rect: Rect2) -> void:
	RenderingServer.canvas_item_add_rect(to_canvas_item, bounds(rect), color)

func _get_draw_rect(rect: Rect2) -> Rect2:
	return bounds(rect)

func _test_mask(point: Vector2, rect: Rect2) -> bool:
	return color.a > 0 and bounds(rect).has_point(point)
