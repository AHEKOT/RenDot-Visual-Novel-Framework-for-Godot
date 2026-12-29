@tool
extends Node3D
## Register this lightweight rig once in Worlds 3D.
## Cameras and animation rigs stay alive when a region leaves the frustum.
const Stream = preload("res://addons/rendot/presentation/world_stream.gd")

@export var views: Dictionary = {}
@export var regions: Dictionary[String, String] = {}
@export var view_resources: Dictionary[String, String] = {}
@export var bounds: Dictionary = {}
@export var portals: Array[Dictionary] = []
@export var routes: Dictionary = {}
@export var look_degrees := Vector2.ZERO
@export_range(0.01, 1) var edge := 0.20
@export_range(1, 360) var speed := 45.0

# Imported models keep their hierarchy and scripts below the presentation rig.
var content: Node3D
var stream := Stream.new()
var loaded := {}
var object_layout := preload("world_layout.gd").new()
var view_id := ""
var revision := -1
var shot: Camera3D
var base: Transform3D
var base_near: float
var base_size: float
var base_offset: Vector2
var angles := Vector2.ZERO
var authored_look := {}
var applied := {}
var can_move: Callable
var surface: Control
var character_planes: Array[Control] = []
var cinematic: AnimationPlayer
var last_pose: Transform3D
var last_camera: Camera3D
var last_gates := []
var last_projection: Projection

const LENS := ["projection", "keep_aspect", "fov", "size", "frustum_offset", "near", "far", "h_offset", "v_offset", "cull_mask"]

func world_root() -> Node3D:
	return content if content else self

func make_camera(data: Dictionary) -> Camera3D:
	var camera := Camera3D.new()
	var source: String = data.get("lens_source", "")
	if not source.is_empty():
		var original := world_root().get_node_or_null(NodePath(source)) as Camera3D
		if original:
			camera.environment = original.environment
			camera.attributes = original.attributes
			camera.compositor = original.compositor
	for key in LENS:
		if data.has(key): camera.set(key, data[key])
	camera.transform = data.placement
	return camera

func configure_views(definitions: Dictionary) -> void:
	views = definitions.duplicate(true)
	for id in views:
		var data: Dictionary = views[id]
		if not data.has("placement"): continue
		data.placement = JSON.to_native(data.placement)
		data.frustum_offset = JSON.to_native(data.frustum_offset)
		var camera := make_camera(data)
		camera.name = data.camera
		world_root().add_child(camera, true)
		data.camera = str(camera.name)

func select_view(value: String) -> String:
	if not views.has(value): return "Unknown 3D view: " + value
	var next := world_root().get_node_or_null(NodePath(views[value].camera)) as Camera3D
	if not next: return "Missing Camera3D for " + value
	reset_view()
	shot = next
	base = shot.transform
	base_near = shot.near
	base_size = shot.size
	base_offset = shot.frustum_offset
	angles = Vector2.ZERO
	view_id = value
	if is_inside_tree():
		shot.make_current()
		sync_regions(true)
	return ""

func _ready() -> void:
	if shot:
		shot.make_current()
		sync_regions(true)

func play_cues(cues: Dictionary) -> String:
	for channel in cues:
		var cue: Dictionary = cues[channel]
		if applied.get(channel) == cue.serial: continue
		var player := (content if content else self).get_node_or_null(NodePath(channel)) as AnimationPlayer
		if not player or not player.has_animation(cue.clip):
			return "Missing 3D animation %s on %s." % [cue.clip, channel]
		if routes.has(cue.clip):
			cinematic = player
			reset_camera()
		player.speed_scale = cue.speed
		player.stop(true)
		player.play(cue.clip, 0.0, 1.0, cue.speed < 0.0)
		player.advance(0.0)
		applied[channel] = cue.serial
	sync_regions()
	return ""

func set_look(options: Dictionary) -> void:
	if authored_look.is_empty():
		authored_look = {"yaw": look_degrees.x, "pitch": look_degrees.y, "edge": edge, "speed": speed}
	var settings := authored_look if options.is_empty() else options
	look_degrees = Vector2(settings.yaw, settings.pitch)
	edge = settings.edge
	speed = settings.speed
	if shot and not cinematic and look_degrees == Vector2.ZERO and angles != Vector2.ZERO:
		reset_camera()
		sync_regions(true)

func _process(delta: float) -> void:
	if not shot: return
	var enabled: bool = not can_move.is_valid() or can_move.call() == true
	if enabled and look_degrees != Vector2.ZERO and not cinematic and is_instance_valid(surface) and surface.is_visible_in_tree():
		var cursor := surface.get_local_mouse_position()
		var dir := Vector2.ZERO
		if Rect2(Vector2.ZERO, surface.size).has_point(cursor):
			dir = cursor / surface.size * 2.0 - Vector2.ONE
		look(dir, delta)
	sync_regions()

func reset_view() -> void:
	if cinematic:
		cinematic.pause()
		cinematic = null
	if shot: reset_camera()

func reset_camera() -> void:
	angles = Vector2.ZERO
	shot.transform = base
	if shot.projection == Camera3D.PROJECTION_FRUSTUM:
		shot.set_frustum(base_size, base_offset, base_near, shot.far)
	project_characters()

func look(cursor: Vector2, delta: float) -> void:
	var direction := ((cursor.abs() - Vector2.ONE) / edge + Vector2.ONE).clamp(Vector2.ZERO, Vector2.ONE) * cursor.sign()
	if look_degrees.x >= 360.0:
		angles.x = wrapf(angles.x + direction.x * speed * delta, -180.0, 180.0)
	else:
		angles.x = move_toward(angles.x, direction.x * look_degrees.x * 0.5, speed * delta)
	angles.y = move_toward(angles.y, direction.y * look_degrees.y * 0.5, speed * delta)
	# Some storyboard cameras start behind a clipped wall. For wide turns
	# enter the room along the view axis and keep the angular field intact.
	var inset: float = views[view_id].get("inset", 0.0)
	var offset := inset * smoothstep(0.0, 21.0, angles.length())
	if inset > 0.0 and shot.projection == Camera3D.PROJECTION_FRUSTUM:
		var clip := maxf(0.01, base_near - offset + sin(deg_to_rad(minf(90, angles.length()))) * (inset - offset))
		if not is_equal_approx(clip, shot.near):
			shot.set_frustum(base_size * clip / base_near, base_offset * clip / base_near, clip, shot.far)
	shot.transform = base.translated_local(Vector3.FORWARD * offset).rotated_local(Vector3.UP, -deg_to_rad(angles.x)).rotated_local(Vector3.RIGHT, -deg_to_rad(angles.y))
	project_characters()

func project_characters() -> void:
	if character_planes.is_empty(): return
	var shift := Vector2.ZERO
	var visible_in_front := true
	if angles != Vector2.ZERO:
		# Follow the original frame center at room depth, including off-axis
		# lenses and the small forward movement of a camera behind a wall.
		var projection := lens(shot)
		var room: AABB = bounds.get(views[view_id].get("region", ""), AABB())
		var depth := maxf(base_near, (base.origin - room.get_center()).dot(base.basis.z))
		var center := Vector3(projection.z.x / projection.x.x, projection.z.y / projection.y.y, -1.0) * depth
		var point := shot.transform.affine_inverse() * (base * center)
		var clip := projection * Vector4(point.x, point.y, point.z, 1.0)
		visible_in_front = clip.w > 0.0
		if visible_in_front:
			shift = Vector2(clip.x, -clip.y) * surface.size * (0.5 / clip.w)
	for plane in character_planes:
		if not is_instance_valid(plane): continue
		plane.visible = visible_in_front
		plane.position = shift

func gate_open(portal: Dictionary) -> bool:
	if not portal.has("gate"): return true
	var hinge := get_node(NodePath(portal.gate)) as Node3D
	return not hinge.transform.is_equal_approx(Transform3D.IDENTITY)

# Match the horizontal sensor used for off-axis Blender cameras. Using
# the vertical sensor here would stream rooms beyond the screen edges.
static func lens(camera: Camera3D) -> Projection:
	if camera.projection != Camera3D.PROJECTION_FRUSTUM or camera.keep_aspect != Camera3D.KEEP_WIDTH:
		return camera.get_camera_projection()
	var extent := camera.get_viewport().get_visible_rect().size
	var half := Vector2(1.0, extent.y / extent.x) * (0.5 * camera.size)
	var low := camera.frustum_offset - half
	var high := camera.frustum_offset + half
	return Projection.create_frustum(low.x, high.x, low.y, high.y, camera.near, camera.far)

func opening_rect(box: AABB, transform_to_clip: Projection, aperture: Rect2) -> Rect2:
	var low := Vector2(INF, INF)
	var high := -low
	var clipped := 0
	var distant := 0
	var behind := false
	var outside := 15
	for i in 8:
		var point := box.get_endpoint(i)
		var clip := transform_to_clip * Vector4(point.x, point.y, point.z, 1.0)
		# Reject openings entirely outside any side plane even when the
		# bounding box straddles the eye (e.g. a door behind the camera).
		if clip.x >= aperture.position.x * clip.w: outside &= ~1
		if clip.x <= aperture.end.x * clip.w: outside &= ~2
		if clip.y >= aperture.position.y * clip.w: outside &= ~4
		if clip.y <= aperture.end.y * clip.w: outside &= ~8
		if clip.z < -clip.w: clipped += 1
		if clip.z > clip.w: distant += 1
		if clip.w <= 0:
			behind = true
			continue
		var uv := Vector2(clip.x, clip.y) / clip.w
		low = low.min(uv)
		high = high.max(uv)
	if outside or clipped == 8 or distant == 8: return Rect2()
	# Keep both sides active while tracking across the portal itself.
	return aperture if behind else aperture.intersection(Rect2(low, high - low))

func sync_regions(force := false) -> void:
	if not is_inside_tree() or regions.is_empty() or view_id.is_empty(): return
	var camera := get_viewport().get_camera_3d()
	if not camera: return
	var gates := portals.map(gate_open)
	var projection := lens(camera)
	if not force and last_camera == camera and last_pose == camera.global_transform and last_gates == gates and last_projection == projection: return
	last_pose = camera.global_transform
	last_camera = camera
	last_projection = projection
	last_gates = gates
	var region: String = views[view_id].get("region", "")
	if region.is_empty() or camera != shot or cinematic:
		for key in bounds:
			if bounds[key].has_point(camera.global_position):
				region = key
				break
	if region.is_empty():
		region = regions.keys()[0]
		var nearest := INF
		for key in bounds:
			var distance: float = bounds[key].get_center().distance_squared_to(camera.global_position)
			if distance < nearest and regions.has(key):
				nearest = distance
				region = key
	var required := {region: true}
	var viewport := Rect2(-1, -1, 2, 2)
	var queue := [{"room": region, "aperture": viewport}]
	var windows := {region: [viewport]}
	var transform_to_clip := projection * Projection(camera.get_camera_transform().affine_inverse())
	while not queue.is_empty():
		var visit: Dictionary = queue.pop_front()
		var room: String = visit.room
		for i in portals.size():
			var p := portals[i]
			if room != p.a and room != p.b: continue
			var window := opening_rect(p.box, transform_to_clip, visit.aperture)
			if not window.has_area(): continue
			if p.has("door"): required[p.door] = true
			var other: String = p.b if p.a == room else p.a
			if not gates[i] or other not in regions: continue
			# Separate openings into one room can reveal different rooms beyond it.
			var seen: Array = windows.get_or_add(other, [])
			if seen.any(func(previous: Rect2): return previous.encloses(window)): continue
			seen.append(window)
			required[other] = true
			queue.append({"room": other, "aperture": window})
	for key in loaded.keys():
		if key not in required:
			var old: Node = loaded[key]
			remove_child(old)
			old.queue_free()
			loaded.erase(key)
	for key in required:
		if loaded.has(key): continue
		var scene := stream.fetch(regions[key]) as PackedScene
		if not scene:
			push_error("Unable to load 3D region " + regions[key])
			continue
		var instance := scene.instantiate()
		instance.name = key
		loaded[key] = instance
		add_child(instance)
		region_loaded(key, instance)
	object_layout.sync(self)

func region_loaded(_key: String, _instance: Node) -> void:
	pass

func capture_actor_state() -> Dictionary:
	var camera := get_viewport().get_camera_3d()
	return {"revision": revision, "angles": [angles.x, angles.y], "applied": applied.duplicate(),
		"camera": str(get_path_to(camera)) if camera else "",
		"cinematic": str(get_path_to(cinematic)) if cinematic else ""}

func restore_actor_state(data: Dictionary) -> bool:
	if not data.get("applied", {}) is Dictionary: return false
	var saved = data.get("angles", [0.0, 0.0])
	if not saved is Array or saved.size() != 2: return false
	for amount in saved:
		if not (amount is float or amount is int) or not is_finite(float(amount)): return false
	applied = data.get("applied", {}).duplicate()
	angles = Vector2(saved[0], saved[1])
	cinematic = null
	if data.get("cinematic", "") != "":
		cinematic = get_node_or_null(NodePath(data.cinematic)) as AnimationPlayer
		if not cinematic: return false
	var camera := shot
	if data.get("camera", "") != "":
		camera = get_node_or_null(NodePath(data.camera)) as Camera3D
		if not camera: return false
	# The first checkpoint after a cut can still carry the previous shot's pose.
	# Older snapshots lack revisions, so compare cameras outside cinematics.
	var cut: bool = data.revision != revision if data.has("revision") else not cinematic and camera != shot
	if cut:
		reset_view()
		camera = shot
	elif not cinematic:
		look(Vector2.ZERO, 0.0)
	camera.make_current()
	sync_regions(true)
	return true
