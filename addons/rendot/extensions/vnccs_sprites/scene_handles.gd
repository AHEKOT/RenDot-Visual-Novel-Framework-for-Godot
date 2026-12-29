@tool
extends "pose_studio/view.gd"
## Use Pose Studio in the selected mannequin's parent space, with the shot's
## shifted lens and metre scale instead of the standalone orbit camera.
signal objects_edited(previous_changes: Dictionary)
signal tool_requested(index: int)
var shot
var stamp := []
var offset := Vector2.ZERO
var previous := Vector2.ZERO
var saved: Transform3D
var saved_pose := {}
var parts := {}
var center := Vector3.ZERO
var initial := {}
var previous_changes := {}
var rotation_delta := Basis.IDENTITY

func _init() -> void:
	super(false)

func _ready() -> void:
	shot = get_parent()
	mouse_filter = MOUSE_FILTER_IGNORE
	clip_contents = true
	hide()

func bind(skeleton: Rig) -> void:
	clear_selection()
	rig = skeleton
	gizmo = rig != null
	show()
	sync()

func sync() -> void:
	if not shot or not shot.draft: return
	for part in parts.values():
		if not is_instance_valid(part) or not part.is_inside_tree():
			clear_object()
			break
	var camera: Camera3D = shot.draft
	var frame: Rect2 = shot.frame_rect()
	var next := [frame,camera.global_transform,camera.fov,camera.size,camera.near,camera.frustum_offset,shot.selected]
	if stamp == next: return
	stamp = next
	position = frame.position
	size = frame.size
	queue_redraw()

func clear_selection() -> void:
	end_drag()
	clear_object()
	hand_activated.emit("")
	joint = ""
	gizmo = false
	leave()

func clear_object() -> void:
	if parts.is_empty(): return
	end_drag()
	parts.clear()
	gizmo = false
	queue_redraw()

func select_object(id: String) -> void:
	var nodes: Dictionary = shot.props.members(shot.rig)
	if not nodes.has(id): return
	clear_selection()
	if tool == "Pose": tool_requested.emit(1)
	parts = shot.props.parts_for(id,nodes)
	center = shot.props.center_of(parts)
	gizmo = true
	queue_redraw()

func set_tool(value: String) -> void:
	if value == "Pose": clear_object()
	super(value)

func leave() -> void:
	hover = ""
	if shot: shot.mouse_default_cursor_shape = CURSOR_ARROW
	queue_redraw()

func redraw_pose() -> void:
	queue_redraw()

func parent_frame() -> Transform3D:
	if not parts.is_empty(): return Transform3D.IDENTITY
	return (rig.get_parent() as Node3D).global_transform

func pivot() -> Vector3:
	return center if not parts.is_empty() else super()

func camera_axes() -> Basis:
	return parent_frame().basis.orthonormalized().inverse() * shot.draft.global_basis

func axes() -> Basis:
	if not parts.is_empty():
		return parts.values()[0].global_basis.orthonormalized() if local_space else Basis.IDENTITY
	if tool != "Pose" and not local_space: return parent_frame().basis.orthonormalized().inverse()
	return super()

func behind(point: Vector3) -> bool:
	var camera: Camera3D = shot.draft
	var local := camera.get_camera_transform().affine_inverse() * (parent_frame()*point)
	return -local.z <= camera.near or -local.z >= camera.far

func screen(point: Vector3) -> Vector2:
	return shot.project(parent_frame()*point)*size

func project(pos: Vector2) -> Vector3:
	var line: Array[Vector3] = shot.ray(pos/size)
	var inverse := parent_frame().affine_inverse()
	var intersection = plane.intersects_ray(inverse*line[0],(inverse.basis*line[1]).normalized())
	return intersection if intersection != null else start

func pixels_per_unit(point: Vector3) -> float:
	return maxf(0.001,screen(point).distance_to(screen(point+camera_axes().x)))

func radius() -> float:
	return minf(65*unit,size.y*0.19)/pixels_per_unit(pivot())

func joint_size(bone: String) -> float:
	var radius_px := clampf(0.12*pixels_per_unit(world(bone)),3.0*unit,10.0*unit)
	return radius_px*0.5 if finger(bone) else radius_px

func translate_rig(value: Vector3) -> void:
	if parts.is_empty():
		rig.position = value
	else:
		center = value
		shot.props.transform_parts(parts,initial,Transform3D(Basis.IDENTITY,center - start))

func rotate_axis(pos: Vector2, relative: Vector2) -> void:
	if parts.is_empty():
		super(pos,relative)
		return
	rotation_delta = (Basis(axis_rotation(pos,relative)) * rotation_delta).orthonormalized()
	shot.props.transform_parts(parts,initial,Transform3D(rotation_delta,start - rotation_delta * start))

func start_object(pos: Vector2, handle: int) -> void:
	previous_changes = shot.props.changes.duplicate(true)
	initial = shot.props.placements(parts)
	rotation_delta = Basis.IDENTITY
	origin = pos
	axis = handle
	axis_center = screen(center)
	start = center
	waiting_for_drag = true
	mode = "move" if tool == "Move" else "axis"
	if mode == "move":
		plane = Plane(camera_axes().z if axis < 4 else axes()[axis - 4],center)
		drag_offset = project(pos)

func highlight(uv: Vector2) -> void:
	if not is_instance_valid(rig) and parts.is_empty(): return
	move_pointer(uv*size,Vector2.ZERO)
	shot.mouse_default_cursor_shape = mouse_default_cursor_shape

func begin(uv: Vector2, snap: bool) -> bool:
	var line: Array[Vector3] = shot.ray(uv)
	if snap and is_instance_valid(rig) and parts.is_empty():
		clear_selection()
		var surface: Dictionary = shot.surface_hit(line,shot.geometry(),shot.draft.far)
		if not surface.is_empty():
			gizmo = true
			editing.emit()
			shot.cast[shot.selected].position = surface.point
			shot.update_figure()
			finished.emit()
		return true
	var pos := uv*size
	previous = pos
	var active := is_instance_valid(rig) or not parts.is_empty()
	var handle := pick_axis(pos) if active and not behind(pivot()) else -1
	# A projected bone can cross a prop even when the prop is in front.
	var hit: Dictionary = {} if handle >= 0 else shot.pick_visible(uv)
	if hit.has("id"):
		select_object(hit.id)
		if tool == "Move": start_object(pos,3)
		return true
	if handle >= 0 or (active and tool == "Pose" and not pick(pos).is_empty()):
		if parts.is_empty():
			gizmo = true
			saved = rig.transform
			saved_pose = rig.snapshot()
			start_drag(pos)
		else:
			start_object(pos,handle)
		if mode == "move" and axis < 3:
			# A camera-facing plane alone cannot move a handle along camera depth.
			var normal := (parent_frame().basis.inverse()*line[1]).slide(axes()[axis]).normalized()
			if not normal.is_zero_approx():
				plane = Plane(normal,pivot())
				drag_offset = project(pos)
		return true
	var index := -1
	if hit.has("color"):
		index = shot.cast.find_custom(func(actor): return actor.color == hit.color)
	clear_selection()
	if index < 0: return false
	if index != shot.selected: shot.picked.emit(index)
	gizmo = true
	mode = "floor"
	start = shot.cast[index].position
	offset = shot.project(start)-uv
	editing.emit()
	return true

func drag(uv: Vector2) -> void:
	if mode == "floor":
		var line: Array[Vector3] = shot.ray(uv+offset)
		var point = Plane(Vector3.UP,start.y).intersects_ray(line[0],line[1])
		if point != null and line[0].distance_to(point) < shot.draft.far:
			shot.cast[shot.selected].position = point
			shot.update_figure()
	else:
		move_pointer(uv*size,uv*size-previous)
		previous = uv*size

func release_pointer() -> void:
	# A drag belongs to the gizmo. A click can still reach a prop under it.
	var click := waiting_for_drag and mode in ["axis","move"]
	end_drag()
	if click:
		var hit: Dictionary = shot.pick_visible(origin / size)
		if hit.has("id") and not parts.has(hit.id): select_object(hit.id)

func end_drag() -> void:
	if not initial.is_empty():
		mode = ""
		initial.clear()
		if not waiting_for_drag: objects_edited.emit(previous_changes)
		previous_changes = {}
		queue_redraw()
		return
	if mode == "floor": finished.emit()
	super()

func cancel() -> void:
	var canceling_actor_drag := not mode.is_empty() and parts.is_empty()
	if not initial.is_empty():
		shot.props.restore_changes(shot.rig,previous_changes)
		waiting_for_drag = true
	elif mode == "floor":
		shot.cast[shot.selected].position = start
		shot.update_figure()
	elif mode in ["move","axis","ik"]:
		rig.transform = saved
		rig.restore(saved_pose)
	clear_selection()
	gizmo = canceling_actor_drag

func _draw() -> void:
	if not shot or not shot.draft or size.y < 2: return
	if parts.is_empty() and not is_instance_valid(rig): return
	for part in parts.values():
		if not is_instance_valid(part) or not part.is_inside_tree(): return
	draw_handles()
