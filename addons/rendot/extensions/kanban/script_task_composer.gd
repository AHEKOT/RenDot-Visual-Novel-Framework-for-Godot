@tool
extends ConfirmationDialog

const Board = preload("res://addons/rendot/extensions/kanban/board.gd")
const Ranges = preload("res://addons/rendot/editor/source_ranges.gd")

var board: Board
var reattach := {}
var source: CodeEdit
var links: Array
var task_title: LineEdit
var description: TextEdit
var link_list: VBoxContainer
var error: Label

func _ready() -> void:
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	dialog_hide_on_ok = false
	cancel_button_text = "Cancel"
	confirmed.connect(submit)
	canceled.connect(return_focus)
	var form := VBoxContainer.new()
	form.custom_minimum_size.x = 380 * EditorInterface.get_editor_scale()
	add_child(form)
	task_title = LineEdit.new()
	task_title.placeholder_text = "Task title"
	task_title.max_length = Board.TITLE_LIMIT
	task_title.text_submitted.connect(func(_value): submit())
	form.add_child(task_title)
	description = TextEdit.new()
	description.placeholder_text = "Description (optional)"
	description.custom_minimum_size.y = 84 * EditorInterface.get_editor_scale()
	form.add_child(description)
	link_list = VBoxContainer.new()
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.y = 48 * EditorInterface.get_editor_scale()
	scroll.add_child(link_list)
	form.add_child(scroll)
	error = Label.new()
	error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	form.add_child(error)

func caption() -> String:
	return "Create Kanban Task…" if reattach.is_empty() else "Reattach Kanban Link…"

func begin_reattach(id: String, link: Dictionary) -> void:
	reattach = {"id": id, "link": link}
	EditorInterface.set_main_screen_editor("Script")
	EditorInterface.get_editor_toaster().push_toast("Select the replacement in an RDS tab, then choose Reattach Kanban Link…")

func open(editor: CodeEdit, attachments: Array) -> void:
	source = editor
	links = attachments
	title = caption().trim_suffix("…")
	ok_button_text = "Create Task" if reattach.is_empty() else "Reattach"
	task_title.visible = reattach.is_empty()
	description.visible = reattach.is_empty()
	task_title.clear()
	description.clear()
	error.text = ""
	for row in link_list.get_children():
		link_list.remove_child(row)
		row.queue_free()
	for link in links:
		var label := Label.new()
		label.text = Ranges.caption(link)
		label.tooltip_text = link.path + "\n" + link.sample
		link_list.add_child(label)
	popup_centered()
	if task_title.visible: task_title.grab_focus()
	else: get_ok_button().grab_focus()

func submit() -> void:
	if not visible: return
	var result: Dictionary
	if reattach.is_empty():
		result = board.save_task("", {"title": task_title.text, "description": description.text, "script_links": links})
	else:
		if links.size() != 1:
			error.text = "Select a single replacement fragment."
			return
		result = board.replace_script_link(reattach.id, reattach.link, links[0])
	if result.has("error"):
		error.text = result.error
		return
	var message := "Created Kanban task in Todo." if reattach.is_empty() else "Updated Kanban script link."
	reattach.clear()
	hide()
	return_focus()
	EditorInterface.get_editor_toaster().push_toast(message)

func return_focus() -> void:
	reattach.clear()
	if is_instance_valid(source) and source.is_visible_in_tree(): source.grab_focus()
	source = null
