@tool
extends SubViewport
## Editor orbit and output camera share a world. Only the editor draws handles.
const Rig = preload("rig.gd")
const CAPTURE_SIZE := Vector2i(640, 1536)
const DEFAULT_LENS := {"yaw":0.0, "pitch":0.0, "fov":30.0, "distance":45.0, "maintain":false}
var rig := Rig.new()
var camera := Camera3D.new()
var backdrop := Environment.new()
var angles := Vector2.ZERO
var target := Vector3.ZERO
var distance := 30.0
var lens := DEFAULT_LENS.duplicate()
var zoom := 1.0
var output := CAPTURE_SIZE
var center := Vector3.ZERO
var studio := false

func _init() -> void:
	own_world_3d = true
	disable_3d = false
	handle_input_locally = false
	gui_disable_input = true
	size = CAPTURE_SIZE
	msaa_3d = Viewport.MSAA_4X
	render_target_update_mode = SubViewport.UPDATE_DISABLED
	backdrop.background_mode = Environment.BG_COLOR
	backdrop.background_color = Color("292d35")
	backdrop.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	camera.environment = backdrop
	camera.fov = 30.0
	camera.current = true
	add_child(camera)
	add_child(rig)
	backdrop.ambient_light_color = Color("505050")
	var light := DirectionalLight3D.new()
	light.light_energy = 1.3
	light.basis = Basis.looking_at(Vector3(-10, -20, -30), Vector3.UP)
	add_child(light)

func orientation() -> Basis:
	return Basis(Vector3.UP, angles.x) * Basis(Vector3.RIGHT, angles.y)

func output_basis() -> Basis:
	return Basis(Vector3.UP, deg_to_rad(lens.yaw)) * Basis(Vector3.RIGHT, deg_to_rad(lens.pitch))

func half_frame() -> Vector2:
	return Vector2(Vector2(output).aspect(), 1) * lens.distance * tan(deg_to_rad(lens.fov) / 2) / zoom

func update_camera() -> void:
	var basis := orientation()
	camera.transform = Transform3D(basis, target + basis.z * distance)
	render_target_update_mode = UPDATE_ONCE

func preview() -> void:
	target = center
	angles = Vector2(deg_to_rad(lens.yaw), deg_to_rad(lens.pitch))
	distance = lens.distance
	var ratio := maxf(1.0, Vector2(output).aspect() / Vector2(size).aspect())
	camera.fov = rad_to_deg(2 * atan(tan(deg_to_rad(lens.fov) / 2) * ratio / zoom * tan(PI / 8) / tan(PI / 12)))
	update_camera()

func frame() -> void:
	var basis := orientation()
	var box := rig.posed_bounds(basis.transposed() * rig.basis)
	target = rig.position + basis * box.get_center()
	var height := maxf(box.size.y, box.size.x / Vector2(size).aspect())
	distance = height * 0.55 / tan(deg_to_rad(camera.fov) * 0.5) + box.size.z * 0.5
	update_camera()

func snapshot(body: Dictionary) -> Dictionary:
	return {"body":body.duplicate(), "pose":rig.snapshot(), "transform":rig.transform,
		"zoom":zoom, "center":center, "lens":lens.duplicate(), "output":output}

func restore_pose(data: Dictionary) -> void:
	rig.restore(data.get("pose", {}))
	rig.transform = data.get("transform", Transform3D.IDENTITY)
	output = data.get("output", CAPTURE_SIZE)
	zoom = data.get("zoom", 1.0)
	center = data.get("center", rig.bounds.get_center())
	lens = data.get("lens", DEFAULT_LENS).duplicate()

func auto_frame() -> void:
	var box := rig.posed_bounds(rig.basis)
	center = rig.position + box.get_center()
	zoom = 1.0
	var extent := half_frame() * 1.80
	zoom = clampf(minf(extent.x / box.size.x, extent.y / box.size.y), 0.1, 7)

func capture(full_body := false) -> Image:
	if DisplayServer.get_name() == "headless": return null
	var previous_size := size
	var previous_target := target
	var previous_distance := distance
	var previous_bg := backdrop.background_color
	var previous_alpha := transparent_bg
	var previous_angles := angles
	var previous_fov := camera.fov
	size = CAPTURE_SIZE if full_body else output
	transparent_bg = studio
	backdrop.background_color = Color.WHITE
	if studio: angles = Vector2(deg_to_rad(lens.yaw), deg_to_rad(lens.pitch))
	if studio and not full_body:
		target = center
		camera.fov = rad_to_deg(2 * atan(half_frame().y / lens.distance))
		distance = lens.distance
		update_camera()
	else:
		frame()
	await RenderingServer.frame_post_draw
	var image := get_texture().get_image()
	transparent_bg = previous_alpha
	backdrop.background_color = previous_bg
	size = previous_size
	target = previous_target
	distance = previous_distance
	angles = previous_angles
	camera.fov = previous_fov
	update_camera()
	return image
