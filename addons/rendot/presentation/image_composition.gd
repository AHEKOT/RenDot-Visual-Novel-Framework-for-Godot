@tool
extends RefCounted
const RuntimeGeometry = preload("res://addons/rendot/presentation/image_proxy.gd")
const RuntimeFileImage = preload("res://addons/rendot/presentation/file_image.gd")
var error := ""
var resolve_visual: Callable
var pending_nodes: Array[Node] = []
var resources
var aliases := {}

func fail(message: String) -> void:
	if error.is_empty(): error = message

func visual(descriptor: Dictionary, canvas: Vector2, image_definitions: Dictionary, provider, resolver: Callable) -> Control:
	aliases = image_definitions
	resources = provider
	resolve_visual = resolver
	var tree := descriptor.duplicate(true)
	if not RuntimeGeometry.Numbers.restore(tree, tree.get("integer_paths", [])):
		fail("Invalid composition numeric metadata.")
		return null
	var root := build(tree, canvas)
	var result: Control
	if not root.is_empty():
		root.name = "Composition"
		result = make_node(root)
		result.set_meta("rendot_source_visual", true)
		if root.get("texture_only", false): result.set_meta("rendot_static_texture", true)
		if not root.has("instance") and not root.props.has("script") and result.get_child_count() > 0:
			result.set_script(preload("res://addons/rendot/presentation/composition.gd"))
	for child in pending_nodes:
		if child != result and child.get_parent() == null: child.free()
	return result

func node(type: String, size: Vector2, children := [], props := {}) -> Dictionary:
	return {"name": "Visual", "type": type, "size": size, "children": children, "props": props, "placement": {}}

func build(tree: Dictionary, area: Vector2, depth := 0) -> Dictionary:
	if depth > 32: fail("Cyclic or excessively nested composition image dependencies."); return {}
	var result := {}
	match tree.get("kind"):
		"tile", "frame":
			var framed: bool = tree.kind == "frame"
			var geometry: Dictionary = RuntimeGeometry.normalized(tree.get("geometry", {}))
			var dimensions := [geometry.get("xsize", 1.0), geometry.get("ysize", 1.0)]
			var allocation := Vector2(RuntimeGeometry.Placement.coordinate(dimensions[0], area.x), RuntimeGeometry.Placement.coordinate(dimensions[1], area.y))
			if framed and (tree.tile is String or tree.tile): allocation = allocation.floor()
			var ratio := Vector2(dimensions[0] if dimensions[0] is float else -1.0, dimensions[1] if dimensions[1] is float else -1.0)
			var fill := ratio == Vector2.ONE
			for key in ["size", "xysize", "xsize", "ysize"]: geometry.erase(key)
			var visual := build(tree.visual, allocation, depth + 1)
			if visual.is_empty(): return {}
			if not framed and (visual.size.x < 1 or visual.size.y < 1): fail("Tile source must render at least one pixel in each dimension."); return {}
			if framed and visual.size.x >= 1 and visual.size.y >= 1 and ((visual.size.x < 2 and tree.borders[0] + tree.borders[2] > 0) or (visual.size.y < 2 and tree.borders[1] + tree.borders[3] > 0)): fail("Frame borders require at least two source pixels on their axis."); return {}
			var slot := child_slot(visual, allocation, true); slot.name = "Source"
			var cell: Vector2 = visual.size.floor()
			var viewport := node("SubViewport", Vector2.ZERO, [slot], {"size": Vector2i(maxf(cell.x, 2), maxf(cell.y, 2)), "transparent_bg": true, "disable_3d": true, "gui_disable_input": true, "render_target_update_mode": SubViewport.UPDATE_ALWAYS}); viewport.name = "Viewport"
			var material := ShaderMaterial.new(); material.resource_local_to_scene = true; material.shader = preload("res://addons/rendot/presentation/tile_frame.gdshader"); material.set_shader_parameter("cell_size", cell)
			var picture := node("TextureRect", allocation, [], {"anchor_right": 1.0, "anchor_bottom": 1.0, "offset_right": 0.0, "offset_bottom": 0.0, "material": material, "expand_mode": TextureRect.EXPAND_IGNORE_SIZE, "stretch_mode": TextureRect.STRETCH_TILE, "texture_repeat": CanvasItem.TEXTURE_REPEAT_ENABLED}); picture.name = "Repeat"
			result = node("Control", allocation, [viewport, picture], {"script": preload("res://addons/rendot/presentation/tile_view.gd"), "allocation_ratio": ratio, "clip_contents": true, "metadata/rendot_runtime_surface": true})
			if framed:
				material.shader = preload("res://addons/rendot/presentation/viewport_frame.gdshader")
				material.set_shader_parameter("source_extent", cell)
				var mode := NinePatchRect.AXIS_STRETCH_MODE_TILE_FIT if tree.tile is String else NinePatchRect.AXIS_STRETCH_MODE_TILE if tree.tile else NinePatchRect.AXIS_STRETCH_MODE_STRETCH
				picture.type = "NinePatchRect"; picture.name = "Patch"
				for key in ["expand_mode", "stretch_mode", "texture_repeat"]: picture.props.erase(key)
				picture.props["axis_stretch_horizontal"] = mode; picture.props["axis_stretch_vertical"] = mode
				picture.props["region_rect"] = Rect2(Vector2.ZERO, cell)
				picture.props["visible"] = cell.x > 0 and cell.y > 0
				var insets := Vector4i(tree.borders[0], tree.borders[1], tree.borders[2], tree.borders[3])
				var reduced := preload("res://addons/rendot/presentation/nine_patch_view.gd").effective_borders(insets, cell, allocation)
				for axis in 4: picture.props[["patch_margin_left", "patch_margin_top", "patch_margin_right", "patch_margin_bottom"][axis]] = reduced[axis]
				result.props.script = preload("res://addons/rendot/presentation/nine_patch_view.gd"); result.props["borders"] = insets
			if fill: result["fill_parent"] = true; result.props["metadata/rendot_fill_parent"] = true
			return decorate(result, geometry)
		"image":
			var reader := RuntimeFileImage.new(); var texture := reader.texture(tree, resources)
			if texture == null: fail(reader.error); return {}
			result = node("TextureRect", RuntimeGeometry.Placement.texture_size(texture), [], {"texture": texture, "expand_mode": TextureRect.EXPAND_IGNORE_SIZE, "texture_filter": RuntimeGeometry.Placement.texture_filter(texture, tree.get("geometry", {}).get("nearest", false))})
			result["texture_only"] = true
		"reference":
			var source: Dictionary = aliases.get(tree.name, {}).get("composition", {})
			if source.get("relative_size", false):
				# A named Solid can be reused in differently sized compositions.
				var child := source.duplicate(true)
				if not RuntimeGeometry.Numbers.restore(child, child.get("integer_paths", [])):
					fail("Invalid Solid dimensions."); return {}
				result = build(child, area, depth + 1)
				if result.is_empty(): return {}
				return decorate(result, tree.get("geometry", {}))
			var visual: Control = resolve_visual.call(tree.name)
			if visual == null: fail("Missing composition image: " + str(tree.name)); return {}
			pending_nodes.append(visual)
			result = node(visual.get_class(), visual.size)
			result["instance"] = visual
			result["placement"] = visual.get_meta("rendot_image_placement", visual.get_meta("intrinsic_properties", {}))
			result["fill_parent"] = visual.get_meta("rendot_fill_parent", false)
			result["texture_only"] = visual.get_meta("rendot_static_texture", false) or visual is TextureRect and visual.get_child_count() == 0
		"solid":
			result = node("ColorRect", area, [], {"color": Color(tree.color)})
			if tree.get("geometry", {}).is_empty():
				result["fill_parent"] = true
				result.props["metadata/rendot_fill_parent"] = true
		"null": result = node("Control", Vector2(tree.size[0], tree.size[1]))
		"composite":
			var size := Vector2(tree.size[0], tree.size[1]); var children := []
			for index in tree.parts.size():
				var part: Dictionary = tree.parts[index]; var visual := build(part.visual, size, depth + 1)
				if visual.is_empty(): return {}
				var slot := child_slot(visual, size, false); slot.name = "Part" + str(index + 1)
				for axis in 2:
					var value = part.position[axis]; var absolute: float = 0.0 if value is float else value
					var relative: float = value if value is float else 0.0
					var first: String = "left" if axis == 0 else "top"; var last: String = "right" if axis == 0 else "bottom"
					slot.props["anchor_" + first] = relative; slot.props["anchor_" + last] = relative
					slot.props["offset_" + first] = absolute; slot.props["offset_" + last] = absolute + visual.size[axis]
				children.append(slot)
			result = node("Control", size, children)
		"crop", "transform":
			result = build(tree.visual, area, depth + 1)
			if result.is_empty(): return {}
			if tree.get("texture_only", false) and not result.get("texture_only", false): fail("im.Crop requires a static texture image, not an animated/composite scene."); return {}
			if tree.get("texture_only", false):
				var buffer := texture(tree.visual, {"images": aliases}, resources)
				if buffer == null and result.has("instance"): buffer = result.instance.get("texture") as Texture2D
				if buffer == null: buffer = result.props.get("texture") as Texture2D
				if buffer == null: fail("im.Crop requires an available static image buffer."); return {}
				if tree.region[0] < 0 or tree.region[1] < 0 or tree.region[0] + tree.region[2] > buffer.get_width() or tree.region[1] + tree.region[3] > buffer.get_height(): fail("im.Crop rectangle must stay inside its texture."); return {}
				var cropped := AtlasTexture.new(); cropped.atlas = buffer; cropped.region = Rect2(tree.region[0], tree.region[1], tree.region[2], tree.region[3])
				if buffer.has_meta("rendot_mipmap"): cropped.set_meta("rendot_mipmap", buffer.get_meta("rendot_mipmap"))
				result = node("TextureRect", cropped.get_size(), [], {"texture": cropped, "expand_mode": TextureRect.EXPAND_IGNORE_SIZE, "texture_filter": RuntimeGeometry.Placement.texture_filter(cropped)})
				result["texture_only"] = true
				return decorate(result, tree.get("geometry", {}))
			var props: Dictionary = tree.get("geometry", {}).duplicate(true)
			if tree.kind == "crop": props["crop"] = tree.region
			result = decorate(result, props)
			if tree.get("texture_only", false) and tree.get("geometry", {}).is_empty() and not result.is_empty(): result["texture_only"] = true
			return result
		_: fail("Invalid native composition data."); return {}
	return decorate(result, tree.get("geometry", {}))

func child_slot(visual: Dictionary, area: Vector2, render_only: bool) -> Dictionary:
	visual.name = "Visual"
	var properties := {"xpos": 0, "ypos": 0, "xanchor": 0, "yanchor": 0}
	if visual.get("fill_parent", false): properties["xysize"] = [{"absolute": area.x, "relative": 0.0}, {"absolute": area.y, "relative": 0.0}]
	return node("Control", visual.size, [visual], {"script": preload("res://addons/rendot/presentation/composition_part.gd"), "allocation_size": area, "content_properties": properties, "content_attributes": PackedStringArray(visual.get("attributes", [])), "render_only": render_only})

func decorate(visual: Dictionary, properties: Dictionary) -> Dictionary:
	if properties.is_empty(): return visual
	if visual.size.x <= 0 or visual.size.y <= 0: fail("RuntimeGeometry on empty composition parts requires native adaptation."); return {}
	var props := RuntimeGeometry.normalized(properties)
	var frame := RuntimeGeometry.frame(visual.size, props)
	var slot := child_slot(visual, visual.size, true); slot.name = "Source"
	slot.props["offset_left"] = -frame.origin.x; slot.props["offset_top"] = -frame.origin.y
	slot.props["offset_right"] = visual.size.x - frame.origin.x; slot.props["offset_bottom"] = visual.size.y - frame.origin.y
	var transform := node("Control", frame.size, [slot], {"scale": frame.scale, "rotation": frame.rotation, "pivot_offset": frame.pivot_offset, "modulate": Color(1, 1, 1, frame.alpha), "clip_contents": frame.clip})
	transform.name = "Transform"
	transform.props["offset_left"] = frame.position.x; transform.props["offset_top"] = frame.position.y
	transform.props["offset_right"] = frame.position.x + frame.size.x; transform.props["offset_bottom"] = frame.position.y + frame.size.y
	if frame.nearest != null: transform.props["texture_filter"] = CanvasItem.TEXTURE_FILTER_NEAREST if frame.nearest else CanvasItem.TEXTURE_FILTER_LINEAR
	var result := node("Control", frame.extent, [transform]); result.placement = RuntimeGeometry.placement([props], visual.get("placement", {}))
	if not result.placement.is_empty(): result.props["metadata/rendot_image_placement"] = result.placement
	return result

func make_node(spec: Dictionary, parent: Node = null) -> Node:
	var instance: Node = spec.instance if spec.has("instance") else ClassDB.instantiate(spec.type)
	var script = spec.props.get("script")
	if script != null: instance.set_script(script)
	instance.name = spec.name
	if parent != null: parent.add_child(instance)
	if instance is Control:
		instance.size = spec.size
		instance.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for key in spec.props:
		if key == "script": continue
		instance.set(key, spec.props[key])
	for child in spec.children: make_node(child, instance)
	return instance

static func texture(tree: Dictionary, program: Dictionary, resources, depth := 0) -> Texture2D:
	if depth > 32: return null
	if tree.has("integer_paths"):
		tree = tree.duplicate(true)
		if not RuntimeGeometry.Numbers.restore(tree, tree.integer_paths): return null
	if tree.get("kind") == "image" and tree.get("geometry", {}).is_empty(): return RuntimeFileImage.new().texture(tree, resources)
	if tree.get("kind") == "reference":
		var name: String = tree.name
		if not program.get("images", {}).has(name): return resources.resource({"type": "Constant", "value": name}, "texture")
		var image: Dictionary = program.images[name]
		if image.has("composition") and image.get("native_ready", false): return texture(image.composition, program, resources, depth + 1)
		if image.has("embedded_image") and image.get("native_ready", false) and image.embedded_image.get("geometry", {}).is_empty(): return preload("res://addons/rendot/presentation/embedded_image.gd").texture(image.embedded_image, resources)
		var expression = image.get("expression")
		if expression is Dictionary and expression.get("type") == "Constant" and expression.get("value") is String: return texture({"kind": "reference", "name": expression.value}, program, resources, depth + 1)
		return null
	if tree.get("kind") != "crop" or not tree.get("geometry", {}).is_empty(): return null
	var atlas := texture(tree.visual, program, resources, depth + 1)
	if atlas == null: return null
	var size := RuntimeGeometry.Placement.texture_size(atlas)
	var region: Array = tree.region
	var rectangle := Rect2(RuntimeGeometry.Placement.coordinate(region[0], size.x), RuntimeGeometry.Placement.coordinate(region[1], size.y), RuntimeGeometry.Placement.coordinate(region[2], size.x), RuntimeGeometry.Placement.coordinate(region[3], size.y)) if not tree.get("texture_only", false) else Rect2(region[0], region[1], region[2], region[3])
	if not tree.get("texture_only", false): rectangle = Rect2(rectangle.position * atlas.get_size() / size, rectangle.size * atlas.get_size() / size)
	if not Rect2(Vector2.ZERO, atlas.get_size()).encloses(rectangle): return null
	var result := AtlasTexture.new(); result.atlas = atlas; result.region = rectangle
	if not tree.get("texture_only", false): result.set_meta("rendot_logical_size", rectangle.size * size / atlas.get_size())
	if atlas.has_meta("rendot_mipmap"): result.set_meta("rendot_mipmap", atlas.get_meta("rendot_mipmap"))
	return result
