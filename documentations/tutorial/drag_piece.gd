extends TextureRect

func _get_drag_data(_at: Vector2) -> Variant:
	var preview := Control.new()
	var copy := duplicate() as TextureRect
	copy.position = -size * 0.5
	copy.modulate.a = 0.8
	preview.add_child(copy)
	set_drag_preview(preview)
	return self
