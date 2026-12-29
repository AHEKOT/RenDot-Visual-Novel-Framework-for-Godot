@tool
extends "connector_page.gd"
const Backgrounds = preload("background_library.gd")
const Generator = preload("background_generation.gd")
const Styles = preload("background_styles.gd")
const WorldsPage = preload("background_3d_page.gd")
const TIMES := ["Unchanged", "Day", "Morning", "Evening", "Night", "Dawn", "Sunset", "Midnight"]

var store := Backgrounds.new()
var activity := ""
var working: bool:
	get: return not activity.is_empty()
var chosen := ""
var active := ""
var initialized := false
var variants := {}
var variant_buttons := {}
var remove_buttons: Array[Button] = []
var drafts := {}
var preview_cache := {}
var image_tasks := {}
var image_requests := {}

var mode := TabBar.new()
var world_page: WorldsPage
var scroll: ScrollContainer
var split := BoxContainer.new()
var header := BoxContainer.new()
var review := BoxContainer.new()
var caption: Label
var selector: OptionButton
var new_button: Button
var name_field: LineEdit
var load_button: Button
var viewer := Viewer.new()
var destination: Label
var accept: Button
var accept_all: Button
var discard: Button
var show_base: Button
var feedback: Label
var tiles := GridContainer.new()
var add_button: Button
var editor: VBoxContainer
var variant_name: LineEdit
var time: OptionButton
var weather: LineEdit
var details: TextEdit
var base_controls: VBoxContainer
var variant_controls: VBoxContainer
var variant_heading: Label
var variant_time: OptionButton
var variant_weather: LineEdit
var variant_details: TextEdit
var location: OptionButton
var description: TextEdit
var composition := {}
var styles := Styles.new()
var run: Button

func _ready() -> void:
	set_process(false)
	build_mode_selector()
	var content := scroll_column(self)
	# Breakpoints follow the viewport even when the previous row was wider.
	scroll = content.get_parent() as ScrollContainer
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	content.add_child(split)
	split.add_theme_constant_override("separation", px(12))
	var stage := card(split)
	stage.get_parent().size_flags_stretch_ratio = 1.75
	stage.get_parent().size_flags_vertical = SIZE_SHRINK_BEGIN
	build_stage(stage)
	build_scene(column(split))
	content.resized.connect(resize_layout)
	resized.connect(resize_layout)
	viewer.resized.connect(resize_preview)
	tiles.resized.connect(resize_tiles)
	visibility_changed.connect(func():
		if not is_visible_in_tree(): close_editor())
	resize_layout()

func build_mode_selector() -> void:
	var track := PanelContainer.new()
	track.size_flags_horizontal = SIZE_SHRINK_CENTER
	track.add_theme_stylebox_override("panel", host.surface(host.surface_color.darkened(0.28), 10, 3))
	add_child(track)
	track.add_child(mode)
	mode.clip_tabs = false
	mode.add_theme_constant_override("h_separation", px(8))
	mode.add_theme_constant_override("icon_max_width", px(16))
	mode.add_theme_font_size_override("font_size", px(14))
	mode.add_theme_color_override("font_selected_color", host.accent)
	mode.add_theme_color_override("font_unselected_color", host.foreground)
	for state in ["selected", "unselected", "hovered", "disabled"]:
		var style := StyleBoxFlat.new()
		style.bg_color = Color(host.accent, 0.21 if state == "selected" else 0.09 if state == "hovered" else 0.0)
		style.set_corner_radius_all(px(7))
		for side in [SIDE_LEFT, SIDE_RIGHT]: style.set_content_margin(side, px(34))
		for side in [SIDE_TOP, SIDE_BOTTOM]: style.set_content_margin(side, px(7))
		mode.add_theme_stylebox_override("tab_" + state, style)
	for icon in ["Image", "BoxMesh"]:
		var texture := get_theme_icon(icon, "EditorIcons") if has_theme_icon(icon, "EditorIcons") else null
		mode.add_tab("2D" if icon == "Image" else "3D", texture)
	mode.tab_changed.connect(change_mode)

func field(parent: Control, placeholder: String, limit := 80) -> LineEdit:
	var edit := LineEdit.new()
	edit.placeholder_text = placeholder
	edit.accessibility_name = placeholder
	edit.max_length = limit
	edit.size_flags_horizontal = SIZE_EXPAND_FILL
	edit.add_theme_font_size_override("font_size", px(13))
	parent.add_child(edit)
	return edit

func multiline(parent: Control, title: String, height: int) -> TextEdit:
	text(parent, title, 13, false, true)
	var edit := TextEdit.new()
	edit.accessibility_name = title
	edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	edit.custom_minimum_size.y = px(height)
	edit.add_theme_font_size_override("font_size", px(13))
	parent.add_child(edit)
	return edit

func build_stage(stage: VBoxContainer) -> void:
	stage.add_child(header)
	header.add_theme_constant_override("separation", px(8))
	var title := row(header)
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	caption = text(title, "Background", 16, true)
	caption.autowrap_mode = TextServer.AUTOWRAP_OFF
	caption.size_flags_horizontal = SIZE_SHRINK_BEGIN
	selector = picker(title, "Background", [], select_background)
	new_button = action(title, "New Background", new_background)
	var inputs := row(header)
	inputs.size_flags_horizontal = SIZE_EXPAND_FILL
	name_field = field(inputs, "Background name")
	name_field.text_changed.connect(func(_value): message(""); update_actions())
	load_button = action(inputs, "Load Image…", choose_file)
	stage.add_child(viewer)
	stage.add_child(review)
	review.add_theme_constant_override("separation", px(8))
	destination = text(review, "", 13, false, true)
	var buttons := row(review)
	accept = action(buttons, "Accept", toggle_accept, true)
	discard = action(buttons, "Discard Result", discard_result)
	feedback = text(stage, "")
	feedback.hide()
	host.divider(stage)
	var bar := HFlowContainer.new()
	stage.add_child(bar)
	var title_label := text(bar, "Variants", 16, true)
	title_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	show_base = action(bar, "Show Base", preview.bind(""))
	accept_all = action(bar, "Accept All Ready", accept_ready)
	add_button = action(bar, "Add Variant", open_editor)
	tiles.add_theme_constant_override("h_separation", px(8))
	tiles.add_theme_constant_override("v_separation", px(8))
	stage.add_child(tiles)
	build_variant_editor(stage)

func build_variant_editor(stage: VBoxContainer) -> void:
	editor = column(stage)
	editor.hide()
	text(editor, "New Variant", 15, true)
	var pair := row(editor)
	var names := column(pair)
	text(names, "Name", 13, false, true)
	variant_name = field(names, "Rainy afternoon", 40)
	var times := column(pair)
	text(times, "Time of day", 13, false, true)
	time = picker(times, "Time of day", TIMES, func(index):
		if variant_name.text.is_empty() or variant_name.text in TIMES:
			variant_name.text = TIMES[index] if index > 0 else "")
	text(editor, "Weather", 13, false, true)
	weather = field(editor, "Light rain")
	details = multiline(editor, "Additional details", 62)
	var actions := row(editor)
	actions.alignment = BoxContainer.ALIGNMENT_END
	action(actions, "Cancel", preview.bind(""))
	action(actions, "Add Variant", add_variant, true)

func build_scene(side: VBoxContainer) -> void:
	base_controls = column(side)
	var scene := card(base_controls)
	var heading := row(scene)
	text(heading, "Scene", 16, true)
	location = picker(heading, "Scene type", ["Exterior", "Interior"], Callable())
	description = multiline(scene, "Scene description", 92)
	description.text_changed.connect(update_actions)
	var fold := FoldableContainer.new()
	fold.title = "Composition and negative prompt"
	fold.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	fold.add_theme_font_size_override("font_size", px(13))
	fold.folded = true
	scene.add_child(fold)
	var fields := column(fold)
	var regions := GridContainer.new()
	fields.add_child(regions)
	regions.add_theme_constant_override("h_separation", px(8))
	regions.add_theme_constant_override("v_separation", px(8))
	for key: String in ["front", "back", "left", "right"]:
		composition[key] = multiline(column(regions), key.capitalize(), 94)
	regions.resized.connect(func(): regions.columns = 2 if regions.size.x >= px(384) else 1)
	composition.negative = field(fields, "Negative prompt", 0)
	var style := card(base_controls)
	text(style, "Style", 16, true)
	style.add_child(styles)
	styles.setup(self)
	variant_controls = column(side)
	var controls := card(variant_controls)
	variant_heading = text(controls, "", 16, true)
	text(controls, "Time of day", 13, false, true)
	variant_time = picker(controls, "Time of day", TIMES, func(_index): save_variant())
	variant_weather = field(controls, "Weather")
	variant_weather.text_changed.connect(func(_value): save_variant())
	variant_details = multiline(controls, "Additional details", 120)
	variant_details.text_changed.connect(save_variant)
	variant_controls.hide()
	run = action(side, "Generate", generate, true)
	run.clip_text = true
	run.custom_minimum_size.y = px(38)
	side.minimum_size_changed.connect(fit_styles.bind(side))
	resized.connect(fit_styles.bind(side))

func fit_styles(side: VBoxContainer) -> void:
	if not base_controls.visible: return
	var other := side.get_combined_minimum_size().y - styles.grid.custom_minimum_size.y
	var available := float(px(292)) if split.vertical else size.y - other
	styles.grid.custom_minimum_size.y = clampf(available, px(155), px(292))

func resize_layout() -> void:
	var width := size.x - px(14)
	split.vertical = width < px(840)
	var left := width if split.vertical else width * 0.63
	header.vertical = left < px(740 if chosen.is_empty() else 550)
	caption.visible = left >= px(460)
	review.vertical = left < px(485)
	resize_preview()
	resize_tiles()

func resize_preview() -> void:
	var aspect := 9.0 / 16.0
	if store.game != null: aspect = store.game.design_size.y / store.game.design_size.x
	viewer.custom_minimum_size.y = clampf(viewer.size.x * aspect, px(150), maxf(px(245), size.y - px(302)))

func resize_tiles() -> void:
	tiles.columns = clampi(floori((tiles.size.x + px(8)) / px(132)), 1, 4)

func message(value: String) -> void:
	feedback.text = value
	feedback.visible = not value.is_empty()

func base_name() -> String:
	return chosen if not chosen.is_empty() else name_field.text.strip_edges().to_lower()

func current_id() -> String:
	return Backgrounds.full_name(base_name(), active)

func in_3d() -> bool:
	return mode.current_tab == 1

func change_mode(_index: int) -> void:
	scroll.visible = not in_3d()
	if in_3d() and not world_page:
		world_page = WorldsPage.new()
		world_page.setup(host, library)
		world_page.size_flags_vertical = SIZE_EXPAND_FILL
		add_child(world_page)
	if world_page: world_page.visible = in_3d()
	if in_3d() or store.game != library.game: refresh()
	host.update_import_button()

func refresh() -> void:
	if in_3d():
		world_page.refresh()
		return
	if working: return
	styles.load_catalog()
	if library.game != store.game:
		drafts.clear()
		preview_cache.clear()
		initialized = false
		message("")
	store.scan(library.game, true)
	var groups := store.groups()
	if not initialized or (not chosen.is_empty() and not groups.has(chosen)):
		chosen = "" if groups.is_empty() else groups.keys()[0]
		restore_form()
		initialized = true
	else: sync_variants()
	fill_selector()
	resize_preview()
	rebuild_tiles()
	preview(active)
	if store.root.is_empty(): message("Register a game with an asset folder.")

func fill_selector() -> void:
	selector.clear()
	for base: String in store.groups():
		selector.add_item(base)
		if base == chosen: selector.select(selector.item_count - 1)
	if chosen.is_empty():
		selector.select(-1)
		selector.text = "Select…"
	selector.visible = selector.item_count > 0
	name_field.visible = chosen.is_empty()
	name_field.get_parent().size_flags_horizontal = SIZE_EXPAND_FILL if chosen.is_empty() else SIZE_SHRINK_END
	resize_layout()

func new_background() -> void:
	switch_background("")
	name_field.grab_focus()

func select_background(index: int) -> void:
	switch_background(selector.get_item_text(index))

func switch_background(base: String) -> void:
	if not chosen.is_empty(): save_form()
	chosen = base
	restore_form()
	fill_selector()
	rebuild_tiles()
	message("")
	preview("")
	scroll.scroll_vertical = 0

func save_form() -> void:
	var fields := {"description": description.text, "location": location.selected, "variants": variants.duplicate(true),
		"style": styles.selected, "custom": styles.custom.button_pressed, "prompt": styles.prompt.text}
	for key in composition: fields[key] = composition[key].text
	drafts[chosen] = fields

func restore_form() -> void:
	active = ""
	close_editor()
	var data: Dictionary = drafts.get(chosen, {})
	name_field.clear()
	description.text = data.get("description", "")
	location.select(data.get("location", 0))
	for key in composition: composition[key].text = data.get(key, "")
	styles.search.clear()
	styles.selected = data.get("style", styles.styles.keys()[0])
	styles.prompt.text = data.get("prompt", "")
	styles.filter("")
	styles.select_style("" if data.get("custom", false) else styles.selected)
	variants = data.get("variants", {}).duplicate(true)
	sync_variants()

static func default_variant(tag: String) -> Dictionary:
	var known := tag.capitalize() in TIMES
	return {"time": tag.capitalize() if known else "", "weather": "", "details": "" if known else tag.replace("_", " ")}

func sync_variants() -> void:
	var tags: Array = store.groups().get(chosen, [])
	for tag in variants.keys():
		if tag not in tags and variants[tag].get("in_game", false): variants.erase(tag)
	for tag: String in tags:
		if not variants.has(tag): variants[tag] = default_variant(tag)
		variants[tag].in_game = store.files.has(Backgrounds.full_name(chosen, tag))

func open_editor() -> void:
	preview("")
	editor.show()
	variant_name.grab_focus()
	update_actions()

func close_editor() -> void:
	editor.hide()
	variant_name.clear()
	weather.clear()
	details.clear()
	time.select(0)

func add_variant() -> void:
	if working or not editor.visible: return
	var tag := "_".join(variant_name.text.strip_edges().to_lower().split(" ", false))
	if not tag.is_valid_ascii_identifier() or variants.has(tag):
		message("Enter a unique variant name using letters, numbers, spaces or underscores.")
		return
	variants[tag] = {"time": TIMES[time.selected] if time.selected > 0 else "",
		"weather": weather.text.strip_edges(), "details": details.text.strip_edges()}
	rebuild_tiles()
	preview(tag if not store.preview_path(chosen).is_empty() else "")

func save_variant() -> void:
	if active.is_empty() or not variants.has(active): return
	variants[active].time = TIMES[variant_time.selected] if variant_time.selected > 0 else ""
	variants[active].weather = variant_weather.text.strip_edges()
	variants[active].details = variant_details.text.strip_edges()

func remove_variant(tag: String) -> void:
	if working: return
	var id := Backgrounds.full_name(chosen, tag)
	if store.files.has(id): return
	store.pending.erase(id)
	variants.erase(tag)
	if not chosen.is_empty() and not store.groups().has(chosen):
		name_field.text = chosen
		chosen = ""
	fill_selector()
	rebuild_tiles()
	message("")
	preview("" if tag == active else active)

static func decode_preview(path: String, limit: int, output: Dictionary) -> void:
	var image := Batch.read_source_image(path)
	if not image: return
	var longest := maxi(image.get_width(), image.get_height())
	if longest > limit:
		var size := (Vector2(image.get_size()) * (float(limit) / longest)).round()
		image.resize(maxi(1, int(size.x)), maxi(1, int(size.y)), Image.INTERPOLATE_BILINEAR)
	# Avoid expensive RGB texture sampling in the compatibility renderer.
	image.convert(Image.FORMAT_RGBA8)
	output.image = image

func show_texture(target: Control, texture: ImageTexture) -> void:
	if target == viewer:
		viewer.texture = texture
		viewer.queue_redraw()
	else:
		target.icon = texture

func request_image(target: Control, path: String) -> void:
	image_requests.erase(target)
	if target == viewer:
		viewer.path = path
		viewer.camera_frame = true
	if path.is_empty():
		show_texture(target, null)
		return
	var key := [path, 1920 if target == viewer else 256, FileAccess.get_modified_time(path)]
	if preview_cache.has(key):
		var texture: ImageTexture = preview_cache[key]
		preview_cache.erase(key)
		preview_cache[key] = texture
		show_texture(target, texture)
		return
	show_texture(target, null)
	image_requests[target] = key
	set_process(true)

func _process(_delta: float) -> void:
	for key in image_tasks.keys():
		var job: Dictionary = image_tasks[key]
		if not WorkerThreadPool.is_task_completed(job.task): continue
		WorkerThreadPool.wait_for_task_completion(job.task)
		image_tasks.erase(key)
		# Only upload images that still belong to a visible choice.
		var texture: ImageTexture
		for target in image_requests.keys():
			if image_requests[target] != key: continue
			if not texture and job.output.has("image"):
				texture = ImageTexture.create_from_image(job.output.image)
				preview_cache[key] = texture
				if preview_cache.size() > 6: preview_cache.erase(preview_cache.keys()[0])
			show_texture(target, texture)
			image_requests.erase(target)
	# Prioritize the selected image and bound concurrent full-size decodes.
	var queue := image_requests.values()
	if image_requests.has(viewer): queue.push_front(image_requests[viewer])
	for key in queue:
		if image_tasks.size() >= 2: break
		if image_tasks.has(key): continue
		var output := {}
		var task := WorkerThreadPool.add_task(decode_preview.bind(key[0], key[1], output), false, "Background preview")
		image_tasks[key] = {"task": task, "output": output}
	set_process(not image_tasks.is_empty())

func _exit_tree() -> void:
	for job: Dictionary in image_tasks.values(): WorkerThreadPool.wait_for_task_completion(job.task)
	image_tasks.clear()

func rebuild_tiles() -> void:
	for button in variant_buttons.values(): image_requests.erase(button)
	clear(tiles)
	variant_buttons.clear()
	remove_buttons.clear()
	tiles.visible = not variants.is_empty()
	for tag: String in variants:
		var id := Backgrounds.full_name(chosen, tag)
		var tile := column(tiles)
		var path := store.preview_path(id)
		var label := tag.capitalize() + (" ✓" if store.pending.get(id, {}).get("accepted", false) else "")
		var line := row(tile)
		var button := action(line if path.is_empty() else tile, label if path.is_empty() else "", preview.bind(tag))
		variant_buttons[tag] = button
		button.toggle_mode = true
		button.set_pressed_no_signal(tag == active)
		button.accessibility_name = "Preview " + tag
		button.clip_text = true
		button.tooltip_text = tag.capitalize()
		button.size_flags_horizontal = SIZE_EXPAND_FILL
		if not path.is_empty():
			tile.move_child(button, 0)
			request_image(button, path)
			button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
			button.expand_icon = true
			button.custom_minimum_size.y = px(78)
			var title := text(line, label)
			title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		if not store.files.has(id):
			var remove := action(line, "×", remove_variant.bind(tag))
			remove.tooltip_text = "Remove " + tag.capitalize()
			remove.accessibility_name = remove.tooltip_text
			remove.custom_minimum_size.x = px(30)
			remove_buttons.append(remove)
	resize_tiles()

func preview(tag: String) -> void:
	close_editor()
	if not working: message("")
	active = tag if variants.has(tag) else ""
	for key in variant_buttons: variant_buttons[key].set_pressed_no_signal(key == active)
	base_controls.visible = active.is_empty()
	variant_controls.visible = not active.is_empty()
	if not active.is_empty():
		var data: Dictionary = variants[active]
		variant_heading.text = active.capitalize()
		variant_time.select(maxi(0, TIMES.find(data.time)))
		variant_weather.text = data.weather
		variant_details.text = data.details
	var path := store.preview_path(current_id()) if not chosen.is_empty() else ""
	if path.is_empty() and not chosen.is_empty(): path = store.preview_path(chosen)
	request_image(viewer, path)
	update_actions()

func generation_tags() -> Array:
	if not active.is_empty(): return [active]
	return [""] + variants.keys()

func generation_variants() -> Dictionary:
	var result := {}
	for tag: String in generation_tags():
		if tag.is_empty(): continue
		var data: Dictionary = variants[tag].duplicate()
		if data.time.is_empty() and data.weather.is_empty() and data.details.is_empty():
			data.details = tag.replace("_", " ")
		result[tag] = data
	return result

func update_actions() -> void:
	if not is_instance_valid(run): return
	mode.set_tab_disabled(1, working)
	var id := current_id()
	var base := base_name()
	var ready := not chosen.is_empty() and store.pending.has(id)
	var known := not chosen.is_empty() and store.files.has(id)
	var path := store.target(base, active) if not base.is_empty() else store.root
	if store.game != null: path = path.trim_prefix(store.game.resource_path.get_base_dir() + "/")
	destination.text = path
	selector.disabled = working
	new_button.disabled = working or chosen.is_empty()
	add_button.visible = not editor.visible
	add_button.disabled = working
	show_base.visible = not active.is_empty()
	for remove in remove_buttons: remove.disabled = working
	name_field.editable = not working
	load_button.disabled = working or store.root.is_empty()
	accept.text = "Accepted" if ready and store.pending[id].accepted else ("In game" if known and not ready else "Accept")
	accept.disabled = working or not ready
	discard.visible = ready
	discard.disabled = working
	var count := 0
	for entry: Dictionary in store.pending.values():
		if entry.base == chosen and not entry.accepted: count += 1
	accept_all.visible = count > 1
	accept_all.text = "Accept All Ready (%d)" % count
	accept_all.disabled = working
	var count_to_generate := generation_tags().size()
	run.text = "Regenerate" if ready or known else "Generate"
	if not active.is_empty(): run.text += " " + active.capitalize()
	elif count_to_generate > 1: run.text += " (%d)" % count_to_generate
	run.tooltip_text = run.text
	if working: run.text = activity
	run.disabled = host.busy() or editor.visible or store.root.is_empty() or base.is_empty()
	if active.is_empty(): run.disabled = run.disabled or description.text.strip_edges().is_empty()
	else: run.disabled = run.disabled or chosen.is_empty() or store.preview_path(chosen).is_empty()
	host.update_import_button()

func toggle_accept() -> void:
	var entry: Dictionary = store.pending[current_id()]
	entry.accepted = not entry.accepted
	rebuild_tiles()
	update_actions()

func accept_ready() -> void:
	for entry: Dictionary in store.pending.values():
		if entry.base == chosen: entry.accepted = true
	rebuild_tiles()
	update_actions()

func discard_result() -> void:
	store.pending.erase(current_id())
	if not store.groups().has(chosen):
		name_field.text = chosen
		chosen = ""
	fill_selector()
	rebuild_tiles()
	message("")
	preview(active)

func choose_file() -> void:
	var dialog := FileDialog.new()
	dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.filters = PackedStringArray(["*.png,*.jpg,*.jpeg,*.webp ; Images"])
	add_child(dialog)
	dialog.file_selected.connect(load_image)
	dialog.visibility_changed.connect(func():
		if not dialog.visible: dialog.queue_free())
	dialog.popup_centered_ratio(0.7)

func load_image(path: String) -> void:
	if working: return
	if base_name().is_empty(): name_field.text = path.get_file().get_basename().to_snake_case()
	var plan := store.plan(base_name(), [active], not chosen.is_empty())
	if plan.has("error"): message(plan.error); return
	var image := Batch.read_source_image(path)
	if image == null: message("Cannot read " + path.get_file()); return
	stage(plan.entries, {active: image})

func stage(entries: Dictionary, images: Dictionary) -> String:
	var issue := store.stage(entries, images)
	message(issue)
	if not issue.is_empty(): return issue
	if chosen.is_empty():
		chosen = base_name()
		drafts.erase("")
	fill_selector()
	rebuild_tiles()
	preview(entries.keys()[0])
	return ""

func set_activity(value: String) -> void:
	activity = value
	if working: message(value)
	host.update_actions()
	host.update_import_button()

func scene_fields() -> Dictionary:
	var scene := {"description": description.text.strip_edges(), "location": location.get_item_text(location.selected), "style": styles.value()}
	for key in composition: scene[key] = composition[key].text.strip_edges()
	return scene

func generation_request() -> Dictionary:
	if run.disabled or in_3d() or host.busy(): return {"error":"Finish the 2D scene or wait for the active operation."}
	var base := base_name()
	var source := store.preview_path(chosen) if not active.is_empty() else ""
	if not active.is_empty() and source.is_empty(): return {"error":"Choose an existing base image."}
	var plan := store.plan(base, generation_tags(), not chosen.is_empty())
	if plan.has("error"): return plan
	return {"base":base, "entries":plan.entries, "variants":generation_variants(), "scene":scene_fields(),
		"source":source, "model":batch.default_model_name,
		"megapixels":host.resolution.value, "design":Vector2i(store.game.design_size), "address":host.client.address}

func generate() -> void:
	if run.disabled: return
	var request := generation_request()
	if request.has("error"): message(request.error); return
	await generate_request(request)

func generation_client() -> Generator.Client:
	return Generator.Client.new()

func generate_request(request: Dictionary) -> Dictionary:
	var source: Image
	if not request.source.is_empty():
		source = Batch.read_source_image(request.source)
		if source == null:
			message("Cannot read the base image.")
			return {"error":feedback.text}
	var client := generation_client()
	client.address = request.address
	add_child(client)
	var game := store.game
	set_activity("Generating…")
	var result := await Generator.generate(client, request.model, request.megapixels, request.design,
		request.scene, request.variants, source, func(tag): message("Generating " + Backgrounds.full_name(request.base, tag) + "…"))
	client.queue_free()
	set_activity("")
	if library.game != game or store.game != game:
		refresh()
		return {"error":"The active game changed during generation."}
	if result.has("error"): message(result.error); return result
	var issue := stage(request.entries, result.images)
	if not issue.is_empty(): return {"error":issue}
	return {"ids":request.entries.keys().map(func(tag): return Backgrounds.full_name(request.base, tag))}

func import_accepted(only_ids := []) -> Dictionary:
	if in_3d() or host.busy() or store.accepted_ids().is_empty() or store.game != library.game:
		return {"error":"Select accepted backgrounds in the active game."}
	set_activity("Importing backgrounds…")
	await get_tree().process_frame
	if store.game != library.game:
		set_activity("")
		refresh()
		return {"error":"The active game changed during import."}
	var result := store.import_accepted(only_ids)
	preview_cache.clear()
	if not result.has("error") and Engine.is_editor_hint():
		var filesystem := EditorInterface.get_resource_filesystem()
		while filesystem.is_scanning() or filesystem.is_importing(): await get_tree().process_frame
		# Let the editor schedule changed and new textures in the same scan.
		filesystem.scan()
		while filesystem.is_scanning() or filesystem.is_importing(): await get_tree().process_frame
	set_activity("")
	refresh()
	if result.has("error"): message(result.error)
	else:
		var count: int = result.added.size() + result.replaced.size()
		message("Imported 1 background." if count == 1 else "Imported %d backgrounds." % count)
	return result
