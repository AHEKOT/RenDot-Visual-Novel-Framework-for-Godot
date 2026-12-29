extends RefCounted
## Forward pointer positions in the preview's own coordinate system to Godot.
## The Viewport performs hit testing, focus, capture and drag negotiation.
var view: SubViewport
var previous := Vector2.ZERO
var held := false

func _init(target: SubViewport) -> void:
	view = target

func motion(point: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = point
	event.global_position = point
	event.relative = point - previous
	if held: event.button_mask = MOUSE_BUTTON_MASK_LEFT
	view.push_input(event,true)
	previous = point

func button(point: Vector2, down: bool, cancel := false) -> void:
	var event := InputEventMouseButton.new()
	event.position = point
	event.global_position = point
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = down
	event.canceled = cancel
	if down: event.button_mask = MOUSE_BUTTON_MASK_LEFT
	view.push_input(event,true)
	held = down

func pointer(what: String, point: Vector2) -> void:
	match what:
		"down":
			view.notify_mouse_entered()
			motion(point)
			button(point,true)
		"move":
			if held: motion(point)
		"up","cancel":
			if not held: return
			if what == "cancel":
				if view.gui_is_dragging(): view.gui_cancel_drag()
			elif point != previous: motion(point)
			button(point,false,what == "cancel")
			view.notify_mouse_exited()

func transfer(origin: Vector2, destination: Vector2) -> void:
	pointer("down",origin)
	pointer("move",origin.lerp(destination,0.5))
	pointer("move",destination)
	pointer("up",destination)

func key(code: Key) -> void:
	for down in [true,false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.pressed = down
		view.push_input(event,true)
