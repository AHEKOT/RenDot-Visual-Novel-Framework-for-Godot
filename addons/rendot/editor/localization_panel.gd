@tool
extends MarginContainer
## Scene-based translation workspace embedded in the RenDot editor tab.

const Catalog = preload("res://addons/rendot/editor/localization_catalog.gd")
const Index = preload("res://addons/rendot/editor/localization_index.gd")
const Service = preload("res://addons/rendot/editor/project_service.gd")
const Preview = preload("res://addons/rendot/editor/localization_preview.gd")

enum Mode { STORY, INTERFACE, QUEUE }

signal source_requested(path: String, line: int)
signal saved_sources(config: Resource, edits: Dictionary)
signal localization_agent_changed
var source_edits: Callable
var scale_factor := 1.0
var config: Resource
var data := Index.new()
var registration := ""
var language := ""
var scene := ""
var screen := ""
var route: Array = []
var scene_routes := {}
var current := ""
var mode := Mode.STORY
var compact := false
var show_lines := true
var loading := false
var index_dirty := true
var preparation: Thread
var displayed_catalogs := {}
var last_selection := {}
var searches := {}
var drafts := {}
var readings := {}
var visible_ids: Array[String] = []
var items := {}
var segment := 0
var selecting := false
var localization_agent: RefCounted
var agent_dialog: Callable

var empty: VBoxContainer
var empty_text: Label
var reload_button: Button
var language_picker: OptionButton
var media_button: Button
var add_language_button: Button
var agent_button: Button
var accept_drafts_button: MenuButton
var accept_drafts_dialog: ConfirmationDialog
class DraftAcceptance:
	var registration: String
	var language: String
	var scope: String
	var version: String
	var catalog: Translation

	func _init(panel, selection: String, revision: String) -> void:
		registration = panel.registration
		language = panel.language
		scope = selection
		version = revision
		catalog = panel.catalog()

	func current(panel) -> bool:
		return panel.registration == registration and panel.language == language and panel.catalog() == catalog \
				and not panel.loading and not panel.index_dirty and (scope.is_empty() or panel.acceptance_scope() == scope)

var pending_acceptance: DraftAcceptance
var progress: Label
var mode_buttons: Array[Button] = []
var split: HSplitContainer
var navigation_card: PanelContainer
var navigation: VBoxContainer
var editor: VBoxContainer
var workbench: HBoxContainer
var editor_content: BoxContainer
var form: VBoxContainer
var scene_picker: OptionButton
var screen_picker: OptionButton
var route_picker: OptionButton
var search: LineEdit
var entries: Tree
var nav_empty: Label
var back: Button
var screen_list_button: Button
var no_entry: Label
var body_scroll: ScrollContainer
var body: VBoxContainer
var breadcrumb: Label
var source_heading: HFlowContainer
var speaker: Label
var source_button: Button
var open_scene_button: Button
var text_pair: BoxContainer
var original_area: PanelContainer
var original_caption: Label
var source_text: Label
var translation_heading: Label
var target: TextEdit
var part_picker: OptionButton
var voice_filename_button: Button
var validation_label: Label
var context_card: PanelContainer
var context_scroll: ScrollContainer
var context_button: Button
var context_rows: VBoxContainer
var preview_button: Button
var preview: Preview
var screen_preview: Preview
var back_entry: Button
var next_entry: Button
var save_button: Button
var status_label: Label
var language_dialog: ConfirmationDialog
var language_input: LineEdit
var language_feedback: Label
var language_matches: ItemList

func _ready() -> void:
	var root := stack(self, 10)
	var toolbar := HFlowContainer.new()
	toolbar.add_theme_constant_override("h_separation", px(15))
	toolbar.add_theme_constant_override("v_separation", px(7))
	root.add_child(toolbar)
	var languages := row(toolbar, 7)
	language_picker = picker(languages, "Target language", language_selected)
	language_picker.custom_minimum_size.x = px(148)
	add_language_button = button(languages, "Add Language…", show_language_dialog)
	add_language_button.accessibility_name = "Add Language"
	add_language_button.tooltip_text = "Add Language"
	var resources := row(toolbar, 7)
	agent_button = button(resources, "Glossary…", open_agent_dialog)
	agent_button.accessibility_name = "Translation Glossary"
	agent_button.hide()
	media_button = button(resources, "Media…", show_media)
	var publishing := row(toolbar, 7)
	progress = label(publishing, "")
	accept_drafts_button = MenuButton.new()
	accept_drafts_button.text = "Accept Drafts"
	accept_drafts_button.flat = false
	accept_drafts_button.hide()
	publishing.add_child(accept_drafts_button)
	var accept_menu := accept_drafts_button.get_popup()
	accept_menu.add_item("This Scene…", 0)
	accept_menu.add_item("All Reviewed Drafts…", 1)
	accept_menu.about_to_popup.connect(update_accept_drafts_menu)
	accept_menu.id_pressed.connect(func(id): show_accept_drafts(id == 1))
	accept_drafts_dialog = ConfirmationDialog.new()
	accept_drafts_dialog.title = "Accept Translation Drafts"
	accept_drafts_dialog.dialog_hide_on_ok = false
	accept_drafts_dialog.confirmed.connect(confirm_accept_drafts)
	add_child(accept_drafts_dialog)
	root.clip_contents = true
	empty = stack(root, 10)
	empty_text = label(empty, "", true)
	reload_button = button(empty, "Reload", reload_index)
	reload_button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	split = HSplitContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_theme_constant_override("separation", px(12))
	split.clip_contents = true
	root.add_child(split)
	build_navigation()
	build_editor()
	build_language_dialog()
	resized.connect(update_layout)
	visibility_changed.connect(refresh_visible)
	set_empty("Register a RenDot game to start translating.")
	refresh_visible.call_deferred()

func build_navigation() -> void:
	navigation_card = card(split, 11)
	navigation = stack(navigation_card, 8)
	var modes := row(card(navigation, 3, -0.015), 3)
	var group := ButtonGroup.new()
	var views := ["Scene order", "Interface", "Work queue"]
	for index in views.size():
		var choice := button(modes, views[index], mode_selected.bind(index))
		choice.toggle_mode = true
		choice.button_group = group
		choice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		style_tab(choice)
		choice.set_pressed_no_signal(index == mode)
		mode_buttons.append(choice)
	var filters := row(navigation, 6)
	scene_picker = picker(filters, "Scene", scene_selected)
	scene_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	screen_picker = picker(filters, "Screen", screen_selected)
	screen_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	screen_picker.hide()
	route_picker = picker(filters, "Branch", branch_selected)
	route_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	search = LineEdit.new()
	search.placeholder_text = "Find a line…"
	search.accessibility_name = "Find a line"
	search.clear_button_enabled = true
	search.text_changed.connect(func(_value): refresh_list())
	navigation.add_child(search)
	entries = Tree.new()
	entries.name = "Entries"
	entries.accessibility_name = "Translation entries"
	entries.hide_root = true
	entries.columns = 2
	entries.set_column_expand(0, true)
	entries.set_column_expand(1, false)
	entries.set_column_custom_minimum_width(1, px(55))
	entries.size_flags_vertical = Control.SIZE_EXPAND_FILL
	entries.add_theme_font_size_override("font_size", px(13))
	entries.add_theme_constant_override("v_separation", px(7))
	entries.add_theme_constant_override("item_margin", px(9))
	entries.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	var selection := surface(5, 0, 0.0, true)
	entries.add_theme_stylebox_override("selected", selection)
	entries.add_theme_stylebox_override("selected_focus", selection)
	entries.item_selected.connect(tree_selected)
	entries.item_activated.connect(open_selected_entry)
	entries.gui_input.connect(func(event):
		if compact and event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
			var item := entries.get_item_at_position(event.position)
			if item != null and item.get_metadata(0) is String: open_selected_entry.call_deferred())
	navigation.add_child(entries)
	nav_empty = label(navigation, "", true)

func build_editor() -> void:
	editor = stack(split, 7)
	editor.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	editor.resized.connect(update_context_layout)
	back = button(editor, "Lines", show_line_list)
	back.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	if has_theme_icon("Back", "EditorIcons"): back.icon = get_theme_icon("Back", "EditorIcons")
	no_entry = label(editor, "Select an entry to translate.", true)
	workbench = row(editor, 12)
	workbench.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var edit_card := card(workbench, 14)
	edit_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	editor_content = BoxContainer.new()
	editor_content.vertical = true
	editor_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	edit_card.add_child(editor_content)
	screen_preview = Preview.new()
	screen_preview.full_screen = true
	screen_preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	screen_preview.hide()
	editor_content.add_child(screen_preview)
	screen_list_button = button(screen_preview.toolbar, "Texts", show_line_list)
	screen_list_button.accessibility_name = "Back to interface texts"
	screen_list_button.tooltip_text = "Back to interface texts"
	if back.icon != null: screen_list_button.icon = back.icon
	screen_preview.toolbar.move_child(screen_list_button, 0)
	screen_list_button.hide()
	open_scene_button = button(screen_preview.toolbar, "Open Scene", open_source)
	open_scene_button.accessibility_name = "Open Scene"
	form = stack(editor_content, 7)
	form.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_scroll = ScrollContainer.new()
	body_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	body_scroll.follow_focus = true
	body_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	form.add_child(body_scroll)
	body = stack(body_scroll, 10)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	breadcrumb = label(body, "", true)
	source_heading = HFlowContainer.new()
	source_heading.add_theme_constant_override("h_separation", px(8))
	body.add_child(source_heading)
	speaker = label(source_heading, "")
	style_heading(speaker, 23)
	source_button = button(source_heading, "Locate Source", open_source)
	text_pair = BoxContainer.new()
	text_pair.add_theme_constant_override("separation", px(9))
	text_pair.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(text_pair)
	var original := card(text_pair, 9)
	original.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var original_layout := stack(original, 5)
	original_caption = label(original_layout, "Original", true)
	original_caption.custom_minimum_size.y = px(29)
	style_heading(original_caption, 13)
	original_area = card(original_layout, 8, -0.02)
	original_area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	source_text = label(original_area, "", true)
	source_text.text_direction = Control.TEXT_DIRECTION_AUTO
	source_text.size_flags_vertical = Control.SIZE_FILL
	source_text.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	source_text.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	source_text.add_theme_font_size_override("font_size", px(15))
	var translation_card := card(text_pair, 9)
	translation_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var translation := stack(translation_card, 5)
	var translation_header := HFlowContainer.new()
	translation_header.add_theme_constant_override("h_separation", px(8))
	translation_header.custom_minimum_size.y = px(29)
	translation.add_child(translation_header)
	translation_heading = label(translation_header, "Translation")
	style_heading(translation_heading, 13)
	part_picker = picker(translation_header, "Translation part", part_selected)
	voice_filename_button = button(translation_header, "Copy Voice Filename", copy_voice_filename)
	voice_filename_button.add_theme_font_size_override("font_size", px(12))
	target = TextEdit.new()
	target.name = "TranslationText"
	target.accessibility_name = "Translation"
	target.placeholder_text = "Write the translation…"
	target.custom_minimum_size.y = px(88)
	target.size_flags_vertical = Control.SIZE_EXPAND_FILL
	target.add_theme_stylebox_override("normal", surface(5, 8, -0.13))
	target.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	target.text_direction = Control.TEXT_DIRECTION_AUTO
	target.context_menu_enabled = true
	target.text_changed.connect(translation_changed)
	target.gui_input.connect(translation_input)
	translation.add_child(target)
	validation_label = label(translation, "", true)
	var error_color := get_theme_color("error_color", "Editor")
	if error_color.a > 0: validation_label.add_theme_color_override("font_color", error_color)
	build_context()
	form.add_child(HSeparator.new())
	var footer := HFlowContainer.new()
	footer.add_theme_constant_override("h_separation", px(8))
	form.add_child(footer)
	status_label = label(footer, "", true)
	status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var actions := row(footer, 6)
	back_entry = button(actions, "Previous", move.bind(-1))
	next_entry = button(actions, "Next", move.bind(1))
	save_button = button(actions, "Save & Next", save_current)
	save_button.theme_type_variation = &"AccentButton"
	save_button.tooltip_text = "Save and move on (Cmd/Ctrl + Enter)"

func build_context() -> void:
	context_card = card(body, 11)
	var context := stack(context_card, 9)
	var tabs := row(card(context, 3, -0.015), 3)
	var group := ButtonGroup.new()
	context_button = button(tabs, "Scene context", toggle_context)
	context_button.toggle_mode = true
	context_button.button_group = group
	context_button.set_pressed_no_signal(true)
	preview_button = button(tabs, "Game preview", toggle_preview)
	preview_button.toggle_mode = true
	preview_button.button_group = group
	for value in [context_button, preview_button]:
		value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		style_tab(value)
	context_scroll = ScrollContainer.new()
	context_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	context_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	context.add_child(context_scroll)
	var inner := stack(context_scroll, 8)
	inner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	context_rows = stack(inner, 10)
	preview = Preview.new()
	preview.hide()
	inner.add_child(preview)
	preview.canvas.custom_minimum_size.y = px(174)

func build_language_dialog() -> void:
	language_dialog = ConfirmationDialog.new()
	language_dialog.title = "Add Language"
	language_dialog.ok_button_text = "Add Language"
	language_dialog.dialog_hide_on_ok = false
	language_dialog.confirmed.connect(add_language)
	add_child(language_dialog)
	var controls := stack(language_dialog, 6)
	controls.custom_minimum_size.x = px(320)
	language_input = LineEdit.new()
	language_input.accessibility_name = "Language or locale code"
	language_input.placeholder_text = "Find a language or enter a locale…"
	language_input.clear_button_enabled = true
	language_input.text_changed.connect(update_language_matches)
	language_input.text_submitted.connect(func(_value):
		if not language_dialog.get_ok_button().disabled: add_language())
	controls.add_child(language_input)
	language_matches = ItemList.new()
	language_matches.accessibility_name = "Matching languages"
	language_matches.custom_minimum_size.y = px(148)
	language_matches.item_selected.connect(func(index):
		language_input.text = language_matches.get_item_metadata(index)
		language_feedback.text = Catalog.locale_name(language_input.text)
		language_dialog.get_ok_button().disabled = false)
	language_matches.item_activated.connect(func(_index): add_language())
	controls.add_child(language_matches)
	language_feedback = label(controls, "", true)

func set_game(value: Resource) -> void:
	var path: String = value.resource_path if value != null else ""
	config = value
	if registration != path:
		registration = path
		index_dirty = true
		current = ""
		scene = ""
		screen = ""
		route = []
		scene_routes.clear()
		last_selection.clear()
		searches.clear()
		if is_instance_valid(search): search.text = ""
		language = ""
		prepare_index()
	refresh_visible()

func prepare_index() -> void:
	if not Engine.is_editor_hint() or registration.is_empty() or preparation != null: return
	var edits: Dictionary = source_edits.call(config) if source_edits.is_valid() else {}
	# Loading registered scenes can compile embedded GDScript. Keep scene loads on the editor thread.
	var draft := Service.localization_draft(registration, edits)
	if draft == null: return
	preparation = Thread.new()
	if preparation.start(Service.prepare_localization.bind(registration, draft), Thread.PRIORITY_LOW) != OK:
		preparation = null

func _exit_tree() -> void:
	if preparation != null:
		preparation.wait_to_finish()
		preparation = null

func sources_match() -> bool:
	var issues := []
	var files := Service.source_files(config, issues)
	if not issues.is_empty() or files.size() != data.source_hashes.size(): return false
	for path in files:
		if FileAccess.get_file_as_string(config.source_root.path_join(path)).sha256_text() != data.source_hashes.get(path): return false
	return screens_match(data)

func screens_match(index: Index) -> bool:
	var hashes := {}
	for path in index.scene_hashes:
		if index.scene_hash(path, hashes) != index.scene_hashes[path]: return false
	return true

func invalidate() -> void:
	if not is_node_ready() or config == null: return
	if index_dirty or sources_match(): return
	index_dirty = true
	if not is_visible_in_tree(): prepare_index()
	refresh_visible.call_deferred()

func refresh_visible() -> void:
	if not is_node_ready() or not is_visible_in_tree() or loading: return
	if config == null:
		set_empty("Register a RenDot game to start translating.")
	elif index_dirty:
		reload_index()
	elif displayed_catalogs != config.translation_catalogs:
		readings.clear()
		refresh_languages()

func take_prepared_index() -> Service.LocalizationPreparation:
	# A file can change between project load and the first visit to this tab.
	for _attempt in 2:
		prepare_index()
		if preparation == null: break
		if preparation.is_alive(): set_empty("Reading story and screen text…")
		while preparation != null and preparation.is_alive():
			await get_tree().process_frame
		if preparation == null: break
		var prepared: Service.LocalizationPreparation = preparation.wait_to_finish()
		preparation = null
		if prepared == null or config == null: break
		prepared.index.collect_interfaces(prepared.config)
		var edits: Dictionary = source_edits.call(config) if source_edits.is_valid() else {}
		if Service.localization_current(prepared, registration, edits) and screens_match(prepared.index):
			return prepared
	return null

func reload_index() -> void:
	if config == null or loading: return
	loading = true
	var prepared := await take_prepared_index()
	if not is_inside_tree() or config == null:
		loading = false
		return
	var edits := {}
	if prepared != null:
		var service := Service.new()
		service.publish_localization_bindings(prepared)
		if not service.failures.is_empty():
			loading = false
			set_empty("Could not read the story. " + service.failures[0], true)
			return
		data = prepared.index
		edits = prepared.edits
	else:
		set_empty("Reading story and screen text…")
		await get_tree().process_frame
		if not is_instance_valid(config):
			loading = false
			return
		edits = source_edits.call(config) if source_edits.is_valid() else {}
		var result := Service.new().build_registration(registration, Service.BuildMode.LOCALIZATION, {"editor_tree": Engine.is_editor_hint(), "edits": edits})
		if not result.success:
			loading = false
			set_empty("Could not read the story. " + result.message, true)
			return
		data.collect(result, config)
	if not edits.is_empty(): saved_sources.emit(config, edits)
	loading = false
	screen_preview.defaults = null
	index_dirty = false
	readings.clear()
	populate_scenes()
	refresh_languages()

func invalidate_catalogs() -> void:
	displayed_catalogs.clear()

func refresh_languages() -> void:
	displayed_catalogs = config.translation_catalogs.duplicate()
	var preferred := language
	language_picker.clear()
	var keys: Array = config.translation_catalogs.keys().filter(func(key): return key != "" and config.translation_catalogs[key] != null)
	keys.sort_custom(func(left, right): return Catalog.locale_name(config.translation_catalogs[left].locale).naturalnocasecmp_to(Catalog.locale_name(config.translation_catalogs[right].locale)) < 0)
	for key: String in keys:
		var translation: Translation = displayed_catalogs[key]
		if not translation.changed.is_connected(invalidate_catalogs):
			translation.changed.connect(invalidate_catalogs, CONNECT_ONE_SHOT)
		language_picker.add_item(Catalog.locale_name(config.translation_catalogs[key].locale))
		language_picker.set_item_metadata(language_picker.item_count - 1, key)
	if keys.is_empty():
		language = ""
		set_empty("Add a target language to start translating this game.")
		return
	language = preferred if preferred in keys else keys[0]
	language_picker.select(keys.find(language))
	language_picker.show()
	media_button.show()
	add_language_button.show()
	progress.show()
	if data.entries.is_empty():
		set_empty("No dialogue, choices or screen captions were found.")
		return
	empty.hide()
	split.show()
	accept_drafts_button.visible = localization_agent != null
	refresh_list()
	update_layout()

func populate_scenes() -> void:
	scene_picker.clear()
	screen_picker.clear()
	screen_picker.add_item("All Screens")
	screen_picker.set_item_metadata(0, "")
	for id: String in data.story_scenes:
		scene_picker.add_item(data.scenes[id].name)
		var index := scene_picker.item_count - 1
		scene_picker.set_item_metadata(index, id)
		scene_picker.set_item_tooltip(index, id)
	if scene not in data.story_scenes: scene = data.story_scenes[0] if not data.story_scenes.is_empty() else ""
	if not scene.is_empty(): scene_picker.select(data.story_scenes.find(scene))
	var screens: Array = data.scenes.keys().filter(func(id): return data.scenes[id].interface)
	screens.sort_custom(func(left, right): return data.scenes[left].name.naturalnocasecmp_to(data.scenes[right].name) < 0)
	if not screen in screens: screen = ""
	for id in screens:
		screen_picker.add_item(data.scenes[id].name)
		var index := screen_picker.item_count - 1
		screen_picker.set_item_metadata(index, id)
		screen_picker.set_item_tooltip(index, id)
		if id == screen: screen_picker.select(index)
	screen_picker.disabled = screens.is_empty()
	scene_picker.visible = mode == Mode.STORY
	screen_picker.visible = mode == Mode.INTERFACE
	populate_routes()

func populate_routes() -> void:
	var previous: String = scene_routes.get(scene, "")
	route = []
	route_picker.clear()
	route_picker.add_item("All branches")
	var routes: Dictionary = data.scenes.get(scene, {}).get("routes", {})
	for key in routes:
		var path: Array = routes[key]
		var title := Index.route_label(path)
		route_picker.add_item(Index.excerpt(title, 48))
		var index := route_picker.item_count - 1
		route_picker.set_item_tooltip(index, title)
		route_picker.set_item_metadata(index, path)
		if key == previous:
			route = path
			route_picker.select(index)
	route_picker.visible = mode == Mode.STORY and not routes.is_empty()

func set_empty(message: String, retry := false) -> void:
	split.hide()
	empty.show()
	empty_text.text = message
	reload_button.visible = retry
	language_picker.hide()
	media_button.visible = config != null and not language.is_empty() and not loading
	if media_button.visible: language_picker.show()
	progress.hide()
	accept_drafts_button.hide()
	add_language_button.visible = config != null and not loading

func language_selected(index: int) -> void:
	language = language_picker.get_item_metadata(index)
	readings.clear()
	refresh_list()
	localization_agent_changed.emit()

func show_media() -> void:
	if config == null or language.is_empty(): return
	var media := Service.LocalizedMedia.collect(config, Service.asset_index(config, registration.get_base_dir(), Engine.is_editor_hint()).assets)
	var reviewer = Service.LocalizationReview
	var entries: Dictionary = reviewer.inspect(config, data, media, false, false).media.get(language, {})
	var dialog := AcceptDialog.new()
	dialog.title = "Localized Media · " + language
	var body := VBoxContainer.new()
	dialog.add_child(body)
	var paths := ItemList.new()
	paths.custom_minimum_size = Vector2(px(660), px(360))
	body.add_child(paths)
	var keys := entries.keys()
	keys.sort()
	for key: String in keys:
		var entry: Dictionary = entries[key]
		var status: String = ("[%s] " % entry.state.capitalize()) if not entry.state.is_empty() else ""
		var row := paths.add_item("%s%s  →  %s" % [status, entry.original, entry.path])
		paths.set_item_metadata(row, key)
		paths.set_item_tooltip(row, entry.original + "\n" + entry.path)
	for issue in media.issues: paths.add_item("%s  ·  %s" % [issue.file, issue.message], null, false)
	if paths.item_count == 0: paths.add_item("Add replacements in localization/%s/assets/ or voice/." % language, null, false)
	var feedback := label(body, "", true)
	var approval := dialog.add_button("Confirm Selected Review", false, "confirm")
	approval.disabled = true
	paths.item_selected.connect(func(row: int):
		var entry: Dictionary = entries[paths.get_item_metadata(row)]
		approval.disabled = entry.state.is_empty() or entry.fingerprint.is_empty())
	var reviewed_language := language
	dialog.custom_action.connect(func(action: StringName):
		if action != &"confirm" or paths.get_selected_items().is_empty(): return
		var key: String = paths.get_item_metadata(paths.get_selected_items()[0])
		var current: Dictionary = reviewer.inspect(config, data, Service.LocalizedMedia.collect(config, data.assets), false, false).media.get(reviewed_language, {}).get(key, {})
		if current.get("fingerprint") != entries[key].fingerprint or current.get("path") != entries[key].path:
			feedback.text = "The resource changed while this review was open. Reopen Media to review it again."
			return
		feedback.text = reviewer.confirm_media(config, reviewed_language, key, current.fingerprint)
		if feedback.text.is_empty():
			dialog.hide()
			show_media())
	if Engine.is_editor_hint():
		dialog.add_button("Edit Overrides", true, "inspect")
		dialog.custom_action.connect(func(action):
			if action == &"inspect": EditorInterface.inspect_object(config, "localized_media"); dialog.hide())
	dialog.visibility_changed.connect(func():
		if not dialog.visible: dialog.queue_free())
	add_child(dialog)
	dialog.popup_centered()

func copy_voice_filename() -> void:
	var entry: Dictionary = data.entries.get(current, {})
	if entry.get("kind") != "dialogue": return
	var id: String = entry.key.trim_prefix("dialogue/")
	if translated_entry(entry).size() > 1: id += "--" + str(segment + 1)
	DisplayServer.clipboard_set(id + ".ogg")

func set_localization_agent(backend: RefCounted, open_dialog: Callable) -> void:
	localization_agent = backend
	agent_dialog = open_dialog
	agent_button.visible = backend != null
	accept_drafts_button.visible = backend != null and split.visible and catalog() != null
	if config != null and not loading and not index_dirty: agent_changed()

func open_agent_dialog() -> void:
	if agent_dialog.is_valid(): agent_dialog.call()

func acceptance_scope() -> String:
	if mode == Mode.STORY: return scene
	if mode == Mode.INTERFACE and not screen.is_empty(): return screen
	return data.entries.get(current, {}).get("scene", "")

func update_accept_drafts_menu() -> void:
	var scope := acceptance_scope()
	var menu := accept_drafts_button.get_popup()
	menu.set_item_disabled(0, scope.is_empty())
	menu.set_item_text(0, "This Screen…" if data.scenes.get(scope, {}).get("interface", false) else "This Scene…")

func show_accept_drafts(all_reviewed: bool) -> void:
	if localization_agent == null or catalog() == null or loading or index_dirty: return
	var scope := "" if all_reviewed else acceptance_scope()
	if scope.is_empty() and not all_reviewed: return
	var plan: Dictionary = localization_agent.acceptance_plan(language, scope)
	pending_acceptance = null
	var count: int = plan.get("changes", {}).size()
	accept_drafts_dialog.get_ok_button().visible = count > 0
	accept_drafts_dialog.get_cancel_button().text = "Close" if count == 0 else "Cancel"
	if count > 0:
		var scope_name: String = "All reviewed scenes and screens" if all_reviewed else data.scenes[scope].name
		var language_name := Catalog.locale_name(catalog().locale)
		var quantity := "1 draft" if count == 1 else "%d drafts" % count
		accept_drafts_dialog.dialog_text = "%s · %s\n\nSave %s to the game’s translation catalog?" % [language_name, scope_name, quantity]
		if not all_reviewed:
			var group: Dictionary = data.scenes[scope]
			if group.interface: accept_drafts_dialog.dialog_text += "\nMatching text shares a translation across screens."
			elif not group.routes.is_empty(): accept_drafts_dialog.dialog_text += "\nAll branches of the scene are included."
		accept_drafts_dialog.get_ok_button().text = "Accept %s" % quantity
		pending_acceptance = DraftAcceptance.new(self, scope, plan.version)
	else:
		accept_drafts_dialog.dialog_text = plan.get("error", "There are no eligible drafts in this selection.")
	accept_drafts_dialog.popup_centered()

func confirm_accept_drafts() -> void:
	if pending_acceptance == null: return
	var request := pending_acceptance
	pending_acceptance = null
	var result: Dictionary = {"error": "The active selection changed. Open Accept Drafts again."}
	if localization_agent != null and request.current(self):
		result = localization_agent.accept_drafts(language, request.scope, request.version)
	var message: String = result.get("error", result.get("cleanup", ""))
	if result.has("saved"):
		agent_changed()
		status_label.text = "1 draft accepted" if result.saved == 1 else "%d drafts accepted" % result.saved
		if not message.is_empty(): message = "Saved %d drafts. %s" % [result.saved, message]
	if message.is_empty():
		accept_drafts_dialog.hide()
	else:
		accept_drafts_dialog.dialog_text = message
		accept_drafts_dialog.get_ok_button().hide()
		accept_drafts_dialog.get_cancel_button().text = "Close"

func agent_changed() -> void:
	if config != null and not loading and not index_dirty:
		var text := target.text
		var caret := Vector2i(target.get_caret_column(), target.get_caret_line())
		var editing := target.has_focus()
		readings.clear()
		refresh_languages()
		if editing and target.text == text:
			target.set_caret_line(caret.y)
			target.set_caret_column(caret.x)
	localization_agent_changed.emit()

func mode_selected(selected: Mode) -> void:
	if mode == selected: return
	last_selection[mode] = current
	searches[mode] = search.text
	mode = selected
	mode_buttons[mode].set_pressed_no_signal(true)
	current = last_selection.get(mode, "")
	scene_picker.visible = mode == Mode.STORY
	screen_picker.visible = mode == Mode.INTERFACE
	route_picker.visible = mode == Mode.STORY and route_picker.item_count > 1
	search.accessibility_name = ["Find a line", "Find text or a control", "Search the work queue"][mode]
	search.placeholder_text = search.accessibility_name + "…"
	search.text = searches.get(mode, "")
	back.text = "Interface" if mode == Mode.INTERFACE else "Work queue" if mode == Mode.QUEUE else "Lines"
	refresh_list()

func open_agent_entry(id: String, catalog_key: String) -> void:
	var entry: Dictionary = data.entries.get(id, {})
	if entry.is_empty() or catalog_key.is_empty() or index_dirty or loading: return
	if Engine.is_editor_hint(): EditorInterface.set_main_screen_editor("RenDot")
	var tabs := get_parent() as TabContainer
	if tabs != null: tabs.current_tab = tabs.get_tab_idx_from_control(self)
	if language != catalog_key:
		language = catalog_key
		readings.clear()
		refresh_languages()
	if entry.kind == "interface":
		mode_selected(Mode.INTERFACE)
		screen = entry.scene
		for index in screen_picker.item_count:
			if screen_picker.get_item_metadata(index) == screen:
				screen_picker.select(index)
				break
	else:
		mode_selected(Mode.STORY)
		set_story_scene(entry.scene)
		branch_selected(0)
		route_picker.select(0)
	search.text = ""
	current = id
	show_lines = false
	refresh_list()

func scene_selected(index: int) -> void:
	set_story_scene(scene_picker.get_item_metadata(index))
	refresh_list()

func set_story_scene(id: String) -> void:
	scene = id
	scene_picker.select(data.story_scenes.find(id))
	populate_routes()

func screen_selected(index: int) -> void:
	screen = screen_picker.get_item_metadata(index)
	refresh_list()

func branch_selected(index: int) -> void:
	route = [] if index == 0 else route_picker.get_item_metadata(index)
	scene_routes[scene] = Index.path_key(route)
	refresh_list()

func refresh_list() -> void:
	if language.is_empty(): return
	visible_ids.clear()
	items.clear()
	entries.clear()
	var start := entries.create_item()
	var previous_group := ""
	var parent := start
	var query := search.text.strip_edges().to_lower()
	var candidates := scoped_entries()
	if mode == Mode.QUEUE:
		var review: Array = []
		var remaining: Array = []
		for id in candidates:
			var entry: Dictionary = data.entries[id]
			var state := entry_status(entry)
			if state == "Review": review.append(id)
			elif state != "Done": remaining.append(id)
		candidates = review + remaining
	for id: String in candidates:
		var entry: Dictionary = data.entries[id]
		if mode == Mode.STORY and not Index.route_matches(entry.routes, route): continue
		var screen_name: String = data.scenes[entry.scene].name
		if not matches_search(entry, query): continue
		var state := entry_status(entry)
		var group := group_name(entry, state)
		if group != previous_group:
			parent = start if group.is_empty() else entries.create_item(start)
			if parent != start:
				parent.set_text(0, group)
				parent.set_selectable(0, false)
				parent.set_selectable(1, false)
			previous_group = group
		var item := entries.create_item(parent)
		var title: String = entry.source if mode == Mode.STORY and entry.speaker == "Narration" else entry.speaker + " · " + entry.source
		if entry.kind == "interface": title = "%s · %s / %s" % [entry.source, entry.speaker, entry.field]
		if mode == Mode.QUEUE: title = screen_name + " · " + title
		item.set_text(0, Index.excerpt(title, 60))
		item.set_tooltip_text(0, title)
		item.set_text_overrun_behavior(0, TextServer.OVERRUN_TRIM_ELLIPSIS)
		item.set_autowrap_mode(0, TextServer.AUTOWRAP_WORD_SMART)
		item.set_metadata(0, id)
		item.set_selectable(1, false)
		items[id] = item
		update_item_status(item, state)
		visible_ids.append(id)
	nav_empty.visible = visible_ids.is_empty()
	nav_empty.text = "Nothing left in the queue." if mode == Mode.QUEUE and query.is_empty() else "No matching entries."
	if candidates.is_empty() and mode == Mode.INTERFACE: nav_empty.text = "No translatable text was found in the registered screens."
	if not visible_ids.has(current): current = visible_ids[0] if not visible_ids.is_empty() else ""
	show_entry(current)
	update_progress()

func matches_search(entry: Dictionary, query: String) -> bool:
	if query.is_empty(): return true
	var haystack := "%s %s %s" % [entry.source, entry.speaker, text_of(translated_entry(entry))]
	if entry.kind == "interface":
		haystack += " %s %s %s" % [data.scenes[entry.scene].name, entry.node, entry.field]
	return haystack.to_lower().contains(query)

func group_name(entry: Dictionary, state: String) -> String:
	if mode == Mode.QUEUE: return "Needs Review" if state == "Review" else "Untranslated and Drafts"
	if mode == Mode.INTERFACE: return data.scenes[entry.scene].name if screen.is_empty() else ""
	var branch := Index.route_label(entry.routes)
	if entry.kind == "choice": return "Options" if branch.is_empty() else branch + " / Options"
	return "Shared Lines" if branch.is_empty() and route_picker.item_count > 1 else branch

func update_item_status(item: TreeItem, state: String) -> void:
	item.set_text(1, state)
	var color_name := {"Review": "warning_color", "Draft": "warning_color", "Done": "success_color"}.get(state, "") as String
	if not color_name.is_empty() and has_theme_color(color_name, "Editor"): item.set_custom_color(1, get_theme_color(color_name, "Editor"))
	else: item.clear_custom_color(1)

func tree_selected() -> void:
	if selecting: return
	var item := entries.get_selected()
	if item == null: return
	var id: String = item.get_metadata(0)
	show_entry(id)

func open_selected_entry() -> void:
	if current.is_empty(): return
	show_lines = false
	update_layout()
	target.grab_focus()

func show_entry(id: String, focus := false) -> void:
	current = id
	var entry: Dictionary = data.entries.get(current, {})
	var interface_entry: bool = entry.get("kind") == "interface"
	voice_filename_button.visible = entry.get("kind") == "dialogue"
	screen_preview.visible = interface_entry
	preview_button.visible = not entry.is_empty() and not interface_entry
	breadcrumb.visible = not interface_entry
	source_heading.visible = not interface_entry
	original_caption.visible = not interface_entry
	update_layout()
	body_scroll.visible = not entry.is_empty()
	no_entry.visible = entry.is_empty()
	workbench.visible = not entry.is_empty()
	back_entry.disabled = step_target(-1).is_empty()
	next_entry.disabled = step_target(1).is_empty()
	if entry.is_empty():
		save_button.disabled = true
		status_label.text = ""
		return
	var item: TreeItem = items.get(id)
	if item != null:
		selecting = true
		item.select(0)
		selecting = false
		entries.scroll_to_item(item)
	var branch := Index.route_label(entry.routes)
	breadcrumb.text = data.scenes[entry.scene].name + (" / " + branch if not branch.is_empty() else "")
	if entry.kind == "interface": breadcrumb.text = "%s / %s" % [breadcrumb.text, entry.field]
	speaker.text = Index.excerpt(entry.speaker, 48)
	if interface_entry:
		open_scene_button.tooltip_text = "Open Scene\n%s / %s" % [entry.file, entry.node]
	else:
		source_button.tooltip_text = "%s:%d" % [entry.file, entry.line]
	source_text.text = entry.source
	source_text.max_lines_visible = 1 if interface_entry else -1
	source_text.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS if interface_entry else TextServer.OVERRUN_NO_TRIMMING
	source_text.tooltip_text = entry.source if interface_entry else ""
	translation_heading.text = Catalog.locale_name(catalog().locale) + " translation"
	if interface_entry: translation_heading.text += " · %s / %s" % [entry.speaker, entry.field]
	var values := translated_entry(entry)
	part_picker.clear()
	for index in values.size(): part_picker.add_item("Part %d of %d" % [index + 1, values.size()])
	part_picker.visible = values.size() > 1
	part_picker.select(0)
	segment = 0
	target.text = values[0].text
	target.clear_undo_history()
	target.set_caret_line(0)
	target.set_caret_column(0)
	populate_context(entry)
	refresh_entry()
	body_scroll.set_deferred("scroll_vertical", 0)
	if focus: target.grab_focus.call_deferred()

func populate_context(entry: Dictionary) -> void:
	for node in context_rows.get_children():
		context_rows.remove_child(node)
		node.queue_free()
	if entry.kind != "interface":
		context_button.text = "Sibling options" if entry.kind == "choice" else "Scene context"
		var groups := {"Option": entry.siblings} if entry.kind == "choice" else {"Before": entry.previous, "After": entry.next}
		for group in groups:
			var shown := 0
			for id: String in groups[group]:
				if id == entry.id: continue
				var neighbor: Dictionary = data.entries[id]
				if mode == Mode.STORY and not Index.route_matches(neighbor.routes, route): continue
				if shown >= 6:
					label(context_rows, "More entries are available in the scene list.", true)
					break
				shown += 1
				var branch := Index.route_label(neighbor.routes)
				var title: String = group if groups[group].size() == 1 or branch.is_empty() else branch
				var excerpt := Index.excerpt(neighbor.source, 180)
				add_context_text(title, excerpt if neighbor.speaker == "Narration" else "%s · %s" % [neighbor.speaker, excerpt])
	else:
		context_button.text = "Screen review"
	if localization_agent != null and catalog() != null:
		var notes: Dictionary = localization_agent.notes(catalog().locale, entry.scene, entry.id)
		if notes.has("synopsis"): add_context_text(notes.synopsis.title, notes.synopsis.text)
		if notes.has("review"): add_review(notes.review)
	context_button.visible = context_rows.get_child_count() > 0
	if not context_button.visible and preview_button.visible: preview_button.set_pressed_no_signal(true)
	toggle_context()

func add_context_text(title: String, value: String) -> void:
	var group := context_group(title)
	label(group, value, true)

func context_group(title: String) -> VBoxContainer:
	if context_rows.get_child_count() > 0: context_rows.add_child(HSeparator.new())
	var group := stack(context_rows, 4)
	style_heading(label(group, title, true), 12)
	return group

func add_review(review: Dictionary) -> void:
	var group := context_group(review.title)
	var heading := group.get_child(0) as Label
	heading.add_theme_color_override("font_color", get_theme_color("success_color" if review.passed else "warning_color", "Editor"))
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", px(8))
	grid.add_theme_constant_override("v_separation", px(4))
	group.add_child(grid)
	for metric: String in review.scores:
		var name := label(grid, metric)
		name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name.add_theme_font_size_override("font_size", px(12))
		name.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
		var score := label(grid, review.scores[metric])
		score.add_theme_font_size_override("font_size", px(12))
		score.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
		score.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	for comment: String in review.comments: label(group, comment, true)

func edit_snapshot(entry: Dictionary) -> Dictionary:
	var draft := active_draft(entry)
	var saved := saved_reading(entry)
	var values := Catalog.segments(draft.values) if draft.has("values") else saved
	var review := Catalog.review_state(catalog(), entry)
	var has_text := Catalog.has_text(values)
	var issue := Catalog.validation(entry, values) if has_text else ""
	var state := "Draft" if not draft.is_empty() else "Review" if not review.is_empty() else "Done" if has_text else "To Do"
	return {"draft": draft, "baseline": draft.get("baseline", saved), "values": values, "state": state,
		"review": review, "issue": issue, "can_save": state in ["Draft", "Review"] and has_text and issue.is_empty()}

func refresh_entry() -> void:
	var entry: Dictionary = data.entries.get(current, {})
	if entry.is_empty(): return
	var edit := edit_snapshot(entry)
	var state: String = edit.state
	var issue: String = edit.issue
	validation_label.text = issue
	validation_label.visible = not issue.is_empty()
	var review_state: String = edit.review
	var review := not review_state.is_empty()
	status_label.text = "Source changed · translation is stale" if review_state == "stale" else "Source revision unverified · review translation" if review else "Unsaved draft" if state == "Draft" else "Translated" if state == "Done" else "Untranslated"
	status_label.remove_theme_color_override("font_color")
	if state == "Done" or state in ["Draft", "Review"]:
		status_label.add_theme_color_override("font_color", get_theme_color("success_color" if state == "Done" else "warning_color", "Editor"))
	var action := "Confirm" if review and state != "Draft" else "Save"
	save_button.text = action if next_entry.disabled else action + " & Next"
	save_button.disabled = not edit.can_save
	if entry.kind == "interface" or preview.visible: render_preview(entry)

func translation_changed() -> void:
	var entry: Dictionary = data.entries.get(current, {})
	if entry.is_empty(): return
	invalidate_catalogs()
	var key := draft_key(entry)
	var baseline := saved_reading(entry)
	var value := translated_entry(entry).duplicate(true)
	value[segment].text = target.text
	if value == baseline and generated_draft(entry).is_empty():
		drafts.erase(key)
	elif drafts.has(key):
		drafts[key].values = value
	else:
		drafts[key] = {"values": value, "baseline": baseline, "source": entry.source}
	if items.has(current): update_item_status(items[current], entry_status(entry))
	refresh_entry()

func translation_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode in [KEY_ENTER, KEY_KP_ENTER] and (event.ctrl_pressed or event.meta_pressed):
		target.accept_event()
		save_current()

func part_selected(index: int) -> void:
	segment = index
	target.text = translated_entry(data.entries[current])[segment].text
	target.clear_undo_history()
	refresh_entry()

func step_target(delta: int) -> String:
	var position := visible_ids.find(current)
	if position < 0: return ""
	var next := position + delta
	if next >= 0 and next < visible_ids.size(): return visible_ids[next]
	if mode != Mode.STORY: return ""
	var query := search.text.strip_edges().to_lower()
	var scene_index := data.story_scenes.find(scene) + delta
	while scene_index >= 0 and scene_index < data.story_scenes.size():
		var other_scene: String = data.story_scenes[scene_index]
		var group: Dictionary = data.scenes[other_scene]
		var other_route: Array = group.routes.get(scene_routes.get(other_scene, ""), [])
		var candidates: Array = group.entries
		for offset in candidates.size():
			var id: String = candidates[offset if delta > 0 else candidates.size() - 1 - offset]
			var entry: Dictionary = data.entries[id]
			if Index.route_matches(entry.routes, other_route) and matches_search(entry, query): return id
		scene_index += delta
	return ""

func move(delta: int) -> void:
	var id := step_target(delta)
	if id.is_empty(): return
	if mode == Mode.STORY and data.entries[id].scene != scene:
		set_story_scene(data.entries[id].scene)
		current = id
		refresh_list()
		target.grab_focus.call_deferred()
	else:
		show_entry(id, true)

func source_matches_disk(entry: Dictionary) -> bool:
	if entry.kind == "interface":
		var file_hashes := {}
		return entry.placements.all(func(placement):
			var hash: String = data.scene_hash(placement[0], file_hashes)
			return not hash.is_empty() and hash == data.scene_hashes.get(placement[0]))
	var file: String = config.source_root.path_join(entry.file)
	return FileAccess.file_exists(file) and FileAccess.get_file_as_string(file).sha256_text() == data.source_hashes.get(entry.file)

func save_current() -> void:
	if save_button.disabled or current.is_empty(): return
	var entry: Dictionary = data.entries[current]
	if not source_matches_disk(entry):
		status_label.text = "Source changed on disk. Reloading the scene…"
		index_dirty = true
		reload_index()
		return
	var key := draft_key(entry)
	var edit := edit_snapshot(entry)
	if not edit.can_save: return
	var draft: Dictionary = edit.draft
	if draft.has("source") and draft.source != entry.source:
		draft.source = entry.source
		status_label.text = "Source changed. Check the draft, then save again."
		return
	var next := step_target(1)
	var result := Catalog.save(config, language, entry, edit.values, edit.baseline)
	if not result.is_empty():
		status_label.text = result
		return
	drafts.erase(key)
	var cleanup := ""
	if localization_agent != null: cleanup = localization_agent.discard(catalog().locale, entry.key)
	readings.clear()
	if not next.is_empty():
		if mode == Mode.STORY and data.entries[next].scene != scene: set_story_scene(data.entries[next].scene)
		current = next
	refresh_list()
	if not current.is_empty():
		status_label.text = "Saved" if cleanup.is_empty() else "Saved. " + cleanup
		target.grab_focus()
	localization_agent_changed.emit()

func catalog() -> Translation:
	return config.translation_catalogs.get(language) if config != null else null

func draft_key(entry: Dictionary) -> Array:
	return [registration, language, entry.key]

func saved_reading(entry: Dictionary) -> Array[Dictionary]:
	if not readings.has(entry.key): readings[entry.key] = Catalog.reading(catalog(), entry)
	return readings[entry.key]

func translated_entry(entry: Dictionary) -> Array[Dictionary]:
	var draft := active_draft(entry)
	return Catalog.segments(draft.values) if draft.has("values") else saved_reading(entry)

func active_draft(entry: Dictionary) -> Dictionary:
	var key := draft_key(entry)
	return drafts[key] if drafts.has(key) else generated_draft(entry)

func generated_draft(entry: Dictionary) -> Dictionary:
	if localization_agent == null or catalog() == null: return {}
	return localization_agent.candidate(catalog().locale, entry, saved_reading(entry))

func entry_status(entry: Dictionary) -> String:
	if not active_draft(entry).is_empty(): return "Draft"
	if Catalog.needs_review(catalog(), entry): return "Review"
	if not Catalog.has_text(saved_reading(entry)): return "To Do"
	return "Done"

func update_progress() -> void:
	var complete := {}
	var candidates := scoped_entries() if mode == Mode.INTERFACE else data.entries.keys()
	for id: String in candidates:
		var entry: Dictionary = data.entries[id]
		if mode == Mode.STORY and entry.kind == "interface": continue
		complete[entry.key] = entry_status(entry) == "Done"
	var done := complete.values().count(true)
	progress.text = "%d of %d saved" % [done, complete.size()]
	progress.tooltip_text = "Translations saved to the game catalog."

func scoped_entries() -> Array:
	match mode:
		Mode.STORY: return data.scenes.get(scene, {}).get("entries", [])
		Mode.INTERFACE:
			if not screen.is_empty(): return data.scenes.get(screen, {}).get("entries", [])
			return data.entries.keys().filter(func(id): return data.entries[id].kind == "interface")
		_: return data.entries.keys()

func toggle_context() -> void:
	preview.visible = preview_button.visible and preview_button.button_pressed
	context_rows.visible = context_button.visible and (context_button.button_pressed or not preview_button.visible)
	context_scroll.visible = context_rows.visible or preview.visible
	context_card.visible = context_button.visible or preview_button.visible
	update_context_layout()

func toggle_preview() -> void:
	toggle_context()
	if preview.visible and data.entries.has(current): render_preview(data.entries[current])

func render_preview(entry: Dictionary) -> void:
	if entry.kind == "interface":
		var messages := {}
		var slots := {}
		for id: String in data.scenes[entry.scene].entries:
			var row: Dictionary = data.entries[id]
			var draft := active_draft(row)
			if draft.is_empty(): continue
			var value := text_of(draft.values)
			messages[row.key] = row.source if value.strip_edges().is_empty() else value
			slots[row.slot] = row.source
		screen_preview.render_interface(config, data.program, data.assets, entry, catalog(), messages, slots)
		return
	var values := translated_entry(entry)
	var options: Array[String] = []
	if entry.kind == "choice":
		for id: String in entry.siblings:
			var choice: Dictionary = data.entries[id]
			var result := text_of(translated_entry(choice))
			options.append(choice.source if result.strip_edges().is_empty() else result)
	var text: String = values[segment].text
	preview.render(config, data.program, entry, text if not text.strip_edges().is_empty() else entry.source, options, catalog())

func open_source() -> void:
	var entry: Dictionary = data.entries.get(current, {})
	if entry.is_empty(): return
	if entry.kind == "interface":
		EditorInterface.open_scene_from_path(entry.file)
		select_screen_node.call_deferred(entry.file, entry.node)
	else:
		source_requested.emit(config.source_root.path_join(entry.file), entry.line)

func select_screen_node(path: String, node: NodePath) -> void:
	var root := EditorInterface.get_edited_scene_root()
	if root == null or root.scene_file_path != path: return
	var control := root.get_node_or_null(node)
	if control != null: EditorInterface.edit_node(control)

func show_line_list() -> void:
	show_lines = true
	update_layout()
	entries.grab_focus()

func update_layout() -> void:
	if not is_node_ready() or not split.visible: return
	var narrow := size.x < px(675)
	if narrow and not compact: show_lines = current.is_empty()
	compact = narrow
	navigation_card.custom_minimum_size.x = 0 if compact else px(306 if size.x >= px(1260) else 242)
	navigation_card.visible = not compact or show_lines
	editor.visible = not compact or not show_lines
	back.visible = compact and not screen_preview.visible
	screen_list_button.visible = compact
	progress.visible = not (compact and not show_lines and screen_preview.visible)
	var tight := compact and not show_lines and size.x < px(420)
	var add_icon := get_theme_icon("Add", "EditorIcons") if tight and has_theme_icon("Add", "EditorIcons") else null
	var scene_icon := get_theme_icon("PackedScene", "EditorIcons") if tight and has_theme_icon("PackedScene", "EditorIcons") else null
	add_language_button.icon = add_icon
	add_language_button.text = "" if add_icon != null else "+" if tight else "Add Language…"
	open_scene_button.icon = scene_icon
	open_scene_button.text = "Open Scene" if scene_icon == null else ""
	screen_list_button.text = "" if tight and screen_list_button.icon != null else "Texts"
	var short_editor := size.y < px(380)
	var side_by_side := screen_preview.visible and size.x >= px(1140)
	editor_content.vertical = not side_by_side
	editor_content.add_theme_constant_override("separation", px(14 if side_by_side else 5))
	form.custom_minimum_size.x = px(304) if side_by_side else 0
	body_scroll.custom_minimum_size.y = px(101 if short_editor else 118) if screen_preview.visible and not side_by_side else 0
	screen_preview.scroll.custom_minimum_size.y = px(44 if short_editor else 60)
	form.add_theme_constant_override("separation", px(4 if screen_preview.visible else 7))
	update_context_layout()

func update_context_layout() -> void:
	if not is_node_ready() or not split.visible: return
	var wide := not screen_preview.visible and size.x >= px(1240) and editor.size.x >= px(940)
	var host: Control = workbench if wide else body
	if context_card.get_parent() != host: context_card.reparent(host, false)
	context_card.custom_minimum_size.x = px(296) if wide and context_card.visible else 0
	context_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO if wide else ScrollContainer.SCROLL_MODE_DISABLED
	var comparison_width := editor.size.x - (px(308) if wide and context_card.visible else 0)
	text_pair.vertical = screen_preview.visible or comparison_width < px(526)
	original_area.custom_minimum_size.y = 0 if screen_preview.visible else px(76 if text_pair.vertical else 168)
	target.custom_minimum_size.y = px(52 if screen_preview.visible else 120 if text_pair.vertical else 168)

func show_language_dialog() -> void:
	if config == null: return
	language_input.text = ""
	update_language_matches("")
	language_dialog.popup_centered()
	language_input.grab_focus()

func update_language_matches(value: String) -> void:
	var query := value.strip_edges().to_lower()
	var code := Catalog.normalized_locale(value)
	language_feedback.text = Catalog.locale_name(code) if not code.is_empty() else ""
	language_dialog.get_ok_button().disabled = code.is_empty()
	language_matches.clear()
	var options := []
	for locale: String in TranslationServer.get_all_languages():
		var title := Catalog.locale_name(locale)
		if query.is_empty() or locale.begins_with(query) or title.to_lower().contains(query): options.append([title, locale])
	options.sort_custom(func(left, right): return left[0].naturalnocasecmp_to(right[0]) < 0)
	for option in options:
		var index := language_matches.add_item("%s · %s" % option)
		language_matches.set_item_metadata(index, option[1])

func add_language() -> void:
	var code := Catalog.normalized_locale(language_input.text)
	var error := Catalog.add_language(config, code)
	if not error.is_empty():
		language_feedback.text = error
		return
	language_dialog.hide()
	language = code
	readings.clear()
	if index_dirty: reload_index()
	else: refresh_languages()

static func text_of(parts: Array[Dictionary]) -> String:
	return "\n".join(parts.map(func(part): return part.text))

func px(value: int) -> int:
	return roundi(value * scale_factor)

func stack(parent: Node, separation: int) -> VBoxContainer:
	var result := VBoxContainer.new()
	result.add_theme_constant_override("separation", px(separation))
	parent.add_child(result)
	return result

func row(parent: Node, separation: int) -> HBoxContainer:
	var result := HBoxContainer.new()
	result.add_theme_constant_override("separation", px(separation))
	parent.add_child(result)
	return result

func card(parent: Node, padding: int, shade := 0.025) -> PanelContainer:
	var result := PanelContainer.new()
	result.add_theme_stylebox_override("panel", surface(7, padding, shade))
	parent.add_child(result)
	return result

func surface(radius: int, padding: int, shade: float, selected := false) -> StyleBoxFlat:
	var result := StyleBoxFlat.new()
	var foreground := get_theme_color("font_color", "Label")
	var base := get_theme_color("base_color", "Editor")
	var accent := get_theme_color("accent_color", "Editor")
	result.bg_color = base.darkened(-shade) if shade < 0 else base.lerp(foreground, shade)
	if selected: result.bg_color = base.lerp(accent, 0.19)
	result.border_color = result.bg_color.lerp(accent if selected else foreground, 0.18)
	result.set_border_width_all(px(1))
	result.set_corner_radius_all(px(radius))
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]: result.set_content_margin(side, px(padding))
	return result

func style_heading(value: Label, font_size: int) -> void:
	value.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	value.add_theme_font_override("font", get_theme_font("bold", "EditorFonts"))
	value.add_theme_font_size_override("font_size", px(font_size))
	value.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

func style_tab(value: Button) -> void:
	value.add_theme_font_size_override("font_size", px(12))
	value.custom_minimum_size.y = px(28)
	value.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	value.add_theme_stylebox_override("hover", surface(4, 0, 0.06))
	value.add_theme_stylebox_override("pressed", surface(4, 0, 0.0, true))

func label(parent: Node, text: String, wrap := false) -> Label:
	var result := Label.new()
	result.text = text
	if wrap: result.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(result)
	return result

func button(parent: Node, title: String, action: Callable) -> Button:
	var result := Button.new()
	result.text = title
	result.pressed.connect(action)
	parent.add_child(result)
	return result

func picker(parent: Node, title: String, action: Callable) -> OptionButton:
	var result := OptionButton.new()
	result.accessibility_name = title
	result.fit_to_longest_item = false
	result.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	result.item_selected.connect(action)
	parent.add_child(result)
	return result
