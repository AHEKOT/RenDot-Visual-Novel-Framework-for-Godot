extends Node
## Entry scene for a disposable RenDot playtest launched by the editor.
const REQUEST := "res://.godot/rendot-mcp-playtest.json"
const Model = preload("res://addons/rendot/editor/project_model.gd")
const Player = preload("res://addons/rendot/runtime/program_player.gd")
const Storage = preload("res://addons/rendot/runtime/storage.gd")

func _ready() -> void:
	if not OS.is_debug_build() or not EngineDebugger.is_active():
		fail("RenDot MCP playtests require the editor debugger.")
		return
	var data = preload("res://addons/rendot/runtime/json_numbers.gd").parse_request(FileAccess.get_file_as_string(REQUEST))
	if not data is Dictionary or not str(data.get("id", "")).is_valid_hex_number() or not data.get("request") is Dictionary:
		fail("RenDot MCP playtest request is missing or invalid.")
		return
	DirAccess.remove_absolute(REQUEST)
	var config := load(Model.registration()) as Model.Config
	if config == null:
		fail("RenDot game registration is missing.")
		return
	var scene := load(config.main_scene) as PackedScene
	if scene == null:
		fail("The registered game scene could not be opened.")
		return
	var game := scene.instantiate()
	var players: Array[Node] = game.find_children("*", "", true, false).filter(func(node): return node is Player)
	if game is Player: players.push_front(game)
	if players.size() != 1:
		game.free()
		fail("Direct RenDot MCP launch requires one ProgramPlayer in the registered scene.")
		return
	OS.set_environment("RENDOT_USER_DIR", ProjectSettings.globalize_path("res://.godot/rendot-mcp-playtests").path_join(data.id))
	var profile := Storage.new(config.storage_id, true)
	if profile.write_preferences({"music_volume": 0.0, "sound_volume": 0.0, "voice_volume": 0.0}) != OK:
		game.free()
		fail("Cannot prepare the isolated muted playtest profile.")
		return
	var player: Player = players[0]
	player.debug_request = data.request
	player.set_meta("rendot_mcp_launch", data.id)
	add_child(game)

func fail(message: String) -> void:
	push_error(message)
	get_tree().quit(1)
