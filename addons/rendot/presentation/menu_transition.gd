extends Node
## UI transitions retain a rendered frame, never clone live game Controls or callbacks.
const Geometry = preload("res://addons/rendot/runtime/transition_geometry.gd")
signal finished
signal failed(message: String)

var layer: CanvasLayer
var tween: Tween
var active := false
var generation := 0
var last_property := ""
func begin(spec, property: String, embedded_view: Control, design_size: Vector2, displayable := Callable()) -> void:
	if spec == null: cancel(); return
	var kind := str(spec.get("constructor", "")) if spec is Dictionary else ""
	if kind == "BuiltinTransition": kind = str(spec.args[0])
	var moving := kind in Geometry.FIELDS or kind in Geometry.CROP or kind in Geometry.PUSH or kind in ["Swing", "swing"]
	if not moving and kind not in ["dissolve", "Dissolve", "fade", "Fade"]:
		failed.emit("Native menu transition requires an adapter: " + kind)
		return
	var texture: ImageTexture
	var viewport := get_viewport()
	if DisplayServer.get_name() != "headless":
		var image: Image = viewport.get_texture().get_image()
		if not image.is_empty(): texture = ImageTexture.create_from_image(image)
	cancel()
	active = true
	last_property = property
	layer = CanvasLayer.new()
	layer.layer = 100
	add_child(layer)
	var surface := Control.new()
	surface.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(surface)
	if embedded_view != null:
		layer.transform = embedded_view.get_global_transform_with_canvas()
		surface.size = design_size
		surface.clip_contents = true
	else:
		surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# Map the frozen viewport pixels back into the clipped visual novel canvas.
	var snapshot := Node2D.new()
	snapshot.transform = layer.transform.affine_inverse() * viewport.get_stretch_transform().affine_inverse()
	surface.add_child(snapshot)
	var picture := TextureRect.new()
	picture.texture = texture
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if texture != null: picture.size = texture.get_size()
	if moving:
		# Sample the live menu behind the overlay, even when another screen shader ran earlier.
		var capture := BackBufferCopy.new()
		capture.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
		surface.add_child(capture)
		surface.add_child(picture)
		picture.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		picture.material = ShaderMaterial.new()
		picture.material.shader = preload("res://addons/rendot/presentation/menu_motion.gdshader")
		var transform := viewport.get_stretch_transform() * surface.get_global_transform_with_canvas()
		var viewport_size := Vector2(viewport.get_texture().get_size())
		picture.material.set_shader_parameter("canvas_size", surface.size)
		picture.material.set_shader_parameter("axis_x", transform.x * surface.size.x / viewport_size)
		picture.material.set_shader_parameter("axis_y", transform.y * surface.size.y / viewport_size)
		if kind in ["Swing", "swing"]:
			picture.material.set_shader_parameter("is_swing", true)
			var duration := preload("res://addons/rendot/runtime/swing_transition.gd").configure(picture.material, spec, design_size, swing_background.bind(design_size, displayable))
			if duration < 0.0:
				cancel()
				failed.emit("Unable to create the Swing background.")
				return
			picture.set_meta("swing_duration", duration)
	else: snapshot.add_child(picture)
	call_deferred("animate", spec, kind, surface, picture, generation)
func swing_background(value, size: Vector2, displayable: Callable) -> Texture2D:
	if not displayable.is_valid(): return null
	var control: Control = displayable.call(value, 0, &"backdrop")
	if control == null: return null
	var backdrop := SubViewport.new()
	backdrop.size = Vector2i(size)
	backdrop.transparent_bg = true
	backdrop.add_child(control)
	layer.add_child(backdrop)
	return backdrop.get_texture()

func animate(spec: Dictionary, kind: String, surface: Control, picture: TextureRect, token: int) -> void:
	if token != generation or not is_instance_valid(picture): return
	tween = create_tween()
	if picture.material != null:
		var duration: float = picture.get_meta("swing_duration") if picture.has_meta("swing_duration") else Geometry.configure(picture.material, spec)
		tween.tween_method(func(amount: float): picture.material.set_shader_parameter("progress", amount), 0.0, 1.0, maxf(0.001, duration))
	elif kind in ["dissolve", "Dissolve"]:
		var duration := float(spec.args[0]) if kind == "Dissolve" else 0.5
		var fade := tween.tween_property(picture, "modulate:a", 0.0, maxf(0.001, duration))
		var curve = spec.get("kwargs", {}).get("time_warp")
		if curve != null: fade.set_custom_interpolator(preload("res://addons/rendot/presentation/atl.gd").warp.bind(curve))
	else:
		var cover := ColorRect.new()
		cover.color = Color(str(spec.kwargs.get("color", "#000000")))
		cover.mouse_filter = Control.MOUSE_FILTER_STOP
		cover.modulate.a = 0
		surface.add_child(cover)
		cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var out_time := float(spec.args[0]) if kind == "Fade" else 0.5
		var hold_time := float(spec.args[1]) if kind == "Fade" else 0.0
		var in_time := float(spec.args[2]) if kind == "Fade" else 0.5
		tween.tween_property(cover, "modulate:a", 1.0, maxf(0.001, out_time))
		tween.tween_callback(picture.hide)
		tween.tween_interval(maxf(0, hold_time))
		tween.tween_property(cover, "modulate:a", 0.0, maxf(0.001, in_time))
	tween.finished.connect(func():
		if generation == token: cancel())
func cancel() -> void:
	generation += 1
	var was_active := active
	active = false
	if is_instance_valid(tween): tween.kill()
	tween = null
	if is_instance_valid(layer):
		layer.get_parent().remove_child(layer)
		layer.queue_free()
	layer = null
	if was_active: finished.emit.call_deferred()
