@tool
extends ConfirmationDialog

const DIRECT_FIELDS := ["literal", "block", "text", "number", "integer", "identifier", "name", "image_name", "multiple_dialogue"]

var make_edits: Callable
var get_preview: Callable
var get_choices: Callable
var apply_edits: Callable
var fields: Array = []
var inputs: Array[TextEdit] = []
var layout: VBoxContainer
var preview: TextEdit
var message: Label
var picker: PopupPanel
var search: LineEdit
var options: ItemList
var choice_values: Array = []
var choice_input: TextEdit

func _ready() -> void:
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	dialog_hide_on_ok = false
	cancel_button_text = "Cancel"
	ok_button_text = "Apply"
	confirmed.connect(commit)
	var scale := EditorInterface.get_editor_scale() if Engine.is_editor_hint() else 1.0
	var main := VBoxContainer.new()
	main.custom_minimum_size.x = 470 * scale
	add_child(main)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.y = 135 * scale
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	main.add_child(scroll)
	layout = VBoxContainer.new()
	layout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(layout)
	preview = TextEdit.new()
	preview.editable = false
	preview.context_menu_enabled = false
	preview.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	preview.custom_minimum_size.y = 76 * scale
	main.add_child(preview)
	message = Label.new()
	message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	main.add_child(message)
	picker = PopupPanel.new()
	add_child(picker)
	visibility_changed.connect(func():
		if not visible: picker.hide())
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(330, 235) * scale
	picker.add_child(box)
	search = LineEdit.new()
	search.placeholder_text = "Filter choices"
	search.clear_button_enabled = true
	search.text_changed.connect(refresh_options)
	box.add_child(search)
	options = ItemList.new()
	options.size_flags_vertical = Control.SIZE_EXPAND_FILL
	options.item_activated.connect(use_choice)
	box.add_child(options)
	search.text_submitted.connect(func(_value):
		if options.item_count > 0: use_choice(options.get_selected_items()[0] if options.is_anything_selected() else 0))

func open(caption: String, specs: Array, note := "") -> void:
	title = caption
	fields = specs
	inputs.clear()
	for child in layout.get_children():
		layout.remove_child(child)
		child.queue_free()
	for field: Dictionary in fields:
		var label := Label.new()
		label.text = field.label
		layout.add_child(label)
		var row := HBoxContainer.new()
		layout.add_child(row)
		var input := TextEdit.new()
		input.custom_minimum_size.y = 52 if field.type in ["text", "literal", "block"] or field.raw.contains("\n") else 32
		input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		input.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
		input.text = field.get("initial", field.raw)
		row.add_child(input)
		inputs.append(input)
		input.text_changed.connect(refresh)
		if field.type not in DIRECT_FIELDS and not field.has("mate"):
			var choices: Array = get_choices.call(field)
			if not choices.is_empty():
				var choose := Button.new()
				choose.text = "Choose…"
				choose.pressed.connect(open_picker.bind(choices, input))
				row.add_child(choose)
	message.tooltip_text = note
	refresh()
	popup_centered(Vector2i(size.x, mini(580, 210 + fields.size() * 60)))
	if not inputs.is_empty(): inputs[0].grab_focus()

func refresh() -> void:
	var result: Dictionary = make_edits.call(fields, inputs.map(func(input): return input.text))
	var problem: String = result.get("error", "")
	var warning: String = result.get("warning", "")
	message.text = problem if not problem.is_empty() else warning if not warning.is_empty() else message.tooltip_text
	var edits: Array = result.get("edits", [])
	preview.text = get_preview.call(edits)
	get_ok_button().disabled = edits.is_empty() or not problem.is_empty()

func commit() -> void:
	var result: Dictionary = make_edits.call(fields, inputs.map(func(input): return input.text))
	var problem: String = result.get("error", "")
	if not problem.is_empty():
		message.text = problem
		return
	if not result.edits.is_empty() and apply_edits.call(result.edits): hide()
	else: message.text = "The source changed. Close this form and open it again."

func open_picker(choices: Array, input: TextEdit) -> void:
	choice_input = input
	choice_values = choices
	search.clear()
	refresh_options("")
	picker.popup_centered()
	search.grab_focus()

func refresh_options(query: String) -> void:
	options.clear()
	for option: Dictionary in choice_values:
		if not query.is_empty() and option.display.findn(query) < 0: continue
		var id := options.add_item(option.display)
		options.set_item_metadata(id, option.value)
		options.set_item_tooltip(id, option.get("path", option.value))
	if options.item_count == 0:
		options.add_item("No matching choices")
		options.set_item_disabled(0, true)

func use_choice(index: int) -> void:
	if options.is_item_disabled(index): return
	choice_input.text = str(options.get_item_metadata(index))
	picker.hide()
	choice_input.grab_focus()
	refresh()
