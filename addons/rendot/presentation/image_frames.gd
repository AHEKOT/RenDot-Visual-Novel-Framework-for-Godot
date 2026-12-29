extends RefCounted
## Builds native texture tracks only for the displayable being instantiated.

static func frame_visual(descriptor: Dictionary, program: Dictionary, resources) -> TextureRect:
	var textures := frame_textures(descriptor, program, resources)
	if textures.is_empty(): return null
	var parallel_textures := []
	for clip in descriptor.get("parallel_clips", []):
		var lane := frame_textures(clip, program, resources)
		if lane.is_empty(): return null
		parallel_textures.append(lane)
	var visual := preload("res://addons/rendot/presentation/image_frame.gd").visual(descriptor, textures, parallel_textures)
	if visual and visual.has_method("native_image_properties"):
		if visual.texture: visual.set_meta("source_texture", visual.texture)
		var design: Array = program.get("design_size", [1280, 720])
		visual.set("preview_canvas_size", Vector2(design[0], design[1]))
		preload("res://addons/rendot/presentation/stage_placement.gd").place(visual, {}, Vector2(design[0], design[1]))
	return visual

static func frame_textures(descriptor: Dictionary, program: Dictionary, resources) -> Array[Texture2D]:
	var textures: Array[Texture2D] = []
	for name in descriptor.frames:
		if name == null: textures.append(null); continue
		var expression := {"type": "Constant", "value": name}
		var seen := []
		var texture: Texture2D
		while program.get("images", {}).has(str(expression.value)):
			var target: String = expression.value
			if target in seen or seen.size() >= 16: return []
			seen.append(target)
			if program.images[target].has("composition"):
				texture = preload("res://addons/rendot/presentation/image_composition.gd").texture({"kind": "reference", "name": target}, program, resources)
				if texture == null: return []
				break
			if program.images[target].has("embedded_image"):
				if not program.images[target].get("native_ready", false) or not program.images[target].embedded_image.get("geometry", {}).is_empty(): return []
				texture = preload("res://addons/rendot/presentation/embedded_image.gd").texture(program.images[target].embedded_image, resources)
				break
			var next = program.images[target].get("expression")
			if not next is Dictionary or next.get("type") != "Constant" or not next.get("value") is String: return []
			expression = next
		if texture == null: texture = resources.resource(expression, "texture")
		if texture == null: return []
		textures.append(texture)
	return textures
