@tool
extends Control
signal changed(point: Vector2)
var unit := 1.0
var dot := Vector2.ZERO
var tint := Color.WHITE
var aspect := 1.0

func _draw() -> void:
	var center := size / 2
	var radius := minf(center.x, center.y)
	var grid := Color("242424")
	draw_rect(Rect2(Vector2.ZERO, size), Color("111111"))
	var box := Vector2(minf(1, aspect), minf(1, 1.0 / aspect)) * radius
	draw_rect(Rect2(center - box / 2, box), Color("242424"))
	draw_rect(Rect2(center - box / 2, box), Color("393939"), false, unit)
	draw_line(Vector2(0, center.y), Vector2(size.x, center.y), grid, unit)
	draw_line(Vector2(center.x, 0), Vector2(center.x, size.y), grid, unit)
	draw_circle(center + dot * radius, unit * 5, tint, true, -1, true)

func _gui_input(event: InputEvent) -> void:
	if (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT) or (event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT):
		dot = ((event.position - size / 2) / (minf(size.x, size.y) / 2)).clamp(Vector2(-1,-1), Vector2.ONE)
		queue_redraw()
		changed.emit(dot)
