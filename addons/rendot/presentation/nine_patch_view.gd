@tool
extends "res://addons/rendot/presentation/child_surface.gd"
## Native Frame insets are authored here; the NinePatchRect owns its fill policy.
@export var borders := Vector4i.ZERO:
	set(value):
		borders = value
		if is_inside_tree(): refresh_viewport()

static func effective_borders(insets: Vector4i, extent: Vector2, allocation: Vector2) -> Vector4i:
	var result := Vector4i.ZERO
	for axis in 2:
		var total := int(insets[axis]) + int(insets[axis + 2])
		if total == 0: continue
		var available := maxf(0, minf(total, minf(extent[axis] - 2, allocation[axis])))
		result[axis] = int(floorf(insets[axis] * available / total))
		result[axis + 2] = int(floorf(insets[axis + 2] * available / total))
	return result

func surface_name() -> String:
	return "Frame"

func minimum_source_extent() -> float:
	return 0.0

func prepare_allocation() -> void:
	var picture := get_node_or_null("Patch") as NinePatchRect
	if picture:
		if picture.axis_stretch_horizontal != NinePatchRect.AXIS_STRETCH_MODE_STRETCH: size.x = floorf(size.x)
		if picture.axis_stretch_vertical != NinePatchRect.AXIS_STRETCH_MODE_STRETCH: size.y = floorf(size.y)

func refresh_surface(extent: Vector2) -> void:
	var picture := get_node_or_null("Patch") as NinePatchRect
	var empty := extent.x <= 0 or extent.y <= 0
	if borders.x < 0 or borders.y < 0 or borders.z < 0 or borders.w < 0: surface_error = "Frame borders must be nonnegative."
	elif not empty and ((extent.x < 2 and int(borders.x) + int(borders.z) > 0) or (extent.y < 2 and int(borders.y) + int(borders.w) > 0)): surface_error = "Frame borders require at least two source pixels on their axis."
	if picture:
		picture.visible = surface_error.is_empty() and not empty
		if surface_error.is_empty():
			picture.region_rect = Rect2(Vector2.ZERO, extent)
			if picture.material is ShaderMaterial and picture.material.shader == preload("res://addons/rendot/presentation/viewport_frame.gdshader"):
				picture.material.set_shader_parameter("source_extent", extent)
			var reduced := effective_borders(borders, extent, size)
			for side in 4: picture.set_patch_margin(side, reduced[side])
