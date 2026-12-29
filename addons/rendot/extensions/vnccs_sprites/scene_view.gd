@tool
extends "background_world.gd"
## World-space blocking. Figures are siblings of the streamed stage in the same viewport.
const Body = preload("pose_studio/rig.gd")
const Props = preload("scene_props.gd")
var props := Props.new()
# Rest bounds in the bundled rig are about 13.5 to 14.6 units for an adult.
const METRES_PER_UNIT := 0.122
const COLORS := {"White":"ffffff","Pink":"ff73ae","Blue":"60a5ff","Orange":"fb923c","Green":"22c55e",
	"Purple":"8b5cf6","Yellow":"facc15","Cyan":"22d3ee","Red":"ef4444","Lime":"a3e635",
	"Brown":"95582e","Navy":"273575","Magenta":"c5238a","Gray":"808080"}
signal picked(index: int)
var morph := Body.Morph.new()
var figures := Node3D.new()
var cast: Array = []
var selected := -1
var handles := preload("scene_handles.gd").new()
var moving: bool:
	get: return not handles.mode.is_empty()
var hits := {}
var capturing := false

func _ready() -> void:
	super()
	viewport.add_child(figures)
	add_child(handles)
	mouse_exited.connect(handles.leave)
	get_window().focus_exited.connect(handles.clear_selection)

func _process(delta: float) -> void:
	super(delta)
	props.sync(rig)
	handles.sync()

func set_cast(items: Array) -> void:
	handles.clear_selection()
	for figure in figures.get_children(): figure.free()
	cast = items
	for item in cast: build_figure(item)
	selected = 0 if not cast.is_empty() else -1
	hits.clear()

func first_color() -> String:
	for color in COLORS:
		if not cast.any(func(item): return item.color == color): return color
	return ""

func add_figure(item: Dictionary) -> bool:
	item.color = first_color()
	if item.color.is_empty() or not draft: return false
	item.position = Vector3.ZERO
	item.yaw = 0.0
	item.pose = {}
	if not build_figure(item): return false
	item.position = spawn(item.height)
	var towards: Vector3 = draft.global_position - item.position
	item.yaw = rad_to_deg(atan2(towards.x, towards.z))
	selected = cast.size()
	cast.append(item)
	update_figure()
	return true

func remove_figure() -> void:
	handles.clear_selection()
	figures.get_child(selected).free()
	cast.remove_at(selected)
	selected = mini(selected, cast.size() - 1)

func build_figure(item: Dictionary) -> bool:
	var body := Body.new()
	var params: Dictionary = item.pose.get("body", Body.Morph.defaults(item.age, item.sex))
	var shape := morph.solve(params)
	if shape.is_empty():
		body.free()
		return false
	var pivot := Node3D.new()
	figures.add_child(pivot)
	pivot.add_child(body)
	body.build(shape, params)
	body.restore(item.pose.get("pose", {}))
	# MakeHuman is Y-up and faces +Z. Convert its native units to metres once,
	# before posing, so a crouch never grows to the height of a standing adult.
	item.get_or_add("height", snappedf(body.bounds.size.y * METRES_PER_UNIT, 0.01))
	body.rotation_order = EULER_ORDER_XYZ
	var model: Transform3D = item.pose.get("transform",Transform3D.IDENTITY)
	body.basis = model.basis.orthonormalized()
	var bounds := body.posed_bounds(body.basis)
	var feet := body.basis * (body.point("foot_l") + body.point("foot_r")) * 0.5
	body.position = -Vector3(feet.x, bounds.position.y, feet.z)
	# Keep color identity stable under arbitrary scene light and exposure.
	var material := ShaderMaterial.new()
	material.shader = preload("scene_figure.gdshader")
	body.surface.material_override = material
	body.surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pivot.set_meta("bounds", AABB(bounds.position + body.position, bounds.size))
	place(pivot, item)
	return true

func rebuild() -> void:
	handles.clear_selection()
	var item: Dictionary = cast[selected]
	if not build_figure(item): return
	figures.get_child(selected).free()
	figures.move_child(figures.get_child(-1), selected)
	if handles.visible: handles.bind(figures.get_child(selected).get_child(0))

func place(pivot: Node3D, item: Dictionary) -> void:
	var body := pivot.get_child(0) as Body
	var factor: float = item.height / body.bounds.size.y
	pivot.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(item.yaw)).scaled(Vector3.ONE * factor), item.position)
	body.surface.material_override.set_shader_parameter("tint", Color(COLORS[item.color]))

func update_figure() -> void:
	if selected >= 0: place(figures.get_child(selected), cast[selected])
	handles.queue_redraw()

# Keep the solved world pose when moving the editor pivot under the new ankle midpoint.
func store_pose(index: int) -> void:
	var pivot := figures.get_child(index) as Node3D
	var body := pivot.get_child(0) as Body
	var item: Dictionary = cast[index]
	var bounds := body.posed_bounds(body.basis)
	var feet := body.basis * (body.point("foot_l") + body.point("foot_r")) * 0.5
	var origin := -Vector3(feet.x,bounds.position.y,feet.z)
	item.position = pivot.transform * (body.position - origin)
	pivot.position = item.position
	body.position = origin
	pivot.set_meta("bounds",AABB(bounds.position + origin,bounds.size))
	item.pose.merge({"source":[item.tag,item.costume,item.age,item.sex],"pose":body.snapshot(),
		"body":body.params.duplicate(),"transform":Transform3D(body.basis,Vector3.ZERO)},true)
	handles.queue_redraw()

# Fit the actual image inside the TextureRect, excluding the letterbox margins.
func frame_rect() -> Rect2:
	var extent := Vector2(viewport.size)
	extent *= minf(size.x / extent.x, size.y / extent.y)
	return Rect2(0.5 * (size - extent),extent)

func frame_uv(point: Vector2) -> Vector2:
	var frame := frame_rect()
	return (point - frame.position) / frame.size

func ray(uv: Vector2) -> Array[Vector3]:
	# Camera3D.project_ray_normal does not account for every shifted KEEP_WIDTH frustum.
	var eye := draft.get_camera_transform()
	var projection := Stage.lens(draft).inverse()
	var near_point := projection * Vector4(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0, -1, 1)
	var local := Vector3(near_point.x, near_point.y, near_point.z) / near_point.w
	var direction := Vector3.FORWARD if draft.projection == Camera3D.PROJECTION_ORTHOGONAL else local.normalized()
	return [eye * local, eye.basis * direction]

# Imported worlds often have no physics colliders. Cache mesh acceleration
# structures, but refresh world transforms after region or camera changes.
func geometry() -> Array:
	var parts := []
	var nodes := Props.members(rig)
	for id in nodes:
		var part: MeshInstance3D = nodes[id]
		if part.is_visible_in_tree() and part.layers & draft.cull_mask:
			parts.append(Props.part(id,part))
	return parts

func surface_hit(line: Array[Vector3], parts: Array, distance: float) -> Dictionary:
	var best := {}
	for part: Dictionary in parts:
		var box: AABB = part.box
		if not box.intersects_segment(line[0], line[0] + line[1] * distance): continue
		var inverse: Transform3D = part.inverse
		var origin := inverse * line[0]
		var direction := inverse.basis * line[1]
		var key: int = part.mesh.get_instance_id()
		if not hits.has(key): hits[key] = part.mesh.generate_triangle_mesh()
		var mesh: TriangleMesh = hits[key]
		if not mesh: continue
		var hit := mesh.intersect_ray(origin, direction.normalized())
		if hit.is_empty(): continue
		var point: Vector3 = part.transform * hit.position
		var length := line[0].distance_to(point)
		if length < distance:
			distance = length
			best = {"id":part.id,"point":point,"normal":(inverse.basis.transposed() * hit.normal).normalized()}
	return best

func floor_height() -> float:
	var room: String = rig.views[DRAFT].get("region","")
	return rig.bounds[room].position.y if rig.bounds.has(room) else 0.0

func project(point: Vector3) -> Vector2:
	var local := draft.get_camera_transform().affine_inverse() * point
	var clip := Stage.lens(draft) * Vector4(local.x, local.y, local.z, 1.0)
	return Vector2(0.5,0.5) + Vector2(clip.x,-clip.y) / (2.0 * clip.w)

func spawn(height: float) -> Vector3:
	var parts := geometry()
	var floor_y := floor_height()
	if rig.bounds.is_empty():
		var found := false
		for x in [0.5,0.2,0.8]:
			var hit := surface_hit(ray(Vector2(x,0.9)), parts, draft.far)
			if not hit.is_empty() and hit.normal.y > 0.7:
				floor_y = minf(floor_y,hit.point.y) if found else hit.point.y
				found = true
	var eye := draft.get_camera_transform()
	var focus := maxf(draft.near + 0.45, height * Stage.lens(draft).y.y / 1.4)
	var options := []
	var margin := eye.basis.x * height * 0.11
	# Rank a small set of standing positions by projected size, headroom and
	# separation. Search around furniture instead of scaling the body to fit.
	for u in [0.50,0.73,0.27,0.84,0.16,0.62,0.38]:
		var line := ray(Vector2(u,0.5))
		for ratio in [1.0,1.14,0.88,1.32,0.75,1.55,0.64,1.9]:
			var depth: float = focus * ratio
			if depth < draft.near + 0.23 or depth >= draft.far: continue
			var point := line[0] + line[1] * ((depth - draft.near) / -eye.basis.z.dot(line[1]))
			point.y = floor_y
			var top := project(point + Vector3.UP * height)
			var bottom := project(point)
			var score := absf(bottom.y - top.y - 0.7) + absf(u - 0.5) * 0.45
			score += 6.0 * (maxf(0.0, 0.06 - top.y) + maxf(0.0, bottom.y - 0.95))
			for item in cast:
				var delta := absf(project(item.position).x - bottom.x)
				score += 5.0 * maxf(0.0, 0.23 - delta)
				if point.distance_to(item.position) < height * 0.53: score += 4.0
			options.append({"point":point,"score":score})
	options.sort_custom(func(a,b): return a.score < b.score)
	for option in options:
		var foot: Vector3 = option.point
		var ground := surface_hit([foot + Vector3.UP * (height + 0.04),Vector3.DOWN], parts,height + 0.3)
		if not ground.is_empty():
			if absf(ground.point.y - floor_y) > 0.20 or ground.normal.y < 0.65: continue
			foot.y = ground.point.y
		elif not rig.bounds.is_empty(): continue
		var free := true
		for side in [margin,-margin]:
			if not surface_hit([foot + side + Vector3.UP * height,Vector3.DOWN],parts,height - 0.08).is_empty():
				free = false
				break
		if not free: continue
		var chest := foot + Vector3.UP * (height * 0.72)
		var sight := ray(project(chest))
		if surface_hit(sight,parts,sight[0].distance_to(chest)).is_empty(): return foot
	return options[0].point if not options.is_empty() else eye.origin - eye.basis.z * focus

# Include skinned triangles so a hand's bounding box never hides a nearby prop.
func pick_visible(uv: Vector2) -> Dictionary:
	var line := ray(uv)
	var hit := surface_hit(line,geometry(),draft.far)
	var distance := draft.far
	var result := {}
	if not hit.is_empty():
		distance = line[0].distance_to(hit.point)
		result = {"id":hit.id,"point":Props.V.triplet(hit.point),"normal":Props.V.triplet(hit.normal)}
	for i in cast.size():
		var pivot := figures.get_child(i) as Node3D
		var bounds: AABB = pivot.global_transform * pivot.get_meta("bounds")
		if not bounds.intersects_segment(line[0],line[0] + line[1] * distance): continue
		var body := pivot.get_child(0) as Body
		var skin := Props.V.new(body)
		var inverse := body.global_transform.affine_inverse()
		var data := skin.pick(inverse * line[0],(inverse.basis * line[1]).normalized())
		if data.is_empty(): continue
		var point := body.to_global(skin.at(data.anchor))
		if line[0].distance_to(point) >= distance: continue
		distance = line[0].distance_to(point)
		result = {"color":cast[i].color,"point":Props.V.triplet(point),"anchor":data.anchor,"bone":data.bone,
			"normal":Props.V.triplet((body.global_basis * Props.V.xyz(data.normal)).normalized())}
	return result

func start_view() -> void:
	super()
	tooltip_text = "Click an object to select it · Shift-click to place feet · Right-drag to look · WASD to fly"
	handles.sync()

func restore_view(view: Dictionary) -> void:
	# Restore shifted lenses, portal preload and clipping after free flight.
	var camera_path: String = rig.views[DRAFT].camera
	rig.views[DRAFT] = view.duplicate(true)
	rig.views[DRAFT].camera = camera_path
	draft.transform = view.placement
	for key in Stage.LENS:
		if view.has(key): draft.set(key,view[key])
	rig.sync_regions(true)

func stop_motion() -> void:
	super()
	handles.end_drag()

func _input(event: InputEvent) -> void:
	# Observe outside presses before another control receives them, including
	# clicks on non-focusable panels and the margins around the actual frame.
	if not draft or capturing or not is_visible_in_tree(): return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if not frame_rect().has_point(make_canvas_position_local(event.position)):
			handles.clear_selection()

func _gui_input(event: InputEvent) -> void:
	if not draft or capturing: return
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		handles.cancel()
		super.stop_motion()
		accept_event()
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed and not dragging:
			grab_focus()
			handles.sync()
			var uv := frame_uv(event.position)
			if not Rect2(Vector2.ZERO,Vector2.ONE).has_point(uv): return
			if handles.begin(uv,event.shift_pressed):
				keys.clear()
				accept_event()
				return
		elif not event.pressed and moving:
			handles.release_pointer()
			accept_event()
			return
	if moving:
		if event is InputEventMouseMotion: handles.drag(frame_uv(event.position))
		accept_event()
		return
	if event is InputEventMouseMotion and not dragging:
		handles.highlight(frame_uv(event.position))
	super(event)

func capture(include_clean := true) -> Dictionary:
	if DisplayServer.get_name() == "headless" or not draft: return {"error":"Open a camera in the graphical editor."}
	stop_motion()
	capturing = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	if include_clean: figures.hide()
	# A background editor can keep processing MCP without drawing window frames.
	await get_tree().process_frame
	var clean: Image
	if include_clean:
		RenderingServer.force_draw(false)
		clean = viewport.get_texture().get_image()
		figures.show()
	RenderingServer.force_draw(false)
	var staged := viewport.get_texture().get_image()
	viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	capturing = false
	if staged == null or staged.is_empty() or (include_clean and (clean == null or clean.is_empty())):
		return {"error":"Could not capture the scene."}
	return {"clean":clean,"staged":staged} if include_clean else {"staged":staged}
