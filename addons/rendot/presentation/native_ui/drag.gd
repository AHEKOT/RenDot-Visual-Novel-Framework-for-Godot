@tool
extends "res://addons/rendot/presentation/native_ui/container.gd"
## A draggable screen child. Input and signals belong to the live Control.
## Only numeric placement data is shared with the screen's saved state.
signal activated(members: Array)
signal dragging(members: Array)
signal dragged(members: Array, target: Control)
signal dropped(target: Control, members: Array)
signal clicked(item: Control)
signal snapped(item: Control, x: int, y: int, completed: bool)

const FIELDS := ["drag_name", "draggable", "droppable", "drag_raise", "drag_handle", "drag_offscreen", "mouse_drop", "focus_mask"]
const EVENTS := ["activated", "dragging", "dragged", "dropped", "clicked", "alternate", "hovered", "unhovered", "snapped"]
const PREDICATES := ["drop_allowable", "drag_joined"]
@export var draggable := true
@export var droppable := true
@export var drag_raise := true
@export var mouse_drop := false
@export var focus_mask := false
var mask_texture: Texture2D
var mask: BitMap
@export var drag_handle := [0.0, 0.0, 1.0, 1.0]
var drag_name
var drag_offscreen = false
var drag_group: Control
var callbacks := {}
var host
var positions := {}
var slot := ""
var authored := Vector2.ZERO
var pointer_id := -1
var grab := Vector2.ZERO
var start_point := Vector2.ZERO
var hold: Tween
var moved := false
var members := []
var offsets := []
var animation: Tween
var destination := Vector2.ZERO

func _init() -> void:
	arrangement = Mode.OVERLAY
	mouse_entered.connect(hover.bind(true))
	mouse_exited.connect(hover.bind(false))
	visibility_changed.connect(check_visibility)

static func option_error(key: String, value) -> String:
	match key:
		"drag_name":
			if value != null and not (value is String or value is int): return "drag_name requires a string or integer."
		"draggable", "droppable", "drag_raise", "mouse_drop", "focus_mask":
			if not value is bool: return key + " requires a Boolean."
		"drag_handle":
			if not value is Array or value.size() != 4 or not value.all(preload("res://addons/rendot/presentation/stage_placement.gd").coordinate_valid):
				return "drag_handle requires four coordinates."
		"drag_offscreen":
			if value is bool or value is Callable or value is String and value in ["vertical", "horizontal"]: return ""
			if not value is Array or value.size() not in [2, 4] or not value.all(func(n): return n is int):
				return "drag_offscreen requires a Boolean, an axis, two visible dimensions or four edge limits."
		"drag_joined", "drop_allowable":
			if value != null and not value is Callable: return key + " requires a native callable."
	return ""

func configure(options: Dictionary, screen) -> void:
	host = screen
	callbacks.clear()
	for key in options:
		var problem := option_error(key, options[key])
		if not problem.is_empty(): screen.binding_failure(problem); return
		if key in FIELDS: set(key, options[key])
		elif options[key] != null: callbacks[key] = options[key]
	drag_group = get_parent_control()
	while drag_group != null and drag_group.get("layout_transparent") == true: drag_group = drag_group.get_parent_control()
	if drag_group == null or not drag_group.has_method("drop_target"): drag_group = null
	var owner_node: Control = drag_group if drag_group != null else self
	var next: Dictionary = {} if screen.preview or screen.editor_preview else screen.clock_state("native_drags", owner_node, {})
	var key := JSON.stringify([drag_name]) if drag_name != null else str(owner_node.get_path_to(self))
	if not is_same(next, positions) or slot != key:
		stop_motion()
		positions = next
		slot = key
		if get_parent() is Container: get_parent().queue_sort()
	var active := draggable or callbacks.has("clicked") or callbacks.has("alternate") or callbacks.has("hovered") or callbacks.has("unhovered")
	mouse_filter = Control.MOUSE_FILTER_STOP if active and not screen.preview and not screen.editor_preview else Control.MOUSE_FILTER_IGNORE

func resolve_drag_position(initial: Vector2) -> Vector2:
	authored = initial
	var saved = positions.get(slot)
	if saved == null: return initial
	if Vector2(saved[2], saved[3]) != initial:
		stop_motion()
		positions.erase(slot)
		return initial
	if animation != null and animation.is_valid(): return position
	return Vector2(saved[0], saved[1])

func remember(point: Vector2) -> void:
	positions[slot] = [point.x, point.y, authored.x, authored.y]

func _has_point(point: Vector2) -> bool:
	var rect := Rect2()
	for axis in 2:
		rect.position[axis] = Layout.coordinate(drag_handle[axis], size[axis])
		rect.size[axis] = Layout.coordinate(drag_handle[axis + 2], size[axis])
	if not rect.has_point(point): return false
	if not focus_mask: return true
	for child in controls():
		if child is TextureRect and child.texture != null:
			if texture_hit(child, point): return true
		elif child is ColorRect:
			if child.color.a > 0 and child.get_rect().has_point(point): return true
		elif child.get("_content") is TextureRect:
			if texture_hit(child._content, child.get_transform().affine_inverse() * point): return true
		elif child.get_rect().has_point(point): return true
	return false

func texture_hit(child: TextureRect, point: Vector2) -> bool:
	if child.texture == null: return false
	if child.texture != mask_texture:
		var image := child.texture.get_image()
		if image == null or image.is_empty(): return false
		if image.is_compressed() and image.decompress() != OK: return false
		mask = BitMap.new()
		mask.create_from_image_alpha(image, 0.0)
		mask_texture = child.texture
	var local := child.get_transform().affine_inverse() * point
	var extent := child.texture.get_size() if child.stretch_mode == TextureRect.STRETCH_KEEP else child.size
	if not Rect2(Vector2.ZERO, extent).has_point(local): return false
	return mask.get_bitv(Vector2i(local / extent * Vector2(mask.get_size())))

func active() -> bool:
	return not Engine.is_editor_hint() and is_inside_tree() and is_visible_in_tree() and can_process() and (host == null or not host.preview and not host.editor_preview and not host.retiring)

func check_visibility() -> void:
	if not is_visible_in_tree(): stop_motion()

func cancel_hold() -> void:
	if hold != null: hold.kill()
	hold = null

func long_press() -> void:
	hold = null
	if pointer_id <= 0 or moved or not active(): return
	stop_motion()
	dispatch("alternate", [])

func stop_motion() -> void:
	cancel_hold()
	pointer_id = -1
	members = []
	offsets = []
	if animation != null: animation.kill()
	animation = null

func hover(inside: bool) -> void:
	if active() and pointer_id == -1: dispatch("hovered" if inside else "unhovered", [])

func dispatch(event: String, args: Array) -> bool:
	if not active(): return true
	if has_signal(event): callv("emit_signal", [event] + args)
	var callback = callbacks.get(event)
	if callback == null or not active(): return not active()
	var result = callback
	if callback is Callable:
		result = callback.callv(args)
		if result == null or event in ["activated", "snapped"]: return not active()
		if not preload("res://addons/rendot/language/native_api.gd").state_value_valid(result):
			host.binding_failure("A drag callback must return a serializable value.")
			return true
		result = {"constructor": "Return", "args": [result], "kwargs": {}}
	if host == null or host.player == null: return false
	var player = host.player
	var before: Dictionary = player.vm.waiting
	player.screen_action(result, host.screen_name, self)
	return not active() or not is_same(player.vm.waiting, before)

func allows_drop(joined: Array) -> bool:
	return not callbacks.has("drop_allowable") or callbacks.drop_allowable.call(self, joined) == true

func top() -> void:
	if get_parent() != null: move_to_front()

func bottom() -> void:
	if get_parent() != null: get_parent().move_child(self, 0)

func snap(x, y, delay := 0.0, warper := Callable()) -> void:
	var bounds := parent_extent()
	destination = Vector2(int(Layout.coordinate(x, bounds.x)), int(Layout.coordinate(y, bounds.y)))
	remember(destination)
	if animation != null: animation.kill()
	if delay <= 0 or not active():
		position = destination
		animation = null
		if active(): dispatch("snapped", [self, int(destination.x), int(destination.y), true])
		return
	var origin := position
	animation = create_tween()
	animation.tween_method(func(t: float):
		position = origin.lerp(destination, warper.call(t) if warper.is_valid() else t), 0.0, 1.0, delay)
	animation.tween_callback(finish_snap.bind(true))

func finish_snap(completed: bool) -> void:
	if animation == null: return
	if not completed: animation.kill()
	animation = null
	if completed: position = destination
	remember(position)
	dispatch("snapped", [self, int(destination.x), int(destination.y), completed])

func parent_extent() -> Vector2:
	return drag_group.size if drag_group != null else get_parent_control().size if get_parent_control() != null else Vector2.ZERO

func constrained(point: Vector2, limits) -> Vector2:
	var bounds := parent_extent()
	var lower := Vector2.ZERO
	var upper := (bounds - size).max(Vector2.ZERO)
	if limits is Callable:
		var custom = limits.call(int(point.x), int(point.y))
		if custom is Vector2 and custom.is_finite(): return custom
		if custom is Array and custom.size() == 2 and custom.all(finite_number): return Vector2(custom[0], custom[1])
		if host != null: host.binding_failure("drag_offscreen must return two finite coordinates.")
		return position
	if limits is Array:
		if limits.size() == 2:
			var visible_size := Vector2(limits[0], limits[1])
			lower = visible_size - size
			upper = bounds - visible_size
		else:
			lower = Vector2(limits[0], limits[2])
			upper = bounds - size + Vector2(limits[1], limits[3])
	elif limits is String:
		if limits == "horizontal": return Vector2(point.x, clampf(point.y, lower.y, upper.y))
		return Vector2(clampf(point.x, lower.x, upper.x), point.y)
	elif limits: return point
	return point.clamp(lower, upper.max(lower))

static func finite_number(value) -> bool:
	return value is int or value is float and is_finite(value)

func begin(pointer: int, point: Vector2) -> void:
	if pointer_id >= 0 or not active(): return
	members = [self]
	offsets = [Vector2.ZERO]
	grab = point - position
	if draggable and callbacks.has("drag_joined"):
		var joined = callbacks.drag_joined.call(self)
		members = []
		offsets = []
		if not joined is Array:
			if host != null: host.binding_failure("drag_joined must return a list of drag triples.")
			return
		for entry in joined:
			if not entry is Array or entry.size() != 3 or not finite_number(entry[1]) or not finite_number(entry[2]):
				if host != null: host.binding_failure("Each drag_joined entry requires a drag and two offsets.")
				return
			var item = entry[0]
			if not item is Control and drag_group != null: item = drag_group.get_child_by_name(item)
			if not item is Control or not item.has_method("resolve_drag_position") or item.drag_group != drag_group or item in members: continue
			var delta := Vector2(entry[1], entry[2])
			if item == self: grab += delta
			members.append(item)
			offsets.append(delta)
		if members.is_empty(): return
	pointer_id = pointer
	start_point = point
	moved = false
	if pointer > 0 and callbacks.has("alternate"):
		hold = create_tween()
		hold.tween_interval(0.5)
		hold.tween_callback(long_press)
	for item in members: item.finish_snap(false)
	if draggable: members[0].dispatch("activated", [members])

func motion(point: Vector2) -> void:
	if not draggable or members.is_empty(): return
	for item in members:
		if not is_instance_valid(item) or not item.active(): stop_motion(); return
	if not moved:
		if point.is_equal_approx(start_point): return
		cancel_hold()
		moved = true
		if drag_raise and drag_group != null:
			for item in members: item.top()
	for index in members.size():
		var item = members[index]
		item.position = item.constrained(Vector2(Vector2i(point - grab + offsets[index])), drag_offscreen)
		item.remember(item.position)
	if members[0].dispatch("dragging", [members]): stop_motion()

func release(point: Vector2) -> void:
	cancel_hold()
	motion(point)
	pointer_id = -1
	var joined := members
	members = []
	offsets = []
	if joined.is_empty() or not active(): return
	if not moved:
		dispatch("clicked", [self])
		return
	var target = drag_group.drop_target(joined, point, mouse_drop) if drag_group != null else null
	if joined[0].dispatch("dragged", [joined, target]): return
	if is_instance_valid(target): target.dispatch("dropped", [target, joined])

func _gui_input(event: InputEvent) -> void:
	if not active(): return
	if not (event is InputEventMouseButton or event is InputEventMouseMotion or event is InputEventScreenTouch or event is InputEventScreenDrag): return
	var point: Vector2 = get_transform() * event.position
	var pointer: int = event.index + 1 if event is InputEventScreenTouch or event is InputEventScreenDrag else 0
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and callbacks.has("alternate"):
		accept_event()
		if event.pressed: dispatch("alternate", [])
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT or event is InputEventScreenTouch:
		accept_event()
		if event.pressed: begin(pointer, point)
		elif pointer == pointer_id:
			if event.canceled: stop_motion()
			else: release(point)
	elif pointer == pointer_id:
		accept_event()
		motion(point)
