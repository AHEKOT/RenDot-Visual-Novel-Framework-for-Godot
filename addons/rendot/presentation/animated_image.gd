@tool
extends TextureRect
## Editable native pose tracks; no source expressions or ATL statements at runtime.
const Placement = preload("res://addons/rendot/presentation/stage_placement.gd")
signal native_bounds_changed
signal native_placement_changed
@export var pose: Dictionary = {}:
	set(value):
		pose = value.duplicate(true); refresh_editor_pose()
@export var pose_enabled: Dictionary = {}:
	set(value):
		pose_enabled = value.duplicate(true); refresh_editor_pose()
@export var pose_bias: Dictionary = {}:
	set(value):
		pose_bias = value.duplicate(true); refresh_editor_pose()
@export var preview_canvas_size := Vector2(1280, 720):
	set(value):
		preview_canvas_size = value; refresh_editor_pose()
@export var frame_blend: Dictionary = {}:
	set(value):
		frame_blend = value
		refresh_editor_pose()
@export var frame_time := 0.0:
	set(value):
		frame_time = value
		refresh_editor_pose()
var blend_material: ShaderMaterial
var active_blend: Dictionary = {}
var layout_properties: Dictionary = {}
var layout_area := Vector2(1280, 720)
var layout_bound := false
var resolved_properties: Dictionary = {}
var last_extent := Vector2.ZERO
var last_placement: Dictionary = {}

func _ready() -> void:
	refresh_editor_pose()

func refresh_editor_pose() -> void:
	if not Engine.is_editor_hint() or not is_inside_tree(): return
	apply_frame_blend()
	if layout_bound: apply_animation_pose()
	else: Placement.place(self, {}, preview_canvas_size.max(Vector2.ONE), false)

func apply_frame_blend(player = null) -> void:
	var elapsed := frame_time - float(frame_blend.get("start", 0.0))
	if frame_blend.is_empty() or texture == null or elapsed < 0 or elapsed >= frame_blend.duration or is_equal_approx(elapsed, frame_blend.duration):
		if blend_material != null and material == blend_material:
			material = null
			active_blend = {}
			size = Placement.texture_size(texture)
		return
	var previous: Texture2D = frame_blend.previous
	if is_instance_valid(player) and player.has_method("localized_resource"):
		previous = player.localized_resource(previous)
	if blend_material == null:
		blend_material = ShaderMaterial.new()
		blend_material.shader = preload("res://addons/rendot/presentation/frame_blend.gdshader")
	var previous_size := Placement.texture_size(previous)
	var next_size := Placement.texture_size(texture)
	size = previous_size.max(next_size)
	if active_blend != frame_blend or blend_material.get_shader_parameter("previous_frame") != previous or blend_material.get_shader_parameter("next_size") != next_size:
		active_blend = frame_blend
		blend_material.set_shader_parameter("previous_frame", previous)
		blend_material.set_shader_parameter("previous_size", previous_size)
		blend_material.set_shader_parameter("next_size", next_size)
		blend_material.set_shader_parameter("effect", 1 if frame_blend.has("geometry") else 2 if frame_blend.has("steps") else 0)
		if frame_blend.has("geometry"):
			preload("res://addons/rendot/runtime/transition_geometry.gd").configure(blend_material, frame_blend.geometry)
		if frame_blend.has("steps"): blend_material.set_shader_parameter("pixel_steps", float(frame_blend.steps))
	var weight := preload("res://addons/rendot/presentation/atl.gd").warp(elapsed / frame_blend.duration, frame_blend.get("curve"))
	blend_material.set_shader_parameter("progress", clampf(weight, 0, 1))
	material = blend_material

func native_image_extent() -> Vector2:
	return Placement.transformed_size(size, resolved_properties)

func refresh_native_bounds() -> void:
	var extent := native_image_extent()
	if not extent.is_equal_approx(last_extent):
		last_extent = extent; native_bounds_changed.emit()
	var placement := {}
	for key in ["xpos", "ypos", "xanchor", "yanchor", "xoffset", "yoffset"]:
		if resolved_properties.has(key): placement[key] = resolved_properties[key]
	if placement != last_placement:
		last_placement = placement.duplicate(true); native_placement_changed.emit()

func native_image_properties() -> Dictionary:
	var result := {}
	for key in pose:
		if not pose_enabled.get(key, false): continue
		var value = pose[key]
		if pose_bias.has(key):
			if value is Dictionary: value = {"absolute": value.absolute + pose_bias[key].absolute, "relative": value.relative + pose_bias[key].relative}
			else: value += pose_bias[key]
		result[key] = value
	return result

func bind_native_layout(properties: Dictionary, area: Vector2) -> void:
	layout_properties = properties.duplicate(true); layout_area = area; layout_bound = true

func apply_animation_pose() -> void:
	if layout_bound: Placement.place(self, layout_properties, layout_area, false, get_meta("rendot_render_only", false))
