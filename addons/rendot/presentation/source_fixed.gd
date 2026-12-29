@tool
extends Container
## Fixed fills its available area unless an axis explicitly fits its children.
var fit_x := false
var fit_y := false
var layout_child: Callable

func _get_minimum_size() -> Vector2:
	var extent := Vector2.ZERO
	for child in get_children():
		if child is Control and child.visible:
			var natural: Vector2 = child.get_combined_minimum_size().max(child.get_meta("rendot_intrinsic_size", Vector2.ZERO))
			if fit_x: extent.x = maxf(extent.x, natural.x)
			if fit_y: extent.y = maxf(extent.y, natural.y)
	return extent

func _notification(what: int) -> void:
	if what != NOTIFICATION_SORT_CHILDREN or not layout_child.is_valid(): return
	for child in get_children():
		if child is Control and child.visible: layout_child.call(child, Rect2(Vector2.ZERO, size))
