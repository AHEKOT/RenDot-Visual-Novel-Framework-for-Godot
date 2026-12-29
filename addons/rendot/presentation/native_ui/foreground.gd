@tool
extends Control
## Editable decoration above a window's contents, outside its padding.
const Boxes = preload("res://addons/rendot/presentation/native_ui/box_style.gd")
@export var state_boxes: Dictionary[String, StyleBox] = {}:
	set(value):
		for box in state_boxes.values():
			if box != null and box.changed.is_connected(queue_redraw): box.changed.disconnect(queue_redraw)
		state_boxes = value
		watch_resources()
		queue_redraw()
var button: BaseButton
var current_state := "normal"
var values: Dictionary = {}
var configured := false

func _ready() -> void:
	watch_resources()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_meta("rendot_decoration", true)
	var ancestor := get_parent()
	while ancestor != null:
		if ancestor is BaseButton: button = ancestor; break
		ancestor = ancestor.get_parent()
	get_parent().resized.connect(arrange)
	arrange()
	refresh()

func watch_resources() -> void:
	for box in state_boxes.values():
		if box != null and not box.changed.is_connected(queue_redraw): box.changed.connect(queue_redraw)

func arrange() -> void:
	position = Vector2.ZERO
	size = get_parent().size
	queue_redraw()

func _process(_delta: float) -> void:
	refresh()

func refresh() -> void:
	var state := "normal"
	if is_instance_valid(button):
		if button.disabled: state = "rendot_selected_disabled" if button.button_pressed else "disabled"
		elif button.is_hovered() or button.has_focus(): state = "hover_pressed" if button.button_pressed else "hover"
		elif button.button_pressed: state = "pressed"
	if current_state != state:
		current_state = state
		queue_redraw()

func update_values(properties: Dictionary, host) -> void:
	if host.player == null or configured and values == properties: return
	var resolved: Dictionary[String, StyleBox] = {}
	for state in Boxes.PREFIXES:
		if state == "panel": continue
		var value = null
		for prefix in Boxes.PREFIXES[state]:
			if properties.has(prefix + "foreground"):
				value = properties[prefix + "foreground"]
				break
		var box := Boxes.make_box(value, state, host)
		if box == null: return
		resolved[state] = box
	values = properties.duplicate(true)
	configured = true
	state_boxes = resolved
	queue_redraw()

func _draw() -> void:
	var box: StyleBox = state_boxes.get(current_state, state_boxes.get("normal"))
	if box != null: draw_style_box(box, Rect2(Vector2.ZERO, size))
