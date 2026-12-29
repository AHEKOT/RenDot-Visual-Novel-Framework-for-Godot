@tool
extends MarginContainer

const Catalog = preload("res://addons/rendot/presentation/visual_filters/catalog.gd")
const Config = preload("res://addons/rendot/runtime/game_config.gd")
const ScenePreview = preload("res://addons/rendot/editor/visual_filters_preview.gd")
const Registration = preload("res://addons/rendot/editor/localization_catalog.gd")

const FILTER_GROUPS := {
	"Color & Tone": ["brightness_contrast", "hue_saturation", "grayscale", "sepia", "invert", "solarize", "gradient_map", "threshold", "posterize", "palette", "curves", "channel_mixer", "lut_3d", "split_toning", "selective_color", "palette_swap", "palette_quantization"],
	"Pixel Art": ["pixelate", "bayer", "noise_dither", "error_diffusion", "mosaic_cells", "pixel_art_scaling", "ascii_art"],
	"Print & Texture": ["halftone", "crosshatch", "engrave", "stippling", "surface_texture", "ink_bleed"],
	"Edges & Silhouettes": ["outline", "sobel", "emboss", "dog_lines", "alpha_morphology", "bevel", "edge_glow", "drop_shadow"],
	"Drawing & Painting": ["pencil_sketch", "charcoal_chalk", "watercolor", "brush_strokes", "oil_paint", "kuwahara", "paper_cutout"],
	"Blur, Sharpness & Light": ["box_blur", "gaussian_blur", "motion_blur", "radial_blur", "lens_blur", "sharpen", "median_filter", "bilateral_filter", "bloom", "lens_flare"],
	"Film & Photography": ["film_grain", "vignette", "film_halation", "film_wear", "light_leak", "exposure_flicker", "gate_weave"],
	"Displays, Video & Glitch": ["scanlines", "vhs", "rgb_shift", "display_mask", "composite_video", "interlacing", "display_persistence", "block_glitch", "offset_stripes", "jpeg_artifacts", "pixel_stretch"],
	"Distortion": ["wave", "lens_warp", "twirl", "kaleidoscope", "polar_remap", "perspective_warp", "displacement_map", "wind"],
	"Transparency": ["color_key", "alpha_clip", "alpha_mask", "dissolve"],
}

var scale_factor := 1.0
var game: Config
var blocks: Array[Dictionary] = []
var baseline: Array[Dictionary] = []
var cached_blocks: Array[Dictionary] = []
var registration_hash := ""
var selected := -1
var block_list: Tree
var add_block: Button
var block_up: Button
var block_down: Button
var remove_block: Button
var workbench: BoxContainer
var editor: VBoxContainer
var chain_scroll: ScrollContainer
var catalog_list: ItemList
var catalog_search: LineEdit
var texture_dialog: FileDialog
var texture_selected: Callable
var current_editor: VBoxContainer
var apply_button: Button
var compare_button: Button
var current_filter: Dictionary = {}
var replacement := -1
var preview_card: PanelContainer
var scene_preview: ScenePreview
var status: Label

func _ready() -> void:
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", px(12))
	add_child(layout)
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", px(12))
	columns.size_flags_vertical = SIZE_EXPAND_FILL
	layout.add_child(columns)
	var sidebar := VBoxContainer.new()
	sidebar.add_theme_constant_override("separation", px(12))
	columns.add_child(sidebar)
	build_blocks(sidebar)
	build_catalog(sidebar)
	texture_dialog = FileDialog.new()
	texture_dialog.title = "Choose Filter Texture"
	texture_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	texture_dialog.access = FileDialog.ACCESS_RESOURCES
	texture_dialog.filters = PackedStringArray(["*.png, *.webp, *.jpg, *.jpeg, *.svg, *.bmp, *.tres, *.res ; Texture resources"])
	texture_dialog.file_selected.connect(func(path: String):
		if texture_selected.is_valid():
			texture_selected.call(path))
	add_child(texture_dialog)
	workbench = BoxContainer.new()
	workbench.vertical = true
	workbench.size_flags_horizontal = SIZE_EXPAND_FILL
	workbench.add_theme_constant_override("separation", px(12))
	columns.add_child(workbench)
	build_chain()
	preview_card = card(workbench, 16)
	preview_card.size_flags_horizontal = SIZE_EXPAND_FILL
	preview_card.hide()
	scene_preview = ScenePreview.new()
	scene_preview.scale_factor = scale_factor
	preview_card.add_child(scene_preview)
	compare_button = button_at(scene_preview.heading, "Show Chain Only", Callable())
	compare_button.toggle_mode = true
	compare_button.toggled.connect(func(_pressed: bool): update_preview())
	preview_card.resized.connect(resize_preview)
	resized.connect(resize_workbench)

	status = label_at(layout, "")
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if has_theme_color("error_color", "Editor"):
		status.add_theme_color_override("font_color", get_theme_color("error_color", "Editor"))
	refresh()
	resize_workbench()

func build_blocks(parent: Control) -> void:
	var panel := card(parent, 12)
	panel.custom_minimum_size.x = px(246)
	var sidebar := VBoxContainer.new()
	sidebar.add_theme_constant_override("separation", px(10))
	panel.add_child(sidebar)
	var heading := HBoxContainer.new()
	sidebar.add_child(heading)
	heading_at(heading, "Filter Blocks").size_flags_horizontal = SIZE_EXPAND_FILL
	add_block = button_at(heading, "Add Block", append_block)
	block_list = Tree.new()
	block_list.accessibility_name = "Filter Blocks"
	block_list.hide_root = true
	block_list.columns = 2
	block_list.select_mode = Tree.SELECT_ROW
	block_list.set_column_expand(1, false)
	block_list.set_column_custom_minimum_width(1, px(74))
	block_list.add_theme_constant_override("v_separation", px(5))
	block_list.add_theme_constant_override("item_margin", px(8))
	block_list.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	var accent := editor_accent()
	var selection := surface(editor_base().lerp(accent, 0.19), accent, 5, 0)
	block_list.add_theme_stylebox_override("selected", selection)
	block_list.add_theme_stylebox_override("selected_focus", selection)
	block_list.item_selected.connect(func():
		var item := block_list.get_selected()
		if item != null:
			select_block(int(item.get_metadata(0))))
	sidebar.add_child(block_list)
	var font_height := block_list.get_theme_font("font").get_height(block_list.get_theme_font_size("font_size"))
	block_list.custom_minimum_size.y = 4 * (ceilf(font_height) + px(20))
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", px(5))
	sidebar.add_child(actions)
	block_up = button_at(actions, "Move Up", move_block.bind(-1), 12)
	block_down = button_at(actions, "Move Down", move_block.bind(1), 12)
	remove_block = button_at(actions, "Remove", delete_block, 12)
	block_up.accessibility_name = "Move block up"
	block_down.accessibility_name = "Move block down"
	remove_block.accessibility_name = "Remove block"

func build_catalog(parent: Control) -> void:
	var panel := card(parent, 12)
	panel.size_flags_vertical = SIZE_EXPAND_FILL
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", px(8))
	panel.add_child(content)
	heading_at(content, "Filter Catalog")
	catalog_search = LineEdit.new()
	catalog_search.placeholder_text = "Find a filter…"
	catalog_search.accessibility_name = "Find a filter"
	catalog_search.clear_button_enabled = true
	catalog_search.custom_minimum_size.y = px(30)
	catalog_search.text_changed.connect(update_catalog)
	content.add_child(catalog_search)
	catalog_list = ItemList.new()
	catalog_list.accessibility_name = "Filter Catalog"
	catalog_list.size_flags_vertical = SIZE_EXPAND_FILL
	catalog_list.custom_minimum_size.y = px(100)
	catalog_list.add_theme_constant_override("v_separation", px(6))
	var accent := editor_accent()
	var selection := surface(editor_base().lerp(accent, 0.19), accent, 5, 0)
	catalog_list.add_theme_stylebox_override("selected", selection)
	catalog_list.add_theme_stylebox_override("selected_focus", selection)
	catalog_list.item_selected.connect(func(index: int):
		var id: String = str(catalog_list.get_item_metadata(index))
		if Catalog.FILTERS.has(id):
			select_filter(id))
	content.add_child(catalog_list)
	update_catalog("")

func update_catalog(query: String) -> void:
	catalog_list.clear()
	var groups := FILTER_GROUPS.duplicate()
	var remaining := Catalog.FILTERS.keys()
	for ids in FILTER_GROUPS.values():
		for id in ids:
			remaining.erase(id)
	if not remaining.is_empty():
		groups["Other"] = remaining
	var search := query.strip_edges()
	for group in groups:
		var matches: Array = groups[group].filter(func(id): return Catalog.FILTERS[id][0].containsn(search) or search.is_empty())
		if matches.is_empty():
			continue
		var header := catalog_list.add_item(group, null, false)
		catalog_list.set_item_custom_fg_color(header, get_theme_color("font_color", "Label").lerp(editor_base(), 0.24))
		for id in matches:
			var index := catalog_list.add_item(Catalog.FILTERS[id][0])
			catalog_list.set_item_metadata(index, id)
	if catalog_list.item_count == 0:
		catalog_list.add_item("No matching filters.", null, false)
	select_catalog_item()

func select_catalog_item() -> void:
	catalog_list.deselect_all()
	for index in catalog_list.item_count:
		if catalog_list.get_item_metadata(index) == current_filter.get("id", ""):
			catalog_list.select(index)
			break

func build_chain() -> void:
	var panel := card(workbench, 14)
	panel.custom_minimum_size.x = px(384)
	panel.size_flags_vertical = SIZE_EXPAND_FILL
	chain_scroll = ScrollContainer.new()
	chain_scroll.custom_minimum_size.y = px(90)
	chain_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	chain_scroll.follow_focus = true
	panel.add_child(chain_scroll)
	editor = VBoxContainer.new()
	editor.size_flags_horizontal = SIZE_EXPAND_FILL
	editor.add_theme_constant_override("separation", px(10))
	chain_scroll.add_child(editor)

func resize_workbench() -> void:
	var compact := size.x < px(1010)
	workbench.vertical = compact
	workbench.move_child(preview_card, 0 if compact else 1)
	resize_preview()

func resize_preview() -> void:
	var available_width := maxf(0.0, preview_card.size.x - px(32))
	var height_limit := maxf(px(150), size.y - px(148))
	if workbench.vertical:
		height_limit = clampf(size.y * 0.25, px(110), px(196))
	scene_preview.set_image_height(clampf(available_width * 9.0 / 16.0, px(110), height_limit))

func set_game(config: Config) -> void:
	if config == game and (game == null or Catalog.clean(game.visual_filter_blocks) == cached_blocks):
		return
	if config != null and game != null and config.resource_path == game.resource_path and is_dirty():
		game = config
		return
	var opening := game != config
	game = config
	cached_blocks = Catalog.clean(game.visual_filter_blocks) if game != null else []
	blocks = Catalog.clean(cached_blocks)
	if opening:
		# The workspace may have cached this registration before the panel opened.
		registration_hash = FileAccess.get_sha256(game.resource_path) if game != null and FileAccess.file_exists(game.resource_path) else ""
		if not registration_hash.is_empty():
			var saved := ResourceLoader.load(game.resource_path, "", ResourceLoader.CACHE_MODE_IGNORE) as Config
			if saved != null: blocks = Catalog.clean(saved.visual_filter_blocks)
	baseline = Catalog.clean(blocks)
	clear_current()
	selected = 0 if not blocks.is_empty() else -1
	if is_node_ready():
		refresh()

func select_block(index: int) -> void:
	if selected == index:
		return
	selected = index
	clear_current()
	select_catalog_item()
	build_editor()
	update_controls()

func append_block() -> void:
	clear_current()
	blocks.append({"scope": "characters", "filters": []})
	selected = blocks.size() - 1
	refresh()
	block_list.grab_focus()

func move_block(offset: int) -> void:
	var destination := selected + offset
	var block := blocks[selected]
	blocks.remove_at(selected)
	blocks.insert(destination, block)
	selected = destination
	refresh()

func delete_block() -> void:
	clear_current()
	blocks.remove_at(selected)
	selected = mini(selected, blocks.size() - 1)
	refresh()

func refresh() -> void:
	select_catalog_item()
	update_list()
	build_editor()
	update_controls()

func update_list() -> void:
	block_list.set_block_signals(true)
	block_list.clear()
	var root := block_list.create_item()
	for index in blocks.size():
		var block := blocks[index]
		var count: int = block.filters.size()
		var item := block_list.create_item(root)
		var id: String = block.get("id", "")
		item.set_text(0, Catalog.SCOPES[block.scope] if id.is_empty() else id)
		item.set_tooltip_text(0, Catalog.SCOPES[block.scope])
		item.set_text(1, "%d filter" % count if count == 1 else "%d filters" % count)
		item.set_custom_color(1, get_theme_color("font_color", "Label").lerp(editor_base(), 0.24))
		item.set_text_alignment(1, HORIZONTAL_ALIGNMENT_RIGHT)
		item.set_metadata(0, index)
		if index == selected:
			item.select(0)
	block_list.set_block_signals(false)

func build_editor() -> void:
	current_editor = null
	apply_button = null
	for child in editor.get_children():
		editor.remove_child(child)
		child.queue_free()
	if game == null:
		heading_at(editor, "Filter Chain")
		label_at(editor, "Register a RenDot game to configure its filters.")
		return
	if selected < 0:
		heading_at(editor, "Filter Chain")
		label_at(editor, "Add a block to choose where its filters apply.")
		return
	var block := blocks[selected]
	var scope := OptionButton.new()
	scope.accessibility_name = "Apply to"
	scope.custom_minimum_size.x = px(156)
	scope.tooltip_text = "Full Screen applies after the other areas."
	var scope_ids := Catalog.SCOPES.keys()
	for id in scope_ids:
		scope.add_item(Catalog.SCOPES[id])
	scope.select(scope_ids.find(block.scope))
	scope.item_selected.connect(func(index: int):
		block.scope = scope_ids[index]
		update_list()
		update_controls())
	var header := HFlowContainer.new()
	header.add_theme_constant_override("h_separation", px(10))
	editor.add_child(header)
	heading_at(header, "Filter Chain").size_flags_horizontal = SIZE_EXPAND_FILL
	var target := HBoxContainer.new()
	header.add_child(target)
	label_at(target, "Apply to").vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	target.add_child(scope)
	var script_id := LineEdit.new()
	script_id.accessibility_name = "Script ID"
	script_id.text = block.get("id", "")
	script_id.placeholder_text = "Optional"
	script_id.size_flags_horizontal = SIZE_EXPAND_FILL
	script_id.text_changed.connect(func(value: String):
		block["id"] = value.strip_edges()
		update_list()
		update_controls())
	field_row(editor, "Script ID", script_id)
	var startup := CheckBox.new()
	startup.text = "Enable on Start"
	startup.button_pressed = block.get("enabled_on_start", true)
	startup.toggled.connect(func(enabled: bool):
		block["enabled_on_start"] = enabled
		update_controls())
	editor.add_child(startup)
	var filters: Array = block.filters
	for index in filters.size():
		add_applied_filter(filters, index)
	current_editor = VBoxContainer.new()
	editor.add_child(current_editor)
	build_current_filter()

func select_filter(id: String) -> void:
	if selected < 0 or current_filter.get("id") == id:
		return
	current_filter = Catalog.new_filter(id)
	compare_button.set_pressed_no_signal(false)
	build_current_filter()
	update_preview()
	reveal_current.call_deferred()

func begin_replacement(index: int) -> void:
	replacement = index
	compare_button.set_pressed_no_signal(false)
	build_editor()
	update_preview()
	catalog_list.grab_focus()
	reveal_current.call_deferred()

func reveal_current() -> void:
	if is_instance_valid(current_editor):
		chain_scroll.ensure_control_visible(current_editor)

func clear_current() -> void:
	current_filter = {}
	replacement = -1
	if is_instance_valid(compare_button):
		compare_button.set_pressed_no_signal(false)

func apply_current() -> void:
	if selected < 0 or current_filter.is_empty():
		return
	var filters: Array = blocks[selected].filters
	if replacement >= 0:
		filters[replacement] = current_filter
	else:
		filters.append(current_filter)
	clear_current()
	refresh()
	catalog_list.grab_focus()

func build_current_filter() -> void:
	apply_button = null
	for child in current_editor.get_children():
		current_editor.remove_child(child)
		child.queue_free()
	if current_filter.is_empty():
		var hint := "Choose a replacement from the catalog." if replacement >= 0 else "Choose a filter from the catalog."
		label_at(current_editor, hint)
		return
	var panel := card(current_editor, 10)
	var accent := editor_accent()
	panel.add_theme_stylebox_override("panel", surface(editor_base().lerp(accent, 0.10), accent, 6, 10))
	var fields := filter_fields(panel)
	filter_heading(fields, current_filter)
	if replacement >= 0:
		var original: Dictionary = blocks[selected].filters[replacement]
		label_at(fields, "Replacing %s" % Catalog.FILTERS[original.id][0])
	add_filter_fields(fields, current_filter)
	apply_button = button_at(fields, "Apply", apply_current)
	style_primary(apply_button)

func add_applied_filter(filters: Array, index: int) -> void:
	var filter: Dictionary = filters[index]
	var title: String = Catalog.FILTERS[filter.id][0]
	var panel := card(editor, 10)
	if index == replacement:
		var accent := editor_accent()
		panel.add_theme_stylebox_override("panel", surface(editor_base().lerp(accent, 0.19), accent, 6, 10))
	var fields := filter_fields(panel)
	filter_heading(fields, filter)
	add_filter_fields(fields, filter)
	var actions := HFlowContainer.new()
	actions.add_theme_constant_override("h_separation", px(5))
	fields.add_child(actions)
	var up := button_at(actions, "Move Up", move_filter.bind(filters, index, -1), 12)
	var down := button_at(actions, "Move Down", move_filter.bind(filters, index, 1), 12)
	var replace := button_at(actions, "Replace…", begin_replacement.bind(index), 12)
	var remove := button_at(actions, "Remove", func():
		filters.remove_at(index)
		if replacement == index:
			replacement = -1
		elif replacement > index:
			replacement -= 1
		refresh()
		catalog_list.grab_focus(), 12)
	up.accessibility_name = "Move %s up" % title
	down.accessibility_name = "Move %s down" % title
	replace.accessibility_name = "Replace %s" % title
	remove.accessibility_name = "Remove %s" % title
	up.disabled = index == 0
	down.disabled = index == filters.size() - 1

func filter_heading(parent: Control, filter: Dictionary) -> void:
	var header := HFlowContainer.new()
	header.add_theme_constant_override("h_separation", px(8))
	parent.add_child(header)
	var title: String = Catalog.FILTERS[filter.id][0]
	heading_at(header, title, 16).size_flags_horizontal = SIZE_EXPAND_FILL
	var bypass := CheckButton.new()
	bypass.text = "Bypass"
	bypass.accessibility_name = "Bypass %s" % title
	bypass.tooltip_text = "Skip this filter while keeping its settings."
	bypass.button_pressed = filter.get("bypass", false)
	bypass.toggled.connect(func(enabled: bool):
		filter.bypass = enabled
		update_controls())
	header.add_child(bypass)

func filter_fields(panel: Control) -> VBoxContainer:
	var fields := VBoxContainer.new()
	fields.add_theme_constant_override("separation", px(8))
	panel.add_child(fields)
	return fields

func add_filter_fields(parent: Control, filter: Dictionary) -> void:
	var definition: Array = Catalog.FILTERS[filter.id]
	var intensity := HBoxContainer.new()
	intensity.add_theme_constant_override("separation", px(8))
	parent.add_child(intensity)
	label_at(intensity, "Strength").vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var slider := HSlider.new()
	slider.accessibility_name = "Strength"
	slider.size_flags_horizontal = SIZE_EXPAND_FILL
	slider.size_flags_vertical = SIZE_SHRINK_CENTER
	slider.max_value = 100
	slider.step = 1
	slider.value = filter.strength
	intensity.add_child(slider)
	var strength := number_field("Strength", filter.strength, 0, 100, 1, " %")
	strength.custom_minimum_size.x = px(86)
	intensity.add_child(strength)
	slider.value_changed.connect(func(value: float): strength.value = value)
	strength.value_changed.connect(func(value: float):
		slider.set_value_no_signal(value)
		filter.strength = int(value)
		update_controls())
	for key in definition[2]:
		var field: Array = definition[2][key]
		if field[1] is Color:
			var color := ColorPickerButton.new()
			color.accessibility_name = field[0]
			color.edit_alpha = filter.id == "drop_shadow"
			color.color = filter.parameters[key]
			color.custom_minimum_size = Vector2(px(144), px(28))
			color.color_changed.connect(func(value: Color): set_parameter(filter, key, value))
			field_row(parent, field[0], color)
		elif field[1] == null:
			field_row(parent, field[0], texture_field(filter, key, field[0]))
		elif field.size() == 3:
			var option := OptionButton.new()
			option.accessibility_name = field[0]
			option.custom_minimum_size.x = px(144)
			for caption in field[2]:
				option.add_item(caption)
			option.select(filter.parameters[key])
			option.item_selected.connect(func(value: int): set_parameter(filter, key, value))
			field_row(parent, field[0], option)
		else:
			var entry := number_field(field[0], filter.parameters[key], field[2], field[3], field[4], field[5])
			entry.value_changed.connect(func(value: float): set_parameter(filter, key, value))
			field_row(parent, field[0], entry)

func texture_field(filter: Dictionary, key: String, title: String) -> Control:
	var controls := HBoxContainer.new()
	controls.size_flags_horizontal = SIZE_EXPAND_FILL
	var choose := button_at(controls, "Choose…", Callable())
	choose.accessibility_name = title
	choose.size_flags_horizontal = SIZE_EXPAND_FILL
	choose.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var clear := button_at(controls, "Clear", Callable())
	clear.accessibility_name = "Clear %s" % title
	var display_texture := func(texture: Texture2D):
		choose.text = texture.resource_path.get_file() if texture != null else "Choose…"
		choose.tooltip_text = texture.resource_path if texture != null else title
		clear.disabled = texture == null
	display_texture.call(filter.parameters[key])
	var assign := func(texture: Texture2D):
		display_texture.call(texture)
		set_parameter(filter, key, texture)
	clear.pressed.connect(func(): assign.call(null))
	choose.pressed.connect(func():
		texture_selected = func(path: String):
			if not is_instance_valid(choose) or not choose.is_inside_tree():
				return
			var texture := ResourceLoader.load(path) as Texture2D if ResourceLoader.exists(path, "Texture2D") else null
			if texture == null:
				status.text = "Choose a Texture2D resource."
				status.show()
				return
			assign.call(texture)
		texture_dialog.popup_centered_ratio(0.65))
	return controls

func move_filter(filters: Array, index: int, offset: int) -> void:
	var filter: Dictionary = filters[index]
	filters.remove_at(index)
	var destination := index + offset
	filters.insert(destination, filter)
	if replacement == index:
		replacement = destination
	elif replacement == destination:
		replacement = index
	refresh()

func set_parameter(filter: Dictionary, key: String, value: Variant) -> void:
	filter.parameters[key] = value
	update_controls()

func is_dirty() -> bool:
	return game != null and Catalog.clean(blocks) != baseline

func update_preview() -> void:
	compare_button.disabled = current_filter.is_empty()
	compare_button.text = "Show Selected Filter" if compare_button.button_pressed else "Show Chain Only"
	if game == null:
		return
	var visible_blocks := blocks
	if selected >= 0:
		visible_blocks = blocks.duplicate(true)
		visible_blocks[selected]["enabled_on_start"] = true
		if not current_filter.is_empty() and not compare_button.button_pressed:
			var filters: Array = visible_blocks[selected].filters
			if replacement >= 0:
				filters[replacement] = current_filter
			else:
				filters.append(current_filter)
	scene_preview.show_draft(game, visible_blocks)

func update_controls() -> void:
	update_preview()
	preview_card.visible = game != null
	catalog_search.editable = selected >= 0
	catalog_list.focus_mode = FOCUS_ALL if selected >= 0 else FOCUS_NONE
	catalog_list.mouse_filter = MOUSE_FILTER_STOP if selected >= 0 else MOUSE_FILTER_IGNORE
	add_block.disabled = game == null
	remove_block.disabled = selected < 0
	block_up.disabled = selected <= 0
	block_down.disabled = selected < 0 or selected >= blocks.size() - 1
	status.text = save_changes()
	status.visible = not status.text.is_empty()

func save_changes() -> String:
	var problem := Catalog.block_error(blocks)
	if not problem.is_empty() or not is_dirty():
		return problem
	if Catalog.clean(game.visual_filter_blocks) != cached_blocks:
		return "Filters changed in the game registration. Reload before editing."
	var path := game.resource_path
	var revision := FileAccess.get_sha256(path) if FileAccess.file_exists(path) else ""
	if revision.is_empty(): return "Unable to read the game registration. Reload before editing."
	var latest := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as Config
	if latest == null: return "Unable to read the game registration. Reload before editing."
	if revision != registration_hash and Catalog.clean(latest.visual_filter_blocks) != baseline:
		return "Filters changed on disk. Reload before editing."
	latest.visual_filter_blocks = Catalog.clean(blocks)
	var published := {}
	var error := Registration.save_resource(latest, path, revision, null, published)
	if error == OK:
		game.visual_filter_blocks = latest.visual_filter_blocks
		registration_hash = published.hash
		baseline = Catalog.clean(blocks)
		cached_blocks = baseline
		return ""
	return "Unable to save filters. %s" % error_string(error)

func field_row(parent: Control, title: String, control: Control) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", px(12))
	parent.add_child(row)
	var caption := label_at(row, title)
	caption.custom_minimum_size.x = px(132)
	row.add_child(control)

func number_field(title: String, value: float, low: float, high: float, step_size: float, suffix: String) -> SpinBox:
	var field := SpinBox.new()
	field.accessibility_name = title
	field.update_on_text_changed = true
	field.min_value = low
	field.max_value = high
	field.step = step_size
	field.suffix = suffix
	field.value = value
	field.custom_minimum_size.x = px(144)
	return field

func label_at(parent: Control, title: String) -> Label:
	var caption := Label.new()
	caption.text = title
	parent.add_child(caption)
	return caption

func button_at(parent: Control, title: String, action: Callable, font_size := 0) -> Button:
	var button := Button.new()
	button.text = title
	button.custom_minimum_size.y = px(28)
	if font_size > 0:
		button.add_theme_font_size_override("font_size", px(font_size))
	if action.is_valid():
		button.pressed.connect(action)
	parent.add_child(button)
	return button

func heading_at(parent: Control, caption: String, font_size := 19) -> Label:
	var title := label_at(parent, caption)
	title.add_theme_font_override("font", get_theme_font("bold", "EditorFonts"))
	title.add_theme_font_size_override("font_size", px(font_size))
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return title

func card(parent: Control, padding: int) -> PanelContainer:
	var panel := PanelContainer.new()
	var ink := get_theme_color("font_color", "Label")
	panel.add_theme_stylebox_override("panel", surface(editor_base().lerp(ink, 0.035), ink, 8, padding))
	parent.add_child(panel)
	return panel

func surface(fill: Color, border: Color, radius: int, padding: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = fill.lerp(border, 0.18)
	style.set_border_width_all(px(1))
	style.set_corner_radius_all(px(radius))
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		style.set_content_margin(side, px(padding))
	return style

func style_primary(button: Button) -> void:
	var accent := editor_accent()
	button.add_theme_stylebox_override("normal", surface(editor_base().lerp(accent, 0.19), accent, 5, 8))
	button.add_theme_stylebox_override("hover", surface(editor_base().lerp(accent, 0.27), accent, 5, 8))

func editor_base() -> Color:
	return get_theme_color("base_color", "Editor") if has_theme_color("base_color", "Editor") else Color("#272727")

func editor_accent() -> Color:
	return get_theme_color("accent_color", "Editor") if has_theme_color("accent_color", "Editor") else Color("#559eff")

func px(value: int) -> int:
	return roundi(value * scale_factor)
