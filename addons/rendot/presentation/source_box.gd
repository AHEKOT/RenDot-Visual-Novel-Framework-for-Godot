@tool
extends Container
## Sequential source layout with per-child maximum sizes and offsets.
## Godot BoxContainer has no maximum-size or per-child offset contract.
var vertical := true
var separation := 0.0
var layout_child: Callable

func child_extent(child: Control) -> Vector2:
	var extent := child.get_combined_minimum_size().max(child.get_meta("rendot_intrinsic_size", Vector2.ZERO))
	var props: Dictionary = child.get_meta("rendot_layout", {})
	if props.get("xmaximum") != null: extent.x = minf(extent.x, float(props.xmaximum))
	if props.get("ymaximum") != null: extent.y = minf(extent.y, float(props.ymaximum))
	return extent

func expands(axis: int) -> bool:
	for child in get_children():
		if child is Control and child.visible and child.get_meta("rendot_layout", {}).get("yfill" if axis == 1 else "xfill", false): return true
	return false

func _get_minimum_size() -> Vector2:
	var extent := Vector2.ZERO
	var count := 0
	var axis := 1 if vertical else 0
	for child in get_children():
		if not child is Control or not child.visible: continue
		var natural := child_extent(child)
		extent[axis] += natural[axis]
		extent[1 - axis] = maxf(extent[1 - axis], natural[1 - axis])
		count += 1
	if count > 1: extent[axis] += separation * (count - 1)
	return extent

func _notification(what: int) -> void:
	if what != NOTIFICATION_SORT_CHILDREN or not layout_child.is_valid(): return
	var axis := 1 if vertical else 0
	var expandable := 0
	for child in get_children():
		if child is Control and child.visible and child.get_meta("rendot_layout", {}).get("yfill" if vertical else "xfill", false): expandable += 1
	var extra := maxf(0, size[axis] - _get_minimum_size()[axis]) / maxf(1, expandable)
	var offset := 0.0
	for child in get_children():
		if not child is Control or not child.visible: continue
		var extent := child_extent(child)
		var props: Dictionary = child.get_meta("rendot_layout", {})
		if props.get("yfill" if vertical else "xfill", false): extent[axis] += extra
		extent[1 - axis] = size[1 - axis]
		var origin := Vector2.ZERO
		origin[axis] = offset
		layout_child.call(child, Rect2(origin, extent))
		offset += extent[axis] + separation
