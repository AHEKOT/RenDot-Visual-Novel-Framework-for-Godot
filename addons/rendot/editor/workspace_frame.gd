@tool
extends MarginContainer
## Editor-only chrome. The original page controls remain direct children of tabs.
const BOOK = preload("branding/book.svg")
const LORA = preload("branding/Lora.ttf")
const MINT := Color("#9fe0b8")
const NAV_ICONS := ["settings", "sliders", "graph", "kanban", "lang", "plug", "flow"]
const PATHS := {
	"settings": "M10 2h4l.8 3 2 .9 2.8-1.3 2 3.5-2.4 2.1v3.6l2.4 2.1-2 3.5-2.8-1.3-2 .9-.8 3h-4l-.8-3-2-.9-2.8 1.3-2-3.5 2.4-2.1v-3.6L2.4 8.1l2-3.5 2.8 1.3 2-.9zM15.3 12a3.3 3.3 0 1 0-6.6 0 3.3 3.3 0 1 0 6.6 0",
	"sliders": "M3 5h4m4 0h10M3 12h10m4 0h4M3 19h2m4 0h12 M11 5a2 2 0 1 1-4 0 2 2 0 1 1 4 0M17 12a2 2 0 1 1-4 0 2 2 0 1 1 4 0M9 19a2 2 0 1 1-4 0 2 2 0 1 1 4 0",
	"graph": "M3 3h6v5H3zM15 3h6v5h-6zM15 16h6v5h-6zM9 5.5h6M6 8v7q0 3.5 4 3.5h5",
	"kanban": "M3 4h18v16H3zM9 4v16M15 4v16M5.5 8h1M11.5 8h1M17.5 8h1M5.5 12h1M17.5 12h1",
	"lang": "M3 5h12M9 2v3M13 5q-2 9-10 12M5 9q2 4 6 6m1 6 5-12 5 12m-8-4h6",
	"plug": "M14 8l2.5-2.5M17 11l2.5-2.5M8 14l-3 3m2 2-2 2m3-10 5 5-3 3a3.5 3.5 0 0 1-5-5zm3-3 5 5 4-4a3.5 3.5 0 0 0-5-5z",
	"flow": "M3 19C11 19 8 5 17 5m-6 14c6 0 5-8 10-8M3 12c5 0 4-7 8-7M5 19a2 2 0 1 1-4 0 2 2 0 0 1 4 0M21 5a2 2 0 1 1-4 0 2 2 0 0 1 4 0",
	"fold": "M3 4h18v16H3ZM9 4v16m7-11-3 3 3 3",
	"id": "M2 5h20v14H2zM10 10a2 2 0 1 1-4 0 2 2 0 1 1 4 0M5 16q3-5 6 0m3-6h5m-5 4h4",
	"save": "M4 3h13l4 4v14H3V3zM7 3v6h9V3M7 21v-7h10v7",
	"import": "M12 3v12m-5-5 5 5 5-5M3 14v6h18v-6",
	"folder": "M2.5 6q0-2 2-2h5l2 3h8q2 0 2 2v9q0 2-2 2h-15q-2 0-2-2zM3 10h18",
	"layers": "m2 7 10-5 10 5-10 5zM2 12l10 5 10-5M2 17l10 5 10-5",
}

# Wrap text at the available width. Only a true minimum (not a label's
# unwrapped preferred width) should make the whole workspace scroll.
class PageBounds extends Container:
	var limit: float

	func _get_minimum_size() -> Vector2:
		return get_child(0).get_combined_minimum_size() if get_child_count() else Vector2.ZERO

	func _notification(what: int) -> void:
		if what == NOTIFICATION_SORT_CHILDREN and get_child_count():
			var width := minf(size.x, limit)
			fit_child_in_rect(get_child(0), Rect2(floorf((size.x - width) / 2), 0, width, size.y))

var tabs := TabContainer.new()
var heading := Label.new()
var actions := HBoxContainer.new()
var page_actions: Dictionary[Control, HBoxContainer] = {}
var rail := PanelContainer.new()
var gutter := Control.new()
var logo := TextureRect.new()
var word := Label.new()
var fold := Button.new()
var links := VBoxContainer.new()
var buttons: Array[Button] = []
var landscape := Control.new()
var version := Label.new()
var frame := VBoxContainer.new()
var viewport_scroll := ScrollContainer.new()
var fold_icon: Texture2D
var compact := false
var peek := false
var factor := 1.0

func px(value: int) -> int:
	return roundi(value * factor)

func glyph(key: String, points := 18) -> Texture2D:
	var image := Image.new()
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24"><path d="%s" fill="none" stroke="white" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"/></svg>'
	image.load_svg_from_string(svg % PATHS[key], px(points) / 24.0)
	return ImageTexture.create_from_image(image)

func surface(fill: Color, edge: Color, inset: int, radius := 6) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.set_corner_radius_all(px(radius))
	if edge.a > 0:
		box.border_color = edge
		box.set_border_width_all(maxi(1, px(1)))
	box.set_content_margin_all(px(inset))
	return box

func _ready() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 0)
	add_child(row)
	row.add_child(gutter)
	var background := PanelContainer.new()
	background.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(background)
	background.add_child(viewport_scroll)
	get_viewport().gui_focus_changed.connect(_reveal_focus)
	var bounds := PageBounds.new()
	bounds.limit = px(1900)
	bounds.size_flags_horizontal = SIZE_EXPAND_FILL
	bounds.size_flags_vertical = SIZE_EXPAND_FILL
	viewport_scroll.add_child(bounds)
	var inset := MarginContainer.new()
	inset.size_flags_horizontal = SIZE_EXPAND_FILL
	for side in ["left", "right", "bottom"]:
		inset.add_theme_constant_override("margin_" + side, px(18))
	bounds.add_child(inset)
	frame.add_theme_constant_override("separation", px(14))
	inset.add_child(frame)
	var header := HBoxContainer.new()
	header.custom_minimum_size.y = px(64)
	header.add_theme_constant_override("separation", px(10))
	frame.add_child(header)
	heading.size_flags_horizontal = SIZE_EXPAND_FILL
	heading.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	heading.add_theme_font_override("font", LORA)
	heading.add_theme_font_size_override("font_size", px(27))
	header.add_child(heading)
	actions.size_flags_vertical = SIZE_SHRINK_CENTER
	header.add_child(actions)
	header.draw.connect(_draw_header.bind(header))
	tabs.tabs_visible = false
	tabs.size_flags_vertical = SIZE_EXPAND_FILL
	tabs.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	frame.add_child(tabs)
	_build_rail()
	_apply_theme(background, header)
	theme_changed.connect(_apply_theme.bind(background, header))
	resized.connect(_fit)

func _reveal_focus(focused: Control) -> void:
	if not viewport_scroll.is_ancestor_of(focused): return
	# Let each page reveal its own fields. The workspace can only reveal the pane.
	var parent := focused.get_parent()
	while parent != viewport_scroll:
		if parent is ScrollContainer: focused = parent
		parent = parent.get_parent()
	viewport_scroll.ensure_control_visible(focused)

func _draw_header(header: Control) -> void:
	var color := Color(get_theme_color("font_color", "Label"), 0.16)
	header.draw_line(Vector2(0, header.size.y - 1), header.size - Vector2(0, 1), color, maxi(1, px(1)))

func _apply_theme(background: PanelContainer, header: Control) -> void:
	var base := get_theme_color("base_color", "Editor")
	var ink := get_theme_color("font_color", "Label")
	var dark := base.get_luminance() < 0.4
	var accent := MINT if dark else Color("#246548")
	var canvas := base.lerp(Color("#172126"), 0.36) if dark else base.lightened(0.12)
	header.queue_redraw()
	background.add_theme_stylebox_override("panel", surface(canvas, Color.TRANSPARENT, 0, 0))
	heading.add_theme_color_override("font_color", Color("#f2f4e9") if dark else Color("#20382c"))
	# Inherit editor fonts, icons, popups and focus rings. Never mutate the host theme.
	var local := Theme.new()
	local.set_type_variation("AccentButton", "Button")
	local.set_color("accent_color", "Editor", accent)
	local.set_color("base_color", "Editor", canvas)
	local.set_color("font_selected_color", "TabBar", accent)
	for type in ["Tree", "ItemList"]:
		for state: String in ["selected", "selected_focus"]:
			local.set_stylebox(state, type, surface(canvas.lerp(accent, 0.24), Color.TRANSPARENT, 0, 4))
	for type in ["LineEdit", "TextEdit"]:
		var field := surface(canvas.darkened(0.22) if dark else canvas.lightened(0.4), Color(ink, 0.18), 7, 4)
		local.set_stylebox("normal", type, field)
		local.set_color("caret_color", type, accent)
	for state: String in ["normal", "hover", "pressed", "disabled", "hover_pressed"]:
		var amount := 0.45 if state == "disabled" else 0.83 if "pressed" in state else 1.0
		var fill := accent.lightened(0.11) if state == "hover" else canvas.lerp(accent, amount)
		var primary := surface(fill, Color.TRANSPARENT, 7, 4)
		primary.content_margin_left = px(12)
		primary.content_margin_right = px(12)
		local.set_stylebox(state, "AccentButton", primary)
		var key := "font_color" if state == "normal" else "font_" + state + "_color"
		var text_ink := Color("#16342a") if dark else Color.WHITE
		local.set_color(key, "AccentButton", text_ink)
		local.set_color("icon_normal_color" if state == "normal" else "icon_" + state + "_color", "AccentButton", text_ink)
	local.set_font("font", "AccentButton", get_theme_font("bold", "EditorFonts"))
	frame.theme = local

func add_actions(page: Control) -> HBoxContainer:
	var slot := HBoxContainer.new()
	slot.add_theme_constant_override("separation", px(8))
	slot.hide()
	actions.add_child(slot)
	page_actions[page] = slot
	return slot

func _build_rail() -> void:
	rail.size_flags_horizontal = SIZE_SHRINK_BEGIN
	rail.clip_contents = true
	rail.add_theme_stylebox_override("panel", surface(Color("#19372f"), Color.TRANSPARENT, 0, 0))
	add_child(rail)
	var gradient := GradientTexture2D.new()
	gradient.gradient = Gradient.new()
	gradient.gradient.colors = PackedColorArray([Color("#173e34"), Color("#192f2a")])
	gradient.fill_to = Vector2(0, 1)
	var tint := TextureRect.new()
	tint.texture = gradient
	tint.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tint.mouse_filter = MOUSE_FILTER_IGNORE
	rail.add_child(tint)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 0)
	rail.add_child(column)
	var brand := HBoxContainer.new()
	brand.alignment = BoxContainer.ALIGNMENT_CENTER
	brand.custom_minimum_size.y = px(74)
	brand.add_theme_constant_override("separation", px(6))
	column.add_child(brand)
	logo.texture = BOOK
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.custom_minimum_size.x = px(35)
	brand.add_child(logo)
	word.text = "RenDot"
	word.add_theme_font_override("font", LORA)
	word.add_theme_font_size_override("font_size", px(24))
	word.add_theme_color_override("font_color", Color("#f4f6de"))
	brand.add_child(word)
	fold_icon = glyph("fold", 16)
	fold.flat = true
	fold.size_flags_vertical = SIZE_SHRINK_CENTER
	fold.accessibility_name = "Toggle navigation"
	fold.pressed.connect(_toggle)
	brand.add_child(fold)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	scroll.follow_focus = true
	column.add_child(scroll)
	links.size_flags_horizontal = SIZE_EXPAND_FILL
	links.add_theme_constant_override("separation", px(4))
	scroll.add_child(links)
	landscape.mouse_filter = MOUSE_FILTER_IGNORE
	var hills := TextureRect.new()
	hills.texture = preload("branding/hills.webp")
	hills.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	hills.stretch_mode = TextureRect.STRETCH_SCALE
	hills.mouse_filter = MOUSE_FILTER_IGNORE
	hills.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	hills.offset_top = -px(177)
	hills.offset_left = -px(40)
	hills.offset_right = px(40)
	var ink := ShaderMaterial.new()
	ink.shader = Shader.new()
	ink.shader.code = "shader_type canvas_item; render_mode blend_add; void fragment() { COLOR = vec4(vec3(0.66, 0.5, 0.22) * (1.0 - texture(TEXTURE, UV).b), 0.8); }"
	hills.material = ink
	hills.show_behind_parent = true
	landscape.add_child(hills)
	landscape.draw.connect(_draw_landscape)
	column.add_child(landscape)
	var config := ConfigFile.new()
	if config.load("res://addons/rendot/plugin.cfg") == OK:
		version.text = "   v" + str(config.get_value("plugin", "version"))
	version.add_theme_font_size_override("font_size", px(12))
	version.add_theme_color_override("font_color", Color("#a0baae"))
	version.custom_minimum_size.y = px(34)
	column.add_child(version)

func _draw_landscape() -> void:
	var size_px := landscape.size
	var height := minf(px(152), size_px.y)
	var area := Rect2(Vector2((size_px.x - height * 0.9) / 2, size_px.y - height), Vector2(height * 0.9, height))
	landscape.draw_texture_rect_region(preload("branding/sprites.webp"), area, Rect2(0, 0, 380, 423))
	for i in 2:
		var center := Vector2(size_px.x * (0.83 + i * 0.06), size_px.y - height * (0.88 - i * 0.12))
		var points := PackedVector2Array()
		for j in 8:
			points.append(center + Vector2.RIGHT.rotated(j * PI / 4) * px(8 - i * 3) * (1.0 if j % 2 == 0 else 0.32))
		landscape.draw_colored_polygon(points, Color("#f3d493"))


func bind_pages() -> void:
	var group := ButtonGroup.new()
	for i in tabs.get_tab_count():
		if i in [2, 5]:
			var rule := HSeparator.new()
			var line := StyleBoxLine.new()
			line.color = Color("#38574a")
			line.thickness = px(1)
			line.grow_begin = -px(14)
			line.grow_end = -px(14)
			rule.add_theme_stylebox_override("separator", line)
			rule.add_theme_constant_override("separation", px(18))
			links.add_child(rule)
		var button := Button.new()
		button.toggle_mode = true
		button.button_group = group
		button.accessibility_name = tabs.get_tab_title(i)
		button.icon = glyph(NAV_ICONS[i])
		button.add_theme_constant_override("h_separation", px(9))
		button.add_theme_font_size_override("font_size", px(13))
		button.custom_minimum_size.y = px(39)
		button.size_flags_horizontal = SIZE_SHRINK_CENTER
		button.clip_text = true
		for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
			var selected := "pressed" in state
			var fill := Color("#305944") if selected else Color("#28483d") if state == "hover" else Color.TRANSPARENT
			var style := surface(fill, Color.TRANSPARENT, 0, 5)
			style.content_margin_left = px(9)
			style.content_margin_right = px(5)
			button.add_theme_stylebox_override(state, style)
			var suffix := "" if state == "normal" else "_" + state
			button.add_theme_color_override("font" + suffix + "_color", Color("#d6f6cf") if selected else Color("#c6dacd"))
			button.add_theme_color_override("icon" + suffix + "_color", Color("#bce9ac") if selected else Color("#a2c3af"))
		button.draw.connect(_draw_marker.bind(button))
		button.pressed.connect(_choose.bind(i))
		links.add_child(button)
		buttons.append(button)
	tabs.sort_children.connect(_fit_page)
	tabs.tab_changed.connect(_selected)
	_selected(tabs.current_tab)
	_fit()

func _draw_marker(button: Button) -> void:
	if button.button_pressed:
		button.draw_rect(Rect2(0, px(9), px(3), button.size.y - px(18)), Color("#abdf9e"))

func _choose(index: int) -> void:
	tabs.current_tab = index
	if peek:
		peek = false
		_fit()

func _fit_page() -> void:
	# Flow containers can invalidate a page's offsets when their rows change.
	var page := tabs.get_current_tab_control()
	if page: tabs.fit_child_in_rect(page, Rect2(Vector2.ZERO, tabs.size))

func _selected(index: int) -> void:
	if index < 0: return
	tabs.queue_sort()
	buttons[index].button_pressed = true
	heading.text = tabs.get_tab_title(index)
	heading.tooltip_text = heading.text
	for page in page_actions:
		page_actions[page].visible = page == tabs.get_current_tab_control()
	viewport_scroll.scroll_horizontal = 0
	viewport_scroll.scroll_vertical = 0

func _toggle() -> void:
	if size.x < px(930): peek = not peek
	else: compact = not compact
	_fit()

func _fit() -> void:
	var narrow := size.x < px(930)
	if not narrow: peek = false
	var collapsed := not peek if narrow else compact
	gutter.custom_minimum_size.x = px(54 if narrow or collapsed else 186)
	rail.custom_minimum_size.x = px(54 if collapsed else 186)
	logo.visible = not collapsed
	word.visible = not collapsed
	fold.tooltip_text = "Expand navigation" if collapsed else "Collapse navigation"
	fold.icon = BOOK if collapsed else fold_icon
	fold.add_theme_constant_override("icon_max_width", px(30))
	landscape.visible = not collapsed and size.y >= px(595)
	landscape.custom_minimum_size.y = clampf(size.y - px(525), px(60), px(152))
	version.visible = landscape.visible
	for button in buttons:
		button.text = "" if collapsed else button.accessibility_name
		button.tooltip_text = button.accessibility_name if collapsed else ""
		button.alignment = HORIZONTAL_ALIGNMENT_CENTER if collapsed else HORIZONTAL_ALIGNMENT_LEFT
		button.custom_minimum_size.x = px(42 if collapsed else 168)
