@tool
extends Control
## Keeps the live displayable in its original stage coordinates while filtering its rendered pixels.
const Catalog = preload("res://addons/rendot/presentation/visual_filters/catalog.gd")
const FrameHistory = preload("res://addons/rendot/presentation/visual_filters/frame_history.gd")

@export var filters: Array
@export var stage_size: Vector2
var source_view: SubViewport
var source: Control
var output: TextureRect
var passes: Array[SubViewport] = []
var materials: Array[ShaderMaterial] = []
var padding := 0.0
var histories := {}
var whole_stage := false

func configure(displayable: Control, chain: Array, extent: Vector2) -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_meta("rendot_filter_surface", true)
	filters = chain
	stage_size = extent
	var viewport := make_view()
	viewport.size_2d_override = Vector2i(extent)
	add_child(viewport)
	if displayable.get_parent() == null:
		viewport.add_child(displayable)
	else:
		displayable.reparent(viewport, false)

static func drawn(displayable: Control) -> Control:
	if is_instance_valid(displayable) and displayable.get_parent() is SubViewport:
		var surface := displayable.get_parent().get_parent()
		if is_instance_valid(surface) and surface.has_meta("rendot_filter_surface"):
			return surface
	return displayable

static func sync_displayable(displayable: Control, chain: Array, extent: Vector2) -> void:
	var visual := drawn(displayable)
	if visual != displayable and not chain.is_empty():
		visual.update_filters(chain)
		return
	if visual == displayable and chain.is_empty():
		return
	var parent := visual.get_parent()
	var index := visual.get_index()
	if chain.is_empty():
		displayable.reparent(parent, false)
		parent.remove_child(visual)
		visual.queue_free()
		parent.move_child(displayable, index)
	else:
		var surface = new()
		surface.configure(displayable, chain, extent)
		parent.add_child(surface)
		parent.move_child(surface, index)

static func make_view() -> SubViewport:
	var viewport := SubViewport.new()
	viewport.world_2d = World2D.new()
	viewport.disable_3d = true
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_PARENT_VISIBLE
	return viewport

func _ready() -> void:
	source_view = get_child(0) as SubViewport
	source_view.world_2d = World2D.new()
	source = source_view.get_child(0) as Control
	build_passes()
	RenderingServer.frame_pre_draw.connect(update_frame)

func build_passes() -> void:
	var texture: Texture2D = source_view.get_texture()
	for index in filters.size():
		var picture := TextureRect.new()
		picture.texture = texture
		picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
		picture.texture_repeat = CanvasItem.TEXTURE_REPEAT_DISABLED
		picture.size = Vector2(source_view.size)
		var material := Catalog.material(filters[index])
		material.set_shader_parameter("source_texture", texture)
		picture.material = material
		materials.append(material)
		if index == filters.size() - 1:
			add_child(picture, false, INTERNAL_MODE_BACK)
			output = picture
		else:
			var viewport := make_view()
			viewport.size = source_view.size
			add_child(viewport, false, INTERNAL_MODE_BACK)
			viewport.add_child(picture)
			texture = viewport.get_texture()
			passes.append(viewport)
	refresh_padding()
	update_frame()
	refresh_history()

func update_filters(chain: Array) -> void:
	filters = chain
	if chain.size() != materials.size():
		remove_child(output)
		output.queue_free()
		for viewport in passes:
			remove_child(viewport)
			viewport.queue_free()
		passes.clear()
		materials.clear()
		FrameHistory.release(histories)
		build_passes()
		return
	for index in chain.size():
		Catalog.apply_parameters(materials[index], chain[index])
	refresh_padding()
	update_frame()
	refresh_history()

func refresh_history() -> void:
	FrameHistory.configure(histories, materials, filters)
	FrameHistory.listen(histories, capture_history)

func _exit_tree() -> void:
	if RenderingServer.frame_post_draw.is_connected(capture_history):
		RenderingServer.frame_post_draw.disconnect(capture_history)

func _enter_tree() -> void:
	FrameHistory.listen(histories, capture_history)

func capture_history() -> void:
	if not is_visible_in_tree() or not output.visible:
		return
	var now := Time.get_ticks_usec()
	for index in histories:
		var input := source_view if index == 0 else passes[index - 1]
		histories[index].capture_pass(self, input, materials[index], now)

func refresh_padding() -> void:
	padding = 0.0
	whole_stage = false
	for filter in filters:
		var extent := Catalog.sample_extent(filter)
		if is_inf(extent): whole_stage = true
		else: padding += extent

func update_frame() -> void:
	if not is_inside_tree() or not is_visible_in_tree():
		return
	var canvas := Rect2(Vector2.ZERO, stage_size)
	# Native scenes can draw beyond their root Control. They own the whole stage allocation.
	var bounds := canvas
	if not whole_stage and source.size.x > 0 and source.size.y > 0 and not source.has_meta("rendot_stage_scene"):
		# A transform samples to the child's edge. Let the sampler clamp there.
		var margin := 0.0 if filters.size() == 1 and filters[0].get("transform_blur", false) else ceilf(padding) + 1.0
		bounds = (source.get_transform() * Rect2(Vector2.ZERO, source.size)).grow(margin).intersection(canvas)
	var origin := bounds.position.floor()
	var extent := Vector2i((bounds.end.ceil() - origin).max(Vector2(2, 2)))
	if source_view.size != extent:
		source_view.size = extent
		for viewport in passes:
			viewport.size = extent
			(viewport.get_child(0) as TextureRect).size = Vector2(extent)
		output.size = Vector2(extent)
	source_view.canvas_transform = Transform2D(0.0, -origin)
	output.position = origin
	output.visible = source.visible and bounds.has_area()
	z_index = source.z_index
