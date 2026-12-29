@tool
extends Container
## A source frame lays children over the same padded area, respecting placement.
## Godot PanelContainer stretches every child and discards source offsets/anchors.
var layout_child: Callable
var layout_background: Callable
var frame_style: StyleBox
var bounds := Vector2(-1, -1)
var margins := Vector4.ZERO

func margin_size() -> Vector2:
	return Vector2(margins.x + margins.z, margins.y + margins.w)

func _get_minimum_size() -> Vector2:
	var extent := Vector2.ZERO
	for child in get_children():
		if child is Control and child.visible and not child.get_meta("rendot_background", false): extent = extent.max(child.get_combined_minimum_size())
	if frame_style: extent += frame_style.get_minimum_size()
	extent += margin_size()
	if bounds.x >= 0: extent.x = minf(extent.x, bounds.x)
	if bounds.y >= 0: extent.y = minf(extent.y, bounds.y)
	return extent

func _notification(what: int) -> void:
	if what == NOTIFICATION_DRAW and frame_style: draw_style_box(frame_style, Rect2(Vector2(margins.x, margins.y), (size - margin_size()).max(Vector2.ZERO)))
	if what == NOTIFICATION_RESIZED: queue_redraw()
	if what != NOTIFICATION_SORT_CHILDREN or not layout_child.is_valid(): return
	var origin := Vector2(margins.x, margins.y)
	var extent := size - margin_size()
	if frame_style:
		origin += Vector2(frame_style.get_margin(SIDE_LEFT), frame_style.get_margin(SIDE_TOP))
		extent -= frame_style.get_minimum_size()
	for child in get_children():
		if not child is Control or not child.visible: continue
		if child.get_meta("rendot_background", false):
			if layout_background.is_valid(): layout_background.call(child, Rect2(Vector2(margins.x, margins.y), size - margin_size()))
		else: layout_child.call(child, Rect2(origin, extent.max(Vector2.ZERO)))
