@tool
extends TextureRect
## An isolated view of the registered scene. Only the draft camera responds to input.
const Stage = preload("../../presentation/world_stage.gd")
const DRAFT := "@draft"
const MOVE_SPEED := 3.0
const LOOK_SPEED := 0.004
signal canceled
var viewport := SubViewport.new()
var rig: Stage
var draft: Camera3D
var previous := ""
var keys := {}
var dragging := false

func _ready() -> void:
	expand_mode = EXPAND_IGNORE_SIZE
	stretch_mode = STRETCH_KEEP_ASPECT_CENTERED
	texture_filter = TEXTURE_FILTER_LINEAR
	viewport.own_world_3d = true
	viewport.world_2d = World2D.new()
	viewport.handle_input_locally = false
	viewport.gui_disable_input = true
	viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	add_child(viewport)
	texture = viewport.get_texture()
	focus_exited.connect(stop_motion)
	set_process(false)

func clear_world() -> void:
	stop_motion()
	draft = null
	previous = ""
	texture = null
	set_process(false)
	focus_mode = FOCUS_NONE
	tooltip_text = ""
	if is_instance_valid(rig):
		viewport.remove_child(rig)
		rig.queue_free()
	rig = null

func resize_view(design: Vector2) -> void:
	viewport.size = Vector2i((design * minf(1.0, 1920.0 / maxf(design.x, design.y))).round()).max(Vector2i.ONE)

func open(scene: PackedScene, views: Dictionary, selected: String, design: Vector2, stream: Stage.Stream = null) -> String:
	clear_world()
	var node := scene.instantiate()
	if not node is Node3D:
		if node: node.free()
		return "Expected a 3D background."
	if node is Stage and node.has_method("configure_views"):
		rig = node
	else:
		rig = Stage.new()
		rig.content = node
		rig.add_child(node)
	rig.process_mode = PROCESS_MODE_DISABLED
	if stream: rig.stream = stream
	rig.configure_views(views)
	resize_view(design)
	if not selected.is_empty():
		var issue := rig.select_view(selected)
		if not issue.is_empty():
			rig.free()
			rig = null
			return issue
	viewport.add_child(rig)
	texture = viewport.get_texture()
	return ""

func select(id: String) -> String:
	if not rig or draft: return "Finish the current view first."
	return rig.select_view(id)

func start_view() -> void:
	if not rig or draft: return
	previous = rig.view_id
	var data: Dictionary = rig.views.get(previous, {}).duplicate(true)
	if rig.shot:
		var source := rig.shot
		data.placement = rig.world_root().global_transform.affine_inverse() * source.global_transform
		data.lens_source = data.get("lens_source", data.camera)
		for key in Stage.LENS: data[key] = source.get(key)
		data.resource = data.get("resource", data.camera)
	else:
		data.placement = Transform3D(Basis.IDENTITY, Vector3(0, 1.6, 3))
	draft = rig.make_camera(data)
	draft.name = "ViewDraft"
	rig.world_root().add_child(draft, true)
	data.camera = str(rig.world_root().get_path_to(draft))
	rig.views[DRAFT] = data
	rig.select_view(DRAFT)
	focus_mode = FOCUS_ALL
	tooltip_text = "WASD to move · Drag to look · Esc to cancel"
	grab_focus()
	set_process(true)

func finish_view() -> void:
	if not draft: return
	stop_motion()
	set_process(false)
	focus_mode = FOCUS_NONE
	tooltip_text = ""
	if not previous.is_empty(): rig.select_view(previous)
	else:
		rig.shot = null
		rig.view_id = ""
	rig.views.erase(DRAFT)
	draft.get_parent().remove_child(draft)
	draft.queue_free()
	draft = null

func placement(id: String) -> Dictionary:
	var data: Dictionary = rig.views[DRAFT].duplicate(true)
	data.camera = "__view_" + id
	data.placement = draft.transform
	for key in Stage.LENS: data[key] = draft.get(key)
	return data

func stop_motion() -> void:
	keys.clear()
	dragging = false

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		stop_motion()

func _gui_input(event: InputEvent) -> void:
	if not draft: return
	if event is InputEventMouseButton and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		dragging = event.pressed
		if dragging: grab_focus()
		accept_event()
	elif event is InputEventMouseMotion and dragging:
		turn(event.relative)
		accept_event()
	elif event is InputEventKey:
		var code: Key = event.physical_keycode if event.physical_keycode else event.keycode
		if code == KEY_ESCAPE and event.pressed:
			accept_event()
			canceled.emit()
		elif code in [KEY_W, KEY_A, KEY_S, KEY_D] and not (event.ctrl_pressed or event.meta_pressed or event.alt_pressed):
			keys[code] = event.pressed
			accept_event()

func _process(delta: float) -> void:
	if not draft or not has_focus() or keys.is_empty(): return
	var direction := Vector3(int(keys.get(KEY_D, false)) - int(keys.get(KEY_A, false)), 0,
		int(keys.get(KEY_S, false)) - int(keys.get(KEY_W, false)))
	if direction == Vector3.ZERO: return
	draft.global_position += draft.global_basis.orthonormalized() * direction.normalized() * MOVE_SPEED * minf(delta, 0.1)
	sync_position_region()

func sync_position_region() -> void:
	var data: Dictionary = rig.views[DRAFT]
	for room in rig.bounds:
		if rig.bounds[room].has_point(draft.global_position):
			data.region = room
			# Storyboard lenses may start outside a wall, with the near plane inside.
			if data.get("inset", 0.0) > 0 and draft.projection == Camera3D.PROJECTION_FRUSTUM:
				var ratio := 0.02 / draft.near
				draft.set_frustum(draft.size * ratio, draft.frustum_offset * ratio, 0.02, draft.far)
				data.erase("inset")
			break
	rig.sync_regions()

func turn(motion: Vector2) -> void:
	if not draft: return
	var angles := draft.global_basis.get_euler()
	angles.y -= motion.x * LOOK_SPEED
	angles.x = clampf(angles.x - motion.y * LOOK_SPEED, -deg_to_rad(89), deg_to_rad(89))
	angles.z = 0
	draft.global_basis = Basis.from_euler(angles)
	rig.sync_regions()

func align_axis(vertical: bool) -> void:
	if not draft: return
	var angles := draft.global_basis.get_euler()
	if vertical: angles.x = 0
	else: angles.y = snappedf(angles.y, PI * 0.5)
	angles.z = 0
	draft.global_basis = Basis.from_euler(angles)
	rig.sync_regions()
	grab_focus()

# A shifted Blender camera stores its film gate at the near plane.
func field_of_view() -> float:
	if draft.projection == Camera3D.PROJECTION_FRUSTUM:
		return rad_to_deg(2.0 * atan(draft.size / (2.0 * draft.near)))
	return draft.fov

func set_field_of_view(degrees: float) -> void:
	if not draft: return
	if draft.projection == Camera3D.PROJECTION_FRUSTUM:
		var width := 2.0 * draft.near * tan(deg_to_rad(degrees) * 0.5)
		draft.set_frustum(width, draft.frustum_offset * (width / draft.size), draft.near, draft.far)
	elif draft.projection == Camera3D.PROJECTION_PERSPECTIVE:
		draft.fov = degrees
	rig.sync_regions(true)
