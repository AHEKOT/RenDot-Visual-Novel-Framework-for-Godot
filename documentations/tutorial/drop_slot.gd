extends TextureRect

@export var accepts := "Ticket"

func _can_drop_data(_at: Vector2, piece: Variant) -> bool:
	return texture == null and piece is TextureRect \
		and piece.name == accepts

func _drop_data(_at: Vector2, piece: Variant) -> void:
	texture = piece.texture
