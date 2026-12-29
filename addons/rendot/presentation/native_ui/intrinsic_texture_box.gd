@tool
extends StyleBox
## Image decoration at its original size; content padding remains independent.
@export var texture: Texture2D:
	set(value):
		texture = value
		emit_changed()

func _init() -> void:
	set_content_margin_all(0)

func _draw(to_canvas_item: RID, rect: Rect2) -> void:
	if texture != null: texture.draw(to_canvas_item, rect.position)

func _get_draw_rect(rect: Rect2) -> Rect2:
	return rect.merge(Rect2(rect.position, texture.get_size())) if texture != null else rect
