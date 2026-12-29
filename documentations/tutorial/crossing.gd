@tool
extends "res://addons/rendot/presentation/native_ui/screen.gd"
## Both pressed signals supply their own bound string.
func choose(path: String) -> void:
	if Engine.is_editor_hint() or preview or editor_preview or player == null: return
	if player.vm.waiting.get("screen") == screen_name:
		player.vm.submit(path)
