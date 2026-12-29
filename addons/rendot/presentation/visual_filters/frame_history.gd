@tool
extends RefCounted
## Captures a previous rendered frame without sampling a viewport as it draws.
const MAX_DIMENSION := 768

var rate := 16.0
var capture_after := 0
var source_size := Vector2i.ZERO
var buffers: Array[SubViewport] = []
var pending := -1
var next_buffer := 0

static func listen(active: Dictionary, callback: Callable) -> void:
	var connected := RenderingServer.frame_post_draw.is_connected(callback)
	if not active.is_empty() and not connected and DisplayServer.get_name() != "headless":
		RenderingServer.frame_post_draw.connect(callback)
	elif active.is_empty() and connected:
		RenderingServer.frame_post_draw.disconnect(callback)

static func release(active: Dictionary) -> void:
	for item in active.values(): item.clear()
	active.clear()

func clear() -> void:
	for buffer in buffers:
		if is_instance_valid(buffer): buffer.queue_free()
	buffers.clear()
	pending = -1

# A pass samples the completed buffer while the other is written. The copy
# stays on the GPU and does not force a synchronous read of the input image.
func capture_pass(host: Node, input: Viewport, material: ShaderMaterial, now: int, draw_input := Callable()) -> void:
	var extent := Vector2i(input.get_texture().get_size())
	if extent.x <= 0 or extent.y <= 0: return
	if pending >= 0:
		if extent == source_size:
			material.set_shader_parameter("history_texture", buffers[pending].get_texture())
			material.set_shader_parameter("has_history", true)
		pending = -1
	if not is_due(now, extent): return
	if buffers.is_empty():
		for i in 2:
			var buffer := SubViewport.new()
			buffer.world_2d = input.find_world_2d() if draw_input.is_valid() else World2D.new()
			buffer.disable_3d = true
			buffer.transparent_bg = true
			buffer.render_target_update_mode = SubViewport.UPDATE_DISABLED
			if not draw_input.is_valid():
				var copy := TextureRect.new()
				copy.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				copy.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
				copy.mouse_filter = Control.MOUSE_FILTER_IGNORE
				var replace := CanvasItemMaterial.new()
				replace.blend_mode = CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA
				copy.material = replace
				buffer.add_child(copy)
			host.add_child(buffer, false, Node.INTERNAL_MODE_BACK)
			buffers.append(buffer)
	if source_size != extent: material.set_shader_parameter("has_history", false)
	source_size = extent
	var scale := minf(1.0, float(MAX_DIMENSION) / maxi(source_size.x, source_size.y))
	var buffer := buffers[next_buffer]
	buffer.size = Vector2i((Vector2(source_size) * scale).round()).max(Vector2i(2, 2))
	if draw_input.is_valid():
		draw_input.call(buffer)
	else:
		var copy := buffer.get_child(0) as TextureRect
		copy.size = Vector2(buffer.size)
		copy.texture = input.get_texture()
	buffer.render_target_update_mode = SubViewport.UPDATE_ONCE
	pending = next_buffer
	next_buffer = 1 - next_buffer
	capture_after = now + int(1000000.0 / rate)

func is_due(now: int, extent: Vector2i) -> bool:
	return now >= capture_after or extent != source_size

static func configure(active: Dictionary, materials: Array[ShaderMaterial], chain: Array) -> void:
	for index in chain.size():
		var filter: Dictionary = chain[index]
		if filter.id == "display_persistence" and filter.parameters.p0 > 0:
			if not active.has(index):
				active[index] = new()
			active[index].rate = filter.parameters.p1
		elif active.has(index):
			active[index].clear()
			active.erase(index)
			materials[index].set_shader_parameter("has_history", false)
			materials[index].set_shader_parameter("history_texture", null)
