@abstract
extends Control
const CommandButton = preload("res://addons/rendot/presentation/native_ui/command_button.gd")
## RenDot presentation/controller. Story state is independently testable and serializable.
const Storage = preload("res://addons/rendot/runtime/storage.gd")
const GameConfig = preload("res://addons/rendot/runtime/game_config.gd")
const AssetCatalog = preload("res://addons/rendot/runtime/asset_catalog.gd")
const SEEN_VERSION := 1
const AutosaveJob = preload("res://addons/rendot/runtime/autosave_job.gd")
const AudioMixer = preload("res://addons/rendot/presentation/audio_mixer.gd")
@export var game_config: GameConfig
## The host owns the window and starts labels explicitly in embedded mode.
@export var embedded := false
@export var self_voicing_enabled := true
signal story_ended(result)
signal exit_requested
signal autosaved
var _story_active := false
var _previous_quit_mode := true
var _owns_quit_handler := false

@export_file("*.rds", "*.rpy") var story_path: String
@export_dir var asset_root: String
@export_file("*.json") var translation_path: String
@export_dir var gui_directory: String
@export var game_title := "Visual Novel"
@export var game_version := "1.0"

var vm
var storage = Storage.new()
var compiled: Dictionary
var assets: Dictionary = {}
var asset_issues: Array = []
var missing_backdrops := {}
var translations: Dictionary = {}
var translation_domain := TranslationDomain.new()
var translation_domain_id: StringName
var players: Dictionary = {}
var mixer := AudioMixer.new()
var prefs := Storage.PREFERENCE_DEFAULTS.duplicate()
var preference_defaults := {}
var stored_preferences := {}
var legacy_preferences := {}
var stored_profile := {}
var page := "1"
var page_names: Dictionary = {}
var menu_name := ""
var main_menu := true
var hidden_ui := false
var auto_read := false
var skip_mode := ""
var skipping: bool:
	get: return not skip_mode.is_empty() and skip_allowed()
	set(value): skip_mode = "slow" if value and skip_allowed() else ""
var suppress_held_skip := false
var elapsed := 0.0
var reveal_count := 0.0
var busy := false
var epoch := 0
var tween: Tween
var transition_copy: Node
var restore_audio := false
var last_game_image: Image
var screenshot_pinned := false
var screenshot_wait := ""
var menu_context: Dictionary = {}
var modal_focus: Control
var modal_declined := Callable()
var menu_focus: Control
var autosave_count := 0
var autosave_revision := -1
var autosave_job: RefCounted
var manual_save_job: AutosaveJob
var manual_save_message := ""
var autosave_frame := Signal()
var autosave_epoch := 0
var autosave_capture_ms := 0.0
var autosave_work_ms := 0.0
var slot_requests := {}
var slot_checks := {}
var slot_thread: Thread
var slot_threads_available := not OS.has_feature("web") or OS.has_feature("threads")
var refresh_auto_slots := false
var help_device := "Keyboard"
var self_voicing := false
var speech_region: Control
var seen_cache: Dictionary = {}
var notice_timer: Timer

@export_node_path("Control") var ui_path: NodePath = ^"UI"
@export var view_paths: Dictionary[String, NodePath] = {
	"dialogue": ^"Dialogue", "text": ^"Dialogue/Text", "speaker": ^"Dialogue/Name",
	"choices": ^"Choices", "quick_menu": ^"QuickMenu", "game_menu": ^"GameMenu", "modal": ^"Modal",
	"main_menu": ^"MainMenu", "stage": ^"Stage", "background": ^"Stage/Background", "sprites": ^"Stage/Sprites", "fade": ^"Fade", "notice": ^"Notice"}
@onready var ui: Control = get_node(ui_path)
@onready var dialogue: Control = ui.get_node(view_paths.dialogue)
@onready var dialogue_text: RichTextLabel = ui.get_node(view_paths.text)
@onready var speaker: Label = ui.get_node(view_paths.speaker)
@onready var choices: VBoxContainer = ui.get_node(view_paths.choices)
@onready var quick: HBoxContainer = ui.get_node(view_paths.quick_menu)
@onready var game_menu: Control = ui.get_node(view_paths.game_menu)
@onready var modal: Control = ui.get_node(view_paths.modal)
@onready var main_menu_view: Control = ui.get_node(view_paths.main_menu)
@onready var stage_root: Control = ui.get_node(view_paths.stage)
@onready var stage_backdrop: CanvasItem = ui.get_node_or_null(view_paths.get("stage_backdrop", ^"Stage/Backdrop"))
@onready var stage_backdrop_visible := stage_backdrop.visible if stage_backdrop else false
@onready var background_slot: TextureRect = ui.get_node(view_paths.background)
@onready var sprite_layer: Control = ui.get_node(view_paths.sprites)
@onready var fade_view: ColorRect = ui.get_node(view_paths.fade)

func _ready() -> void:
	preload("res://addons/rendot/runtime/input_actions.gd").install()
	dialogue_text.visible_characters_behavior = TextServer.VC_CHARS_AFTER_SHAPING
	if mixer.get_parent() == null:
		add_child(mixer)
	if not mixer.failed.is_connected(audio_mixer_failed): mixer.failed.connect(audio_mixer_failed)
	# The controller is not an input surface. Interactive children consume their
	# own events; clicks on passive story content reach _unhandled_input.
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED # Game catalogs control localization explicitly.
	translation_domain_id = StringName("rendot/%d" % get_instance_id())
	translation_domain = TranslationServer.get_or_add_domain(translation_domain_id)
	set_translation_domain(translation_domain_id)
	game_menu.theme = null # Its standalone scene has a preview theme.
	if game_config != null: ui.theme = game_config.interface_theme(ui.theme)
	storage.recover_rotations()
	translations = load_json(translation_path)
	var profile: Dictionary = storage.read("profile", valid_profile)
	if profile.get("page_names") is Dictionary:
		for key in profile.page_names:
			if profile.page_names[key] is String: page_names[key] = profile.page_names[key]
	if profile.get("seen_version") == SEEN_VERSION and profile.get("seen") is Dictionary: vm.seen = profile.seen
	stored_profile = {"seen": vm.seen.duplicate(), "seen_version": SEEN_VERSION, "page_names": page_names.duplicate()}
	if profile.has("preferences"): stored_profile.preferences = profile.preferences
	assets = load_assets()
	compiled = load_program()
	for issue in asset_issues:
		var message := "%s: %s" % [issue.file, issue.message]
		if issue.severity == "error": compiled.errors.append(message)
		else: push_error(message)
	for category in mixer.category_buses:
		prefs.get_or_add(category + "_volume", 1.0)
		prefs.get_or_add(category + "_mute", false)
	var legacy = profile.get("preferences")
	if legacy is Dictionary:
		for key: String in prefs:
			var value = preference_value(key, legacy.get(key))
			if value != null: legacy_preferences[key] = value
	load_preferences()
	vm.program = compiled
	vm.presented.connect(present)
	vm.finished.connect(on_story_finished)
	vm.failed.connect(show_error)
	if not embedded:
		_previous_quit_mode = get_tree().auto_accept_quit
		get_tree().auto_accept_quit = false
		get_tree().root.close_requested.connect(request_quit)
		_owns_quit_handler = true
	apply_language()
	build_quick_menu()
	if not embedded and slot_threads_available and compiled.errors.is_empty():
		# Validate the initial page during startup, before the player opens Load.
		for slot in storage.slot_names():
			if slot.begins_with(page + "-") and Storage.valid_slot(slot): request_slot_info(slot)
	build_main_menu()
	if not compiled.errors.is_empty():
		show_error("\n".join(compiled.errors))
	if embedded: hide()

func _notification(what: int) -> void:
	# A scene can be freed before _ready() attaches or replaces the fallback mixer.
	if what == NOTIFICATION_PREDELETE and is_instance_valid(mixer) and mixer.get_parent() == null:
		mixer.free()

func select_audio_mixer() -> void:
	var authored := ui.get_node_or_null(view_paths.get("audio", ^"Audio")) as AudioMixer
	if authored != null and authored != mixer:
		mixer.free()
		mixer = authored

func audio_mixer_failed(message: String) -> void:
	show_error(message)

func configure_game() -> void:
	if game_config == null: return
	story_path = game_config.entry_script
	asset_root = game_config.asset_root
	translation_path = game_config.translation_path
	gui_directory = game_config.gui_directory
	game_title = game_config.title
	game_version = game_config.version
	mixer.channel_mixers = game_config.audio_channel_mixers.duplicate(true)
	mixer.channel_scenes = game_config.audio_channel_scenes
	mixer.configure(game_config.audio_bus_layout, game_config.audio_category_buses, game_config.audio_master_bus, not embedded)

@abstract func load_program() -> Dictionary

func load_assets() -> Dictionary:
	var root := asset_root.get_base_dir()
	if game_config != null and not game_config.resource_path.is_empty():
		root = game_config.resource_path.get_slice("::", 0).get_base_dir()
	var indexed := AssetCatalog.build(game_config, root) if game_config != null else {}
	asset_issues = indexed.get("issues", [])
	missing_backdrops = indexed.get("missing_backdrops", {})
	return indexed.get("assets", {})

func load_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path): return {}
	var json := JSON.new()
	return json.data if json.parse(FileAccess.get_file_as_string(path)) == OK and json.data is Dictionary else {}

func translated(text: String) -> String:
	if native_translation(prefs.language) != null: return str(translation_domain.translate(text))
	return translations.get(prefs.language, {}).get(text, text)

func choice_source(_wait: Dictionary, choice: Dictionary) -> String:
	return translated(choice.text)

func button_caption(text: String, _context: Dictionary, control: Control = null, _substitute := true, translate := true) -> String:
	var parsed := preload("res://addons/rendot/language/text_alternatives.gd").split(translated(text) if _substitute and translate else text)
	preload("res://addons/rendot/presentation/accessibility_text.gd").store_tags(control, parsed)
	if parsed.has("error"): vm.abort(parsed.error); return ""
	return parsed.visible.replace("\u0004", "{")

@abstract func markup(text: String, control: Control = null) -> String

func apply_language() -> void:
	translation_domain.clear()
	translation_domain.set_locale_override("")
	var catalog := native_translation(prefs.language)
	if catalog != null:
		translation_domain.add_translation(catalog)
		translation_domain.set_locale_override(catalog.locale)
	propagate_notification(NOTIFICATION_TRANSLATION_CHANGED)

func clear(parent: Node) -> void:
	for child in parent.get_children():
		parent.remove_child(child)
		child.queue_free()

func texture(path: String, required := true) -> Texture2D:
	var resource_path := asset_root.path_join(path)
	if not required and not ResourceLoader.exists(resource_path, "Texture2D"): return null
	return load(resource_path) as Texture2D

func picture(parent: Node, path: String, rect: Rect2) -> TextureRect:
	var node := TextureRect.new()
	node.texture = texture(path)
	node.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	node.position = rect.position
	node.size = rect.size
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(node)
	return node

func label_at(parent: Node, text: String, rect: Rect2, font_size := 24, color := Color.WHITE) -> Label:
	var node := Label.new()
	node.text = button_caption(text, vm.variables, node)
	node.position = rect.position
	node.size = rect.size
	node.add_theme_font_size_override("font_size", font_size)
	node.add_theme_color_override("font_color", color)
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(node)
	return node

func make_button(parent: Node, text: String, action: Callable, font_size := 24, translate := true) -> Button:
	var node := Button.new()
	node.text = button_caption(text, vm.variables, node, true, translate)
	node.set_meta("action_name", text)
	node.alignment = HORIZONTAL_ALIGNMENT_LEFT
	node.add_theme_font_size_override("font_size", font_size)
	node.custom_minimum_size.y = 36
	node.pressed.connect(action)
	node.focus_entered.connect(speak_control.bind(node))
	node.mouse_entered.connect(speak_control.bind(node))
	parent.add_child(node)
	return node

func boxed_style(path: String, border: Vector4, required := true) -> StyleBoxTexture:
	var box := StyleBoxTexture.new()
	box.texture = texture(path, required)
	box.texture_margin_left = border.x
	box.texture_margin_top = border.y
	box.texture_margin_right = border.z
	box.texture_margin_bottom = border.w
	box.content_margin_left = border.x
	box.content_margin_top = border.y
	box.content_margin_right = border.z
	box.content_margin_bottom = border.w
	return box

func build_main_menu() -> void:
	if embedded:
		main_menu_view.hide()
		return
	if not bind_authored_buttons(main_menu_view.get_node("Navigation")):
		clear(main_menu_view.get_node("Navigation"))
		for item in ["Start", "Load", "Preferences", "About", "Help", "Quit"]:
			if item == "Quit" and OS.has_feature("web"): continue
			make_button(main_menu_view.get_node("Navigation"), item, dispatch.bind(item))
	main_menu_view.get_node("Title").text = translated(game_title)
	var edition: Label = main_menu_view.get_node("Edition")
	if not edition.has_meta("rendot_caption"): edition.set_meta("rendot_caption", edition.text)
	edition.text = translated(game_version if main_menu_view.get_node("Navigation").get_meta("rendot_authored_menu", false) else str(edition.get_meta("rendot_caption")))
	main_menu_view.visible = main_menu and menu_name == ""

func bind_authored_buttons(parent: Node) -> bool:
	if not parent.get_meta("rendot_authored_menu", false): return false
	for button in parent.find_children("*", "Button", true, false):
		if not button is CommandButton: continue
		if not button.requested.is_connected(dispatch): button.requested.connect(dispatch)
		if not button.has_meta("rendot_caption"): button.set_meta("rendot_caption", button.text)
		button.text = translated(button.get_meta("rendot_caption"))
		button.set_meta("action_name", str(button.action))
	return true

func build_quick_menu() -> void:
	if bind_authored_buttons(quick):
		for button in quick.find_children("*", "Button", true, false):
			if not button is CommandButton: continue
			var item := str(button.action)
			button.disabled = (item == "Back" and not vm.can_rollback()) or (item == "Skip" and not skip_sensitive()) or (item in ["Q.Save", "Q.Load"] and automatic_slot_count("quick") <= 0) or (item == "Q.Load" and request_slot_info("quick-1").is_empty())
			button.toggle_mode = item in ["Auto", "Skip"]
			button.set_pressed_no_signal(item == "Auto" and auto_read or item == "Skip" and skipping)
		return
	clear(quick)
	for item in ["Back", "History", "Skip", "Auto", "Save", "Q.Save", "Q.Load", "Prefs"]:
		var button := make_button(quick, item, dispatch.bind(item), 14)
		button.custom_minimum_size.y = 21
		button.add_theme_color_override("font_color", Color("aaaaaa"))
		var box := StyleBoxEmpty.new()
		box.content_margin_left = 10
		box.content_margin_right = 10
		box.content_margin_top = 4
		box.content_margin_bottom = 0
		for style in ["normal", "hover", "pressed"]:
			button.add_theme_stylebox_override(style, box)
		button.disabled = (item == "Back" and not vm.can_rollback()) or (item == "Skip" and not skip_sensitive()) or (item in ["Q.Save", "Q.Load"] and automatic_slot_count("quick") <= 0) or (item == "Q.Load" and request_slot_info("quick-1").is_empty())
		if (item == "Auto" and auto_read) or (item == "Skip" and skipping):
			button.add_theme_color_override("font_color", Color("cc6600"))

func dispatch(action: String) -> void:
	match action:
		"Start": start_game()
		"Back": rollback()
		"History": open_menu("history")
		"Save": open_menu("save")
		"Load": open_menu("load")
		"Prefs", "Preferences": open_menu("preferences")
		"About": open_menu("about")
		"Help": open_menu("help")
		"Quit": request_quit()
		"Main Menu": confirm("Are you sure you want to return to the main menu?\nThis will lose unsaved progress.", to_main_menu)
		"Return": close_menu()
		"Q.Save": save_rotating("quick", true, true)
		"Q.Load":
			if automatic_slot_count("quick") <= 0: return
			if slot_save_pending("quick-1"): return
			if not storage.slot_exists("slot-quick-1"): notice("No quick save exists.")
			else: confirm("Are you sure you want to quick-load?\nThis will lose unsaved progress.", load_slot.bind("quick-1"))
		"Auto":
			auto_read = not auto_read
			prefs.afm_enable = auto_read
			elapsed = 0
			build_quick_menu()
		"Skip":
			if not skipping and not skip_sensitive(): return
			skipping = not skipping
			build_quick_menu()

func start_game(label := "start", args: Array = [], kwargs: Dictionary = {}) -> void:
	prepare_story()
	if compiled.errors.is_empty():
		if args.is_empty() and kwargs.is_empty(): vm.start(compiled, label)
		elif vm.has_method("start_with_arguments"): vm.start_with_arguments(compiled, label, args, kwargs)
		else: show_error("Label arguments require a native compiled program.")
	else: show_error("\n".join(compiled.errors))

func prepare_story() -> void:
	clear_save_screenshot()
	autosave_count = 0
	_story_active = true
	show()
	cancel_transition()
	main_menu = false
	menu_name = ""
	game_menu.hide()
	main_menu_view.hide()
	hidden_ui = false
	auto_read = prefs.afm_enable
	skipping = false
	build_quick_menu()
	restore_audio = true

func on_story_finished() -> void:
	to_main_menu()

func to_main_menu() -> void:
	reset_main_menu()

func reset_main_menu(keep_audio := false) -> void:
	clear_save_screenshot()
	var ended := _story_active
	_story_active = false
	cancel_transition()
	vm.running = false
	main_menu = true
	menu_name = ""
	game_menu.hide()
	dialogue.hide()
	choices.hide()
	quick.hide()
	auto_read = false
	skipping = false
	if not keep_audio: mixer.stop_all()
	save_profile()
	build_main_menu()
	if embedded: hide()
	if ended: story_ended.emit(vm.variables.get("_return"))

func cancel_transition() -> void:
	epoch += 1
	if tween and tween.is_valid(): tween.kill()
	if is_instance_valid(transition_copy):
		transition_copy.queue_free()
		transition_copy = null
	fade_view.hide()
	busy = false

@abstract func draw_stage(state: Dictionary) -> void

@abstract func present(wait: Dictionary) -> void

func show_caption(wait: Dictionary) -> void:
	dialogue_text.text = markup(wait.get("text", ""), dialogue_text)

func show_wait(wait: Dictionary) -> void:
	if not choices.has_method("bind_items"): clear(choices)
	if wait.get("op", "") == "pause":
		dialogue.hide()
	else:
		dialogue.visible = not hidden_ui and menu_name.is_empty()
		dialogue_text.visible_characters = -1 if float(prefs.text_speed) == 0 else 0
		var who: String = wait.get("who", "")
		speaker.visible = not who.is_empty()
		if speaker.visible:
			speaker.text = translated(compiled.characters[who].name)
			speaker.add_theme_color_override("font_color", Color(compiled.characters[who].color))
		show_caption(wait)
	if wait.get("op", "") == "menu": show_choices(wait)
	quick.visible = not hidden_ui and menu_name.is_empty()
	build_quick_menu()
	if self_voicing: speak_current()

func show_choices(wait: Dictionary) -> void:
	if not prefs.skip_after_choices: skipping = false
	if choices.has_method("bind_items"):
		var items := []
		for index in wait.choices.size(): items.append({"id": str(wait.get("id", "")) + "/" + str(index), "caption": choice_source(wait, wait.choices[index]), "enabled": choice_enabled(wait, index), "chosen": choice_chosen(index)})
		choices.bind_items(items, choose)
		for index in items.size():
			var row: Control = choices.rows[items[index].id]
			row.text = button_caption(items[index].caption, vm.variables, row, true, false)
			row.set_meta("rendot_choice_chosen", items[index].chosen)
			var speech := speak_control.bind(row)
			if not row.focus_entered.is_connected(speech): row.focus_entered.connect(speech)
			if not row.mouse_entered.is_connected(speech): row.mouse_entered.connect(speech)
	else:
		for i in wait.choices.size():
			var button := make_button(choices, choice_source(wait, wait.choices[i]), choose.bind(i), 22, false)
			button.disabled = not choice_enabled(wait, i)
			button.set_meta("rendot_choice_chosen", choice_chosen(i))
			button.custom_minimum_size = Vector2(790, 35)
			button.alignment = HORIZONTAL_ALIGNMENT_CENTER
			button.add_theme_color_override("font_color", Color("cccccc"))
			button.add_theme_color_override("font_hover_color", Color.WHITE)
			button.add_theme_stylebox_override("normal", boxed_style("gui/button/choice_idle_background.png", Vector4(100, 4, 100, 4)))
			button.add_theme_stylebox_override("hover", boxed_style("gui/button/choice_hover_background.png", Vector4(100, 4, 100, 4)))
			button.add_theme_stylebox_override("focus", boxed_style("gui/button/choice_hover_background.png", Vector4(100, 4, 100, 4)))
	choices.size.y = 0
	choices.position.y = 270 - (wait.choices.size() * 35 + (wait.choices.size() - 1) * 22) / 2.0
	choices.visible = not hidden_ui and menu_name.is_empty()

func sync_audio(force := false) -> void:
	mixer.assets = assets
	mixer.sync(vm.audio, prefs, force)
	players = mixer.players

func _exit_tree() -> void:
	if not translation_domain_id.is_empty(): TranslationServer.remove_domain(translation_domain_id)
	if _owns_quit_handler:
		get_tree().root.close_requested.disconnect(request_quit)
		get_tree().auto_accept_quit = _previous_quit_mode
	if not autosave_frame.is_null() and autosave_frame.is_connected(capture_autosave):
		autosave_frame.disconnect(capture_autosave)
	autosave_frame = Signal()
	finish_autosave()
	finish_manual_save()
	if slot_thread != null:
		slot_thread.wait_to_finish()
		slot_thread = null
	slot_checks.clear()
	slot_requests.clear()
	storage.before_access = Callable()
	for player in players.values():
		if is_instance_valid(player):
			player.stop()
			player.stream = null
	players.clear()

func apply_volume() -> void:
	mixer.apply_preferences(prefs)

func sync_clock() -> void:
	mixer.sync_clock()

func advance() -> void:
	if main_menu or not menu_name.is_empty() or modal.visible: return
	if hidden_ui:
		hidden_ui = false
		show_wait(vm.waiting)
		return
	if busy:
		cancel_transition()
		draw_stage(vm.stage)
		show_wait(vm.waiting)
		return
	# The dialogue reveal plan already handled say, including a hidden suffix after {done}.
	if vm.waiting.get("op") != "say" and dialogue_text.visible_characters >= 0 and dialogue_text.visible_characters < dialogue_text.get_total_character_count():
		dialogue_text.visible_characters = -1
		return
	sync_clock()
	vm.advance()

func choose(index: int) -> void:
	if busy or modal.visible: return
	sync_clock()
	vm.choose(index)

func choice_enabled(wait: Dictionary, index: int) -> bool:
	return vm.choice_enabled(index) if vm.has_method("choice_enabled") else wait.choices[index].get("selectable", true)

func choice_chosen(index: int) -> bool:
	return vm.menu_choice_chosen(index) if vm.has_method("menu_choice_chosen") else false

@abstract func rollback() -> void

func rollforward() -> void:
	if main_menu or not menu_name.is_empty() or modal.visible: return
	restore_audio = true
	if not vm.rollforward(): advance()

func _process(delta: float) -> void:
	poll_slot_checks()
	process_auto_advance(delta, true)

func skip_allowed() -> bool:
	return vm != null and vm.variables.get("config", {}).get("allow_skipping", true) and vm.variables.get("_skipping", true)

func skip_sensitive() -> bool:
	return not main_menu and skip_allowed() and (prefs.skip_unseen or vm.waiting.get("seen_before", false) or vm.waiting.get("translation_seen_before", false))

func holding_skip() -> bool:
	if not Input.is_action_pressed("vn_hold_skip"):
		suppress_held_skip = false
		return false
	return not suppress_held_skip and skip_allowed()

func process_auto_advance(delta: float, reveal: bool) -> void:
	if not storage.notices.is_empty(): notice(storage.notices.pop_front())
	if main_menu or busy or not menu_name.is_empty() or modal.visible or hidden_ui or not vm.running: return
	elapsed += delta
	if reveal and float(prefs.text_speed) > 0 and dialogue_text.visible_characters >= 0:
		reveal_count += delta * float(prefs.text_speed)
		dialogue_text.visible_characters = int(reveal_count)
	if vm.waiting.get("op") == "pause":
		if float(vm.waiting.seconds) > 0 and elapsed >= float(vm.waiting.seconds): advance()
		return
	if vm.waiting.get("op") == "menu": return
	var hold_skip := holding_skip()
	if skipping or hold_skip:
		if elapsed < float(vm.variables.get("config", {}).get("skip_delay", 50)) / 1000.0: return
		if skip_sensitive():
			dialogue_text.visible_characters = -1
			advance()
		elif skipping: dispatch("Skip")
	elif auto_read and elapsed > auto_delay() and auto_forward_ready():
		advance()

func auto_forward_ready() -> bool:
	return true

func auto_delay() -> float:
	if float(prefs.auto_time) == 0: return INF
	var config: Dictionary = vm.variables.get("config", {})
	var count := auto_character_count()
	return (float(config.get("afm_bonus", 25)) + count) / float(config.get("afm_characters", 250)) * float(prefs.auto_time)

func auto_character_count() -> int:
	return dialogue_text.get_total_character_count()

func manual_advance() -> void:
	if auto_read and not prefs.afm_after_click and vm.variables.get("config", {}).get("default_afm_enable", false) != null and vm.waiting.get("op") == "say" and not busy and not hidden_ui:
		dispatch("Auto")
		return
	advance()

func toggle_interface() -> void:
	if main_menu or menu_name != "" or modal.visible: return
	hidden_ui = not hidden_ui
	dialogue.visible = not hidden_ui and vm.waiting.get("op") != "pause"
	quick.visible = not hidden_ui
	choices.visible = not hidden_ui and vm.waiting.get("op") == "menu"

func _input(event: InputEvent) -> void:
	if embedded and not is_visible_in_tree(): return
	# Dedicated text advance cannot activate a focused menu button.
	if not main_menu and menu_name.is_empty() and not modal.visible:
		if event.is_action_pressed("vn_advance_text"):
			manual_advance()
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed("vn_skip"):
			dispatch("Skip")
			get_viewport().set_input_as_handled()

func speak_current() -> void:
	speak_text(spoken_current())

func spoken_current() -> String:
	var accessible = preload("res://addons/rendot/presentation/accessibility_text.gd")
	var parts: Array[String] = []
	if speaker.visible: parts.append(accessible.text(speaker, self))
	parts.append(accessible.text(dialogue_text, self))
	if vm.waiting.get("op") == "menu":
		for option in choices.get_children():
			if option is Control: parts.append(accessible.text(option, self))
	return ". ".join(parts.filter(func(value): return not value.is_empty()))

func speak_control(control: Control) -> void:
	if self_voicing and is_instance_valid(control): speak_text(preload("res://addons/rendot/presentation/accessibility_text.gd").text(control, self))

func set_voicing(mode: String) -> void:
	if not self_voicing_enabled: return
	if self_voicing and prefs.voicing_mode == "speech" and mode != "speech": DisplayServer.tts_stop()
	self_voicing = not mode.is_empty()
	prefs.voicing_mode = mode
	if is_instance_valid(speech_region) and mode != "screenreader":
		speech_region.queue_free()
		speech_region = null
	if self_voicing: speak_current()

func speak_text(text: String) -> void:
	if not self_voicing_enabled or not self_voicing or text.strip_edges().is_empty(): return
	if prefs.voicing_mode == "screenreader":
		if not is_instance_valid(speech_region):
			speech_region = Control.new()
			speech_region.mouse_filter = Control.MOUSE_FILTER_IGNORE
			speech_region.accessibility_live = AccessibilityServer.LIVE_POLITE
			ui.add_child(speech_region)
		speech_region.accessibility_name = text
		return
	if prefs.voicing_mode == "clipboard":
		if DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD): DisplayServer.clipboard_set(text)
		return
	var voices := DisplayServer.tts_get_voices_for_language(speech_language())
	if voices.is_empty():
		notice("No system speech voice is available.")
		return
	var voice: String = prefs.voicing_voice if prefs.voicing_voice in voices else voices[0]
	DisplayServer.tts_speak(text, voice, 100, 1.0, prefs.voicing_speed, 0, true)

func speech_language() -> String:
	var locale := ""
	if prefs.language.is_empty():
		if game_config != null and game_config.settings != null: locale = game_config.settings.source_locale
	else:
		var catalog := native_translation(prefs.language)
		locale = catalog.locale if catalog != null else legacy_translation_locale(prefs.language)
	return locale.replace("-", "_").get_slice("_", 0).to_lower() if not locale.is_empty() else "en"

func _unhandled_input(event: InputEvent) -> void:
	if embedded and not is_visible_in_tree(): return
	if event.is_action_pressed("vn_menu"):
		if modal.visible: close_modal()
		elif menu_name != "": close_menu()
		elif not main_menu: open_menu("save")
	elif event.is_action_pressed("vn_advance") or event.is_action_pressed("vn_advance_text") or event is InputEventAction and event.is_action_pressed("ui_accept"): manual_advance()
	elif event.is_action_pressed("vn_rollback"): rollback()
	elif event.is_action_pressed("vn_rollforward"): rollforward()
	elif event.is_action_pressed("vn_hide"): toggle_interface()
	elif event.is_action_pressed("vn_skip"): dispatch("Skip")
	elif event.is_action_pressed("vn_quicksave"): save_rotating("quick", true, true)
	elif event.is_action_pressed("vn_quickload"): dispatch("Q.Load")
	elif event.is_action_pressed("vn_fullscreen"): toggle_fullscreen()
	elif event.is_action_pressed("vn_screenshot"): take_screenshot()
	elif self_voicing_enabled and event.is_action_pressed("vn_self_voice", false, true):
		set_voicing("" if self_voicing else "speech")
		save_profile()
	else: return
	get_viewport().set_input_as_handled()

func remember_menu() -> void:
	if menu_name.is_empty(): return
	var scroll := game_menu.get_node_or_null("Content/Scroll") as ScrollContainer
	var focus := get_viewport().gui_get_focus_owner()
	menu_context[menu_name] = {"scroll": scroll.scroll_vertical if scroll else 0, "focus": focus.get_meta("action_name", "") if focus else ""}

func clear_save_screenshot() -> void:
	last_game_image = null
	screenshot_pinned = false
	screenshot_wait = ""

func capture_save_screenshot() -> void:
	last_game_image = capture_current_frame()
	screenshot_pinned = last_game_image != null
	screenshot_wait = vm.waiting.get("id", "")

func capture_current_frame() -> Image:
	if DisplayServer.get_name() == "headless": return null
	return get_viewport().get_texture().get_image()

func menu_background_texture(path: String) -> Texture2D:
	return texture(path)

func current_menu_screen() -> String:
	return menu_name

func open_menu(name: String) -> void:
	if modal.visible: return
	if menu_name.is_empty() and not main_menu:
		if not screenshot_pinned: last_game_image = capture_current_frame()
		menu_focus = get_viewport().gui_get_focus_owner()
	remember_menu()
	menu_name = name
	dialogue.hide()
	choices.hide()
	quick.hide()
	main_menu_view.hide()
	game_menu.show()
	clear(game_menu.get_node("Content"))
	game_menu.get_node("Background").texture = menu_background_texture("gui/main_menu.png" if main_menu else "gui/game_menu.png")
	game_menu.get_node("Heading").text = translated(name.capitalize())
	var nav: VBoxContainer = game_menu.get_node("Navigation")
	var items := ["Start", "Load", "Preferences", "About", "Help", "Quit"] if main_menu else ["History", "Save", "Load", "Preferences", "Main Menu", "About", "Help", "Quit"]
	if bind_authored_buttons(nav):
		for button in nav.find_children("*", "Button", true, false):
			if not button is CommandButton: continue
			button.visible = str(button.action) in items and not (button.hide_on_web and OS.has_feature("web"))
			button.toggle_mode = true
			button.set_pressed_no_signal(str(button.action).to_lower() == name)
	else:
		clear(nav)
		nav.position.y = 202 if not main_menu else 242
		nav.size.y = 0
		for item in items:
			if item == "Quit" and OS.has_feature("web"): continue
			var button := make_button(nav, item, dispatch.bind(item))
			if item.to_lower() == name: button.add_theme_color_override("font_color", Color.WHITE)
	var back: Button = game_menu.get_node("Return")
	back.text = translated("Return")
	if not back.pressed.is_connected(close_menu): back.pressed.connect(close_menu)
	match name:
		"save", "load": build_slots()
		"preferences": build_preferences()
		"history": build_history()
		"about": build_about()
		"help": build_help()
	call_deferred("restore_menu_context")

func restore_menu_context() -> void:
	if menu_name.is_empty(): return
	var context: Dictionary = menu_context.get(menu_name, {})
	var scroll := game_menu.get_node_or_null("Content/Scroll") as ScrollContainer
	if scroll: scroll.scroll_vertical = int(context.get("scroll", 0))
	if context.get("focus", "") != "":
		for control in game_menu.find_children("*", "Button", true, false):
			if control.get_meta("action_name", "") == context.focus:
				control.grab_focus()
				break

func close_menu() -> void:
	remember_menu()
	menu_name = ""
	game_menu.hide()
	if main_menu:
		build_main_menu()
	else:
		dialogue.visible = not hidden_ui
		quick.visible = not hidden_ui
		choices.visible = not hidden_ui and vm.waiting.get("op") == "menu"
	if is_instance_valid(menu_focus): menu_focus.grab_focus()

func panel_path(name: String) -> String:
	var path := gui_directory.path_join(name + ".tscn")
	if ResourceLoader.exists(path): return path
	return "res://addons/rendot/templates/game/gui".path_join(name + ".tscn")

func file_slots_scene() -> PackedScene:
	if game_menu != null and game_menu.has_meta("file_slots_scene"): return game_menu.get_meta("file_slots_scene") as PackedScene
	var path := panel_path("file_slots")
	return load(path) as PackedScene if ResourceLoader.exists(path) else null

func screen_scene(name: String) -> Control:
	return file_slots_scene().instantiate() if name == "file_slots" else load(panel_path(name)).instantiate()

func scroll_content() -> VBoxContainer:
	var scroll := screen_scene("scroll_content")
	game_menu.get_node("Content").add_child(scroll)
	var bar: VScrollBar = scroll.get_v_scroll_bar()
	var track := boxed_style("gui/scrollbar/vertical_idle_bar.png", Vector4(6, 6, 6, 6), false)
	var thumb := boxed_style("gui/scrollbar/vertical_idle_thumb.png", Vector4(6, 6, 6, 6), false)
	if track.texture != null: bar.add_theme_stylebox_override("scroll", track)
	if thumb.texture != null:
		for state in ["grabber", "grabber_highlight", "grabber_pressed"]: bar.add_theme_stylebox_override(state, thumb)
	if track.texture != null or thumb.texture != null:
		var empty := ImageTexture.create_from_image(Image.create_empty(1, 1, false, Image.FORMAT_RGBA8))
		for icon in ["increment", "decrement", "increment_highlight", "decrement_highlight", "increment_pressed", "decrement_pressed"]: bar.add_theme_icon_override(icon, empty)
	return scroll.get_node("Rows")

func build_slots() -> void:
	var screen := screen_scene("file_slots")
	game_menu.get_node("Content").add_child(screen)
	if screen.has_method("bind_player"):
		screen.bind_player(self)
		return
	var page_label: LineEdit = screen.get_node("PageName")
	page_label.text = page_names.get(page, translated("Page {}" ).replace("{}", page)) if page not in ["auto", "quick"] else translated("Automatic saves" if page == "auto" else "Quick saves")
	page_label.alignment = HORIZONTAL_ALIGNMENT_CENTER
	page_label.flat = true
	page_label.text_changed.connect(func(value): page_names[page] = value; save_profile())
	page_label.editable = page not in ["auto", "quick"]
	for i in 6:
		var slot := page + "-" + str(i + 1)
		var data := request_slot_info(slot)
		var button := make_button(screen.get_node("Grid"), "", slot_action.bind(slot), 14)
		button.custom_minimum_size = Vector2(276, 206)
		button.set_meta("action_name", "slot-" + slot)
		button.add_theme_stylebox_override("normal", boxed_style("gui/button/slot_idle_background.png", Vector4(10, 10, 10, 10)))
		button.add_theme_stylebox_override("hover", boxed_style("gui/button/slot_hover_background.png", Vector4(10, 10, 10, 10)))
		button.gui_input.connect(slot_delete_input.bind(button, slot))
		var image: Image = storage.thumbnail("slot-" + slot, data)
		if image:
			var shot := TextureRect.new()
			shot.texture = ImageTexture.create_from_image(image)
			shot.position = Vector2(10, 10)
			shot.size = Vector2(256, 144)
			shot.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			shot.mouse_filter = Control.MOUSE_FILTER_IGNORE
			button.add_child(shot)
		var caption := slot_caption(slot, data)
		var time_label := label_at(button, caption, Rect2(10, 158, 256, 20), 14, Color("aaaaaa"))
		time_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var save_label := label_at(button, data.get("save_name", ""), Rect2(10, 178, 256, 18), 14, Color("aaaaaa"))
		save_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var pages: HBoxContainer = screen.get_node("Pages")
	for name in ["<", "A", "Q", "1", "2", "3", "4", "5", "6", "7", "8", "9", ">"]:
		var button := make_button(pages, name, change_page.bind(name), 24)
		button.custom_minimum_size.x = 35
		button.alignment = HORIZONTAL_ALIGNMENT_CENTER
		if name == page or (name == "A" and page == "auto") or (name == "Q" and page == "quick"):
			button.add_theme_color_override("font_color", Color.WHITE)

func slot_caption(slot: String, data: Dictionary) -> String:
	if not data.is_empty(): return format_time(data)
	return translated("Incompatible save") if storage.occupancy.get("slot-" + slot, {}).get("incompatible", false) else translated("empty slot")

func format_time(data: Dictionary) -> String:
	return preload("res://addons/rendot/presentation/file_actions.gd").format_time(data, "%A, %B %d %Y, %H:%M")

func change_page(name: String) -> void:
	if name == "A": page = "auto"
	elif name == "Q": page = "quick"
	elif name == ">": page = str(maxi(1, page.to_int() + 1))
	elif name == "<": page = str(maxi(1, page.to_int() - 1))
	else: page = name
	open_menu(menu_name)

func can_delete_slot(slot: String) -> bool:
	return vm.replay_stack.is_empty() and not slot_save_pending(slot) and storage.slot_exists("slot-" + slot)

func delete_slot(slot: String) -> bool:
	return vm.replay_stack.is_empty() and storage.delete("slot-" + slot) == OK

func slot_delete_input(event: InputEvent, button: Button, slot: String) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_DELETE and can_delete_slot(slot):
		confirm("Are you sure you want to delete this save?", func(): delete_slot(slot); open_menu(menu_name))
		button.accept_event()

func slot_action(slot: String) -> void:
	if slot_save_pending(slot): return
	if menu_name == "load":
		if storage.slot_exists("slot-" + slot):
			if main_menu: load_slot(slot)
			else: confirm("Loading will lose unsaved progress.\nAre you sure you want to do this?", load_slot.bind(slot))
	elif storage.slot_exists("slot-" + slot):
		confirm("Are you sure you want to overwrite your save?", request_story_save.bind(slot))
	else:
		request_story_save(slot)

func autosave_after_draw(token: int) -> void:
	if token != epoch or not is_inside_tree(): return
	autosave_epoch = token
	autosave_frame = get_tree().process_frame if DisplayServer.get_name() == "headless" else RenderingServer.frame_post_draw
	if not autosave_frame.is_connected(capture_autosave):
		autosave_frame.connect(capture_autosave, CONNECT_ONE_SHOT)

func capture_autosave() -> void:
	autosave_frame = Signal()
	if autosave_epoch == epoch and vm.running and not main_menu and not modal.visible:
		begin_autosave()

func begin_autosave(take_new_image := true, block := false) -> String:
	if not vm.variables.get("_autosave", true): return ""
	if block:
		finish_autosave()
		if manual_save_job != null and manual_save_job.slot.begins_with("auto-"): finish_manual_save()
	if autosave_job != null or not can_save_story(): return ""
	if manual_save_job != null and manual_save_job.slot.begins_with("auto-"): return ""
	var count := automatic_slot_count("auto")
	if count <= 0: return ""
	var started := Time.get_ticks_usec()
	sync_clock()
	if not can_save_story(): return ""
	var capture: Dictionary = vm.capture_save(false)
	capture["game_version"] = game_version
	var image := capture_current_frame() if take_new_image else last_game_image
	if image != null and not take_new_image: image = image.duplicate()
	autosave_capture_ms = (Time.get_ticks_usec() - started) / 1000.0
	storage.before_access = wait_for_slot_save
	autosave_revision = -1 if block else vm.restore_revision
	autosave_job = AutosaveJob.new()
	autosave_job.start(storage.directory, capture, count, image, thumbnail_size(), not block, vm.save_validator())
	return finish_autosave() if block else ""

func wait_for_slot_save(name: String) -> void:
	if name.begins_with("slot-auto-"): finish_autosave()
	if name.begins_with("slot-") and slot_save_pending(name.trim_prefix("slot-")): finish_manual_save()

func poll_autosave() -> void:
	if autosave_job != null and autosave_job.poll(): finish_autosave()
	if manual_save_job != null and manual_save_job.poll(): finish_manual_save()

func finish_autosave() -> String:
	if autosave_job == null: return ""
	var job = autosave_job
	autosave_job = null
	job.finish()
	autosave_work_ms = job.elapsed_ms
	if job.error.is_empty():
		autosave_count = 0
		if autosave_revision >= 0: notify_autosave.call_deferred(autosave_revision)
	if not job.error.is_empty(): notice(job.error)
	elif not job.warning.is_empty(): notice(job.warning)
	if refresh_auto_slots:
		refresh_auto_slots = false
		refresh_slot_views.call_deferred()
	return job.error

func notify_autosave(revision: int) -> void:
	if is_inside_tree() and vm.running and vm.restore_revision == revision and not main_menu:
		autosaved.emit()

func save_rotating(kind: String, feedback: bool, background := false, message := "Saved.") -> bool:
	if not can_save_story(): return false
	var count := automatic_slot_count(kind)
	if count <= 0: return false
	return write_story_slot(kind + "-1", feedback, count, background, message)

func automatic_slot_count(_kind: String) -> int:
	return 10

func thumbnail_size() -> Vector2i:
	var save_screen := game_config.screen_scene("save") if game_config != null else null
	return preload("res://addons/rendot/presentation/native_ui/file_slots_panel.gd").capture_size(save_screen if save_screen != null else file_slots_scene())

func can_save_story() -> bool:
	return not main_menu and vm.running and not busy

func save_slot(slot: String, feedback := true) -> bool:
	return write_story_slot(slot, feedback, 0)

func request_story_save(slot: String) -> bool:
	return write_story_slot(slot, true, 0, true)

func slot_save_pending(slot: String) -> bool:
	return (autosave_job != null and slot.begins_with("auto-")) or (manual_save_job != null and manual_save_job.affects_slot(slot))

func write_story_slot(slot: String, feedback: bool, rotation_count: int, background := false, message := "Saved.", metadata := {}) -> bool:
	if not can_save_story():
		if feedback and (main_menu or not vm.running or busy): notice("Start the game before saving.")
		return false
	if background:
		if manual_save_job != null or (slot.begins_with("auto-") and autosave_job != null):
			if feedback: notice("A save is already in progress.")
			return false
	else:
		finish_manual_save()
		if slot.begins_with("auto-"): finish_autosave()
	sync_clock()
	if not can_save_story(): return false
	var data: Dictionary = vm.capture_save(false)
	data.merge(metadata)
	data["game_version"] = game_version
	var image := last_game_image if screenshot_pinned or not current_menu_screen().is_empty() else capture_current_frame()
	if image != null: image = image.duplicate()
	var job := AutosaveJob.new()
	job.start(storage.directory, data, rotation_count, image, thumbnail_size(), background, vm.save_validator(), slot)
	var feedback_message := message if feedback else ""
	if background:
		manual_save_job = job
		manual_save_message = feedback_message
		storage.before_access = wait_for_slot_save
		if feedback: notice("Saving…")
		return true
	var saved := complete_story_save(job, feedback_message)
	if saved: build_quick_menu()
	return saved

func finish_manual_save() -> void:
	if manual_save_job == null: return
	var job := manual_save_job
	manual_save_job = null
	complete_story_save(job, manual_save_message)
	refresh_slot_views.call_deferred()

func complete_story_save(job: AutosaveJob, message: String) -> bool:
	job.finish()
	for name: String in storage.occupancy.keys():
		if job.affects_slot(name.trim_prefix("slot-")): storage.occupancy.erase(name)
	if not job.error.is_empty():
		notice(job.error)
		return false
	if not job.warning.is_empty(): notice(job.warning)
	elif not message.is_empty(): notice(message)
	return true

func slot_revision() -> Array:
	var revision: String = vm.program.get("hash", "")
	var overrides = vm.get("label_overrides")
	return [revision, overrides.hash() if overrides is Dictionary else 0, vm.program.get("continuations", {}).get("binding_hash", "")]

func slot_info(slot: String) -> Dictionary:
	var revision := slot_revision()
	return {} if revision[0].is_empty() else storage.slot_info("slot-" + slot, vm.inspect_save, revision)

func request_slot_info(slot: String, allow_preview := false) -> Dictionary:
	if autosave_job != null and slot.begins_with("auto-"):
		refresh_auto_slots = true
		return {}
	if slot_save_pending(slot): return {}
	if not slot_threads_available: return slot_info(slot)
	var revision := slot_revision()
	if revision[0].is_empty(): return {}
	return storage.slot_info("slot-" + slot, vm.inspect_save, revision, queue_slot_check, allow_preview)

func queue_slot_check(name: String, entry: Dictionary) -> void:
	if not slot_checks.has(name): slot_requests[name] = entry

func poll_slot_checks() -> void:
	if slot_thread != null:
		if slot_thread.is_alive(): return
		var results = slot_thread.wait_to_finish()
		slot_thread = null
		if not results is Dictionary:
			slot_threads_available = false
			results = {}
		var revision := slot_revision()
		for name: String in results:
			var entry: Dictionary = slot_checks[name]
			if entry.revision != revision or slot_save_pending(name.trim_prefix("slot-")): continue
			var current: Dictionary = storage.slot_stamp(name, not entry.digest.is_empty())
			if entry.stamp != current.stamp or entry.digest != current.digest: continue
			entry["info"] = results[name].info
			entry["incompatible"] = results[name].incompatible
			storage.occupancy[name] = entry
			var message: String = results[name].notice
			if not message.is_empty() and message not in storage.notices: storage.notices.append(message)
		slot_checks.clear()
		refresh_slot_views()
	for name: String in slot_requests.keys():
		if not slot_save_pending(name.trim_prefix("slot-")): continue
		slot_requests.erase(name)
		if autosave_job != null and name.begins_with("slot-auto-"): refresh_auto_slots = true
	if slot_requests.is_empty(): return
	var reader := Storage.new()
	reader.directory = storage.directory
	slot_checks = slot_requests
	slot_requests = {}
	slot_thread = Thread.new()
	# The worker owns its reader and validator, without access to the live player.
	var names := slot_checks.keys()
	var validator: RefCounted = vm.save_validator()
	if slot_thread.start(func(): return reader.read_slots(names, validator), Thread.PRIORITY_LOW) != OK:
		slot_thread = null
		slot_checks.clear()
		slot_threads_available = false
		refresh_slot_views()

func refresh_slot_views() -> void:
	if not is_inside_tree(): return
	build_quick_menu()
	if menu_name in ["save", "load"] and game_menu.visible:
		remember_menu()
		clear(game_menu.get_node("Content"))
		build_slots()
		if not modal.visible: restore_menu_context.call_deferred()

func load_slot(slot: String) -> bool:
	var data: Dictionary = storage.read("slot-" + slot, vm.decode_save)
	if data.is_empty():
		notice(storage.last_error if not storage.last_error.is_empty() else "The save is empty or damaged.")
		return false
	var recovery: String = storage.last_error if storage.recovered_backup else ""
	var problem: String = vm.request_load(apply_slot.bind(data))
	if not problem.is_empty():
		notice(problem)
		return false
	if not recovery.is_empty(): notice(recovery)
	return true

func apply_slot(data: Dictionary) -> void:
	clear_save_screenshot()
	autosave_count = 0
	main_menu = false
	menu_name = ""
	hidden_ui = false
	auto_read = false
	skipping = false
	restore_audio = true
	vm.apply_save(data)
	_story_active = true
	show()
	game_menu.hide()
	main_menu_view.hide()
	modal.hide()
	auto_read = false
	skipping = false

func preference_button(parent: Node, text: String, key: String) -> void:
	var button := make_button(parent, text, func():
		prefs[key] = not prefs[key]
		apply_volume()
		save_profile()
		open_menu("preferences"))
	option_style(button, not prefs[key] if key == "transitions" else prefs[key], "check")

func option_style(button: Button, selected: bool, kind: String) -> void:
	if selected: button.add_theme_color_override("font_color", Color.WHITE)
	# Ren'Py markers occupy a fixed 25px inset, including unselected options.
	var box := StyleBoxEmpty.new()
	box.content_margin_left = 25
	box.content_margin_top = 3
	box.content_margin_bottom = 4
	for state in ["normal", "hover", "pressed"]:
		button.add_theme_stylebox_override(state, box)
	var marker := picture(button, "gui/button/" + kind + ("_selected_foreground.png" if selected else "_foreground.png"), Rect2(0, 0, 25, 36))
	marker.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED

func build_preferences() -> void:
	var content := scroll_content()
	var screen := screen_scene("preferences")
	content.add_child(screen)
	if screen.has_method("bind_player"):
		screen.bind_player(self)
		return
	var cols: Array = screen.get_node("Options").get_children()
	for col in cols:
		col.get_node("Heading").text = translated(col.get_node("Heading").text)
	for mode in ["Window", "Fullscreen"]:
		var button := make_button(cols[0], mode, func():
			set_window_mode(DisplayServer.WINDOW_MODE_WINDOWED if mode == "Window" else DisplayServer.WINDOW_MODE_FULLSCREEN)
			open_menu("preferences"))
		var selected: bool = (DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_WINDOWED) == (mode == "Window")
		option_style(button, selected, "radio")
	preference_button(cols[1], "Unseen Text", "skip_unseen")
	preference_button(cols[1], "After Choices", "skip_after_choices")
	preference_button(cols[1], "Transitions", "transitions")
	var languages := [["Original script", ""], ["Czech", "czech"], ["Danish", "danish"], ["French", "french"], ["Italian", "italian"], ["Malay", "malay"], ["Russian", "russian"], ["Spanish", "spanish"], ["Ukrainian", "ukrainian"], ["Japanese", "japanese"], ["Korean", "korean"], ["Simplified Chinese", "schinese"], ["Traditional Chinese", "tchinese"]]
	languages = available_languages(languages)
	for i in languages.size():
		var item: Array = languages[i]
		var button := make_button(cols[2 if i < 7 else 3], item[0], set_language.bind(item[1]))
		button.text = item[0]
		option_style(button, prefs.language == item[1], "radio")
	for entries in [[["Text Speed", "text_speed", 200.0], ["Auto-Forward Time", "auto_time", 30.0]], [["Music Volume", "music_volume", 1.0], ["Sound Volume", "sound_volume", 1.0]]]:
		var column: VBoxContainer = screen.get_node("Sliders/Reading" if entries[0][1] == "text_speed" else "Sliders/Audio")
		for entry in entries:
			var label := Label.new()
			label.text = translated(entry[0])
			label.add_theme_color_override("font_color", Color("cc6600"))
			label.add_theme_font_size_override("font_size", 28)
			column.add_child(label)
			var slider := HSlider.new()
			slider.custom_minimum_size = Vector2(350, 30)
			slider.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
			slider.max_value = float(entry[2])
			if entry[1] == "text_speed": slider.min_value = 1.0
			slider.step = 0.01
			slider.set_meta("action_name", entry[1])
			slider.tooltip_text = translated(entry[0])
			slider.value = 200.0 if entry[1] == "text_speed" and prefs.text_speed == 0 else float(prefs[entry[1]])
			var track := boxed_style("gui/slider/horizontal_idle_bar.png", Vector4(4, 15, 4, 15), false)
			if track.texture != null:
				slider.add_theme_stylebox_override("slider", track)
				slider.add_theme_stylebox_override("grabber_area", StyleBoxEmpty.new())
			var handle := texture("gui/slider/horizontal_idle_thumb.png", false)
			if handle != null: slider.add_theme_icon_override("grabber", handle)
			var hover_handle := texture("gui/slider/horizontal_hover_thumb.png", false)
			if hover_handle != null: slider.add_theme_icon_override("grabber_highlight", hover_handle)
			slider.value_changed.connect(func(value): prefs[entry[1]] = 0.0 if entry[1] == "text_speed" and value >= 200.0 else value; apply_volume(); save_profile())
			column.add_child(slider)
	var mute_gap := Control.new()
	mute_gap.custom_minimum_size.y = 6
	screen.get_node("Sliders/Audio").add_child(mute_gap)
	preference_button(screen.get_node("Sliders/Audio"), "Mute All", "mute")

func native_translation(language: String) -> Translation:
	return game_config.translation_for(language) if game_config != null else null

func language_available(language: String) -> bool:
	return language.is_empty() or translations.has(language) or game_config != null and game_config.has_translation(language)

func available_languages(languages: Array) -> Array:
	for language: String in translations:
		if not language.is_empty() and not languages.any(func(entry): return entry[1] == language):
			languages.append([language.capitalize(), language])
	if game_config:
		var options := game_config.translation_options()
		for language in options:
			if languages.any(func(entry): return entry[1] == language): continue
			languages.append([TranslationServer.get_language_name(options[language].locale.get_slice("_", 0)), language])
	return languages

func set_language(language: String) -> void:
	prefs.language = language
	apply_language()
	save_profile(true)
	build_quick_menu()
	build_main_menu()
	if vm.running:
		show_wait(vm.waiting)
	open_menu("preferences")

func show_authored_panel(name: String) -> bool:
	var path := panel_path(name)
	if not ResourceLoader.exists(path): return false
	var panel := (load(path) as PackedScene).instantiate()
	if not panel.has_method("bind_player"): panel.free(); return false
	game_menu.get_node("Content").add_child(panel)
	panel.bind_player(self)
	return true

@abstract func build_history() -> void

func text_row(parent: Node, title: String, body: String, small := false) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 15)
	parent.add_child(row)
	var left := Label.new()
	left.text = translated(title)
	left.custom_minimum_size.x = 260 if small else 230
	if not small:
		row.add_theme_constant_override("separation", 20)
		left.add_theme_color_override("font_color", Color("cc6600"))
	left.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	left.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	left.add_theme_font_size_override("font_size", 20 if small else 24)
	row.add_child(left)
	var right := Label.new()
	right.text = translated(body)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(right)

func build_about() -> void:
	if show_authored_panel("about"): return
	var content := scroll_content()
	var credit := RichTextLabel.new()
	credit.bbcode_enabled = true
	credit.fit_content = true
	credit.scroll_active = false
	credit.text = "[font_size=30]" + game_title + "[/font_size]\n" + game_version + "\n\nRenDot for Godot / Godot " + str(Engine.get_version_info().string)
	content.add_child(credit)

func build_help() -> void:
	if show_authored_panel("help"): return
	var content := scroll_content()
	content.add_theme_constant_override("separation", 15)
	var tabs := HBoxContainer.new()
	content.add_child(tabs)
	for device in ["Keyboard", "Mouse", "Gamepad"]:
		var button := make_button(tabs, device, func(): help_device = device; open_menu("help"))
		var box := StyleBoxEmpty.new()
		box.content_margin_left = 12
		box.content_margin_right = 12
		box.content_margin_top = 3
		box.content_margin_bottom = 4
		for state in ["normal", "hover", "pressed"]: button.add_theme_stylebox_override(state, box)
		if device == help_device: button.add_theme_color_override("font_color", Color.WHITE)
	var entries: Array
	match help_device:
		"Keyboard": entries = [["Enter", "Advances dialogue and activates the interface."], ["Space", "Advances dialogue without selecting choices."], ["Arrow Keys", "Navigate the interface."], ["Escape", "Accesses the game menu."], ["Ctrl", "Skips dialogue while held down."], ["Tab", "Toggles dialogue skipping."], ["Page Up", "Rolls back to earlier dialogue."], ["Page Down", "Rolls forward to later dialogue."], ["H", "Hides the user interface."], ["S", "Takes a screenshot."], ["V", "Toggles self-voicing using available system voices."], ["F5 / F9", "Quick save / quick load."], ["F11", "Toggle fullscreen."]]
		"Mouse": entries = [["Left Click", "Advances dialogue and activates the interface."], ["Middle Click", "Hides the user interface."], ["Right Click", "Accesses the game menu."], ["Mouse Wheel Up", "Rolls back to earlier dialogue."], ["Mouse Wheel Down", "Rolls forward to later dialogue."]]
		_: entries = [["A/Bottom Button", "Advances dialogue and activates the interface."], ["Left Shoulder", "Rolls back to earlier dialogue."], ["Right Shoulder", "Rolls forward to later dialogue."], ["D-Pad, Sticks", "Navigate the interface."], ["Start / B", "Accesses the game menu."], ["Y/Top Button", "Hides the user interface."]]
	for entry in entries:
		if entry[0] != "V" or self_voicing_enabled: text_row(content, entry[0], entry[1])

func confirm(message: String, action: Callable, reject := Callable()) -> void:
	modal_declined = reject
	modal_focus = get_viewport().gui_get_focus_owner()
	if modal.has_method("bind_confirmation"):
		modal.bind_confirmation(translated(message), func(): close_modal(true); action.call(), close_modal)
		return
	clear(modal)
	modal.show()
	picture(modal, "gui/overlay/confirm.png", Rect2(0, 0, 1280, 720))
	var frame := PanelContainer.new()
	frame.position = Vector2(275, 240)
	frame.size = Vector2(730, 240)
	frame.add_theme_stylebox_override("panel", boxed_style("gui/frame.png", Vector4(40, 40, 40, 40)))
	modal.add_child(frame)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 30)
	frame.add_child(column)
	var label := Label.new()
	label.text = translated(message)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(label)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 100)
	column.add_child(row)
	var yes := make_button(row, "Yes", func(): close_modal(true); action.call())
	var no := make_button(row, "No", close_modal)
	for button in [yes, no]:
		var other: Button = no if button == yes else yes
		for property in ["focus_next", "focus_previous", "focus_neighbor_left", "focus_neighbor_right", "focus_neighbor_top", "focus_neighbor_bottom"]:
			button.set(property, button.get_path_to(other))
	no.grab_focus()

func close_modal(accepted := false) -> void:
	var reject := modal_declined
	modal_declined = Callable()
	modal.hide()
	if is_instance_valid(modal_focus): modal_focus.grab_focus()
	if not accepted and reject.is_valid(): reject.call()

func notice(message: String) -> void:
	var label := ui.get_node_or_null(view_paths.notice) as Control
	if label == null or not label.is_inside_tree():
		push_error(message)
		return
	label.text = translated(message)
	label.show()
	if not is_instance_valid(notice_timer):
		notice_timer = Timer.new()
		notice_timer.one_shot = true
		add_child(notice_timer)
		notice_timer.timeout.connect(hide_notice)
	notice_timer.start(3.0)

func hide_notice() -> void:
	ui.get_node(view_paths.notice).hide()

func show_error(message: String) -> void:
	push_error(message)
	confirm(message, func(): pass)

func launch_language(system_locale: String) -> String:
	var locales := {}
	var localized_media: Dictionary = compiled.get("localized_media", {})
	var settings: GameConfig.Settings = game_config.settings if game_config != null else null
	if settings != null and not settings.source_locale.is_empty():
		locales[""] = settings.source_locale
	var options := game_config.translation_options() if game_config != null else {}
	for key: String in options:
		if key.is_empty() or not options[key].populated and not localized_media.has(key): continue
		locales[key] = options[key].locale
	for key: String in translations:
		if key.is_empty() or options.has(key): continue
		var data = translations[key]
		if not data is Dictionary: continue
		var strings = data.get("strings", data)
		var dialogue = data.get("dialogue")
		if (strings is Dictionary and not strings.is_empty()) or (dialogue is Dictionary and not dialogue.is_empty()) or data.get("window_title") is String or data.has("assignments") or localized_media.has(key):
			locales[key] = legacy_translation_locale(key)

	for locale: String in [system_locale, "en"]:
		if locale.is_empty(): continue
		var best_key := ""
		var best_score := 0
		for key: String in locales:
			var score := TranslationServer.compare_locales(locale, locales[key])
			if score > best_score:
				best_key = key
				best_score = score
		if best_score > 0: return best_key

	var fallback = vm.variables.get("config", {}).get("default_language", settings.default_language if settings != null else "")
	return fallback if fallback is String and language_available(fallback) else ""

func legacy_translation_locale(key: String) -> String:
	match key.to_lower():
		"schinese": return "zh_CN"
		"tchinese": return "zh_TW"
	var locale := TranslationServer.standardize_locale(key)
	var language := locale.get_slice("_", 0)
	if language.length() <= 3: return locale
	for code: String in TranslationServer.get_all_languages():
		if TranslationServer.get_language_name(code).nocasecmp_to(key) == 0: return code
	return ""

static func valid_profile(profile: Dictionary) -> bool:
	var seen = profile.get("seen", {})
	var names = profile.get("page_names", {})
	return seen is Dictionary and names is Dictionary \
		and seen.values().all(func(value): return value is bool) \
		and names.values().all(func(value): return value is String)

func preference_value(key: String, value):
	var fallback = prefs[key]
	if not Storage.preference_type_valid(value, fallback) or (key == "language" and not language_available(value)): return null
	return float(value) if fallback is float else value

func load_preferences() -> void:
	prefs.language = launch_language(OS.get_locale())
	preference_defaults = prefs.duplicate()
	var config: ConfigFile = storage.read_preferences()
	for key: String in prefs:
		var value = preference_value(key, config.get_value("preferences", key, null)) if config != null and config.has_section_key("preferences", key) else null
		if value != null:
			stored_preferences[key] = value
			legacy_preferences.erase(key)
	prefs.merge(legacy_preferences, true)
	prefs.merge(stored_preferences, true)
	if prefs.voicing_mode not in ["", "speech", "screenreader", "clipboard"]: prefs.voicing_mode = ""
	self_voicing = self_voicing_enabled and not prefs.voicing_mode.is_empty()
	prefs.voicing_speed = clampf(prefs.voicing_speed, 0.1, 10.0)
	for key in prefs:
		if key.ends_with("_volume"): prefs[key] = clampf(prefs[key], 0, 1)
	prefs.text_speed = clampf(prefs.text_speed, 0, 200)
	prefs.auto_time = clampf(prefs.auto_time, 0, 30)

func save_profile(remember_language := false) -> Error:
	if has_method("invalidate_ui"): call("invalidate_ui")
	return flush_profile(remember_language)

func flush_profile(remember_language := false) -> Error:
	var profile := {"seen": vm.seen, "seen_version": SEEN_VERSION, "page_names": page_names}
	var overrides := legacy_preferences.merged(stored_preferences, true)
	var preference_error := OK
	for key in prefs:
		if overrides.has(key) or prefs[key] != preference_defaults.get(key): overrides[key] = prefs[key]
	if remember_language: overrides.language = prefs.language
	if overrides != stored_preferences:
		var saved: Error = storage.write_preferences(overrides)
		if saved == OK:
			stored_preferences = overrides
			legacy_preferences.clear()
		else:
			preference_error = saved
			notice("Cannot save preferences: " + error_string(saved))
	var result := OK
	if not legacy_preferences.is_empty(): profile.preferences = legacy_preferences
	if profile != stored_profile:
		result = storage.write("profile", profile, valid_profile)
		if result == OK: stored_profile = profile.duplicate(true)
		else: notice("Cannot save profile: " + error_string(result))
	return preference_error if preference_error != OK else result

func toggle_fullscreen() -> void:
	set_window_mode(DisplayServer.WINDOW_MODE_WINDOWED if DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN else DisplayServer.WINDOW_MODE_FULLSCREEN)

func set_window_mode(mode: DisplayServer.WindowMode) -> void:
	if not embedded: DisplayServer.window_set_mode(mode)

func exit_game() -> void:
	save_profile()
	if embedded: exit_requested.emit()
	else: get_tree().quit()

func request_quit() -> void:
	if embedded:
		exit_game()
		return
	if not main_menu:
		confirm("Are you sure you want to quit?", exit_game)
	else:
		exit_game()

func screenshot_path(timestamp: int) -> String:
	var base: String = storage.directory.path_join("screenshot-%d" % timestamp)
	var path := base + ".png"
	var suffix := 1
	while FileAccess.file_exists(path):
		path = "%s-%d.png" % [base, suffix]
		suffix += 1
	return path

func take_screenshot() -> void:
	var image := get_viewport().get_texture().get_image()
	var result := image.save_png(screenshot_path(int(Time.get_unix_time_from_system())))
	notice("Screenshot saved." if result == OK else "Could not save screenshot.")
