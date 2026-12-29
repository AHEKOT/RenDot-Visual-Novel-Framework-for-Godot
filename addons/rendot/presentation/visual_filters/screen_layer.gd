@tool
extends CanvasLayer
## A fresh back buffer before each pass makes the declared chain order explicit.
const Catalog = preload("res://addons/rendot/presentation/visual_filters/catalog.gd")
const FrameHistory = preload("res://addons/rendot/presentation/visual_filters/frame_history.gd")

var embedded_ui: Control
var surface: Control
var materials: Array[ShaderMaterial] = []
var histories := {}
var source_layers: Array[Node] = []

func configure(owner_view: Control, view: Control, chain: Array, embedded: bool) -> void:
	layer = 99
	embedded_ui = view if embedded else null
	surface = Control.new()
	surface.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(surface)
	build_passes(chain)
	owner_view.add_child(self)
	owner_view.visibility_changed.connect(func(): visible = owner_view.is_visible_in_tree())
	visible = owner_view.is_visible_in_tree()
	if embedded_ui == null:
		surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		set_process(false)
	else:
		_process(0.0)
	refresh_history(chain)

func build_passes(chain: Array) -> void:
	for filter in chain:
		var material := Catalog.material(filter, true)
		materials.append(material)
		add_pass(surface, material)

static func add_pass(target: Control, material: ShaderMaterial) -> void:
	var copy := BackBufferCopy.new()
	copy.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
	target.add_child(copy)
	var picture := ColorRect.new()
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	picture.material = material
	target.add_child(picture)
	picture.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func update_filters(chain: Array) -> void:
	if chain.size() != materials.size():
		for child in surface.get_children():
			surface.remove_child(child)
			child.queue_free()
		materials.clear()
		FrameHistory.release(histories)
		build_passes(chain)
	else:
		for index in chain.size():
			Catalog.apply_parameters(materials[index], chain[index])
	refresh_history(chain)

func refresh_history(chain: Array) -> void:
	FrameHistory.configure(histories, materials, chain)
	FrameHistory.listen(histories, capture_history)

func _exit_tree() -> void:
	if get_tree().tree_changed.is_connected(invalidate_layers):
		get_tree().tree_changed.disconnect(invalidate_layers)
	invalidate_layers()
	if RenderingServer.frame_post_draw.is_connected(capture_history):
		RenderingServer.frame_post_draw.disconnect(capture_history)

func _enter_tree() -> void:
	FrameHistory.listen(histories, capture_history)

func capture_history() -> void:
	if not visible or not is_inside_tree():
		return
	var now := Time.get_ticks_usec()
	for index in histories:
		histories[index].capture_pass(self, get_viewport(), materials[index], now, draw_input.bind(index))

func invalidate_layers() -> void:
	source_layers.clear()

# World2D supplies the default canvas. Mirror the other canvases drawn below
# this pass without moving their nodes or changing their input viewport.
func sync_layers(buffer: SubViewport) -> void:
	var tree := get_tree()
	if not tree.tree_changed.is_connected(invalidate_layers):
		source_layers = tree.root.find_children("*", "CanvasLayer", true, false)
		tree.tree_changed.connect(invalidate_layers, CONNECT_ONE_SHOT)
	var attached: Dictionary = buffer.get_meta("rendot_canvases", {})
	var current := {}
	var target := buffer.get_viewport_rid()
	for source: CanvasLayer in source_layers:
		if source.layer >= layer: continue
		var viewport := source.custom_viewport if source.custom_viewport != null else source.get_viewport()
		if viewport != get_viewport(): continue
		var canvas := source.get_canvas()
		current[canvas] = source
		if not attached.has(canvas): RenderingServer.viewport_attach_canvas(target, canvas)
		RenderingServer.viewport_set_canvas_stacking(target, canvas, source.layer, source.get_index())
		RenderingServer.viewport_set_canvas_transform(target, canvas, source.transform)
	for canvas in attached:
		if not current.has(canvas) and is_instance_valid(attached[canvas]):
			RenderingServer.viewport_remove_canvas(target, canvas)
	buffer.set_meta("rendot_canvases", current)

# The main viewport already contains the entire filter chain after drawing.
# Render only the passes preceding this one.
func draw_input(buffer: SubViewport, index: int) -> void:
	var viewport := get_viewport()
	buffer.canvas_cull_mask = viewport.canvas_cull_mask
	buffer.canvas_transform = viewport.canvas_transform
	var scale := Vector2(buffer.size) / viewport.get_visible_rect().size
	buffer.global_canvas_transform = viewport.global_canvas_transform.scaled(scale)
	sync_layers(buffer)
	if index == 0: return
	if not buffer.get_child_count():
		var prefix := CanvasLayer.new()
		prefix.layer = layer
		buffer.add_child(prefix)
		var area := Control.new()
		area.mouse_filter = Control.MOUSE_FILTER_IGNORE
		prefix.add_child(area)
		for prior in index: add_pass(area, materials[prior])
	var layer_view := buffer.get_child(0) as CanvasLayer
	layer_view.transform = transform
	layer_view.get_child(0).size = surface.size

func _process(_delta: float) -> void:
	if embedded_ui != null:
		transform = embedded_ui.get_global_transform_with_canvas()
		surface.size = embedded_ui.size
