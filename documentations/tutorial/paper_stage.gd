extends Control
## Use the actual player for layer order, camera transforms and clipping.
## Only the texture source differs. The handbook shares sheets across scenes.
const StoryPlayer = preload("res://picture_player.gd")
var player := StoryPlayer.new()

func present(runner, faces: Dictionary, pictures: Dictionary, area: Vector2) -> void:
	size = area
	player.bind_stage(runner, faces, pictures, area)
	player.ui = self
	player.sprite_layer = self
	player.stage_view = StoryPlayer.StageView.new()
	player.add_child(player.stage_view)
	player.background_slot = TextureRect.new()
	player.add_child(player.background_slot)
	player.stage_view.draw(runner.stage, player, false)

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		player.free()
