@tool
extends Control
var confirm_action: Callable
var cancel_action: Callable
func _ready() -> void:
	if Engine.is_editor_hint(): return
	$Frame/Column/Buttons/Yes.pressed.connect(func(): if confirm_action.is_valid(): confirm_action.call())
	$Frame/Column/Buttons/No.pressed.connect(func(): if cancel_action.is_valid(): cancel_action.call())
func bind_confirmation(message: String, accepted: Callable, rejected: Callable) -> void:
	$Frame/Column/Message.text = message
	confirm_action = accepted
	cancel_action = rejected
	show()
	$Frame/Column/Buttons/No.grab_focus()
