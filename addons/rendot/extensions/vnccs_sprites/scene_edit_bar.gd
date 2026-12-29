@tool
extends HBoxContainer
## Scene edits share one history, independent of the selected mannequin or mesh.
var page
var set_camera: Button
var preview: Button
var undo: Button
var redo: Button
var history := UndoRedo.new()

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and is_instance_valid(history):
		history.free()

func setup(editor: Control) -> void:
	page = editor
	size_flags_horizontal = SIZE_EXPAND_FILL
	add_theme_constant_override("separation",page.px(8))
	set_camera = page.action(self,"Set Camera",page.set_camera)
	set_camera.tooltip_text = "Use this view for Preview, Save and Generate"
	preview = page.action(self,"Preview",page.preview_camera)
	preview.tooltip_text = "Return to the layout camera without changing the scene"
	undo = page.action(self,"↩  Undo",step.bind(false))
	redo = page.action(self,"↪  Redo",step.bind(true))
	for button in [set_camera,preview,undo,redo]:
		button.size_flags_horizontal = SIZE_EXPAND_FILL
	page.studio.undo_button = undo
	page.studio.redo_button = redo
	history.max_steps = 80

func update_buttons(locked: bool) -> void:
	set_camera.disabled = locked
	preview.disabled = locked or page.layout_camera.is_empty()
	undo.disabled = locked or not history.has_undo()
	redo.disabled = locked or not history.has_redo()
	undo.tooltip_text = history.get_current_action_name() if history.has_undo() else ""

func remember(title: String, restore: Callable, before: Variant, after: Variant) -> void:
	if before == after: return
	history.create_action(title)
	history.add_undo_method(restore.bind(before))
	history.add_do_method(restore.bind(after))
	history.commit_action(false)
	update_buttons(false)

func step(forward: bool) -> void:
	if page.working or page.loading or page.result.visible or not page.shot.draft: return
	page.shot.stop_motion()
	if forward: history.redo()
	else: history.undo()
	page.update_actions()
