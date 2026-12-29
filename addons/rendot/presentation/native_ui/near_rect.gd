@tool
extends Container
## Place a screen child beside a rectangle in the game's design coordinates.
const Layout = preload("res://addons/rendot/presentation/native_ui/layout.gd")
const FIELDS := ["rect", "focus", "preferred_side", "prefer_top", "invert_offsets"]
const SIDES := ["top", "bottom", "left", "right"]

@export var target := Rect2():
	set(value):
		target = value
		queue_sort()
@export_enum("top", "bottom", "left", "right") var preferred_side := "bottom":
	set(value):
		preferred_side = value
		queue_sort()
@export var invert_offsets := false:
	set(value):
		invert_offsets = value
		queue_sort()

var focus_root: Control

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func fills_axis(_axis: int) -> bool:
	return true

static func valid_rect(value) -> bool:
	return value is Array and value.size() == 4 and value.all(func(n): return (n is int or n is float) and is_finite(n)) and value[2] >= 0 and value[3] >= 0

func configure(values: Dictionary, host) -> void:
	var side = values.get("preferred_side", "bottom")
	if side not in SIDES or not values.get("prefer_top", false) is bool or not values.get("invert_offsets", false) is bool:
		host.binding_failure("Invalid nearrect side or offset option.")
		return
	var rect = values.get("rect")
	var focus = values.get("focus")
	focus_root = null
	if focus != null:
		if not focus is String:
			host.binding_failure("A focus capture requires a name.")
			return
		rect = host.service("GetFocusRect", [focus])
		visible = rect != null
		if not visible: return
		if host.player != null: focus_root = host.player.ui
	if not valid_rect(rect):
		host.binding_failure("nearrect requires (x, y, width, height).")
		return
	visible = true
	target = Rect2(rect[0], rect[1], rect[2], rect[3])
	preferred_side = "top" if values.get("prefer_top", false) else side
	invert_offsets = values.get("invert_offsets", false)

func _notification(what: int) -> void:
	if what != NOTIFICATION_SORT_CHILDREN: return
	var rect := target
	if is_instance_valid(focus_root):
		rect = get_global_transform().affine_inverse() * focus_root.get_global_transform() * target
	var axis := 1 if preferred_side in ["top", "bottom"] else 0
	var cross := 1 - axis
	var negative := preferred_side in ["top", "left"]
	var before := rect.position[axis]
	var after := size[axis] - rect.end[axis]
	var available := size
	available[axis] = maxf(0.0, maxf(before, after))
	for child in get_children():
		if not child is Control or not child.visible or child.get_meta("rendot_decoration", false) or child.get_meta("rendot_background", false): continue
		Layout.place(child, Rect2(Vector2.ZERO, available), false)
		var props := Layout.values(child)
		var extent: Vector2 = child.size * child.scale.abs() + Layout.margin_size(child)
		var place_before := negative and extent[axis] < before or extent[axis] > after
		var align := Layout.placement(props, cross, rect.size[cross], extent[cross])
		var origin := rect.position
		origin[axis] = before - extent[axis] if place_before else rect.end[axis]
		origin[cross] = clampf(origin[cross] + align.x - align.y, 0.0, maxf(0.0, size[cross] - extent[cross]))
		var offset := Vector2(props.get("xoffset", 0), props.get("yoffset", 0))
		var pair = props.get("offset", [0, 0])
		offset += Vector2(pair[0], pair[1])
		child.position += origin + (-offset if invert_offsets and place_before != negative else offset)
