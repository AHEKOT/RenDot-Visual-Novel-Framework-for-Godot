@tool
extends Button
## An authored menu button. Its owning controller connects the requested action.
signal requested(action: StringName)
@export var action: StringName
@export var hide_on_web := false

func _ready() -> void:
	if Engine.is_editor_hint(): return
	if hide_on_web and OS.has_feature("web"): hide()
	pressed.connect(func(): requested.emit(action))
