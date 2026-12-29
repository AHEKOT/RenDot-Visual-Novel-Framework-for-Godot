@tool
extends "res://addons/rendot/presentation/child_surface.gd"
## Repeat a native child render; child actors retain their own saved clocks/state.

func surface_name() -> String:
	return "Tile"

func refresh_surface(extent: Vector2) -> void:
	var picture := get_node_or_null("Repeat") as TextureRect
	if picture:
		picture.visible = surface_error.is_empty()
		if surface_error.is_empty() and picture.material is ShaderMaterial and picture.material.shader == preload("res://addons/rendot/presentation/tile_frame.gdshader"):
			picture.material.set_shader_parameter("cell_size", extent)
