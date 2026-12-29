@tool
extends Control
## PoseViewerCore interactions. All editor handles stay outside the rendered scene.
const Stage = preload("stage.gd")
const Rig = Stage.Rig
const Hands = preload("hands.gd")
const AXES := [Color("ff4545"), Color("63e64d"), Color("4285ff")]
signal hand_activated(side: String)
signal editing
signal moved
signal finished
var stage: Stage
var rig: Rig
var joint := ""
var hover := ""
var unit := 1.0
var hand_controls := true
var tool := "Pose"
var local_space := false
var mode := ""
var origin := Vector2.ZERO
var start := Vector3.ZERO
var plane := Plane()
var drag_offset := Vector3.ZERO
var anchors := {}
var axis := -1
var axis_center := Vector2.ZERO
var waiting_for_drag := false
var gizmo := true

func _init(standalone := true) -> void:
	if standalone:
		stage = Stage.new()
		rig = stage.rig

func _ready() -> void:
	size_flags_horizontal = SIZE_EXPAND_FILL
	size_flags_vertical = SIZE_EXPAND_FILL
	clip_contents = true
	mouse_filter = MOUSE_FILTER_STOP
	focus_mode = FOCUS_CLICK
	add_child(stage)
	resized.connect(fit)
	mouse_exited.connect(func():
		hover = ""
		queue_redraw())
	focus_exited.connect(end_drag)

func fit() -> void:
	if size.x < 2 or size.y < 2 or rig.get_bone_count() == 0: return
	stage.size = Vector2i(size)
	stage.preview()
	queue_redraw()

func redraw_pose() -> void:
	stage.render_target_update_mode = SubViewport.UPDATE_ONCE
	queue_redraw()

func set_tool(value: String) -> void:
	end_drag()
	tool = value
	joint = ""
	hover = ""
	gizmo = true
	queue_redraw()

func camera_axes() -> Basis:
	return stage.camera.global_basis

func behind(point: Vector3) -> bool:
	return stage.camera.is_position_behind(point)

func joint_size(bone: String) -> float:
	return (0.06 if finger(bone) else 0.12) * rig.scale.x * size.y / (2 * stage.distance * tan(deg_to_rad(stage.camera.fov) / 2))

func screen(world: Vector3) -> Vector2:
	return stage.camera.unproject_position(world)

func world(bone: String) -> Vector3:
	return rig.transform * rig.point(bone)

func joint_screen(bone: String) -> Vector2:
	return screen(world(bone))

func finger(bone: String) -> bool:
	return bone.get_slice("_", 0) in Hands.DIGITS

func pick(pos: Vector2) -> String:
	var result := ""
	var best := 9.0 * unit
	for i in rig.get_bone_count():
		var bone := String(rig.get_bone_name(i))
		if hand_controls and finger(bone): continue
		if behind(world(bone)): continue
		var d := joint_screen(bone).distance_to(pos)
		if d < best:
			best = d
			result = bone
	if not result.is_empty(): return result
	best = 11.0 * unit
	for i in range(1, rig.get_bone_count()):
		var parent := rig.get_bone_parent(i)
		if parent == 0: continue
		var bone := String(rig.get_bone_name(i))
		if behind(world(bone)) or behind(world(rig.get_bone_name(parent))): continue
		var a := joint_screen(rig.get_bone_name(parent))
		var b := joint_screen(bone)
		var d := Geometry2D.get_closest_point_to_segment(pos, a, b).distance_to(pos)
		if d < best:
			best = d
			if hand_controls and finger(bone): result = "@" + bone.right(1)
			else: result = String(rig.get_bone_name(parent))
	return result

func pivot() -> Vector3:
	return world(joint if tool == "Pose" and not joint.is_empty() else "pelvis")

func axes() -> Basis:
	if tool == "Pose": return (rig.basis * rig.frame_of(rig.find_bone(joint)).basis).orthonormalized()
	return rig.basis.orthonormalized() if local_space else Basis.IDENTITY

func radius() -> float:
	return stage.camera.global_position.distance_to(pivot()) * tan(deg_to_rad(stage.camera.fov) * 0.5) * 130 * unit / size.y

func ring(index: int) -> PackedVector2Array:
	var points := PackedVector2Array()
	var center := pivot()
	var basis := axes() if index < 3 else camera_axes()
	var a := basis[(index + 1) % 3] if index < 3 else basis.x
	var b := basis[(index + 2) % 3] if index < 3 else basis.y
	var r := radius() * (1.25 if index == 3 else 1.0)
	for i in 65:
		var angle := TAU * i / 64.0
		points.append(screen(center + (a * cos(angle) + b * sin(angle)) * r))
	return points

func move_square(i: int) -> PackedVector2Array:
	var a := axes()[(i + 1) % 3] * radius()
	var b := axes()[(i + 2) % 3] * radius()
	var points := PackedVector2Array()
	for uv in [Vector2(0.12,0.12),Vector2(0.32,0.12),Vector2(0.32,0.32),Vector2(0.12,0.32)]:
		points.append(screen(pivot() + a * uv.x + b * uv.y))
	return points

func pick_axis(pos: Vector2) -> int:
	if (tool == "Pose" and joint.is_empty()) or not gizmo: return -1
	var best := 5.0 * unit
	var result := -1
	if tool == "Move":
		var center := screen(pivot())
		if pos.distance_to(center) < 8 * unit: return 3
		for i in 3:
			var tip := screen(pivot() + axes()[i] * radius())
			if Geometry2D.get_closest_point_to_segment(pos, center, tip).distance_to(pos) < best: return i
			if Geometry2D.is_point_in_polygon(pos, move_square(i)): return 4 + i
		return -1
	for i in 4:
		var points := ring(i)
		for j in 64:
			var d := Geometry2D.get_closest_point_to_segment(pos, points[j], points[j + 1]).distance_to(pos)
			if d < best:
				best = d
				result = i
	return result

func start_drag(pos: Vector2) -> void:
	origin = pos
	axis = pick_axis(pos)
	if axis >= 0:
		axis_center = screen(pivot())
		if tool == "Move":
			mode = "move"
			start = rig.position
			var normal := camera_axes().z if axis < 4 else axes()[axis - 4]
			plane = Plane(normal, pivot())
			drag_offset = project(pos)
		else: mode = "axis"
	else:
		var hit := pick(pos)
		if tool != "Pose":
			gizmo = not hit.is_empty()
			queue_redraw()
			return
		hand_activated.emit(hit.right(1) if hit.begins_with("@") else "")
		if hit.begins_with("@"): return
		joint = hit
		queue_redraw()
		var chain := rig.chain(joint)
		if not rig.active(chain): return
		mode = "ik"
		var mid: bool = chain in Rig.LIMBS and joint == Rig.LIMBS[chain][1]
		start = world(joint if mid else chain)
		plane = Plane(camera_axes().z, world(joint))
		drag_offset = start - project(pos)
	anchors = {"foot_l": rig.point("foot_l"), "foot_r": rig.point("foot_r")}
	waiting_for_drag = true
	editing.emit()

func project(pos: Vector2) -> Vector3:
	var intersection = plane.intersects_ray(stage.camera.project_ray_origin(pos), stage.camera.project_ray_normal(pos))
	return intersection if intersection != null else start

func end_drag() -> void:
	if mode == "ik" and not waiting_for_drag: joint = ""
	if mode in ["axis", "ik", "move"]: finished.emit()
	mode = ""
	queue_redraw()

func axis_rotation(pos: Vector2, relative: Vector2) -> Quaternion:
	var direction := axes()[axis] if axis < 3 else camera_axes().z
	var facing := direction.dot(camera_axes().z)
	var angle := (pos - relative - axis_center).angle_to(pos - axis_center) * -signf(facing)
	if absf(facing) < 0.18:
		var local := camera_axes().transposed() * direction
		angle = relative.dot(Vector2(local.y, local.x)) * 0.018
	return Quaternion(direction, angle)

func rotate_axis(pos: Vector2, relative: Vector2) -> void:
	var delta := axis_rotation(pos,relative)
	if tool == "Rotate":
		var saved := pivot()
		rig.basis = Basis(delta) * rig.basis
		rig.position += saved - pivot()
	else:
		var frame := rig.basis.get_rotation_quaternion()
		rig.rotate_world(joint, frame.inverse() * delta * frame)

func translate_rig(value: Vector3) -> void:
	rig.position = value.clamp(Vector3(-50,-50,-40),Vector3(50,50,40))

func move_pointer(pos: Vector2, relative: Vector2) -> void:
	match mode:
		"orbit":
			stage.angles.x -= relative.x * 0.008
			stage.angles.y = clampf(stage.angles.y - relative.y * 0.008, -1.56, 1.56)
			stage.update_camera()
		"pan":
			var scale := 2.0 * stage.distance * tan(deg_to_rad(stage.camera.fov) / 2) / size.y
			stage.target += camera_axes() * Vector3(-relative.x, relative.y, 0) * scale
			stage.update_camera()
		"ik", "move", "axis":
			if pos.distance_to(origin) < 3.0 * unit and waiting_for_drag: return
			waiting_for_drag = false
			match mode:
				"ik": rig.drag(joint, rig.transform.affine_inverse() * (project(pos) + drag_offset), anchors)
				"move":
					var delta := project(pos) - drag_offset
					if axis < 3: delta = delta.project(axes()[axis])
					translate_rig(start + delta)
				"axis": rotate_axis(pos, relative)
			redraw_pose()
			moved.emit()
		_:
			hover = pick(pos) if tool == "Pose" else ""
			mouse_default_cursor_shape = CURSOR_POINTING_HAND if not hover.is_empty() else CURSOR_ARROW
	queue_redraw()

func _gui_input(event: InputEvent) -> void:
	if rig.get_bone_count() == 0: return
	if event is InputEventMouseMotion:
		move_pointer(event.position, event.relative)
	elif event is InputEventMouseButton:
		if not event.pressed:
			if event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_MIDDLE, MOUSE_BUTTON_RIGHT]: end_drag()
			return
		grab_focus()
		match event.button_index:
			MOUSE_BUTTON_LEFT: start_drag(event.position)
			MOUSE_BUTTON_RIGHT: mode = "orbit"
			MOUSE_BUTTON_MIDDLE: mode = "pan"
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
				stage.distance = clampf(stage.distance * (0.925 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.075), 0.2, 350)
				stage.update_camera()
				queue_redraw()

func _draw() -> void:
	if size.x < 2 or size.y < 2 or rig.get_bone_count() == 0: return
	draw_texture_rect(stage.get_texture(), Rect2(Vector2.ZERO, size), false)
	var frame := PackedVector2Array()
	var extent := stage.half_frame()
	for corner in [Vector2(-1,-1),Vector2(1,-1),Vector2(1,1),Vector2(-1,1),Vector2(-1,-1)]:
		var pos := stage.center + stage.output_basis() * Vector3(corner.x * extent.x, corner.y * extent.y, 0)
		if not behind(pos): frame.append(screen(pos))
	if frame.size() == 5: draw_polyline(frame, Color("ffaa00"), 1.5 * unit, true)
	draw_handles()

func draw_handles() -> void:
	if gizmo and (tool != "Pose" or not joint.is_empty()) and not behind(pivot()):
		if tool == "Move":
			var center := screen(pivot())
			for i in 3:
				var tip := screen(pivot() + axes()[i] * radius())
				var dir := center.direction_to(tip)
				if dir.is_zero_approx(): continue
				draw_line(center, tip, AXES[i], 3 * unit, true)
				var end := tip - dir * unit * 12
				var side := dir.orthogonal() * 5 * unit
				draw_colored_polygon(PackedVector2Array([tip, end - side, end + side]), AXES[i])
				var polygon := move_square(i)
				if Geometry2D.triangulate_polygon(polygon).size() == 6: draw_colored_polygon(polygon, Color(AXES[i],0.45))
			draw_circle(center, 6 * unit, Color.WHITE)
		else:
			for i in 4: draw_polyline(ring(i), AXES[i] if i < 3 else Color("ffff00"), unit * (3 if mode == "axis" and axis == i else 1.5), true)
	if tool != "Pose": return
	for i in range(1, rig.get_bone_count()):
		var bone := String(rig.get_bone_name(i))
		var a := world(bone)
		var b := world(rig.get_bone_name(rig.get_bone_parent(i)))
		if behind(a) or behind(b): continue
		var colors := PackedColorArray([Color("009aff"), Color("00e884")])
		draw_polyline_colors(PackedVector2Array([screen(a),screen(b)]), colors, 1.4 * unit, true)
	for i in rig.get_bone_count():
		var bone := String(rig.get_bone_name(i))
		if hand_controls and finger(bone): continue
		if behind(world(bone)): continue
		var selected := joint == bone or (rig.active(rig.chain(bone)) and rig.chain(joint) == rig.chain(bone))
		var highlighted := hover == bone or (rig.active(rig.chain(bone)) and rig.chain(hover) == rig.chain(bone))
		var color := Color("00ffffdc") if selected or highlighted else Color("ffaa00ce")
		if hover == "@" + bone.right(1) and bone.begins_with("hand_"): color = Color("ffd666")
		var radius_px := joint_size(bone)
		draw_circle(joint_screen(bone), radius_px * (1.5 if selected else 1.25 if highlighted else 1), color, true, -1, true)
