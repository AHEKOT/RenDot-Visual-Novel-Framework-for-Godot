extends "res://addons/rendot/presentation/story_interaction.gd"

@onready var field = %Field
@onready var multiline: TextEdit = %Multiline

func _ready() -> void:
	%Continue.pressed.connect(submit)
	multiline.text_changed.connect(func():
		if multiline.is_visible_in_tree(): field.accept_multiline(multiline))
	multiline.gui_input.connect(multiline_key)

func multiline_key(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.keycode not in [KEY_ENTER, KEY_KP_ENTER]: return
	multiline.accept_event()
	if event.shift_pressed: multiline.insert_text_at_caret("\n")
	elif not event.echo: submit()

func submit() -> void:
	if multiline.visible: field.accept_multiline(multiline)
	completed.emit(multiline.text if multiline.visible else field.text)

func show_input(player: Node) -> void:
	var multiple: bool = player.vm.waiting.get("input_request", {}).get("multiline", false)
	field.visible = not multiple
	multiline.visible = multiple
	field.configure_story(player)
	show()
	if not multiple:
		field.grab_focus()
		return
	multiline.context_menu_enabled = field.copy_paste_enabled
	multiline.shortcut_keys_enabled = field.copy_paste_enabled
	multiline.middle_mouse_paste_enabled = field.copy_paste_enabled
	multiline.drag_and_drop_selection_enabled = field.copy_paste_enabled
	multiline.text = player.vm.interaction_state.input_text
	multiline.clear_undo_history()
	multiline.set_caret_line(multiline.get_line_count() - 1)
	multiline.set_caret_column(multiline.get_line(multiline.get_caret_line()).length())
	multiline.grab_focus()
