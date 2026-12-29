extends Control
## Keep the inputs live in independent, transparent Godot render targets.
const Placement = preload("res://addons/rendot/presentation/stage_placement.gd")

var mask_control: Control

func compose(kind: String, args: Array, player, depth: int, missing_kind: StringName, canvas: Vector2 = player.design_size) -> bool:
	mouse_filter = MOUSE_FILTER_IGNORE
	var blend := kind == "AlphaBlend"
	var masking := kind == "AlphaMask"
	var place_child: bool = masking and args[3]
	var layers := []
	# Render the control mask with the space offered by the other inputs.
	var order := [1, 2, 0] if blend else [0, 1] if masking else [0]
	for index in order:
		var child: Control = player.displayable(args[index], depth + 1, missing_kind, canvas)
		if child == null: return false
		var view := SubViewport.new()
		view.transparent_bg = true
		view.gui_disable_input = true
		view.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
		add_child(view)
		view.add_child(child)
		var props: Dictionary = child.get_meta("intrinsic_properties", {}).duplicate()
		if args[index] is Dictionary:
			props.merge(args[index].get("kwargs", {}), true)
		var is_mask: bool = blend and index == 0 or masking and index == 1
		if is_mask: mask_control = child
		var available: Vector2 = size if is_mask else canvas
		child.position = Vector2.ZERO
		if child is ColorRect or child is NinePatchRect: child.size = available
		child.size = child.size.max(child.get_combined_minimum_size())
		Placement.place(child, props, available, true, true)
		var extent := Placement.transformed_size(child.size, Placement.image_properties(child, props)).ceil()
		if not is_mask or place_child: size = size.max(extent)
		layers.append({"view": view, "child": child, "props": props})
	if not size.is_finite() or size.x > 16384 or size.y > 16384:
		player.vm.abort(kind + " exceeds the supported viewport dimensions.")
		return false
	for layer in layers:
		layer.view.size = Vector2i(size).max(Vector2i(2, 2))
		if place_child or masking and layer == layers.back():
			var child: Control = layer.child
			child.position = Vector2.ZERO
			# Size was resolved against the input's available space above.
			var placement: Dictionary = layer.props.duplicate()
			for key in ["size", "xysize", "xsize", "ysize"]: placement.erase(key)
			Placement.place(child, placement, size)
	var output := TextureRect.new()
	output.mouse_filter = MOUSE_FILTER_IGNORE
	output.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	output.texture = layers[0].view.get_texture()
	var effect := ShaderMaterial.new()
	effect.shader = preload("res://addons/rendot/presentation/alpha_composition.gdshader")
	if masking or blend:
		effect.set_shader_parameter("use_mask", true)
		effect.set_shader_parameter("mask_frame", layers.back().view.get_texture())
	if masking: effect.set_shader_parameter("invert", args[2])
	if blend:
		effect.set_shader_parameter("blend_frames", true)
		effect.set_shader_parameter("next_frame", layers[1].view.get_texture())
		effect.set_shader_parameter("opaque", not args[3])
	output.material = effect
	add_child(output)
	output.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	return true
