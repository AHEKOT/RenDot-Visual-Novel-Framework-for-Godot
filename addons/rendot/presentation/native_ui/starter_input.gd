@tool
extends "res://addons/rendot/presentation/native_ui/screen.gd"

@export_node_path("LineEdit") var input_field := ^"%Value"

func _update_bindings(_context: Dictionary) -> void:
	var field := get_node_or_null(input_field)
	if field == null or not field.has_method("configure"):
		binding_failure("Story input requires a native input field.")
		return
	field.configure(null, "", null, self)
