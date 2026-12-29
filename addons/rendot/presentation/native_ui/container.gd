@tool
extends Container
## Godot layout for imported fixed, overlay, flow, grid and side scenes.
const Layout = preload("res://addons/rendot/presentation/native_ui/layout.gd")
enum Mode { FIXED, OVERLAY, HORIZONTAL, VERTICAL, GRID, VIEWPORT, SIDE }
@export var arrangement: Mode = Mode.FIXED:
	set(value):
		arrangement = value
		queue_sort()
		update_minimum_size()
		update_configuration_warnings()
@export var fit_content := Vector2i.ZERO
@export_range(1, 1000) var columns := 1
@export_range(0, 1000) var rows := 0
@export var transpose := false
@export var box_reverse := false
@export var order_reverse := false:
	set(value):
		if order_reverse == value: return
		order_reverse = value
		if is_inside_tree(): preload("res://addons/rendot/presentation/native_ui/child_order.gd").apply(self)
@export var box_wrap := false:
	set(value):
		if box_wrap == value: return
		box_wrap = value
		queue_sort()
		update_minimum_size()
@export var box_wrap_spacing := 0.0:
	set(value):
		if box_wrap_spacing == value: return
		box_wrap_spacing = value
		queue_sort()
		update_minimum_size()
@export var draw_panel := false
@export var fill_available := false
@export var layout_transparent := false
@export var spacing := Vector2(-1, -1)
@export var side_positions: PackedStringArray = []:
	set(value):
		side_positions = value.duplicate()
		queue_sort(); update_minimum_size(); update_configuration_warnings()

const EngineLayout = preload("res://addons/rendot/presentation/native_ui/layout_engine.gd")
func controls() -> Array: return EngineLayout.controls(self)
func fills_axis(axis: int) -> bool: return EngineLayout.fills_axis(self, axis)
func separation() -> Vector2: return EngineLayout.separation(self)
func insets() -> Vector4: return EngineLayout.insets(self)
func _get_minimum_size() -> Vector2: return EngineLayout._get_minimum_size(self)
func _notification(what: int) -> void:
	if what == NOTIFICATION_READY: preload("res://addons/rendot/presentation/native_ui/child_order.gd").apply(self, bool(get_meta("rendot_reversed_children", false)) if layout_transparent else false)
	EngineLayout.notify_layout(self, what)
	if what == NOTIFICATION_SORT_CHILDREN and Engine.is_editor_hint(): update_configuration_warnings()

func update_wrap(values: Dictionary, host) -> void:
	if values.has("box_wrap"):
		if not values.box_wrap is bool:
			host.binding_failure("box_wrap requires a boolean."); return
		box_wrap = values.box_wrap
	if values.has("box_wrap_spacing"):
		var value = values.box_wrap_spacing
		if not (value is int or value is float) or not is_finite(float(value)):
			host.binding_failure("box_wrap_spacing requires a finite pixel distance."); return
		box_wrap_spacing = float(value)

func configure_grid(column_count, row_count, host) -> bool:
	if not column_count is int or not row_count is int or column_count <= 0 or row_count <= 0:
		host.binding_failure("Grid dimensions require positive integer columns and rows.")
		return false
	if columns == column_count and rows == row_count: return true
	columns = column_count
	rows = row_count
	queue_sort()
	update_minimum_size()
	return true

func configure_order(value, host) -> void:
	if not value is bool: host.binding_failure("order_reverse requires a boolean."); return
	order_reverse = value

func configure_side(value, host) -> bool:
	var positions := EngineLayout.side_positions(value)
	if positions.has("error"):
		host.binding_failure(positions.error); return false
	if side_positions != positions.positions: side_positions = positions.positions
	return true

func validate_side(host) -> bool:
	var issue := side_error()
	if issue.is_empty(): return true
	host.binding_failure(issue); return false

func side_error() -> String:
	var positions := EngineLayout.side_positions(side_positions)
	if positions.has("error"): return positions.error
	return "Side requires one visible child per position." if controls().size() != side_positions.size() else ""

func _get_configuration_warnings() -> PackedStringArray:
	var issue := side_error() if arrangement == Mode.SIDE else ""
	return [issue] if not issue.is_empty() else []
