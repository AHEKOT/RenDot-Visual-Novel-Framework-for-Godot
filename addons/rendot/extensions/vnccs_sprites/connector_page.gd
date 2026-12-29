@tool
extends VBoxContainer
const Library = preload("sprite_library.gd")
const Batch = preload("batch.gd")
const Viewer = preload("sprite_viewer.gd")
const References = preload("references.gd")
var host: Control
var library: Library
var batch: Batch

func setup(panel: Control, data: Library) -> void:
	host = panel
	library = data
	batch = panel.batch
	add_theme_constant_override("separation", px(10))

func px(value: int) -> int:
	return host.px(value)

func row(parent: Control) -> HBoxContainer:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", px(8))
	parent.add_child(box)
	return box

func column(parent: Control, expand := true) -> VBoxContainer:
	var stack: VBoxContainer = host.column(parent, 8)
	if expand: stack.size_flags_horizontal = SIZE_EXPAND_FILL
	return stack

func card(parent: Control) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", host.surface(host.surface_color.lerp(host.foreground, 0.025), 8, 12))
	parent.add_child(panel)
	return column(panel)

func text(parent: Control, caption: String, points := 13, bold := false, muted := false) -> Label:
	var label: Label = host.label(parent, caption, points, bold, muted)
	label.size_flags_horizontal = SIZE_EXPAND_FILL
	return label

func action(parent: Control, title: String, callback: Callable, primary := false) -> Button:
	var button: Button = host.button(parent, title, callback)
	button.add_theme_font_size_override("font_size", px(13))
	button.size_flags_vertical = SIZE_SHRINK_CENTER
	if primary: button.theme_type_variation = &"AccentButton"
	return button

func picker(parent: Control, title: String, values: Array, callback: Callable) -> OptionButton:
	var menu := OptionButton.new()
	menu.accessibility_name = title
	menu.size_flags_horizontal = SIZE_EXPAND_FILL
	menu.fit_to_longest_item = false
	menu.clip_text = true
	menu.custom_minimum_size.y = px(30)
	menu.add_theme_font_size_override("font_size", px(13))
	for value: String in values: menu.add_item(value)
	if callback.is_valid(): menu.item_selected.connect(callback)
	parent.add_child(menu)
	return menu

func scroll_column(parent: Node) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.follow_focus = true
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	parent.add_child(scroll)
	return column(scroll)

func clear(parent: Node) -> void:
	for child in parent.get_children():
		parent.remove_child(child)
		child.queue_free()
