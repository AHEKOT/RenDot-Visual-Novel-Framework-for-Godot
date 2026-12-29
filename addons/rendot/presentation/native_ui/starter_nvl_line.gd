@tool
extends "res://addons/rendot/presentation/native_ui/screen.gd"

func _update_bindings(context: Dictionary) -> void:
	var line: Dictionary = context.item
	$Speaker.visible = line.who != null
	if $Speaker.visible: update_text($Speaker, line.who, context)
	update_text($Dialogue, line.what, context)
	set_widget_id($Dialogue, line.what_id)
