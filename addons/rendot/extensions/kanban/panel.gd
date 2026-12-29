@tool
extends MarginContainer
## Kanban workspace with native Godot controls and drag and drop.

const Board = preload("res://addons/rendot/extensions/kanban/board.gd")
const Ranges = preload("res://addons/rendot/editor/source_ranges.gd")
var open_script_link: Callable
signal reattach_script_link(id: String, link: Dictionary)

const DELETE_TASK := 3

var scale_factor := 1.0
var board := Board.new()
var _lanes: HBoxContainer
var _lane_scrolls := {}
var _cards := {}
var _thumbnail_textures := {}
var _lane_menus := {}
var _quick_forms := {}
var page_actions: HBoxContainer
var _filter: OptionButton
var _new_column: Button
var _column_form: HBoxContainer
var _column_name: LineEdit
var _column_ok: Button
var _settings: MenuButton
var _status: Label
var _task_form: VBoxContainer
var _save_button: Button
var _finish_button: Button
var _title: TextEdit
var _description: TextEdit
var _column: OptionButton
var _category: OptionButton
var _task_error: Label
var _draft_status: Label
var _image_picker: FileDialog
var _image_picker_task := ""
var _attach_button: Button
var _attachment_rows: VBoxContainer
var _shown_images: Array = []
var _shown_script_links: Array = []
var _shown_attachment_task := ""
var _image_preview: AcceptDialog
var _preview_texture: TextureRect
var _editing := {}
var _edit_base := {}
var _discard_dialog: ConfirmationDialog
var _delete_dialog: ConfirmationDialog
var _delete_task := {}
var _next_task := ""
var _name_dialog: ConfirmationDialog
var _name_input: LineEdit
var _name_error: Label
var _save_name: Callable
var _task_menu: PopupMenu
var _menu_task := ""
var _menu_column := ""
var _menu_anchors: Array[String] = []
var _indicator: ColorRect
var _refresh_pending := false
var _base: Color
var _ink: Color
var _accent: Color
var _task_accent: Color

func _ready() -> void:
	_base = get_theme_color("base_color", "Editor") if has_theme_color("base_color", "Editor") else Color("#292929")
	_ink = get_theme_color("font_color", "Label")
	_accent = get_theme_color("accent_color", "Editor") if has_theme_color("accent_color", "Editor") else Color("#569eff")
	_task_accent = Color("#c6ac86") if _base.get_luminance() < 0.35 else Color("#805e35")
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", _px(10))
	add_child(layout)
	var toolbar := page_actions if page_actions else HBoxContainer.new()
	toolbar.add_theme_constant_override("separation", _px(8))
	if not page_actions: layout.add_child(toolbar)
	_filter = OptionButton.new()
	_filter.accessibility_name = "Filter by category"
	_filter.fit_to_longest_item = false
	_filter.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_filter.custom_minimum_size.x = _px(155)
	_filter.item_selected.connect(func(_index: int): _refresh())
	toolbar.add_child(_filter)
	_settings = MenuButton.new()
	_settings.text = "Board"
	_settings.flat = false
	_settings.focus_mode = Control.FOCUS_ALL
	_settings.get_popup().add_item("New Category…")
	_settings.get_popup().id_pressed.connect(func(_id: int): _open_name("New Category", "", board.add_category))
	toolbar.add_child(_settings)
	_add_spacer(toolbar)
	_build_column_action(toolbar)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	layout.add_child(scroll)
	_lanes = HBoxContainer.new()
	_lanes.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lanes.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_lanes.add_theme_constant_override("separation", _px(12))
	scroll.add_child(_lanes)
	# The inner scroll handles the card. Reveal only its column in the horizontal scroll.
	get_viewport().gui_focus_changed.connect(func(focused: Control):
		if not is_instance_valid(focused) or not _lanes.is_ancestor_of(focused): return
		for lane: Control in _lanes.get_children():
			if lane.is_ancestor_of(focused):
				scroll.ensure_control_visible(lane)
				break
	, CONNECT_DEFERRED)
	_status = _error_label()
	layout.add_child(_status)
	_build_task_form()
	_build_image_dialogs()
	_build_dialogs()
	board.changed.connect(_queue_refresh)
	visibility_changed.connect(func():
		if is_visible_in_tree(): board.reload())
	var timer := Timer.new()
	timer.wait_time = 1.0
	timer.autostart = true
	timer.timeout.connect(func():
		if is_visible_in_tree(): board.reload())
	add_child(timer)
	_refresh()

func _build_column_action(toolbar: HBoxContainer) -> void:
	_new_column = _action(toolbar, "New Column", true)
	_new_column.icon = _editor_icon("Add")
	_column_form = HBoxContainer.new()
	_column_form.hide()
	toolbar.add_child(_column_form)
	_column_name = LineEdit.new()
	_column_name.placeholder_text = "Column name"
	_column_name.accessibility_name = "New column name"
	_column_name.custom_minimum_size.x = _px(166)
	_column_name.max_length = Board.NAME_LIMIT
	_column_form.add_child(_column_name)
	_column_ok = _action(_column_form, "OK", true)
	_column_ok.disabled = true
	_new_column.pressed.connect(func():
		_new_column.hide()
		_column_form.show()
		_column_name.grab_focus())
	_column_name.text_changed.connect(func(value: String): _column_ok.disabled = value.strip_edges().is_empty())
	_column_name.text_submitted.connect(_submit_column)
	_column_ok.pressed.connect(func(): _submit_column(_column_name.text))
	_column_name.gui_input.connect(_cancel_inline.bind(_column_name, _column_form, _new_column, _column_ok))

func _submit_column(value: String) -> void:
	if value.strip_edges().is_empty(): return
	var result := board.save_column("", value)
	_show_result(result)
	if not result.has("error"): _close_inline(_column_name, _column_form, _new_column, _column_ok)

func _queue_refresh() -> void:
	if _refresh_pending: return
	_refresh_pending = true
	_refresh.call_deferred()

func _refresh() -> void:
	if get_viewport().gui_is_dragging():
		_refresh_pending = true
		return
	_refresh_pending = false
	var selection := _selected_id(_filter)
	var data := board.snapshot()
	var filters: Array = [{"id": "*", "name": "All categories"}, {"id": "", "name": "Uncategorized"}]
	filters.append_array(data.categories)
	_fill_options(_filter, filters, "*" if _filter.item_count == 0 else selection)
	selection = _selected_id(_filter)
	_new_column.disabled = not board.error.is_empty()
	_settings.disabled = _new_column.disabled
	_column_name.editable = not _new_column.disabled
	_column_ok.disabled = _new_column.disabled or _column_name.text.strip_edges().is_empty()
	_show_error(_status, board.error)
	if not board.error.is_empty():
		if not _editing.is_empty(): _sync_task(data)
		return
	var focused := get_viewport().gui_get_focus_owner()
	var focus_editor := focused != null and _task_form.is_ancestor_of(focused)
	var focus_task: String = focused.get_meta("task_id", "") if focused != null else ""
	var focus_column: String = focused.get_meta("kanban_column", "") if focused != null else ""
	var focus_quick: String = focused.get_meta("quick_column", "") if focused != null else ""
	var focus_quick_control: String = focused.get_meta("quick_control", "title") if focused != null else "title"
	var drafts := {}
	for id: String in _quick_forms:
		var quick: Dictionary = _quick_forms[id]
		if quick.form.visible:
			drafts[id] = {}
			for key in ["title", "description"]:
				var field: TextEdit = quick[key]
				drafts[id][key] = {"text": field.text, "line": field.get_caret_line(), "column": field.get_caret_column()}
	var scroll_positions := {}
	for id: String in _lane_scrolls:
		scroll_positions[id] = _lane_scrolls[id].scroll_vertical
	# Keep the live fields and their undo history while the surrounding lanes rebuild.
	if _task_form.get_parent() != self:
		_task_form.hide()
		_task_form.reparent(self, false)
	for lane: Node in _lanes.get_children():
		_lanes.remove_child(lane)
		lane.queue_free()
	_lane_scrolls.clear()
	_cards.clear()
	_lane_menus.clear()
	_quick_forms.clear()
	if not _editing.is_empty(): _sync_task(data)
	var groups := {}
	var category_names := {}
	var attached_images := {}
	for category: Dictionary in data.categories:
		category_names[category.id] = category.name
	for column: Dictionary in data.columns:
		groups[column.id] = []
	for card: Dictionary in data.tasks:
		for attachment: Dictionary in card.get("images", []):
			attached_images[attachment.id] = true
		if selection == "*" or selection == card.category_id:
			groups[card.column_id].append(card)
	for id: String in _thumbnail_textures.keys():
		if not attached_images.has(id): _thumbnail_textures.erase(id)
	for index in data.columns.size():
		var column: Dictionary = data.columns[index]
		_add_lane(column, groups[column.id], category_names, index, data.columns.size(), drafts.get(column.id, {}))
		_lane_scrolls[column.id].set_deferred("scroll_vertical", scroll_positions.get(column.id, 0))
	if focus_editor and focused.is_visible_in_tree():
		focused.grab_focus()
	elif not focus_task.is_empty():
		_focus_card(focus_task)
	elif _quick_forms.has(focus_quick):
		var quick: Dictionary = _quick_forms[focus_quick]
		var target: Control = quick.get(focus_quick_control, quick.title) if quick.form.visible else quick.plus
		var restore_focus := func():
			if is_instance_valid(target) and target.is_visible_in_tree() and get_viewport().gui_get_focus_owner() == null:
				target.grab_focus()
		restore_focus.call_deferred()
	elif _lane_menus.has(focus_column):
		_lane_menus[focus_column].grab_focus()

func _add_lane(column: Dictionary, tasks: Array, categories: Dictionary, index: int, count: int, draft: Dictionary) -> void:
	var lane := PanelContainer.new()
	lane.custom_minimum_size.x = _px(174)
	lane.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lane.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lane.add_theme_stylebox_override("panel", _surface(_base.lerp(_ink, 0.025), _ink, 8, 9))
	_lanes.add_child(lane)
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", _px(7))
	lane.add_child(layout)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", _px(5))
	layout.add_child(header)
	var heading := _label(column.name, 16, true)
	heading.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	heading.tooltip_text = column.name
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(heading)
	var total := _label(str(tasks.size()), 13, false, true)
	total.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	total.accessibility_name = "%d tasks" % tasks.size()
	header.add_child(total)
	var actions := MenuButton.new()
	actions.icon = _editor_icon("GuiTabMenu")
	if actions.icon == null: actions.text = "…"
	actions.focus_mode = Control.FOCUS_ALL
	actions.accessibility_name = "Options for " + column.name
	actions.tooltip_text = actions.accessibility_name
	actions.set_meta("kanban_column", column.id)
	_lane_menus[column.id] = actions
	var menu := actions.get_popup()
	menu.add_item("Rename Column…", 0)
	menu.add_item("Move Left", 1)
	menu.add_item("Move Right", 2)
	menu.set_item_disabled(1, index == 0)
	menu.set_item_disabled(2, index == count - 1)
	menu.id_pressed.connect(_column_action.bind(column))
	header.add_child(actions)
	_add_divider(layout)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	layout.add_child(scroll)
	_lane_scrolls[column.id] = scroll
	var cards := VBoxContainer.new()
	cards.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cards.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cards.add_theme_constant_override("separation", _px(6))
	scroll.add_child(cards)
	for i in tasks.size():
		var card: Dictionary = tasks[i]
		var following: String = tasks[i + 1].id if i + 1 < tasks.size() else ""
		if card.id == _editing.get("id", ""):
			var editing_card := PanelContainer.new()
			editing_card.add_theme_stylebox_override("panel", _task_panel_style())
			cards.add_child(editing_card)
			_task_form.reparent(editing_card, false)
			_task_form.show()
			_cards[card.id] = editing_card
			_install_drop(editing_card, column.id, card.id, following)
			continue
		var button := _make_card(card, categories.get(card.category_id, ""), following)
		button.gui_input.connect(_card_input.bind(button, card, tasks, i))
		cards.add_child(button)
	if tasks.is_empty():
		var empty := _label("No tasks" if _selected_id(_filter) == "*" else "No matching tasks", 13, false, true)
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty.mouse_filter = Control.MOUSE_FILTER_PASS
		cards.add_child(empty)
		_install_drop(empty, column.id, "", "")
	_add_quick_form(cards, column, draft)
	var tail := Control.new()
	tail.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tail.custom_minimum_size.y = _px(28)
	cards.add_child(tail)
	_install_drop(tail, column.id, "", "")

func _add_quick_form(cards: VBoxContainer, column: Dictionary, draft: Dictionary) -> void:
	var plus := _action(cards, "", false)
	plus.icon = _editor_icon("Add")
	if plus.icon == null: plus.text = "+"
	plus.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	plus.tooltip_text = "Add task to " + column.name
	plus.accessibility_name = plus.tooltip_text
	plus.set_meta("quick_column", column.id)
	var fill := _base.lerp(_ink, 0.04)
	plus.add_theme_stylebox_override("normal", _surface(fill, _ink, 5, 0, 0.12))
	plus.add_theme_stylebox_override("hover", _surface(fill.lerp(_accent, 0.12), _accent, 5, 0))
	_install_drop(plus, column.id, "", "")
	var form := PanelContainer.new()
	form.add_theme_stylebox_override("panel", _task_panel_style())
	cards.add_child(form)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", _px(8))
	form.add_child(body)
	body.add_child(_card_label("New task", 14, true))
	var title := _task_text_field("Title", 13, true)
	title.placeholder_text = "Name the task"
	title.accessibility_name = "Title for new task in " + column.name
	var title_group := _add_task_field(body, "Title", title)
	var error := _error_label()
	title_group.add_child(error)
	var description := _task_text_field("Description", 13)
	description.placeholder_text = "Add details"
	description.custom_minimum_size.y = _px(54)
	_add_task_field(body, "Description", description, "Optional")
	_add_divider(body)
	var actions := HBoxContainer.new()
	actions.alignment = BoxContainer.ALIGNMENT_END
	body.add_child(actions)
	var cancel := _task_action(actions, "Cancel")
	var create := _task_primary_action(actions, "Create task")
	var quick := {"plus": plus, "form": form, "title": title, "description": description, "cancel": cancel, "create": create, "error": error}
	for key in ["title", "description", "cancel", "create"]:
		var control: Control = quick[key]
		control.set_meta("quick_column", column.id)
		control.set_meta("quick_control", key)
	for key in ["title", "description"]:
		var field: TextEdit = quick[key]
		var saved: Dictionary = draft.get(key, {})
		field.text = saved.get("text", "")
		field.set_caret_line(saved.get("line", 0))
		field.set_caret_column(saved.get("column", 0))
		field.caret_changed.connect(_reveal_task_caret.bind(field, column.id), CONNECT_DEFERRED)
		field.resized.connect(_reveal_task_caret.bind(field, column.id), CONNECT_DEFERRED)
		field.gui_input.connect(_quick_input.bind(field, column.id))
	plus.visible = draft.is_empty()
	form.visible = not draft.is_empty()
	_quick_forms[column.id] = quick
	plus.pressed.connect(func():
		plus.hide()
		form.show()
		title.grab_focus())
	title.text_changed.connect(func(): _show_error(error, ""))
	description.text_changed.connect(func(): _show_error(error, ""))
	cancel.pressed.connect(_close_quick_task.bind(quick))
	create.pressed.connect(_submit_quick_task.bind(column.id))

func _quick_input(event: InputEvent, field: TextEdit, column: String) -> void:
	var quick: Dictionary = _quick_forms[column]
	if event.is_action_pressed("ui_cancel"):
		field.accept_event()
		_close_quick_task(quick)
	elif event is InputEventKey and event.pressed and event.keycode in [KEY_ENTER, KEY_KP_ENTER]:
		if field != quick.title and not event.is_command_or_control_pressed(): return
		field.accept_event()
		if event.echo: return
		if field == quick.title and event.shift_pressed and not event.is_command_or_control_pressed():
			quick.description.grab_focus()
		else: _submit_quick_task(column)

func _submit_quick_task(column: String) -> void:
	var quick: Dictionary = _quick_forms[column]
	var title: String = quick.title.text.strip_edges()
	if title.is_empty() or title.contains("\n") or title.contains("\r"):
		_show_error(quick.error, "Enter a title." if title.is_empty() else "Use one line for the title.")
		quick.title.grab_focus()
		return
	var category := _selected_id(_filter)
	var result := board.save_task("", {"title": title, "description": quick.description.text,
		"column_id": column, "category_id": "" if category == "*" else category})
	_show_error(quick.error, result.get("error", ""))
	if not result.has("error"): _close_quick_task(quick)

func _close_quick_task(quick: Dictionary) -> void:
	quick.title.clear()
	quick.description.clear()
	_show_error(quick.error, "")
	quick.form.hide()
	quick.plus.show()
	quick.plus.grab_focus()

func _cancel_inline(event: InputEvent, input: Control, form: Control, button: Button, ok: Button) -> void:
	if event.is_action_pressed("ui_cancel"):
		input.accept_event()
		_close_inline(input, form, button, ok)

func _close_inline(input: Control, form: Control, button: Button, ok: Button) -> void:
	input.clear()
	ok.disabled = true
	form.hide()
	button.show()
	button.grab_focus()

func _make_card(card: Dictionary, category: String, following: String) -> Button:
	var button := Button.new()
	button.set_meta("task_id", card.id)
	button.accessibility_name = "Expand task: " + card.title
	button.tooltip_text = card.title
	button.pressed.connect(_open_task.bind(card.id))
	_cards[card.id] = button
	var fill := _base.lerp(_ink, 0.066)
	button.add_theme_stylebox_override("normal", _surface(fill, _ink, 7, 0))
	button.add_theme_stylebox_override("hover", _surface(fill.lerp(_ink, 0.045), _ink, 7, 0))
	button.add_theme_stylebox_override("pressed", _surface(fill.lerp(_ink, 0.075), _task_accent, 7, 0, 0.52))
	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, _px(9))
	button.add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var content := VBoxContainer.new()
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_theme_constant_override("separation", _px(5))
	margin.add_child(content)
	var header := HBoxContainer.new()
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(header)
	var text := VBoxContainer.new()
	text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.add_theme_constant_override("separation", _px(2))
	header.add_child(text)
	var title := _card_label(card.title, 14, true)
	title.name = "CardTitle"
	text.add_child(title)
	if not category.is_empty(): text.add_child(_card_label(category, 12, false, true))
	if card.column_id == Board.DONE:
		var icon := TextureRect.new()
		icon.texture = _editor_icon("StatusSuccess")
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.custom_minimum_size = Vector2(_px(14), _px(14))
		icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		header.add_child(icon)
	var disclosure := TextureRect.new()
	disclosure.texture = _editor_icon("GuiTreeArrowRight")
	disclosure.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	disclosure.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(disclosure)
	var delete := _delete_button()
	delete.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	delete.accessibility_name = "Delete task: " + card.title
	delete.pressed.connect(_ask_delete_task.bind(card.id))
	header.add_child(delete)
	if not card.description.is_empty():
		var description := _card_label(card.description, 13, false, true)
		description.name = "CardDescription"
		content.add_child(description)
	_add_script_links(content, card)
	_add_card_thumbnails(content, card.get("images", []))
	button.custom_minimum_size.y = margin.get_combined_minimum_size().y
	margin.minimum_size_changed.connect(func(): button.custom_minimum_size.y = margin.get_combined_minimum_size().y)
	_install_drop(button, card.column_id, card.id, following, _drag_card.bind(button, card))
	return button

func _add_card_thumbnails(content: VBoxContainer, attachments: Array) -> void:
	if attachments.is_empty(): return
	var thumbs := HFlowContainer.new()
	thumbs.name = "CardImagePreviews"
	thumbs.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bounds := Vector2(_px(80), _px(52))
	for attachment: Dictionary in attachments:
		var texture: Texture2D = _thumbnail_textures.get(attachment.id)
		if texture == null:
			var image := board.load_image(attachment)
			if image == null: continue
			var fit := minf(bounds.x / image.get_width(), bounds.y / image.get_height())
			if fit < 1.0:
				image.resize(maxi(1, roundi(image.get_width() * fit)), maxi(1, roundi(image.get_height() * fit)), Image.INTERPOLATE_LANCZOS)
			texture = ImageTexture.create_from_image(image)
			_thumbnail_textures[attachment.id] = texture
		var preview := TextureRect.new()
		preview.accessibility_name = attachment.name
		preview.texture = texture
		preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		preview.custom_minimum_size = bounds
		preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
		thumbs.add_child(preview)
	if thumbs.get_child_count() > 0: content.add_child(thumbs)
	else: thumbs.free()

func _delete_button() -> Button:
	var button := Button.new()
	button.name = "DeleteTask"
	button.flat = true
	button.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	button.icon = _editor_icon("Close")
	if button.icon == null: button.text = "×"
	button.tooltip_text = "Delete Task"
	return button

func _install_drop(control: Control, column: String, before: String, after: String, drag := Callable()) -> void:
	var marker := ColorRect.new()
	marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	marker.color = _accent
	marker.hide()
	control.add_child(marker)
	control.mouse_exited.connect(func():
		if _indicator == marker: _clear_indicator())
	control.set_drag_forwarding(drag, func(point: Vector2, payload: Variant) -> bool:
		if not payload is Dictionary or payload.get("board") != get_instance_id(): return false
		if not board.error.is_empty(): return false
		var bottom := not before.is_empty() and point.y >= control.size.y * 0.5
		if _indicator != marker: _clear_indicator()
		_indicator = marker
		marker.size = Vector2(control.size.x, _px(2))
		marker.position.y = control.size.y - marker.size.y if bottom else 0.0
		marker.show()
		return true,
		func(point: Vector2, payload: Dictionary):
			var anchor := after if not before.is_empty() and point.y >= control.size.y * 0.5 else before
			_show_result(board.move_task(payload.task, column, anchor)))

func _drag_card(_point: Vector2, button: Button, card: Dictionary) -> Dictionary:
	var preview := PanelContainer.new()
	preview.add_theme_stylebox_override("panel", _surface(_base, _accent, 7, 9))
	preview.add_child(_card_label(card.title, 14, true))
	preview.size.x = button.size.x
	preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.set_drag_preview(preview)
	return {"board": get_instance_id(), "task": card.id}

func _notification(what: int) -> void:
	if what == NOTIFICATION_DRAG_END:
		_clear_indicator()
		if _refresh_pending: _refresh.call_deferred()

func _clear_indicator() -> void:
	if is_instance_valid(_indicator): _indicator.hide()
	_indicator = null

func _card_input(event: InputEvent, button: Button, card: Dictionary, cards: Array, index: int) -> void:
	var secondary: bool = event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed
	var keyboard: bool = event is InputEventKey and event.pressed and not event.echo and (event.keycode == KEY_MENU or (event.shift_pressed and event.keycode == KEY_F10))
	if not secondary and not keyboard: return
	button.accept_event()
	button.grab_focus()
	_menu_task = card.id
	_menu_column = card.column_id
	_menu_anchors.assign([cards[index - 1].id if index > 0 else "", cards[index + 2].id if index + 2 < cards.size() else ""])
	_task_menu.set_item_disabled(0, index == 0)
	_task_menu.set_item_disabled(1, index == cards.size() - 1)
	_task_menu.position = Vector2i(button.get_screen_position() + (event.position if secondary else Vector2(0, button.size.y)))
	_task_menu.popup()

func _build_task_form() -> void:
	_task_form = VBoxContainer.new()
	_task_form.add_theme_constant_override("separation", _px(7))
	_task_form.hide()
	add_child(_task_form)
	var title_field := VBoxContainer.new()
	title_field.add_theme_constant_override("separation", _px(3))
	_task_form.add_child(title_field)
	var header := HBoxContainer.new()
	title_field.add_child(header)
	var title_label := _label("Title", 12, false, true)
	title_label.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	header.add_child(title_label)
	_draft_status = _card_label("", 12)
	_draft_status.add_theme_color_override("font_color", _task_accent)
	_draft_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_draft_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	header.add_child(_draft_status)
	var collapse := Button.new()
	collapse.icon = _editor_icon("GuiTreeArrowDown")
	if collapse.icon == null: collapse.text = "⌄"
	collapse.flat = true
	collapse.tooltip_text = "Collapse Task"
	collapse.accessibility_name = collapse.tooltip_text
	collapse.pressed.connect(_open_task.bind(""))
	header.add_child(collapse)
	_title = _task_text_field("Title", 15, true)
	title_field.add_child(_title)
	_title.gui_input.connect(func(event: InputEvent):
		if event is InputEventKey and event.pressed and event.keycode in [KEY_ENTER, KEY_KP_ENTER]:
			_title.accept_event()
			if not event.echo: _submit_task(false))
	_description = _task_text_field("Description", 13)
	_add_task_field(_task_form, "Description", _description)
	for editor in [_title, _description]:
		editor.text_changed.connect(_update_draft_status)
		editor.caret_changed.connect(_reveal_task_caret.bind(editor), CONNECT_DEFERRED)
		editor.resized.connect(_reveal_task_caret.bind(editor), CONNECT_DEFERRED)
		editor.gui_input.connect(_task_editor_input.bind(editor))
	_add_divider(_task_form)
	var metadata := HFlowContainer.new()
	metadata.add_theme_constant_override("h_separation", _px(8))
	metadata.add_theme_constant_override("v_separation", _px(5))
	_task_form.add_child(metadata)
	_column = _task_option(metadata, "Column")
	_category = _task_option(metadata, "Category")
	_build_attachments(_task_form)
	_task_error = _error_label()
	_task_form.add_child(_task_error)
	_add_divider(_task_form)
	var actions := HFlowContainer.new()
	actions.add_theme_constant_override("h_separation", _px(3))
	actions.last_wrap_alignment = FlowContainer.LAST_WRAP_ALIGNMENT_END
	_task_form.add_child(actions)
	_finish_button = _task_action(actions, "Complete")
	_finish_button.pressed.connect(_submit_task.bind(true))
	var commit := HBoxContainer.new()
	commit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	commit.alignment = BoxContainer.ALIGNMENT_END
	actions.add_child(commit)
	_task_action(commit, "Cancel").pressed.connect(_open_task.bind(""))
	_save_button = _task_primary_action(commit, "Save Task")
	_save_button.pressed.connect(_submit_task.bind(false))

func _task_primary_action(parent: Container, caption: String) -> Button:
	var button := _task_action(parent, caption)
	button.flat = false
	var dark := _base.get_luminance() < 0.35
	var paper := Color("#e2d9cb") if dark else Color("#483b2e")
	var ink := Color("#282521") if dark else Color("#f7f1e7")
	button.add_theme_stylebox_override("normal", _surface(paper, paper, 5, 6))
	button.add_theme_stylebox_override("hover", _surface(paper.lerp(ink, 0.10), paper, 5, 6))
	button.add_theme_stylebox_override("pressed", _surface(paper.lerp(ink, 0.18), paper, 5, 6))
	for state in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color"]:
		button.add_theme_color_override(state, ink)
	return button

func _add_task_field(parent: Container, caption: String, control: Control, note := "") -> VBoxContainer:
	var group := VBoxContainer.new()
	group.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	group.add_theme_constant_override("separation", _px(3))
	parent.add_child(group)
	var label := _card_label(caption, 12, false, true)
	if note.is_empty():
		group.add_child(label)
	else:
		var heading := HBoxContainer.new()
		var hint := _label(note, 12, false, true)
		hint.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		group.add_child(heading)
		heading.add_child(label)
		heading.add_child(hint)
	group.add_child(control)
	return group

func _task_option(parent: Container, caption: String) -> OptionButton:
	var option := OptionButton.new()
	option.accessibility_name = caption
	option.fit_to_longest_item = false
	option.custom_minimum_size = Vector2(_px(100), _px(28))
	option.add_theme_font_size_override("font_size", _px(13))
	option.add_theme_stylebox_override("normal", _surface(_base.lerp(_ink, 0.034), _ink, 5, 5))
	option.add_theme_stylebox_override("hover", _surface(_base.lerp(_ink, 0.085), _ink, 5, 5))
	option.item_selected.connect(func(_index: int): _update_draft_status())
	_add_task_field(parent, caption, option)
	return option

func _task_action(parent: Container, caption: String) -> Button:
	var button := _action(parent, caption, false)
	button.flat = true
	button.custom_minimum_size.y = _px(26)
	button.add_theme_font_size_override("font_size", _px(12))
	var normal := StyleBoxEmpty.new()
	for side in [SIDE_LEFT, SIDE_RIGHT, SIDE_TOP, SIDE_BOTTOM]:
		normal.set_content_margin(side, _px(4))
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", _surface(_base.lerp(_ink, 0.12), _ink, 5, 4))
	return button

func _task_text_field(caption: String, font_size: int, bold := false) -> TextEdit:
	var editor := TextEdit.new()
	editor.accessibility_name = caption
	editor.custom_minimum_size.y = _px(28)
	editor.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	editor.scroll_fit_content_height = true
	editor.tab_input_mode = false
	editor.add_theme_font_size_override("font_size", _px(font_size))
	if bold and has_theme_font("bold", "EditorFonts"):
		editor.add_theme_font_override("font", get_theme_font("bold", "EditorFonts"))
	editor.add_theme_stylebox_override("normal", _surface(_base.lerp(_ink, 0.066), _ink, 5, 6))
	var focus := _surface(_base, _task_accent, 5, 0)
	focus.draw_center = false
	focus.border_color = _task_accent
	editor.add_theme_stylebox_override("focus", focus)
	return editor

func _task_editor_input(event: InputEvent, editor: TextEdit) -> void:
	if event.is_action_pressed("ui_cancel"):
		editor.accept_event()
		_open_task("")

func _update_draft_status() -> void:
	_draft_status.text = "Unsaved changes" if not _editing.is_empty() and not _task_changes().is_empty() else ""

func _reveal_task_caret(editor: TextEdit, column := "") -> void:
	if not editor.has_focus(): return
	var scroll: ScrollContainer = _lane_scrolls.get(_editing.get("column_id", "") if column.is_empty() else column)
	if scroll == null: return
	var caret := editor.get_rect_at_line_column(editor.get_caret_line(), editor.get_caret_column())
	if caret.position.y < 0: return
	var top := editor.global_position.y + caret.position.y - _px(6)
	var bottom := top + caret.size.y + _px(12)
	var bounds := scroll.get_global_rect()
	if top < bounds.position.y: scroll.scroll_vertical += floori(top - bounds.position.y)
	elif bottom > bounds.end.y: scroll.scroll_vertical += ceili(bottom - bounds.end.y)

func _build_attachments(form: VBoxContainer) -> void:
	var section := VBoxContainer.new()
	form.add_child(section)
	var header := HBoxContainer.new()
	section.add_child(header)
	var heading := _card_label("Attachments", 12, false, true)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(heading)
	_attach_button = _task_action(header, "Add Images…")
	_attach_button.pressed.connect(func():
		_image_picker_task = _editing.id
		_image_picker.popup_centered_ratio(0.72))
	_attachment_rows = VBoxContainer.new()
	section.add_child(_attachment_rows)

func _build_image_dialogs() -> void:
	_image_picker = FileDialog.new()
	_image_picker.title = "Attach Images"
	_image_picker.access = FileDialog.ACCESS_FILESYSTEM
	_image_picker.file_mode = FileDialog.FILE_MODE_OPEN_FILES
	_image_picker.filters = PackedStringArray(["*.png,*.jpg,*.jpeg,*.webp ; Images"])
	_image_picker.files_selected.connect(func(paths: PackedStringArray):
		_show_error(_task_error, board.add_images(_image_picker_task, paths).get("error", "")))
	add_child(_image_picker)
	_image_preview = AcceptDialog.new()
	_preview_texture = TextureRect.new()
	_preview_texture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_preview_texture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_image_preview.add_child(_preview_texture)
	_image_preview.visibility_changed.connect(func():
		if not _image_preview.visible: _preview_texture.texture = null)
	add_child(_image_preview)

func _show_attachments(task: Dictionary) -> void:
	var images: Array = task.get("images", [])
	var links: Array = task.get("script_links", [])
	if images == _shown_images and links == _shown_script_links and task.get("id", "") == _shown_attachment_task: return
	_shown_images = images
	_shown_script_links = links
	_shown_attachment_task = task.get("id", "")
	for row: Node in _attachment_rows.get_children():
		_attachment_rows.remove_child(row)
		row.queue_free()
	_add_script_links(_attachment_rows, task, true)
	for attachment: Dictionary in images:
		var row := HBoxContainer.new()
		_attachment_rows.add_child(row)
		var preview := _task_action(row, "")
		preview.name = "PreviewImage"
		preview.icon = _editor_icon("GuiVisibilityVisible")
		if preview.icon == null: preview.text = "View"
		preview.accessibility_name = "Preview " + attachment.name
		preview.tooltip_text = preview.accessibility_name
		preview.pressed.connect(_preview_image.bind(attachment))
		var filename := _card_label(attachment.name, 12, false, true)
		filename.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(filename)
		var remove := Button.new()
		remove.name = "RemoveImage"
		remove.flat = true
		remove.icon = _editor_icon("Close")
		if remove.icon == null: remove.text = "×"
		remove.tooltip_text = "Remove image: " + attachment.name
		remove.accessibility_name = remove.tooltip_text
		remove.pressed.connect(_detach_image.bind(task.id, attachment.id))
		row.add_child(remove)

func _add_script_links(parent: VBoxContainer, task: Dictionary, expanded := false) -> void:
	for link: Dictionary in task.get("script_links", []):
		var row := HBoxContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		parent.add_child(row)
		var open := Button.new()
		open.name = "OpenScriptLink"
		open.text = Ranges.caption(link)
		open.icon = _editor_icon("Script")
		open.accessibility_name = "Open script: " + open.text
		open.tooltip_text = link.path + "\n" + link.sample
		open.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		open.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		open.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		open.alignment = HORIZONTAL_ALIGNMENT_LEFT
		open.custom_minimum_size.y = _px(28)
		open.add_theme_font_size_override("font_size", _px(12))
		open.add_theme_constant_override("icon_max_width", _px(16))
		open.add_theme_constant_override("h_separation", _px(7))
		var fill := _base.lerp(_ink, 0.035)
		open.add_theme_stylebox_override("normal", _surface(fill, _ink, 5, 6))
		open.add_theme_stylebox_override("hover", _surface(fill.lerp(_ink, 0.075), _ink, 5, 6))
		open.add_theme_stylebox_override("pressed", _surface(fill.lerp(_ink, 0.11), _ink, 5, 6))
		row.add_child(open)
		open.pressed.connect(func():
			if not open_script_link.is_valid(): return
			var problem: String = open_script_link.call(link)
			if problem.is_empty(): return
			open.tooltip_text = problem
			if expanded: _show_error(_task_error, problem)
			elif Engine.is_editor_hint():
				EditorInterface.get_editor_toaster().push_toast(problem, EditorToaster.SEVERITY_WARNING))
		if expanded:
			_task_action(row, "Reattach…").pressed.connect(func(): reattach_script_link.emit(task.id, link))

func _detach_image(task_id: String, image_id: String) -> void:
	var result := board.remove_image(task_id, image_id)
	_show_error(_task_error, result.get("error", ""))
	if not result.has("error"): _attach_button.grab_focus()

func _preview_image(attachment: Dictionary) -> void:
	var image := board.load_image(attachment)
	if image == null:
		_show_error(_task_error, "Could not load '" + attachment.name + "'.")
		return
	_preview_texture.texture = ImageTexture.create_from_image(image)
	_image_preview.title = attachment.name
	_image_preview.popup_centered_clamped(Vector2i(_px(820), _px(630)))

func _build_dialogs() -> void:
	_discard_dialog = ConfirmationDialog.new()
	_discard_dialog.title = "Discard Task Changes?"
	_discard_dialog.dialog_text = "This task has unsaved changes."
	_discard_dialog.ok_button_text = "Discard"
	_discard_dialog.confirmed.connect(func(): _show_task(_next_task))
	add_child(_discard_dialog)
	_delete_dialog = ConfirmationDialog.new()
	_delete_dialog.title = "Delete Task?"
	_delete_dialog.ok_button_text = "Delete"
	_delete_dialog.dialog_autowrap = true
	_delete_dialog.confirmed.connect(_confirm_delete_task)
	add_child(_delete_dialog)
	_name_dialog = ConfirmationDialog.new()
	_name_dialog.ok_button_text = "Save"
	_name_dialog.dialog_hide_on_ok = false
	_name_dialog.confirmed.connect(_submit_name)
	add_child(_name_dialog)
	var name_form := VBoxContainer.new()
	name_form.custom_minimum_size.x = _px(270)
	_name_dialog.add_child(name_form)
	_name_input = LineEdit.new()
	_name_input.max_length = Board.NAME_LIMIT
	_add_field(name_form, "Name", _name_input)
	_name_dialog.register_text_enter(_name_input)
	_name_error = _error_label()
	name_form.add_child(_name_error)
	_task_menu = PopupMenu.new()
	_task_menu.add_item("Move Up", 0)
	_task_menu.add_item("Move Down", 1)
	_task_menu.add_separator()
	_task_menu.add_item("Delete Task…", DELETE_TASK)
	_task_menu.id_pressed.connect(func(id: int):
		if id == DELETE_TASK: _ask_delete_task(_menu_task)
		else: _show_result(board.move_task(_menu_task, _menu_column, _menu_anchors[id])))
	add_child(_task_menu)

func _ask_delete_task(id: String) -> void:
	var result := board.task(id)
	if result.has("error"):
		_show_result(result)
		return
	_delete_task = result.task
	_delete_dialog.dialog_text = "Permanently delete this task?\n\n" + result.task.title
	_delete_dialog.popup_centered(Vector2i(_px(320), 0))

func _confirm_delete_task() -> void:
	var result := board.delete_task(_delete_task.id, _delete_task)
	_show_result(result)
	if not result.has("error") and _editing.get("id", "") == _delete_task.id:
		_show_task("")

func _open_task(id: String) -> void:
	if _editing.get("id", "") == id: return
	if not _editing.is_empty() and not _task_changes().is_empty():
		_next_task = id
		_discard_dialog.popup_centered()
		return
	_show_task(id)

func _show_task(id: String) -> void:
	if id.is_empty():
		var previous: String = _editing.id
		_editing = {}
		_edit_base = {}
		_show_attachments({})
		_queue_refresh()
		_focus_card.call_deferred(previous)
		return
	board.reload()
	if not board.error.is_empty(): return
	var result := board.task(id)
	if result.has("error"):
		_show_result(result)
		return
	_edit_base = result.task.duplicate()
	_apply_task(result.task, board.snapshot())
	_title.set_caret_line(0)
	_title.set_caret_column(0)
	_description.set_caret_line(0)
	_description.set_caret_column(0)
	_queue_refresh()
	_focus_card.call_deferred(id)

func _focus_card(id: String) -> void:
	if id == _editing.get("id", "") and _task_form.is_visible_in_tree():
		_title.grab_focus()
		_reveal_task_caret.call_deferred(_title)
	else:
		_cards.get(id, _new_column).grab_focus()

func _sync_task(data: Dictionary) -> void:
	var result := board.task(_editing.id) if board.error.is_empty() else {"error": board.error}
	if result.has("error"):
		_save_button.disabled = true
		_finish_button.disabled = true
		_attach_button.disabled = true
		_show_error(_status, result.error)
		return
	if _save_button.disabled: _show_error(_task_error, "")
	var draft := _task_changes()
	for field: String in ["title", "description", "column_id", "category_id"]:
		if not draft.has(field) or draft[field] == result.task[field]:
			_edit_base[field] = result.task[field]
	_apply_task(result.task, data, draft, false)

func _apply_task(task: Dictionary, data: Dictionary, draft := {}, clear_error := true) -> void:
	_editing = task
	var fields := task.merged(draft, true)
	var categories: Array = [{"id": "", "name": "Uncategorized"}]
	categories.append_array(data.categories)
	_fill_options(_category, categories, fields.category_id)
	_fill_options(_column, data.columns, fields.column_id)
	if _title.text != fields.title: _title.text = fields.title
	if _description.text != fields.description: _description.text = fields.description
	_finish_button.text = "Reopen" if _editing.column_id == Board.DONE else "Complete"
	_finish_button.disabled = false
	_save_button.disabled = false
	_attach_button.disabled = false
	_show_attachments(task)
	_update_draft_status()
	if clear_error: _show_error(_task_error, "")

func _task_changes() -> Dictionary:
	var fields := {"title": _title.text, "description": _description.text,
		"column_id": _selected_id(_column), "category_id": _selected_id(_category)}
	for key: String in fields.keys():
		if fields[key] == _editing[key]: fields.erase(key)
	return fields

func _submit_task(finish_action: bool) -> void:
	if _save_button.disabled or _editing.is_empty(): return
	var fields := _task_changes()
	var expected := _edit_base.duplicate()
	if finish_action:
		fields["column_id"] = Board.TODO if _editing.column_id == Board.DONE else Board.DONE
		expected["column_id"] = _editing.column_id
	var result := board.save_task(_editing.id, fields, expected)
	_show_error(_task_error, result.get("error", ""))
	if not result.has("error"): _show_task("")

func _column_action(action: int, column: Dictionary) -> void:
	if action == 0:
		_open_name("Rename Column", column.name, func(value: String): return board.save_column(column.id, value))
	else:
		_show_result(board.shift_column(column.id, -1 if action == 1 else 1))

func _open_name(caption: String, value: String, save: Callable) -> void:
	_save_name = save
	_name_dialog.title = caption
	_name_input.text = value
	_show_error(_name_error, "")
	_name_dialog.popup_centered()
	_name_input.grab_focus()
	_name_input.select_all()

func _submit_name() -> void:
	var result: Dictionary = _save_name.call(_name_input.text)
	_show_error(_name_error, result.get("error", ""))
	if not result.has("error"): _name_dialog.hide()

func _label(text: String, font_size: int, bold := false, secondary := false) -> Label:
	var label := Label.new()
	label.text = text
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", _px(font_size))
	if bold and has_theme_font("bold", "EditorFonts"):
		label.add_theme_font_override("font", get_theme_font("bold", "EditorFonts"))
	if secondary: label.add_theme_color_override("font_color", _ink.lerp(_base, 0.24))
	return label

func _card_label(text: String, font_size: int, bold := false, secondary := false) -> Label:
	var label := _label(text, font_size, bold, secondary)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	return label

func _editor_icon(key: StringName) -> Texture2D:
	return get_theme_icon(key, "EditorIcons") if has_theme_icon(key, "EditorIcons") else null

func _surface(fill: Color, border: Color, radius: int, padding: int, stroke := 0.18) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = fill.lerp(border, stroke)
	style.set_border_width_all(_px(1))
	style.set_corner_radius_all(_px(radius))
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		style.set_content_margin(side, _px(padding))
	return style

func _task_panel_style() -> StyleBoxFlat:
	var style := _surface(_base.lerp(_ink, 0.066), _task_accent, 7, 10, 0.52)
	style.set_border_width(SIDE_TOP, _px(2))
	return style

func _action(parent: Node, caption: String, primary: bool) -> Button:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size.y = _px(30)
	if primary:
		button.add_theme_stylebox_override("normal", _surface(_base.lerp(_accent, 0.19), _accent, 5, 7))
		button.add_theme_stylebox_override("hover", _surface(_base.lerp(_accent, 0.27), _accent, 5, 7))
	parent.add_child(button)
	return button

func _add_divider(parent: Node) -> void:
	var divider := ColorRect.new()
	divider.color = _base.lerp(_ink, 0.17)
	divider.custom_minimum_size.y = _px(1)
	divider.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(divider)

static func _add_spacer(parent: Node) -> void:
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(spacer)

func _error_label() -> Label:
	var label := Label.new()
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if has_theme_color("error_color", "Editor"):
		label.add_theme_color_override("font_color", get_theme_color("error_color", "Editor"))
	label.hide()
	return label

func _show_result(result: Dictionary) -> void:
	_show_error(_status, result.get("error", ""))

func _px(value: int) -> int:
	return roundi(value * scale_factor)

static func _fill_options(option: OptionButton, items: Array, selected: String) -> void:
	option.clear()
	var index := 0
	for item: Dictionary in items:
		option.add_item(item.name)
		var last := option.item_count - 1
		option.set_item_metadata(last, item.id)
		if item.id == selected: index = last
	option.select(index)

static func _selected_id(option: OptionButton) -> String:
	return option.get_selected_metadata() if option.selected >= 0 else ""

static func _add_field(parent: Container, caption: String, control: Control) -> void:
	var group := VBoxContainer.new()
	group.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(group)
	var label := Label.new()
	label.text = caption
	control.accessibility_name = caption
	group.add_child(label)
	group.add_child(control)

static func _show_error(label: Label, message: String) -> void:
	label.text = message
	label.visible = not message.is_empty()
