extends VBoxContainer

const Rooms = preload("res://addons/rendot/runtime/music_room.gd")

func attach(player) -> void:
	for button in get_children():
		var command := ["room", str(button.name), null]
		button.pressed.connect(play.bind(player, command))

func play(player, command: Array) -> void:
	Rooms.perform(player, command, "songs")
