@tool
extends Control
## Gives a fixed dialogue widget an editable native rectangle inside the source layout.
const Layout = preload("res://addons/rendot/presentation/native_ui/layout.gd")
var saved_offsets := PackedFloat32Array()
var overrides := {}

func _get_minimum_size() -> Vector2:
	return get_child(0).size if get_child_count() and get_child(0) is Control else Vector2.ZERO

func _ready() -> void:
	resized.connect(apply_geometry)

func set_character_geometry(properties: Dictionary) -> void:
	var geometry := {}
	for key in properties:
		if key in Layout.GEOMETRY or key in Layout.MARGINS: geometry[key] = properties[key]
	if geometry == overrides: return
	overrides = geometry
	apply_geometry()

func apply_geometry() -> void:
	if get_child_count() == 0: return
	var widget := get_child(0) as Control
	if widget == null: return
	if not saved_offsets.is_empty():
		for side in 4: widget.set_offset(side, saved_offsets[side])
		widget.scale = Vector2.ONE
		widget.rotation = 0
		widget.modulate.a = 1
	if overrides.is_empty(): saved_offsets.clear(); return
	if saved_offsets.is_empty():
		for side in 4: saved_offsets.append(widget.get_offset(side))
	var layout: Node = widget.get_node("Layout")
	var base := {"xpos": widget.anchor_left, "ypos": widget.anchor_top, "xanchor": widget.anchor_left, "yanchor": widget.anchor_top,
		"xoffset": saved_offsets[SIDE_LEFT] + widget.anchor_left * widget.size.x, "yoffset": saved_offsets[SIDE_TOP] + widget.anchor_top * widget.size.y,
		"xsize": roundi(widget.size.x), "ysize": roundi(widget.size.y)}
	base.merge(overrides, true)
	layout.overrides = base
	Layout.place(widget, Rect2(Vector2.ZERO, size))
