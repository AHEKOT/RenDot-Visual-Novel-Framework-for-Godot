@tool
extends VBoxContainer
const PREVIEWS := "res://addons/rendot/extensions/vnccs_sprites/background_previews"
var search := LineEdit.new()
var custom: Button
var grid := ItemList.new()
var prompt := TextEdit.new()
var styles := {}
var selected := ""
var tile_width: int
var empty := Label.new()
var icon_task := -1
var decoded := {}

func setup(page: Control) -> void:
	set_process(false)
	add_theme_constant_override("separation", page.px(8))
	var tools: HBoxContainer = page.row(self)
	search.placeholder_text = "Search styles"
	search.clear_button_enabled = true
	search.size_flags_horizontal = SIZE_EXPAND_FILL
	search.text_changed.connect(filter)
	tools.add_child(search)
	custom = page.action(tools, "Custom", func(): select_style("" if custom.button_pressed else selected))
	custom.toggle_mode = true
	grid.accessibility_name = "Background styles"
	grid.icon_mode = ItemList.ICON_MODE_TOP
	grid.max_columns = 0
	grid.max_text_lines = 3
	grid.allow_search = false
	grid.same_column_width = true
	tile_width = page.px(107)
	grid.fixed_icon_size = Vector2i.ONE * page.px(84)
	grid.add_theme_font_size_override("font_size", page.px(12))
	grid.add_theme_constant_override("v_separation", page.px(8))
	grid.custom_minimum_size.y = page.px(292)
	grid.item_selected.connect(func(index):
		selected = grid.get_item_metadata(index)
		custom.set_pressed_no_signal(false)
		prompt.hide())
	grid.resized.connect(fit_tiles)
	add_child(grid)
	empty.text = "No matching styles"
	empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	empty.mouse_filter = MOUSE_FILTER_IGNORE
	grid.add_child(empty)
	empty.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	prompt.placeholder_text = "Custom style"
	prompt.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	prompt.custom_minimum_size.y = page.px(80)
	add_child(prompt)

func load_catalog() -> void:
	if not styles.is_empty(): return
	var catalog: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(PREVIEWS.path_join("background_styles.json")))
	for group: Dictionary in catalog.groups:
		for style: Dictionary in group.styles:
			styles[style.id] = style
	selected = styles.keys()[0]
	icon_task = WorkerThreadPool.add_task(decode_icons.bind(styles.keys(), decoded), false, "Background styles")
	set_process(true)

static func decode_icons(ids: Array, output: Dictionary) -> void:
	for id: String in ids:
		var image := Image.load_from_file(PREVIEWS.path_join(id + ".webp"))
		if image != null: output[id] = image

func _process(_delta: float) -> void:
	if not WorkerThreadPool.is_task_completed(icon_task): return
	WorkerThreadPool.wait_for_task_completion(icon_task)
	icon_task = -1
	set_process(false)
	for id in decoded: styles[id].icon = ImageTexture.create_from_image(decoded[id])
	decoded.clear()
	# The search result may have changed during decoding.
	for index in grid.item_count:
		grid.set_item_icon(index, styles[grid.get_item_metadata(index)].get("icon"))

func _exit_tree() -> void:
	if icon_task != -1: WorkerThreadPool.wait_for_task_completion(icon_task)

func fit_tiles() -> void:
	var gap := grid.get_theme_constant("h_separation")
	var width := int(grid.size.x - grid.get_theme_stylebox("panel").get_minimum_size().x - grid.get_v_scroll_bar().get_combined_minimum_size().x) - gap
	var count := maxi(1, floori(float(width) / (tile_width + gap)))
	var column_width := maxi(1, floori(float(width) / count) - gap - 1)
	if grid.fixed_column_width == column_width: return
	grid.fixed_column_width = column_width
	for index in grid.item_count:
		grid.set_item_text(index, caption(styles[grid.get_item_metadata(index)].label))

func caption(title: String) -> String:
	var font := grid.get_theme_font("font")
	var points := grid.get_theme_font_size("font_size")
	var lines := PackedStringArray()
	var line := ""
	for word in title.split(" "):
		var next := (line + " " + word).strip_edges()
		if not line.is_empty() and font.get_string_size(next, HORIZONTAL_ALIGNMENT_LEFT, -1, points).x > grid.fixed_column_width - points:
			lines.append(line)
			line = word
		else: line = next
	lines.append(line)
	return "\n".join(lines)

func filter(query: String) -> void:
	grid.clear()
	for style: Dictionary in styles.values():
		if not query.is_empty() and (style.label + " " + style.prompt).findn(query.strip_edges()) < 0: continue
		var index := grid.add_item(caption(style.label), style.get("icon"))
		grid.set_item_metadata(index, style.id)
		grid.set_item_tooltip(index, style.label)
		if selected == style.id and not custom.button_pressed: grid.select(index)
	empty.visible = grid.item_count == 0
	grid.get_v_scroll_bar().value = 0

func select_style(id: String) -> void:
	custom.set_pressed_no_signal(id.is_empty())
	prompt.visible = id.is_empty()
	grid.deselect_all()
	if id.is_empty(): return
	selected = id
	for index in grid.item_count:
		if grid.get_item_metadata(index) == id: grid.select(index)

func value() -> String:
	return prompt.text.strip_edges() if custom.button_pressed else styles[selected].prompt
