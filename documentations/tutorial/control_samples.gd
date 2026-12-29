extends RefCounted
## Small Godot scene-building helpers. Each example owns its Controls and styles.
const FONT := preload("res://Lora.ttf")
const PAPER := Color("#fff9de")
const INK := Color("#183e30")

static func paper(fill: Color, corners := 14, padding := 24) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.set_corner_radius_all(corners)
	style.set_content_margin_all(padding)
	return style

static func pane(parent: Control, style: StyleBox, width := 0) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = width
	panel.add_theme_stylebox_override("panel",style)
	parent.add_child(panel)
	return panel

static func slot(parent: Control, side: String) -> CenterContainer:
	var box := CenterContainer.new()
	box.size = Vector2(parent.size.x * 0.5, parent.size.y - 48)
	box.position = Vector2(0 if side == "left" else box.size.x, 48)
	parent.add_child(box)
	return box

static func stack(parent: Control, gap := 12) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation",gap)
	parent.add_child(column)
	return column

static func label(parent: Control, caption: String, pixels := 0, ink := Color.TRANSPARENT) -> Label:
	var text := Label.new()
	text.text = caption
	text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	text.add_theme_font_override("font",FONT)
	if pixels > 0: text.add_theme_font_size_override("font_size",pixels)
	if ink.a: text.add_theme_color_override("font_color",ink)
	parent.add_child(text)
	return text
