@tool
extends "../connector_page.gd"
## Shared Godot controls for the Pose Studio panels.

func surface_box(parent: Node, padding := 0) -> PanelContainer:
	var panel := PanelContainer.new()
	if padding: panel.add_theme_stylebox_override("panel", host.surface(host.surface_color, 4, padding))
	parent.add_child(panel)
	return panel

func stack(parent: Node, gap := 6) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", px(gap))
	parent.add_child(box)
	return box

func line(parent: Node, gap := 5) -> HBoxContainer:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", px(gap))
	parent.add_child(box)
	return box

func caption(parent: Control, title: String, bold := false, points := 12) -> Label:
	var label := text(parent, title, points, bold)
	label.autowrap_mode = TextServer.AUTOWRAP_OFF
	return label

func btn(parent: Control, title: String, callback: Callable, primary := false, height := 28) -> Button:
	var b := action(parent, title, callback, primary)
	b.custom_minimum_size.y = px(height)
	b.size_flags_horizontal = SIZE_EXPAND_FILL
	return b

func small_button(parent: Control, title: String, callback: Callable) -> Button:
	var b := btn(parent, title, callback, false, 20)
	b.size_flags_horizontal = SIZE_SHRINK_CENTER
	b.flat = true
	return b

func side_panel(parent: Control) -> VBoxContainer:
	var box := scroll_column(surface_box(parent, 6))
	var scroll: ScrollContainer = box.get_parent()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size.x = px(252)
	return box

func section(parent: Control, title: String, expanded: bool) -> VBoxContainer:
	var fold := FoldableContainer.new()
	fold.title = title
	fold.folded = not expanded
	fold.add_theme_font_size_override("font_size", px(13))
	parent.add_child(fold)
	return stack(fold)

func check(parent: Control, title: String, initial: bool, callback: Callable) -> CheckBox:
	var box := CheckBox.new()
	box.text = title
	box.button_pressed = initial
	box.add_theme_font_size_override("font_size", px(13))
	parent.add_child(box)
	box.toggled.connect(callback)
	return box

func number_field(parent: Control, lo: float, hi: float, delta: float, value: float, compact := true) -> SpinBox:
	var field := SpinBox.new()
	field.min_value = lo
	field.max_value = hi
	field.step = delta
	field.value = value
	field.custom_minimum_size.x = px(70)
	field.size_flags_horizontal = SIZE_SHRINK_END if compact else SIZE_EXPAND_FILL
	var input := field.get_line_edit()
	input.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	input.add_theme_constant_override("minimum_character_width", 3)
	input.add_theme_font_size_override("font_size", px(12))
	parent.add_child(field)
	return field

func track(parent: Control, limits: Vector2, delta: float, value: float, vertical := false) -> Slider:
	var bar: Slider = VSlider.new() if vertical else HSlider.new()
	bar.min_value = limits.x
	bar.max_value = limits.y
	bar.step = delta
	bar.value = value
	bar.scrollable = false
	if vertical: bar.size_flags_vertical = SIZE_EXPAND_FILL
	else: bar.size_flags_horizontal = SIZE_EXPAND_FILL
	parent.add_child(bar)
	return bar

func make_slider(parent: Control, title: String, key: String, limits: Vector2, delta: float,
		initial: float, callback: Callable) -> Slider:
	var field := stack(parent, 1)
	var heading := line(field, 3)
	var label := caption(heading, title)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var value := number_field(heading, limits.x, limits.y, delta, initial)
	var bar := track(field, limits, delta, initial)
	bar.accessibility_name = title
	bar.share(value)
	small_button(heading, "↺", func(): bar.value = initial).tooltip_text = "Reset to " + str(initial)
	bar.value_changed.connect(callback.bind(key))
	return bar

func sync_range(bar: Range, value: float) -> void:
	bar.set_block_signals(true)
	bar.value = value
	bar.set_block_signals(false)

func segments(parent: Control, options: Array, selected: int, callback: Callable) -> Array:
	var strip := line(parent, 2)
	var buttons := []
	var group := ButtonGroup.new()
	for i in options.size():
		var button := btn(strip, options[i], callback.bind(i), false, 26)
		button.toggle_mode = true
		button.button_group = group
		button.set_pressed_no_signal(i == selected)
		buttons.append(button)
	return buttons
