@tool
extends Control
## A plane parallel to the viewport projects to a uniform scale and a translation.
## Keep the source Control in its own layout space, including its animation and filters.
const Surface = preload("res://addons/rendot/presentation/visual_filters/stage_surface.gd")
const Placement = preload("res://addons/rendot/presentation/stage_placement.gd")

static func defaults(width: float, fov := 75.0) -> Array:
	return [100.0, 0.5 * width / tan(deg_to_rad(fov * 0.5)), 100000.0]

static func root_for(node: Control) -> Control:
	if not is_instance_valid(node): return null
	var drawn := Surface.drawn(node)
	var parent := drawn.get_parent()
	return parent if parent != null and parent.has_meta("rendot_plane") else drawn

static func set_projected(node: Control, enabled: bool, area: Vector2) -> Control:
	var drawn := Surface.drawn(node)
	var current := root_for(node)
	if (current != drawn) == enabled: return current
	var parent := current.get_parent()
	var index := current.get_index()
	if not enabled:
		drawn.reparent(parent, false)
		parent.remove_child(current)
		current.queue_free()
		parent.move_child(drawn, index)
		return drawn
	var plane := Control.new()
	plane.set_meta("rendot_plane", true)
	plane.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plane.size = area
	parent.add_child(plane)
	parent.move_child(plane, index)
	drawn.reparent(plane, false)
	return plane

static func camera(node: Control, props: Dictionary, area: Vector2, config: Dictionary) -> String:
	if node.has_meta("rendot_projection"): node.remove_meta("rendot_projection")
	var lens = props.get("perspective")
	if lens == null or lens is bool and not lens: return ""
	var planes = config.get("perspective", defaults(area.x))
	if lens is Array: planes = lens
	if not Placement.valid_planes(planes): return "Invalid config.perspective distances."
	var focal: float = planes[1] if lens is bool or lens is Array else lens
	# Placement has already resolved relative coordinates and offsets. A camera
	# translates the scene in the opposite direction, before projection.
	var shift := node.position - (Placement.transformed_size(node.size, props) - node.size) * 0.5
	node.position = Vector2.ZERO
	node.rotation = -node.rotation
	node.set_meta("rendot_projection", {"near": planes[0], "far": planes[2], "focal": focal,
		"shift": shift, "z": props.get("zpos", 0.0), "depth": props.get("gl_depth", false)})
	return ""

static func project(nodes: Array, camera_node: Control, layer: Control, area: Vector2) -> void:
	var view: Dictionary = camera_node.get_meta("rendot_projection", {})
	var sorted_before := camera_node.has_meta("rendot_depth_order")
	if view.is_empty():
		if camera_node.has_meta("rendot_projected"):
			for node in nodes: set_projected(node, false, area)
			camera_node.remove_meta("rendot_projected")
			if sorted_before:
				restore_order(nodes)
				camera_node.remove_meta("rendot_depth_order")
		return
	camera_node.set_meta("rendot_projected", true)
	var space := layer.get_transform() if layer != null else Transform2D.IDENTITY
	if is_zero_approx(space.determinant()): return
	var inverse := space.affine_inverse()
	var origin := inverse * (area * 0.5)
	var shift := inverse.basis_xform(view.shift)
	var layer_z: float = layer.get_meta("rendot_zpos", 0.0) if layer != null else 0.0
	var order := []
	for node in nodes:
		var plane := set_projected(node, true, area)
		var z: float = node.get_meta("rendot_zpos", 0.0)
		var distance: float = view.focal + view.z - (z + layer_z)
		plane.visible = distance >= view.near and distance <= view.far
		if plane.visible:
			var ratio: float = view.focal / distance
			var compensation := 1.0
			var offset := origin * (1.0 - ratio) - shift * ratio
			if node.get_meta("rendot_zzoom", false):
				compensation = (view.focal - z) / view.focal
				var center: Vector2 = node.get_transform() * (node.size * 0.5)
				offset += center * ((1.0 - compensation) * ratio)
			plane.position = offset
			plane.scale = Vector2.ONE * (ratio * compensation)
		if view.depth: order.append([z, order.size(), plane])
	if view.depth:
		order.sort_custom(func(a, b): return a[0] < b[0] or a[0] == b[0] and a[1] < b[1])
		camera_node.set_meta("rendot_depth_order", true)
		for index in order.size():
			var plane: Control = order[index][2]
			if plane.get_index() != index: plane.get_parent().move_child(plane, index)
	elif sorted_before:
		restore_order(nodes)
		camera_node.remove_meta("rendot_depth_order")

static func restore_order(nodes: Array) -> void:
	for index in nodes.size():
		var plane := root_for(nodes[index])
		if plane.get_index() != index: plane.get_parent().move_child(plane, index)
