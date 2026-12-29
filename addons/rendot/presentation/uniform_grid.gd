@tool
extends Container
## Equal-sized cells with source order preserved independently of layout order.
@export_range(1, 1000) var columns := 1:
	set(value):
		columns = maxi(1, value)
		queue_sort()
		update_minimum_size()
@export_range(0, 1000) var rows := 0:
	set(value):
		rows = maxi(0, value)
		queue_sort()
		update_minimum_size()
@export var transpose := false:
	set(value):
		transpose = value
		queue_sort()
@export var separation := Vector2.ZERO:
	set(value):
		separation = value.max(Vector2.ZERO)
		queue_sort()
		update_minimum_size()
@export var cell_minimum_size := Vector2.ZERO:
	set(value):
		cell_minimum_size = value.max(Vector2.ZERO)
		queue_sort()
		update_minimum_size()
var layout_child: Callable

func controls() -> Array:
	return get_children().filter(func(child): return child is Control and child.visible and not child.is_set_as_top_level())

func grid_rows(count: int) -> int:
	return rows if rows > 0 else maxi(1, ceili(float(count) / columns))

func natural_cell_size() -> Vector2:
	var result := cell_minimum_size
	for child in controls():
		result = result.max(child.get_combined_minimum_size()).max(child.get_meta("rendot_intrinsic_size", Vector2.ZERO))
	return result

func _get_minimum_size() -> Vector2:
	var shape := Vector2(columns, grid_rows(controls().size()))
	return natural_cell_size() * shape + separation * (shape - Vector2.ONE)

func _notification(what: int) -> void:
	if what != NOTIFICATION_SORT_CHILDREN: return
	var children := controls()
	var height := grid_rows(children.size())
	var shape := Vector2(columns, height)
	var cell := ((size - separation * (shape - Vector2.ONE)) / shape).max(natural_cell_size())
	for index in children.size():
		var column := index / height if transpose else index % columns
		var row := index % height if transpose else index / columns
		var rect := Rect2(Vector2(column, row) * (cell + separation), cell)
		if layout_child.is_valid(): layout_child.call(children[index], rect)
		else: fit_child_in_rect(children[index], rect)
