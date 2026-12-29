@tool
extends MarginContainer
## Editor and MCP share one ComfyUI connection, batch and review workspace.
const Client = preload("res://addons/rendot/extensions/vnccs_sprites/comfy_client.gd")
const Batch = preload("res://addons/rendot/extensions/vnccs_sprites/batch.gd")
const Simple = preload("res://addons/rendot/extensions/vnccs_sprites/simple_prompt.gd")
const Library = preload("sprite_library.gd")
const Characters = preload("character_page.gd")
const Sprites = preload("sprite_page.gd")
const Backgrounds = preload("background_page.gd")
const Scenes = preload("scene_page.gd")
enum Tab { SETTINGS, CHARACTERS, SPRITES, SIDES, BACKGROUNDS, SCENES, UPSCALE }
const PackageManager = preload("res://addons/rendot/extensions/vnccs_sprites/package_manager.gd")
const UpscaleDialog = preload("res://addons/rendot/extensions/vnccs_sprites/upscale_dialog.gd")
const ADDRESS_KEY := "vnccs_comfyui_address"
const RESOLUTION_KEY := "vnccs_sprite_resolution"
const MODEL_KEY := "vnccs_sprite_model"

var scale_factor := 1.0
var client: Client
var batch: Batch
var tabs := TabBar.new()
var page_actions: HBoxContainer
var layout: VBoxContainer
var library := Library.new()
var characters := Characters.new()
var sprites := Sprites.new()
var sides: Sprites
var backgrounds: Backgrounds
var scenes: Scenes
var pages: Array[Control] = []
var import_button: Button
var notice: Label
var emotion_server := ""
var pending_batch := false
var upscale: UpscaleDialog
var address: LineEdit
var address_save: Button
var connection_check: Button
var package_status: Label
var package_action: Button
var package_summary := ""
var package_version := ""
var package_target := ""
var package_check_id := 0
var package_checking := false
var package_busy := false
var package_restarts := {}
var resolution: SpinBox
var generation_model: OptionButton
var batch_heading: Label
var batch_amount: Label
var batch_status: Label
var batch_details: Label
var progress_button: Button
var connector_layout: BoxContainer
var connection_card: PanelContainer
var foreground: Color
var surface_color: Color
var accent: Color

func _ready() -> void:
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	var settings := EditorInterface.get_editor_settings()
	client = Client.new()
	client.address = str(settings.get_project_metadata("rendot", ADDRESS_KEY, Client.DEFAULT_ADDRESS))
	if not Client.valid_address(client.address): client.address = Client.DEFAULT_ADDRESS
	add_child(client)
	batch = Batch.new()
	batch.checkpoint_path = "res://.godot/rendot-sprite-batch.json"
	batch.client = Client.new()
	batch.add_child(batch.client)
	add_child(batch)
	batch.changed.connect(batch_changed)
	batch.portrait_ready.connect(library.remember_portrait)
	foreground = get_theme_color("font_color", "Label")
	surface_color = get_theme_color("base_color", "Editor")
	accent = get_theme_color("accent_color", "Editor")
	layout = column(self, 12)
	var strip := PanelContainer.new()
	strip.add_theme_stylebox_override("panel", surface(surface_color.darkened(0.22), 5, 3))
	layout.add_child(strip)
	tabs.clip_tabs = true
	tabs.tab_sizing = TabBar.TAB_SIZING_EXPAND
	tabs.add_theme_font_size_override("font_size", px(13))
	tabs.add_theme_constant_override("h_separation", px(2))
	strip.add_child(tabs)
	for title in ["Settings", "Characters", "Sprites", "Sides", "Backgrounds", "Scenes", "Upscale"]: tabs.add_tab(title)
	for state in ["selected", "unselected", "hovered"]:
		var style := StyleBoxFlat.new()
		style.bg_color = surface_color.lerp(accent, 0.23 if state == "selected" else 0.09) if state != "unselected" else Color.TRANSPARENT
		style.set_corner_radius_all(px(3))
		if state == "selected":
			style.border_color = Color(accent, 0.35)
			style.set_border_width_all(px(1))
		for side in [SIDE_LEFT, SIDE_RIGHT]: style.set_content_margin(side, px(8))
		for side in [SIDE_TOP, SIDE_BOTTOM]: style.set_content_margin(side, px(7))
		tabs.add_theme_stylebox_override("tab_" + state, style)
	if page_actions == null:
		page_actions = HBoxContainer.new()
		layout.add_child(page_actions)
	import_button = button(page_actions, "Import Accepted", import_accepted)
	import_button.theme_type_variation = &"AccentButton"
	import_button.size_flags_vertical = SIZE_SHRINK_CENTER
	notice = label(layout, "", 13)
	notice.hide()
	upscale = UpscaleDialog.new()
	upscale.scale_factor = scale_factor
	upscale.working_changed.connect(update_actions)
	characters.setup(self, library)
	sprites.setup(self, library)
	sides = Sprites.new()
	sides.side_mode = true
	sides.setup(self, library)
	library.sides_indexed.connect(sides.sync_library)
	backgrounds = Backgrounds.new()
	backgrounds.setup(self, library)
	scenes = Scenes.new()
	scenes.setup(self, library)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	pages = [scroll, characters, sprites, sides, backgrounds, scenes, upscale]
	for i in pages.size():
		var page := pages[i]
		page.name = tabs.get_tab_title(i)
		page.size_flags_vertical = SIZE_EXPAND_FILL
		page.visible = i == 0
		layout.add_child(page)
	tabs.tab_changed.connect(show_page)
	connector_layout = BoxContainer.new()
	connector_layout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	connector_layout.add_theme_constant_override("separation", px(14))
	scroll.add_child(connector_layout)
	build_sprites(settings)
	build_connection()
	scroll.resized.connect(resize_layout.bind(scroll))
	resize_layout(scroll)
	visibility_changed.connect(refresh_visible)
	batch_changed()
	refresh_visible.call_deferred()

func build_sprites(settings: EditorSettings) -> void:
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", surface(surface_color.lerp(foreground, 0.035), 7, 16))
	connector_layout.add_child(card)
	var content := column(card, 14)
	var heading := column(content, 4)
	label(heading, "Generation", 16, true)
	label(heading, "Defaults for Sprites, Sides, Backgrounds and MCP batches.", 14, false, true)

	var batch_card := PanelContainer.new()
	batch_card.add_theme_stylebox_override("panel", surface(surface_color.darkened(0.08), 6, 16))
	content.add_child(batch_card)
	var generation_layout := column(batch_card, 16)
	var summary := column(generation_layout, 5)
	summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	batch_heading = label(summary, "Latest Sprite Batch", 13, true, true)
	var metrics := HBoxContainer.new()
	metrics.add_theme_constant_override("separation", px(10))
	summary.add_child(metrics)
	batch_amount = label(metrics, "", 34, true)
	batch_amount.autowrap_mode = TextServer.AUTOWRAP_OFF
	batch_status = label(metrics, "", 14, false, true)
	batch_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	batch_status.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	batch_details = label(summary, "", 12, false, true)

	divider(generation_layout)
	var defaults := column(generation_layout, 7)
	defaults.custom_minimum_size.x = px(200)
	defaults.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	label(defaults, "Default generation model", 12, false, true)
	generation_model = OptionButton.new()
	generation_model.fit_to_longest_item = false
	generation_model.clip_text = true
	generation_model.accessibility_name = "Default generation model"
	generation_model.custom_minimum_size.y = px(31)
	generation_model.add_theme_font_size_override("font_size", px(14))
	generation_model.get_popup().add_theme_font_size_override("font_size", px(14))
	defaults.add_child(generation_model)
	var saved_model := str(settings.get_project_metadata("rendot", MODEL_KEY, Simple.PREFERRED_QI2))
	batch.default_model_name = saved_model if Simple.MODELS.has(saved_model) else Simple.PREFERRED_QI2
	for model_name: String in Simple.MODELS:
		generation_model.add_item(Simple.MODELS[model_name])
		var option := generation_model.item_count - 1
		generation_model.set_item_metadata(option, model_name)
		if model_name == batch.default_model_name: generation_model.select(option)
	generation_model.item_selected.connect(func(option: int):
		batch.default_model_name = generation_model.get_item_metadata(option)
		settings.set_project_metadata("rendot", MODEL_KEY, batch.default_model_name))

	label(defaults, "Default generation resolution", 12, false, true)
	resolution = SpinBox.new()
	resolution.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	resolution.custom_minimum_size = Vector2(px(80), px(31))
	resolution.min_value = 1.0
	resolution.max_value = 4.0
	resolution.step = 0.1
	resolution.update_on_text_changed = true
	resolution.value = settings.get_project_metadata("rendot", RESOLUTION_KEY, 1.0)
	resolution.suffix = "MP"
	resolution.get_line_edit().accessibility_name = "Default generation resolution"
	defaults.add_child(resolution)
	resolution.value_changed.connect(func(value: float): settings.set_project_metadata("rendot", RESOLUTION_KEY, value))

	progress_button = button(content, "Review Batch in Sprites", open_batch)

func build_connection() -> void:
	connection_card = PanelContainer.new()
	connection_card.size_flags_horizontal = SIZE_EXPAND_FILL
	connection_card.add_theme_stylebox_override("panel", surface(surface_color.lerp(foreground, 0.035), 7, 16))
	connector_layout.add_child(connection_card)
	var content := column(connection_card, 15)
	content.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	label(content, "Connection", 16, true)

	var server := column(content, 6)
	label(server, "ComfyUI Address", 12, false, true)
	address = LineEdit.new()
	address.text = client.address
	address.placeholder_text = Client.DEFAULT_ADDRESS
	address.accessibility_name = "ComfyUI Address"
	address.custom_minimum_size.y = px(33)
	server.add_child(address)
	var actions := HFlowContainer.new()
	actions.add_theme_constant_override("h_separation", px(7))
	actions.add_theme_constant_override("v_separation", px(7))
	server.add_child(actions)
	address_save = button(actions, "Save Address", save_address)
	connection_check = button(actions, "Check Connection", refresh_package)
	address.text_changed.connect(func(_text): update_actions())
	address.text_submitted.connect(func(_text): save_address())

	divider(content)
	var package := column(content, 6)
	label(package, "VNCCS Version", 13, true)
	var version_row := HBoxContainer.new()
	version_row.add_theme_constant_override("separation", px(10))
	package.add_child(version_row)
	package_status = label(version_row, "", 13, false, true)
	package_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	package_status.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	package_action = button(version_row, "Install VNCCS", apply_package_change)
	package_action.size_flags_vertical = Control.SIZE_SHRINK_CENTER

func resize_layout(scroll: ScrollContainer) -> void:
	connector_layout.vertical = scroll.size.x < px(680)

func set_game(game: Resource) -> void:
	if not is_node_ready(): return
	var game_changed := library.game != game
	library.set_game(game)
	upscale.set_game(game)
	if tabs.current_tab == Tab.BACKGROUNDS and game_changed: backgrounds.refresh()
	if tabs.current_tab == Tab.SCENES and game_changed: show_page(Tab.SCENES)
	if batch.phase != "idle": return
	batch.restore(game, library.settings)
	if batch.phase == "paused" and batch.prompts_submitted: pending_batch = true

func refresh_visible() -> void:
	if not is_node_ready() or not is_visible_in_tree(): return
	if not package_checking: refresh_package()
	show_page(tabs.current_tab)

func show_page(index: int) -> void:
	for i in pages.size(): pages[i].visible = i == index
	update_import_button()
	notice.hide()
	if not is_visible_in_tree(): return
	if index == Tab.UPSCALE:
		upscale.open(client.address)
	elif index == Tab.BACKGROUNDS:
		backgrounds.refresh()
	elif index == Tab.SCENES:
		if not library.scanned: scan_story()
		scenes.refresh()
	elif index in [Tab.CHARACTERS, Tab.SPRITES, Tab.SIDES]:
		if not library.scanned: scan_story()
		if index == Tab.CHARACTERS:
			if not characters.working: characters.refresh()
		else:
			var page := sides if index == Tab.SIDES else sprites
			if pending_batch and page.side_mode == batch.is_side_batch(): focus_batch(page)
			page.refresh()
			if emotion_server != client.address: load_emotions()

func scan_story() -> void:
	var issue := library.scan()
	notice.text = issue
	notice.visible = not issue.is_empty()
	if not issue.is_empty(): return
	sprites.sync_library()

func load_emotions() -> void:
	var server := client.address
	emotion_server = server
	var result := await client.json("/vnccs/get_emotions")
	if client.address != server: return
	if not result.get("value") is Dictionary:
		emotion_server = ""
		return
	library.read_emotions(result.value)
	sprites.schedule_refresh()
	sides.schedule_refresh()

func open_batch() -> void:
	pending_batch = true
	open_sprites(Tab.SIDES if batch.is_side_batch() else Tab.SPRITES)

func open_sprites(tab := Tab.SPRITES) -> void:
	if get_parent() is TabContainer:
		get_parent().current_tab = get_parent().get_tab_idx_from_control(self)
	if tabs.current_tab == tab: show_page(tab)
	else: tabs.current_tab = tab

func focus_batch(page: Sprites) -> void:
	pending_batch = false
	if batch.rows.is_empty(): return
	var ids := batch.rows.keys()
	if ids.any(func(id): return not page.entries.has(id) or not page.entries[id].file.is_empty() and batch.rows[id].status != "saved"): scan_story()
	page.search.clear()
	page.outfit.select(0)
	page.state.select(0)
	page.reset_filter()
	for id in ids:
		if page.entries.has(id): page.selected[id] = true
	if page.selected.has(batch.latest_sprite): page.focus_id(batch.latest_sprite)
	elif not page.selected.is_empty(): page.focus_id(page.order()[0])

func accepted_ids() -> Array:
	var names := []
	for row: Dictionary in batch.rows.values() + batch.review.values():
		if tabs.current_tab in [Tab.SPRITES, Tab.SIDES] and row.entry.get("side", false) != (tabs.current_tab == Tab.SIDES): continue
		if row.get("accepted", false) and Batch.can_save(row): names.append(row.entry.name)
	return names

func import_accepted() -> void:
	if batch.importing or batch.cancelling or backgrounds.working or scenes.working: return
	if tabs.current_tab == Tab.SCENES:
		await scenes.import_accepted()
		return
	if tabs.current_tab == Tab.BACKGROUNDS:
		await backgrounds.import_accepted()
		return
	var ids := accepted_ids()
	if ids.is_empty(): return
	await import_sprites(ids, sides if tabs.current_tab == Tab.SIDES else sprites)

func import_sprites(ids: Array, progress: Sprites) -> void:
	notice.hide()
	progress.progress_panel.reparent(layout, false)
	var renamed := await library.import_accepted(batch, ids, progress.report_import)
	ids = ids.map(func(id): return renamed[id].id if renamed.has(id) else id)
	progress.import_progress.clear()
	progress.progress_panel.reparent(progress, false)
	for id in ids:
		var row := batch.result_for(id)
		var page := sides if row.entry.get("side", false) else sprites
		if row.status == "saved" and page.entries.has(id):
			page.entries[id].file = row.saved_preview
			page.entries[id].story.existing[id] = row.saved_preview
			# Reuse the reviewed thumbnail instead of decoding a page of full-size imports.
			var thumb: Dictionary = page.thumbnails.get(id, {})
			if thumb.get("key") == row.output and thumb.has("texture"):
				thumb.key = row.saved_preview
				thumb.modified = FileAccess.get_modified_time(row.saved_preview)
			else: page.thumbnails.erase(id)
			if page.viewer.path == row.saved_preview: page.viewer.load_sprite("")
	if not renamed.is_empty(): sprites.follow_import(renamed)
	var failed := ids.filter(func(id): return batch.result_for(id).status != "saved")
	notice.text = "Imported %d sprites." % ids.size() if failed.is_empty() else batch.result_for(failed[0]).error
	notice.show()
	progress.update_activity()
	sprites.schedule_refresh()
	sides.schedule_refresh()

func busy() -> bool:
	if is_instance_valid(scenes) and scenes.working: return true
	if is_instance_valid(backgrounds) and backgrounds.working: return true
	return batch.importing or not library.pose_progress.is_empty() or batch.phase in ["preparing", "running", "pausing"] or (batch.phase == "paused" and batch.prompts_submitted) or package_busy or upscale.working or characters.working

func save_address() -> void:
	if address_save.disabled: return
	var value := address.text.strip_edges().trim_suffix("/")
	if not Client.valid_address(value):
		show_package_status("Enter a ComfyUI address beginning with http:// or https://.", true)
		return
	EditorInterface.get_editor_settings().set_project_metadata("rendot", ADDRESS_KEY, value)
	client.address = value
	characters.creator = false
	characters.catalog_address = ""
	library.read_emotions({})
	emotion_server = ""
	address.text = value
	refresh_package()

func refresh_package() -> void:
	if package_busy: return
	package_check_id += 1
	var request_id := package_check_id
	var server := client.address
	package_version = ""
	package_target = ""
	package_checking = false
	if package_restarts.has(server):
		package_summary = package_restarts[server].summary
		show_package_status()
		update_actions()
		return
	package_checking = true
	package_summary = "Checking ComfyUI connection…"
	show_package_status()
	update_actions()
	var transport := Client.new()
	transport.address = server
	add_child(transport)
	var info := await PackageManager.inspect(transport)
	transport.queue_free()
	if request_id != package_check_id: return
	package_checking = false
	package_version = info.get("version", "")
	var version := package_version
	var latest: String = info.get("latest", "")
	if info.has("error"):
		package_summary = ""
		show_package_status(info.error, true)
	elif info.get("missing", false):
		package_summary = "VNCCS installation required."
		package_target = "latest"
	elif info.get("duplicate", false):
		package_summary = "Multiple VNCCS installations detected." if version.is_empty() else "Installed %s · Multiple installations detected" % version
	elif info.get("unloaded", false):
		package_summary = "VNCCS is installed but not loaded." if version.is_empty() else "Installed %s · VNCCS not loaded" % version
	elif version.is_empty():
		package_summary = "Installed version unknown."
	elif not PackageManager.is_release(version) or latest.is_empty():
		package_summary = "Installed %s · Update check unavailable" % version
	elif PackageManager.newer(latest, version):
		package_summary = "Installed %s" % version
		package_target = latest
	else:
		package_summary = "Installed %s" % version
	if not info.has("error"):
		var details := PackedStringArray()
		if info.has("update_issue"): details.append(info.update_issue)
		if info.has("library_issue"): details.append(info.library_issue)
		show_package_status("\n".join(details))
	update_actions()

func apply_package_change() -> void:
	if package_action.disabled or not package_action.visible: return
	var server := client.address
	var restart: Dictionary = package_restarts.get(server, {})
	package_busy = true
	update_actions()
	if not restart.is_empty():
		show_package_status("Restarting ComfyUI and checking the installed version…")
		var result := await PackageManager.restart(client, restart.prefix, restart.target)
		package_busy = false
		if result.has("error"):
			show_package_status(result.error, true)
			update_actions()
			return
		package_restarts.erase(server)
		characters.creator = false
		characters.catalog_address = ""
		emotion_server = ""
		library.read_emotions({})
		refresh_package()
		return
	show_package_status("Installing VNCCS…" if package_target == "latest" else "Updating VNCCS to %s…" % package_target)
	var result := await PackageManager.install(client, package_target)
	package_busy = false
	if result.has("error"):
		show_package_status(result.error, true)
		if result.get("unconfirmed", false): package_target = ""
	else:
		package_summary = "VNCCS installed · Restart required" if package_target == "latest" else (
			"Installed %s\nRestart ComfyUI to finish updating to %s." % [package_version, package_target])
		package_restarts[server] = {"summary": package_summary, "target": package_target, "prefix": result.prefix}
		show_package_status()
	update_actions()

func show_package_status(detail := "", failed := false) -> void:
	package_status.text = detail if package_summary.is_empty() else package_summary
	if not detail.is_empty() and not package_summary.is_empty(): package_status.text += "\n" + detail
	var color := get_theme_color("error_color", "Editor") if failed else foreground.lerp(surface_color, 0.24)
	package_status.add_theme_color_override("font_color", color)

func update_import_button() -> void:
	var scenery := tabs.current_tab == Tab.BACKGROUNDS
	var cg := tabs.current_tab == Tab.SCENES
	import_button.visible = not (scenery and backgrounds.in_3d())
	var accepted := backgrounds.store.accepted_ids().size() if scenery else accepted_ids().size()
	if cg: accepted = scenes.store.accepted_ids().size()
	import_button.text = "Import Accepted (%d)" % accepted
	import_button.disabled = batch.importing or batch.cancelling or accepted == 0 or backgrounds.working or scenes.working or ((scenery or cg) and busy())

func batch_changed() -> void:
	update_actions()
	update_import_button()
	progress_button.text = "Review Batch in Sides" if batch.is_side_batch() else "Review Batch in Sprites"
	batch_heading.text = "Latest Sprite Batch" if batch.phase in ["idle", "finished"] else "Current Sprite Batch"
	batch_amount.hide()
	batch_details.visible = batch.phase != "idle"
	if batch.phase == "idle":
		batch_status.text = "No sprite batch yet."
		return
	var generated := 0
	var total := 0
	var ready := 0
	var added := 0
	var problems := 0
	for row: Dictionary in batch.rows.values():
		if row.status != "blocked": total += 1
		if row.get("image") != null or row.status == "saved": generated += 1
		if row.status == "ready": ready += 1
		if row.status == "saved": added += 1
		if not row.error.is_empty(): problems += 1
	var detail: String = {
		"preparing": "Waiting for prompts",
		"running": "Generating · %d of %d" % [generated, total],
		"pausing": "Stopping · %d of %d" % [generated, total],
		"paused": "Paused · %d of %d" % [generated, total],
		"finished": "Finished",
	}.get(batch.phase, "")
	var notes := PackedStringArray(["Batch resolution · %s MP" % str(batch.resolution)])
	if not batch.model_name.is_empty(): notes.append("Model · " + str(Simple.MODELS.get(batch.model_name, batch.model_name)))
	if batch.phase == "finished" and (added > 0 or ready > 0):
		var amount := added if added > 0 else ready
		batch_amount.text = str(amount)
		batch_amount.show()
		detail = "added to project" if added > 0 else "ready to review"
		detail = ("sprite " if amount == 1 else "sprites ") + detail
		if added > 0 and ready > 0: notes.append("%d ready to review" % ready)
	if problems > 0: notes.append("%d need attention" % problems)
	if not batch.issue.is_empty(): notes.append(batch.issue)
	batch_status.text = detail
	batch_details.text = "\n".join(notes)

func update_actions() -> void:
	if not is_instance_valid(progress_button): return
	if backgrounds.visible: backgrounds.update_actions()
	if is_instance_valid(scenes) and scenes.visible: scenes.update_actions()
	var locked := busy()
	upscale.blocked = locked and not upscale.working
	upscale.update_actions()
	var address_changed := address.text.strip_edges().trim_suffix("/") != client.address
	address.editable = not locked
	address_save.disabled = locked or not address_changed
	resolution.editable = not locked
	generation_model.disabled = locked
	progress_button.disabled = batch.phase == "idle"
	progress_button.modulate.a = 0.6 if progress_button.disabled else 1.0
	var restart_needed := package_restarts.has(client.address)
	connection_check.disabled = address_changed or package_busy or package_checking or restart_needed
	package_action.visible = restart_needed or not package_target.is_empty()
	package_action.disabled = locked or address_changed or package_checking
	if restart_needed: package_action.text = "Restart ComfyUI"
	elif package_target == "latest": package_action.text = "Install VNCCS"
	else: package_action.text = "Update to %s" % package_target

func column(parent: Control, gap: int) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", px(gap))
	parent.add_child(box)
	return box

func label(parent: Control, caption: String, font_size: int, bold := false, secondary := false) -> Label:
	var value := Label.new()
	value.text = caption
	value.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	value.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	value.add_theme_font_size_override("font_size", px(font_size))
	if bold: value.add_theme_font_override("font", get_theme_font("bold", "EditorFonts"))
	if secondary: value.add_theme_color_override("font_color", foreground.lerp(surface_color, 0.24))
	parent.add_child(value)
	return value

func divider(parent: Control) -> void:
	var line := ColorRect.new()
	line.color = surface_color.lerp(foreground, 0.16)
	line.custom_minimum_size.y = px(1)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(line)

func surface(fill: Color, radius: int, padding: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = fill.lerp(foreground, 0.16)
	style.set_border_width_all(px(1))
	style.set_corner_radius_all(px(radius))
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		style.set_content_margin(side, px(padding))
	return style

func button(parent: Control, caption: String, action: Callable) -> Button:
	var value := Button.new()
	value.text = caption
	value.custom_minimum_size.y = px(32)
	value.pressed.connect(action)
	parent.add_child(value)
	return value

func px(value: int) -> int:
	return roundi(value * scale_factor)
