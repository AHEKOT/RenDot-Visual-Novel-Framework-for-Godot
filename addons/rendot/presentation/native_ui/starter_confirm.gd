@tool
extends "res://addons/rendot/presentation/native_ui/screen.gd"

var opened := false
var previous_focus: Control

func _update_bindings(context: Dictionary) -> void:
	bind_key(self, "game_menu", context.no_action)
	if not preview and not opened:
		opened = true
		previous_focus = get_viewport().gui_get_focus_owner()
		%No.grab_focus()

func _exit_tree() -> void:
	if is_instance_valid(previous_focus) and previous_focus.is_visible_in_tree():
		previous_focus.grab_focus()
