@tool
extends MarginContainer
## RenDot project settings and first-time game setup.
const Config = preload("res://addons/rendot/runtime/game_config.gd")
const Model = preload("res://addons/rendot/editor/project_model.gd")
const Service = preload("res://addons/rendot/editor/project_service.gd")
const Metadata = preload("res://addons/rendot/editor/project_metadata.gd")
const REQUIRED_FIELDS := {"name": "Project name", "title": "Game title", "version": "Version"}
const ICONS := [
	["Default", "icon", "*.png,*.svg"],
	["Windows", "windows_native_icon", "*.ico"],
	["macOS", "macos_native_icon", "*.icns"],
	["Linux / BSD", "icon.linuxbsd", "*.png,*.svg"],
	["Android", "icon.android", "*.png,*.svg"],
	["iOS", "icon.ios", "*.png,*.svg"],
	["Web", "icon.web", "*.png,*.svg"],
]

var chrome := preload("workspace_frame.gd").new()
var config: Config
var fields: Dictionary[String, LineEdit]
var game_identity: HBoxContainer
var saved_values: Dictionary
var scale_factor := 1.0
var content: BoxContainer
var identity_column: VBoxContainer
var setup_card: PanelContainer
var scroll: ScrollContainer
var save_bar: VBoxContainer
var save_button: Button
var setup_status: Label
var registration_status: Label
var icon_preview: TextureRect
var icon_preview_path := ""
var status: Label
var has_feedback := false
var report_button: Button
var report_path := ""
var setup_actions: HFlowContainer
var folder_picker: EditorFileDialog
var icon_picker: EditorFileDialog
var icon_key := ""
var setup_dialog: ConfirmationDialog
var setup_title: LineEdit
var setup_source: LineEdit
var setup_source_row: Control
var setup_error: Label
var busy_indicator: ProgressBar
var job: Thread
var setup_result := {}
var service: RefCounted
var setup_mode := ""
var ready_for_setup := false
var story_board: Control
var kanban: Control
var localization: Control
var sprite_generation: Control
var flow: Control
var visual_filters: Control

func _ready() -> void:
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	chrome.factor = scale_factor
	add_child(chrome)
	var tabs := chrome.tabs
	var settings := MarginContainer.new()
	settings.name = "Project Settings"
	tabs.add_child(settings)
	var cover := TextureRect.new()
	cover.texture = preload("branding/books.webp")
	cover.custom_minimum_size = Vector2(px(140), px(52))
	cover.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	cover.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	chrome.add_actions(settings).add_child(cover)
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", px(12))
	settings.add_child(layout)
	visual_filters = preload("res://addons/rendot/editor/visual_filters_panel.gd").new()
	visual_filters.name = "Visual Filters"
	visual_filters.scale_factor = scale_factor
	tabs.add_child(visual_filters)
	story_board = preload("res://addons/rendot/editor/story_board.gd").new()
	story_board.name = "Story Board"
	story_board.page_actions = chrome.add_actions(story_board)
	tabs.add_child(story_board)
	kanban = preload("res://addons/rendot/extensions/kanban/panel.gd").new()
	kanban.name = "Kanban"
	kanban.scale_factor = scale_factor
	kanban.page_actions = chrome.add_actions(kanban)
	tabs.add_child(kanban)
	localization = preload("res://addons/rendot/editor/localization_panel.gd").new()
	localization.name = "Localization"
	localization.scale_factor = scale_factor
	tabs.add_child(localization)
	sprite_generation = preload("res://addons/rendot/extensions/vnccs_sprites/panel.gd").new()
	sprite_generation.name = "VNCCS Connector"
	sprite_generation.scale_factor = scale_factor
	sprite_generation.page_actions = chrome.add_actions(sprite_generation)
	tabs.add_child(sprite_generation)
	flow = preload("res://addons/rendot/extensions/vnccs_flow/editor/panel.gd").new()
	flow.name = "VNCCS Flow"
	flow.scale_factor = scale_factor
	tabs.add_child(flow)
	chrome.bind_pages()
	scroll = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	scroll.follow_focus = true
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout.add_child(scroll)
	content = BoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	content.add_theme_constant_override("separation", px(14))
	scroll.add_child(content)
	# Keep Save beside the form and pinned in view when the form is taller than the panel.
	content.resized.connect(func(): scroll.custom_maximum_size.y = content.size.y)
	scroll.resized.connect(resize_form)
	scroll.get_v_scroll_bar().visibility_changed.connect(resize_form)

	build_identity()
	build_icons()
	build_setup()

	var footer_scroll := ScrollContainer.new()
	footer_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	footer_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	layout.add_child(footer_scroll)
	save_bar = stack(footer_scroll, 10)
	save_bar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	save_bar.add_child(HSeparator.new())
	var footer := row(save_bar)
	status = label(footer, "")
	status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	report_button = button(footer, "Locate Report", func(): EditorInterface.select_file(report_path))
	report_button.hide()
	save_button = button(footer, "Save Settings", save_settings)
	save_button.icon = chrome.glyph("save", 16)
	save_button.theme_type_variation = &"AccentButton"
	make_dialogs()
	game_identity.hide()
	load_values()
	refresh_setup()
	resize_form()

func px(value: int) -> int:
	return roundi(value * scale_factor)

func resize_form() -> void:
	var width := maxf(0, scroll.size.x - (scroll.get_v_scroll_bar().size.x if scroll.get_v_scroll_bar().visible else 0))
	content.vertical = width < px(680)
	var setup_parent: Control = content if content.vertical else identity_column
	if setup_card.get_parent() != setup_parent: setup_card.reparent(setup_parent, false)
	content.custom_minimum_size.x = width
	save_bar.custom_minimum_size.x = width

func build_identity() -> void:
	identity_column = VBoxContainer.new()
	identity_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	identity_column.add_theme_constant_override("separation", px(14))
	content.add_child(identity_column)
	var card := settings_card(identity_column)
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var identity := stack(card, 12)
	heading(identity, "Identity")
	var project := row(identity)
	identity_field(project, REQUIRED_FIELDS["name"], "name").size_flags_stretch_ratio = 1.55
	identity_field(project, REQUIRED_FIELDS["version"], "version")
	game_identity = row(identity)
	identity_field(game_identity, REQUIRED_FIELDS["title"], "title").size_flags_stretch_ratio = 1.55
	identity_field(game_identity, "Author / studio", "author", "Optional")
	identity_field(identity, "Description", "description", "Optional")

func identity_field(parent: Control, caption: String, key: String, placeholder := "") -> VBoxContainer:
	var column := stack(parent, 4)
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label(column, caption)
	add_field(column, caption, key, 34).placeholder_text = placeholder
	return column

func build_icons() -> void:
	var card := settings_card(content)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.size_flags_stretch_ratio = 1.08
	var icons := stack(card, 8)
	heading(icons, "Application Icons")
	label(icons, "Export presets can override these icons.", 12)
	var default_icon := row(icons)
	icon_preview = TextureRect.new()
	icon_preview.accessibility_name = "Default icon preview"
	icon_preview.custom_minimum_size = Vector2(px(52), px(52))
	icon_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon_preview.size_flags_vertical = Control.SIZE_SHRINK_END
	default_icon.add_child(icon_preview)
	var default_fields := stack(default_icon, 4)
	default_fields.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label(default_fields, "Default icon")
	add_icon_field(row(default_fields), ICONS[0], "Godot default")
	icons.add_child(HSeparator.new())
	var platforms := stack(icons, 5)
	for icon in ICONS.slice(1):
		var platform := row(platforms)
		var platform_name := label(platform, icon[0])
		platform_name.autowrap_mode = TextServer.AUTOWRAP_OFF
		platform_name.custom_minimum_size.x = px(96)
		add_icon_field(platform, icon, "Use default icon")

func add_icon_field(parent: HBoxContainer, icon: Array, placeholder: String) -> void:
	var field := add_field(parent, icon[0], icon[1])
	field.placeholder_text = placeholder
	field.add_theme_font_size_override("font_size", px(12))
	var browse := button(parent, "", choose_icon.bind(icon))
	browse.icon = chrome.glyph("folder", 16)
	browse.accessibility_name = "Browse for %s icon" % icon[0]
	browse.tooltip_text = "Choose a %s icon (%s)" % [icon[0], icon[2]]

func build_setup() -> void:
	setup_card = settings_card(identity_column)
	var setup := stack(setup_card, 8)
	var header := HFlowContainer.new()
	header.add_theme_constant_override("h_separation", px(12))
	setup.add_child(header)
	heading(header, "Ren’Py Import")
	registration_status = label(header, "Game registered", 12)
	registration_status.autowrap_mode = TextServer.AUTOWRAP_OFF
	registration_status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	registration_status.add_theme_color_override("font_color", get_theme_color("success_color", "Editor").lerp(get_theme_color("font_color", "Label"), 0.35))
	setup_status = label(setup, "Reading project registration…", 12)
	setup_actions = HFlowContainer.new()
	setup.add_child(setup_actions)
	button(setup_actions, "Import Ren’Py Project…", show_setup.bind("import"))
	button(setup_actions, "Create Blank Game…", show_setup.bind("create"))
	busy_indicator = ProgressBar.new()
	busy_indicator.indeterminate = true
	busy_indicator.show_percentage = false
	busy_indicator.custom_minimum_size.y = px(4)
	setup.add_child(busy_indicator)
	busy_indicator.hide()

func settings_card(parent: Control) -> PanelContainer:
	var card := PanelContainer.new()
	var style := StyleBoxFlat.new()
	var text_color := get_theme_color("font_color", "Label")
	style.bg_color = chrome.frame.get_theme_color("base_color", "Editor").lerp(text_color, 0.035)
	style.border_color = style.bg_color.lerp(text_color, 0.18)
	style.set_border_width_all(px(1))
	style.set_corner_radius_all(px(8))
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]: style.set_content_margin(side, px(16))
	card.add_theme_stylebox_override("panel", style)
	parent.add_child(card)
	return card

func stack(parent: Control, separation: int) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", px(separation))
	parent.add_child(column)
	return column

func row(parent: Control) -> HBoxContainer:
	var controls := HBoxContainer.new()
	controls.add_theme_constant_override("separation", px(10))
	parent.add_child(controls)
	return controls

func heading(parent: Control, caption: String) -> void:
	var line := row(parent)
	var icon := TextureRect.new()
	icon.texture = chrome.glyph({"Identity": "id", "Application Icons": "layers", "Ren’Py Import": "import"}[caption])
	icon.modulate = parent.get_theme_color("accent_color", "Editor")
	icon.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	line.add_child(icon)
	var title := label(line, caption, 16)
	title.autowrap_mode = TextServer.AUTOWRAP_OFF
	title.add_theme_font_override("font", get_theme_font("bold", "EditorFonts"))

func label(parent: Node, value: String, font_size := 0) -> Label:
	var control := Label.new()
	control.text = value
	control.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if font_size > 0: control.add_theme_font_size_override("font_size", px(font_size))
	parent.add_child(control)
	return control

func button(parent: Node, caption: String, action: Callable) -> Button:
	var control := Button.new()
	control.text = caption
	control.custom_minimum_size.y = px(34)
	control.pressed.connect(action)
	parent.add_child(control)
	return control

func add_field(parent: Control, caption: String, key: String, height := 34) -> LineEdit:
	var field := LineEdit.new()
	field.accessibility_name = caption
	field.custom_minimum_size.y = px(height)
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	field.clear_button_enabled = true
	field.add_theme_color_override("font_placeholder_color", get_theme_color("font_color", "Label").lerp(get_theme_color("base_color", "Editor"), 0.24))
	parent.add_child(field)
	fields[key] = field
	field.text_changed.connect(func(_value): update_save_button(true))
	field.text_submitted.connect(func(_value):
		if not save_button.disabled: save_settings())
	return field

func refresh_projects() -> void:
	var draft := pending_changes()
	var path := Model.registration()
	config = load(path) as Config if not path.is_empty() else null
	visual_filters.set_game(config)
	localization.set_game(config)
	sprite_generation.set_game(config)
	flow.set_game(config)
	game_identity.visible = config != null
	load_values()
	for key in draft: fields[key].text = draft[key]
	update_save_button()
	refresh_setup()

func load_values() -> void:
	for key in fields:
		fields[key].text = Metadata.value(config, key)
		saved_values[key] = fields[key].text.strip_edges()
	update_save_button()

func update_save_button(clear_feedback := false) -> void:
	var dirty := not pending_changes().is_empty()
	save_button.disabled = not dirty
	update_icon_preview()
	if clear_feedback: has_feedback = false
	if not has_feedback:
		status.text = "Unsaved changes" if dirty else "All changes saved"
		status.remove_theme_color_override("font_color")

func update_icon_preview() -> void:
	if not is_instance_valid(icon_preview): return
	var path := fields["icon"].text.strip_edges()
	if path == icon_preview_path and icon_preview.texture != null: return
	icon_preview_path = path
	if not path.is_empty() and validate_field("icon", path).is_empty() and ResourceLoader.exists(path, "Texture2D"):
		icon_preview.texture = load(path) as Texture2D
	else:
		icon_preview.texture = get_theme_icon("Godot", "EditorIcons") if path.is_empty() else get_theme_icon("ImageTexture", "EditorIcons")

func pending_changes() -> Dictionary:
	var changes := {}
	for key in fields:
		var value := fields[key].text.strip_edges()
		if value != saved_values[key]: changes[key] = value
	return changes

func save_settings() -> void:
	var changes := pending_changes()
	for key in changes:
		var error := validate_field(key, changes[key])
		if not error.is_empty():
			show_status(error, true)
			fields[key].grab_focus()
			return
	var error := Metadata.save_changes(config, changes)
	if not error.is_empty():
		show_status(error, true)
		return
	load_values()
	show_status("Settings saved.")

func validate_field(key: String, value: String) -> String:
	if value.is_empty() and REQUIRED_FIELDS.has(key): return "%s is required." % REQUIRED_FIELDS[key]
	if value.is_empty(): return ""
	for entry in ICONS:
		if key != entry[1]: continue
		if not value.begins_with("res://") or value.simplify_path() != value or not FileAccess.file_exists(value):
			return "Choose an existing %s icon inside this project." % entry[0]
		if not ("*." + value.get_extension().to_lower()) in entry[2].split(","):
			return "%s icon accepts %s." % [entry[0], entry[2].replace("*.", "").replace(",", " or ").to_upper()]
	return ""

func show_status(message: String, failed := false, report := "") -> void:
	has_feedback = true
	status.text = message
	status.remove_theme_color_override("font_color")
	if failed and has_theme_color("error_color", "Editor"):
		status.add_theme_color_override("font_color", get_theme_color("error_color", "Editor"))
	report_path = report
	report_button.visible = not report.is_empty() and FileAccess.file_exists(report)

func make_dialogs() -> void:
	icon_picker = EditorFileDialog.new()
	icon_picker.access = EditorFileDialog.ACCESS_RESOURCES
	icon_picker.file_mode = EditorFileDialog.FILE_MODE_OPEN_FILE
	add_child(icon_picker)
	icon_picker.file_selected.connect(func(path):
		fields[icon_key].text = path
		update_save_button(true))
	folder_picker = EditorFileDialog.new()
	folder_picker.title = "Select Ren’Py Project Folder"
	folder_picker.access = EditorFileDialog.ACCESS_FILESYSTEM
	folder_picker.file_mode = EditorFileDialog.FILE_MODE_OPEN_DIR
	add_child(folder_picker)
	folder_picker.dir_selected.connect(func(path):
		setup_source.text = path
		if setup_title.text.strip_edges().is_empty():
			setup_title.text = (path.get_base_dir() if path.get_file() == "game" else path).get_file())

	setup_dialog = ConfirmationDialog.new()
	setup_dialog.dialog_hide_on_ok = false
	setup_dialog.confirmed.connect(submit_setup)
	add_child(setup_dialog)
	var form := VBoxContainer.new()
	form.custom_minimum_size.x = px(420)
	form.add_theme_constant_override("separation", px(8))
	setup_dialog.add_child(form)
	setup_source_row = VBoxContainer.new()
	form.add_child(setup_source_row)
	label(setup_source_row, "Ren’Py project or game folder")
	var source_row := HBoxContainer.new()
	setup_source_row.add_child(source_row)
	setup_source = LineEdit.new()
	setup_source.accessibility_name = "Ren’Py project or game folder"
	setup_source.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	source_row.add_child(setup_source)
	button(source_row, "Browse…", func(): folder_picker.popup_centered_ratio(0.65))
	label(form, "Game title")
	setup_title = LineEdit.new()
	setup_title.accessibility_name = "Game title"
	form.add_child(setup_title)
	setup_error = label(form, "")
	if has_theme_color("error_color", "Editor"):
		setup_error.add_theme_color_override("font_color", get_theme_color("error_color", "Editor"))

func choose_icon(icon: Array) -> void:
	icon_key = icon[1]
	icon_picker.title = "Choose %s Icon" % icon[0]
	icon_picker.filters = PackedStringArray([icon[2] + " ; Icon images"])
	if not fields[icon_key].text.is_empty(): icon_picker.current_path = fields[icon_key].text
	icon_picker.popup_centered_ratio(0.65)

func refresh_setup() -> void:
	var registered := not Model.registration().is_empty()
	registration_status.visible = ready_for_setup and job == null and registered
	setup_actions.visible = ready_for_setup and job == null and not registered
	if job != null: return
	if not ready_for_setup: setup_status.text = "Reading project registration…"
	elif setup_actions.visible: setup_status.text = "Import an existing game from its Ren’Py project folder."
	else: setup_status.text = "To import another game or create a blank one, open an empty Godot project."

func show_setup(action: String) -> void:
	setup_mode = action
	var importing := action == "import"
	setup_dialog.title = "Import Ren’Py Project" if importing else "Create Blank Game"
	setup_dialog.get_ok_button().text = "Import" if importing else "Create"
	setup_source_row.visible = importing
	setup_error.text = ""
	setup_dialog.popup_centered()
	if importing: setup_source.grab_focus()
	else: setup_title.grab_focus()

func submit_setup() -> void:
	if job != null: return
	var title := setup_title.text.strip_edges()
	var source := setup_source.text.strip_edges()
	var destination := "res://game"
	var error := Model.can_register(destination.path_join("rendot_game.tres"))
	if error.is_empty() and title.is_empty(): error = "Enter a game title."
	if error.is_empty() and (FileAccess.file_exists(destination) or DirAccess.dir_exists_absolute(destination)):
		error = "Destination already exists: " + destination
	if error.is_empty() and setup_mode == "import" and not DirAccess.dir_exists_absolute(source):
		error = "Choose a readable Ren’Py project or game folder."
	if not error.is_empty():
		setup_error.text = error
		return
	var request := {"action": setup_mode, "root": destination, "title": title, "source": source}
	var code := start_setup(request)
	if code != OK:
		setup_error.text = "Unable to start operation: " + error_string(code)
		return
	setup_dialog.hide()

func start_setup(request: Dictionary) -> Error:
	if job != null: return ERR_BUSY
	setup_result.clear()
	service = Service.new()
	job = Thread.new()
	var code := job.start(func(): return service.run(request))
	if code != OK:
		job = null
		service = null
		return code
	setup_status.text = "Importing Ren’Py project…" if request.action == "import" else "Creating game…"
	busy_indicator.show()
	refresh_setup()
	return OK

func _process(_delta: float) -> void:
	if job == null or not job.is_started() or job.is_alive(): return
	var result: Dictionary = job.wait_to_finish()
	# Keep setup busy until FileSystem can open the new scripts and resources.
	var filesystem := EditorInterface.get_resource_filesystem()
	while filesystem.is_scanning() or filesystem.is_importing(): await get_tree().process_frame
	filesystem.scan()
	while filesystem.is_scanning() or filesystem.is_importing(): await get_tree().process_frame
	job = null
	busy_indicator.hide()
	var message: String = result.message
	var failed: bool = not result.get("runnable", false)
	if result.get("created", false):
		var registration: String = result.config
		var error := Model.register_game(registration, true, result)
		if not error.is_empty():
			failed = true
			message = error
		refresh_projects()
	setup_result = {"success": not failed, "message": message, "config": result.get("config", "")}
	refresh_setup()
	var report: String = result.get("import_report_path", str(result.root).path_join("build/report.json") if result.has("root") else "")
	show_status(message, failed, report)
	if result.has("media_setup"): show_media_setup(result.media_setup)

func show_media_setup(help: Dictionary) -> void:
	var dialog := AcceptDialog.new()
	dialog.title = "Install FFmpeg"
	dialog.dialog_text = "Media import requires FFmpeg and ffprobe with the required encoders.\n\n%s\n\nInstall the tools, then retry Import." % help.command
	dialog.add_button("Download and install…", true, "download")
	dialog.custom_action.connect(func(_action): OS.shell_open(help.url))
	dialog.confirmed.connect(dialog.queue_free)
	dialog.canceled.connect(dialog.queue_free)
	add_child(dialog)
	dialog.popup_centered()

func _exit_tree() -> void:
	if job != null and job.is_started(): job.wait_to_finish()
