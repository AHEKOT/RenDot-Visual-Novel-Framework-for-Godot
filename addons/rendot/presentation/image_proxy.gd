@tool
extends RefCounted
const Placement = preload("res://addons/rendot/presentation/stage_placement.gd")
const Numbers = preload("res://addons/rendot/runtime/json_numbers.gd")
const ATL = preload("res://addons/rendot/presentation/atl.gd")
const PLACEMENT := ["xpos", "ypos", "xanchor", "yanchor", "xoffset", "yoffset"]

static func placement(transforms: Array, inherited: Dictionary = {}) -> Dictionary:
	var result := inherited.duplicate(true)
	for transform in transforms:
		var props := ATL.new().normalize(transform)
		for key in PLACEMENT:
			if not props.has(key): continue
			result[key] = result.get(key, 0) + props[key] if key in ["xoffset", "yoffset"] else props[key]
	return result

static func normalized(props: Dictionary) -> Dictionary:
	props = props.duplicate(true)
	if props.get("size") is Array: props.size = [int(props.size[0]), int(props.size[1])]
	return ATL.new().normalize(props)

static func wrap(visual: Control, transforms: Array) -> Control:
	var current := visual
	var size := visual.size
	for index in transforms.size():
		var item := frame(size, transforms[index])
		var wrapper := Control.new()
		wrapper.name = "Transform" + str(index + 1)
		wrapper.mouse_filter = Control.MOUSE_FILTER_IGNORE
		wrapper.size = item.size; wrapper.position = item.position
		wrapper.scale = item.scale; wrapper.rotation = item.rotation
		wrapper.pivot_offset = item.pivot_offset; wrapper.modulate.a = item.alpha
		wrapper.clip_contents = item.clip
		if item.nearest != null: wrapper.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST if item.nearest else CanvasItem.TEXTURE_FILTER_LINEAR
		current.position += -item.origin
		wrapper.add_child(current)
		current = wrapper; size = item.extent
	# The outer wrapper's geometric size can differ from its rendered bounds.
	var bounds := Control.new(); bounds.name = "Composition"; bounds.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bounds.size = size; bounds.add_child(current)
	return bounds

static func scene_size(scene: PackedScene) -> Vector2:
	var properties := root_properties(scene.get_state())
	return Vector2(float(properties.get("offset_right", 0)) - float(properties.get("offset_left", 0)), float(properties.get("offset_bottom", 0)) - float(properties.get("offset_top", 0)))

static func root_properties(state: SceneState) -> Dictionary:
	var result := root_properties(state.get_base_scene_state()) if state.get_base_scene_state() else {}
	for index in state.get_node_property_count(0): result[str(state.get_node_property_name(0, index))] = state.get_node_property_value(0, index)
	return result

static func frame(size: Vector2, properties: Dictionary) -> Dictionary:
	var origin := Vector2.ZERO
	var extent := size
	if properties.has("crop"):
		var crop: Array = properties.crop
		origin = Vector2(Placement.coordinate(crop[0], size.x), Placement.coordinate(crop[1], size.y))
		extent = Vector2(Placement.coordinate(crop[2], size.x), Placement.coordinate(crop[3], size.y))
	var desired := extent
	if properties.has("xysize"): desired = Vector2(Placement.coordinate(properties.xysize[0], extent.x), Placement.coordinate(properties.xysize[1], extent.y))
	if properties.has("size"): desired = Vector2(properties.size[0], properties.size[1])
	if properties.has("xsize"): desired.x = Placement.coordinate(properties.xsize, extent.x)
	if properties.has("ysize"): desired.y = Placement.coordinate(properties.ysize, extent.y)
	var props := properties.duplicate(true)
	for key in ["crop", "xysize", "size", "xsize", "ysize"]: props.erase(key)
	# Placement belongs outside the rendered transform chain, including its zoom.
	for key in PLACEMENT + ["pos", "anchor", "align", "offset", "xalign", "yalign", "xcenter", "ycenter"]: props.erase(key)
	props["xzoom"] = float(props.get("xzoom", 1)) * desired.x / extent.x
	props["yzoom"] = float(props.get("yzoom", 1)) * desired.y / extent.y
	var control := Control.new(); control.size = extent
	Placement.place(control, props, extent)
	var result := {"size": extent, "position": control.position, "scale": control.scale, "rotation": control.rotation, "pivot_offset": control.pivot_offset, "alpha": control.modulate.a, "clip": properties.has("crop"), "origin": origin, "extent": Placement.transformed_size(extent, props), "nearest": properties.get("nearest")}
	control.free()
	return result
