extends Panel

@export var cells := 3

func _can_drop_data(_at: Vector2, piece: Variant) -> bool:
	return piece == $Plant

func _drop_data(at: Vector2, piece: Variant) -> void:
	if not at.is_finite(): at = size * 0.5
	var cell := size / cells
	piece.position = (at / cell).floor() * cell
