@tool
extends VBoxContainer
## Type-specific editor for one value in the debug profile or live story.
signal edited(value: Variant)
signal reset_requested
signal expanded

const Data = preload("res://addons/rendot/runtime/debug_data.gd")

var scope := ""
var path: Array = []
var kind := TYPE_NIL
var available := true
var writable := false
var value: Variant
var children_group := {}
var divider: ColorRect
var disclosure: Button
var collection_count: Label
var structure_button: Button
var field: LineEdit
var apply_button: Button
var toggle: CheckButton
var slider: HSlider
var slider_commit: Timer
var summary: Label
var reset_button: Button
var feedback: Label
var draft := false
var slider_dragging := false

func _ready() -> void:
	var title := caption()
	divider = ColorRect.new()
	divider.color = get_theme_color("base_color", "Editor").lerp(get_theme_color("font_color", "Label"), 0.13)
	divider.custom_minimum_size.y = px(1)
	divider.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(divider)
	add_theme_constant_override("separation", 0)
	var margin := MarginContainer.new()
	for side in ["left", "right"]: margin.add_theme_constant_override("margin_" + side, px(9))
	for side in ["top", "bottom"]: margin.add_theme_constant_override("margin_" + side, px(4))
	add_child(margin)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", px(7))
	row.custom_minimum_size.y = px(32 if path.size() == 1 else 29)
	margin.add_child(row)
	if is_collection():
		disclosure = Button.new()
		disclosure.flat = true
		disclosure.alignment = HORIZONTAL_ALIGNMENT_LEFT
		disclosure.toggle_mode = true
		disclosure.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		disclosure.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		disclosure.accessibility_name = title
		disclosure.add_theme_font_override("font", get_theme_font("source", "EditorFonts"))
		disclosure.add_theme_font_size_override("font_size", px(12))
		disclosure.toggled.connect(func(open):
			if open and children_group.is_empty(): expanded.emit()
			if not children_group.is_empty(): children_group.host.visible = open
			update_disclosure())
		row.add_child(disclosure)
		collection_count = inline_label(12)
		row.add_child(collection_count)
		row.resized.connect(func(): collection_count.visible = row.size.x >= px(245))
		structure_button = Button.new()
		structure_button.text = "Edit…"
		structure_button.tooltip_text = "Edit collection"
		structure_button.accessibility_name = "Edit " + title
		structure_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		structure_button.add_theme_font_size_override("font_size", px(12))
		structure_button.pressed.connect(edit_collection)
		row.add_child(structure_button)
	else:
		var is_identifier := scope in ["Story", "Persistent"]
		var name_label := inline_label(12 if is_identifier else 13)
		if is_identifier: name_label.add_theme_font_override("font", get_theme_font("source", "EditorFonts"))
		name_label.text = title
		name_label.tooltip_text = title
		name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_label.size_flags_stretch_ratio = 1.35
		if scope == "Preferences" and Data.PREFERENCE_RANGES.has(path[0]):
			name_label.custom_minimum_size.x = px(96)
		row.add_child(name_label)
		add_input(row, title)
	if scope != "Story":
		if path.size() == 1: add_reset(row, title)
		else:
			var inset := Control.new()
			inset.custom_minimum_size.x = px(26)
			inset.mouse_filter = Control.MOUSE_FILTER_IGNORE
			row.add_child(inset)
	feedback = Label.new()
	feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(feedback)
	feedback.hide()

func px(amount: int) -> int:
	return roundi(amount * EditorInterface.get_editor_scale())

func caption() -> String:
	var key = path[-1]
	if key is int: return "Item %d" % (key + 1)
	if scope == "Preferences":
		return {"auto_time": "Auto-forward delay", "auto_read": "Auto-forward", "text_speed": "Text speed"}.get(key, str(key).capitalize())
	return str(key)

func is_collection() -> bool:
	return kind in [TYPE_ARRAY, TYPE_DICTIONARY]

func inline_label(font_size: int) -> Label:
	var label := Label.new()
	label.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	label.add_theme_font_size_override("font_size", px(font_size))
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return label

func add_reset(parent: HBoxContainer, title: String) -> void:
	reset_button = Button.new()
	reset_button.flat = true
	reset_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	reset_button.custom_minimum_size = Vector2(px(26), px(27))
	reset_button.icon = get_theme_icon("Reload", "EditorIcons")
	reset_button.tooltip_text = "Clear " + title.to_lower() if scope == "Progress" else "Reset " + title + " to default"
	reset_button.accessibility_name = reset_button.tooltip_text
	reset_button.pressed.connect(func(): reset_requested.emit())
	parent.add_child(reset_button)

func add_input(parent: HBoxContainer, title: String) -> void:
	if scope == "Progress":
		summary = inline_label(13)
		summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		parent.add_child(summary)
	elif kind == TYPE_BOOL:
		toggle = CheckButton.new()
		toggle.accessibility_name = title
		toggle.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		toggle.add_theme_font_size_override("font_size", px(12))
		toggle.toggled.connect(func(enabled): edited.emit(enabled))
		parent.add_child(toggle)
	elif scope == "Preferences" and Data.PREFERENCE_RANGES.has(path[0]):
		slider = HSlider.new()
		slider.max_value = Data.PREFERENCE_RANGES[path[0]]
		slider.step = 0.01 if slider.max_value == 1.0 else 0.1
		slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slider.size_flags_stretch_ratio = 2.0
		slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		slider.custom_minimum_size.x = px(26)
		slider.accessibility_name = title
		var fill := StyleBoxFlat.new()
		fill.bg_color = get_theme_color("accent_color", "Editor").lerp(get_theme_color("base_color", "Editor"), 0.23)
		fill.set_corner_radius_all(px(2))
		slider.add_theme_stylebox_override("grabber_area", fill)
		slider.add_theme_stylebox_override("grabber_area_highlight", fill)
		slider_commit = Timer.new()
		slider_commit.one_shot = true
		slider_commit.wait_time = 0.15
		slider_commit.timeout.connect(func(): if writable: edited.emit(slider.value))
		add_child(slider_commit)
		slider.value_changed.connect(func(number):
			update_slider_text(number)
			if not slider_dragging: slider_commit.start())
		slider.drag_started.connect(func(): slider_dragging = true; slider_commit.stop())
		slider.drag_ended.connect(func(changed):
			slider_dragging = false
			if changed: slider_commit.start())
		parent.add_child(slider)
		summary = inline_label(12)
		summary.custom_minimum_size.x = px(32 if slider.max_value == 1.0 else 53)
		summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		parent.add_child(summary)
	else:
		var row := HBoxContainer.new()
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_theme_constant_override("separation", px(4))
		parent.add_child(row)
		field = LineEdit.new()
		field.accessibility_name = title
		field.add_theme_font_size_override("font_size", px(13))
		field.custom_minimum_size = Vector2(px(58), px(28))
		if kind in [TYPE_INT, TYPE_FLOAT]: field.alignment = HORIZONTAL_ALIGNMENT_RIGHT
		field.tooltip_text = "Press Enter to apply."
		field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		field.text_changed.connect(func(_text):
			draft = true
			apply_button.show())
		field.text_submitted.connect(submit)
		row.add_child(field)
		apply_button = Button.new()
		apply_button.text = "Apply"
		apply_button.add_theme_font_size_override("font_size", px(12))
		apply_button.pressed.connect(func(): submit(field.text))
		row.add_child(apply_button)
		apply_button.hide()

func sync(current: Variant, editable: bool) -> void:
	value = current
	set_writable(editable)
	if is_collection(): update_disclosure()
	elif toggle:
		toggle.set_pressed_no_signal(value)
		toggle.text = "On" if value else "Off"
	elif slider:
		if not slider_dragging and slider_commit.is_stopped():
			slider.set_value_no_signal(value)
			update_slider_text(value)
	elif field:
		field.placeholder_text = "Set at startup" if not available else "Original language" if path == ["language"] and scope == "Preferences" else ""
		if not draft:
			var display := field_text()
			if field.text != display: field.text = display
	elif summary: summary.text = str(value)

func set_writable(editable: bool) -> void:
	writable = editable
	for button in [toggle, structure_button, reset_button, apply_button]:
		if button: button.disabled = not writable
	if field: field.editable = writable
	if slider: slider.editable = writable

func update_slider_text(number: float) -> void:
	if slider.max_value == 1.0: summary.text = "%d%%" % roundi(number * 100.0)
	else: summary.text = str(snappedf(number, 0.1)) + (" s" if path[0] == "auto_time" else " cps")

func update_disclosure() -> void:
	disclosure.icon = get_theme_icon("GuiTreeArrowDown" if disclosure.button_pressed else "GuiTreeArrowRight", "EditorIcons")
	disclosure.text = caption()
	var count: int = value.size()
	var unit := ("item" if count == 1 else "items") if kind == TYPE_ARRAY else ("entry" if count == 1 else "entries")
	collection_count.text = "%d %s" % [count, unit]
	disclosure.tooltip_text = "%s · %s" % [disclosure.text, collection_count.text]

func field_text() -> String:
	if not available: return ""
	if kind == TYPE_STRING and not escaped_string(): return value
	return JSON.stringify(value, "", true, true)

func escaped_string() -> bool:
	return kind == TYPE_STRING and (value.contains("\n") or value.contains("\r"))

func submit(text: String) -> void:
	if not writable: return
	var parsed := {"value": text} if kind == TYPE_STRING and not escaped_string() else Data.parse_value(text)
	if parsed.has("error"): show_feedback(parsed.error, true); return
	var result = parsed.value
	if kind == TYPE_INT and not result is int: show_feedback("Enter a whole number.", true); return
	if kind == TYPE_FLOAT:
		if not (result is int or result is float): show_feedback("Enter a number.", true); return
		result = float(result)
	if kind == TYPE_STRING and not result is String: show_feedback("Enter quoted text.", true); return
	draft = false
	apply_button.hide()
	edited.emit(result)

func edit_collection() -> void:
	var dialog := ConfirmationDialog.new()
	dialog.title = "Edit " + caption()
	dialog.ok_button_text = "Apply"
	dialog.dialog_hide_on_ok = false
	var body := VBoxContainer.new()
	dialog.add_child(body)
	var editor := TextEdit.new()
	editor.text = JSON.stringify(value, "\t", true, true)
	editor.custom_minimum_size = Vector2(px(440), px(260))
	editor.accessibility_name = caption()
	editor.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(editor)
	var error := Label.new()
	error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	error.add_theme_color_override("font_color", get_theme_color("error_color", "Editor"))
	body.add_child(error)
	dialog.confirmed.connect(func():
		var parsed := Data.parse_value(editor.text)
		if parsed.has("error"): error.text = parsed.error; return
		if typeof(parsed.value) != kind: error.text = "Keep the current collection type."; return
		dialog.queue_free()
		if writable: edited.emit(parsed.value))
	dialog.canceled.connect(dialog.queue_free)
	add_child(dialog)
	dialog.popup_centered()
	editor.grab_focus()

func show_feedback(message: String, failed := false) -> void:
	feedback.text = message
	feedback.visible = not message.is_empty()
	if failed: feedback.add_theme_color_override("font_color", get_theme_color("error_color", "Editor"))
	else: feedback.remove_theme_color_override("font_color")
