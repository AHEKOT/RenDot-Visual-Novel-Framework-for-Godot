@tool
extends VBoxContainer
## Native, single-expression picker for the active sprite.
signal chosen(preset: String)

const PREVIEWS := "res://addons/rendot/extensions/vnccs_sprites/emotion_previews"
var search := LineEdit.new()
var custom := Button.new()
var name_row := MarginContainer.new()
var name_field := LineEdit.new()
var grid := ItemList.new()
var empty := Label.new()
var previews := {}
var catalog := {}
var selected := ""
var sprite := ""
var tile_width: int
var loading := false
var allow_rename := true

func setup(page: Control) -> void:
	var tools := HBoxContainer.new()
	add_child(tools)
	search.placeholder_text = "Search emotions or descriptions"
	search.clear_button_enabled = true
	search.size_flags_horizontal = SIZE_EXPAND_FILL
	search.add_theme_font_size_override("font_size", page.px(13))
	search.text_changed.connect(filter)
	tools.add_child(search)
	custom.text = "Custom"
	custom.toggle_mode = true
	custom.tooltip_text = "Write a custom expression or choose a name for the next sprite." if allow_rename else "Write a custom expression."
	custom.pressed.connect(func(): chosen.emit(""))
	tools.add_child(custom)
	grid.accessibility_name = "Emotion presets"
	grid.icon_mode = ItemList.ICON_MODE_TOP
	grid.max_columns = 0
	grid.max_text_lines = 2
	grid.allow_search = false
	grid.same_column_width = true
	tile_width = page.px(108)
	grid.fixed_icon_size = Vector2i.ONE * page.px(84)
	grid.add_theme_font_size_override("font_size", page.px(12))
	grid.add_theme_constant_override("v_separation", page.px(8))
	grid.item_clicked.connect(func(index, _pos, button):
		if button == MOUSE_BUTTON_LEFT: choose(index))
	grid.item_activated.connect(choose)
	grid.resized.connect(fit_tiles)
	add_child(grid)
	empty.text = "No matching emotions"
	empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	empty.mouse_filter = MOUSE_FILTER_IGNORE
	grid.add_child(empty)
	empty.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	name_row.add_theme_constant_override("margin_top", page.px(10))
	add_child(name_row)
	var fields := HBoxContainer.new()
	name_row.add_child(fields)
	var caption := Label.new()
	caption.text = "Emotion name"
	caption.add_theme_font_size_override("font_size", page.px(13))
	fields.add_child(caption)
	name_field.accessibility_name = caption.text
	name_field.tooltip_text = "Use lowercase words joined by underscores. Import Accepted updates the script and assigns the pose number."
	name_field.size_flags_horizontal = SIZE_EXPAND_FILL
	name_field.add_theme_font_size_override("font_size", page.px(13))
	var outline: StyleBoxFlat = page.host.surface(page.host.surface_color.darkened(0.3), 4, 7)
	outline.border_color = outline.bg_color.lerp(page.host.foreground, 0.45)
	name_field.add_theme_stylebox_override("normal", outline)
	fields.add_child(name_field)
	var fit_height := func():
		grid.custom_minimum_size.y = clampf(page.size.y * 0.4, page.px(148), page.px(400))
	page.resized.connect(fit_height)
	fit_height.call()
	for file in DirAccess.get_files_at(PREVIEWS):
		if file.get_extension() == "webp": previews[file.get_basename()] = null

func fit_tiles() -> void:
	var spacing := grid.get_theme_constant("h_separation")
	# ItemList reserves a gutter beside the scrollbar and spacing after each tile.
	var width := int(grid.size.x - grid.get_theme_stylebox("panel").get_minimum_size().x - grid.get_v_scroll_bar().get_combined_minimum_size().x) - spacing
	var columns := maxi(1, floori(float(width) / (tile_width + spacing)))
	grid.fixed_column_width = maxi(1, floori(float(width) / columns) - spacing - 1)

func present(id: String, emotions: Dictionary, preset: String) -> void:
	var changed := sprite != id or catalog != emotions
	if sprite != id: search.clear()
	sprite = id
	catalog = emotions.duplicate()
	selected = preset if catalog.has(preset) else ""
	if changed: filter(search.text)
	else: highlight()
	if not loading: load_previews()

func filter(query: String) -> void:
	grid.clear()
	var terms := Array(words(query).split(" ", false))
	for key: String in catalog:
		var haystack := words(key + " " + catalog[key])
		if not terms.all(func(term): return term in haystack): continue
		var index := grid.add_item(key.replace("-", " ").capitalize(), previews.get(key))
		grid.set_item_metadata(index, key)
		grid.set_item_tooltip(index, key + "\n" + catalog[key])
	empty.visible = grid.item_count == 0
	grid.get_v_scroll_bar().value = 0
	highlight()

static func words(value: String) -> String:
	return value.to_lower().replace("-", " ").replace("_", " ")

func highlight() -> void:
	custom.set_pressed_no_signal(selected.is_empty())
	name_row.visible = allow_rename and selected.is_empty()
	grid.deselect_all()
	for index in grid.item_count:
		if grid.get_item_metadata(index) == selected:
			grid.select(index)
			grid.ensure_current_is_visible()
			break

func choose(index: int) -> void:
	if index >= 0 and index < grid.item_count: chosen.emit(grid.get_item_metadata(index))

func load_previews() -> void:
	# Keep the inspector interactive while decoding the original 512px WebPs.
	loading = true
	var count := 0
	for key: String in catalog:
		if not visible: break
		if not previews.has(key) or previews[key] != null: continue
		var image := Image.load_from_file(PREVIEWS.path_join(key + ".webp"))
		if image == null: continue
		image.resize(192, 192, Image.INTERPOLATE_BILINEAR)
		previews[key] = ImageTexture.create_from_image(image)
		for index in grid.item_count:
			if grid.get_item_metadata(index) == key:
				grid.set_item_icon(index, previews[key])
				break
		count += 1
		if count % 6 == 0: await get_tree().process_frame
	loading = false
