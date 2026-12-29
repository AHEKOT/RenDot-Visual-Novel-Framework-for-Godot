extends "res://addons/rendot/runtime/player.gd"
## Native presentation for portable RenDot programs. Game-specific behavior belongs in subclasses.
@export_file("*.res", "*.json") var program_path: String
const FlowActor = preload("res://addons/rendot/extensions/vnccs_flow/actor.gd")
var active_flow_portrait: FlowActor
const StoryProgram = preload("res://addons/rendot/runtime/story_program.gd")
const DialogueTranslation = preload("res://addons/rendot/runtime/dialogue_translation.gd")
const StoryFieldValue = preload("res://addons/rendot/runtime/story_field_value.gd")
@export var storage_id := ""
@export var design_size := Vector2(1280, 720)
@export var ui_texture_aliases: Dictionary = {}
@export_dir var editable_source_root: String
@export var screen_variants: PackedStringArray = []
signal ui_invalidated(changed_roots: Array)
signal label_entered(label: String, abnormal: bool)
var observed_story_fields: Dictionary[String, StoryFieldValue] = {}
var story_publication_queued := false
var gui_module_cache := {}
const CursorPlayer = preload("res://addons/rendot/presentation/cursor_player.gd")
var cursor_player: CursorPlayer

func invalidate_ui(changed_roots: Array = []) -> void:
	if is_instance_valid(background_node): refresh_dynamic_displayables(background_node)
	for node in actors.values(): refresh_dynamic_displayables(node)
	if is_instance_valid(screen_layer):
		for view in screen_layer.get_children():
			if view.is_visible_in_tree() and not view.get_meta("rendot_retiring", false): refresh_dynamic_displayables(view)
	ui_invalidated.emit(changed_roots)

var menu_auxiliary_visibility: Dictionary = {}
var world_stream := preload("res://addons/rendot/presentation/world_stream.gd").new()
const StageScenes = preload("res://addons/rendot/presentation/stage_scenes.gd")
const SceneView = preload("res://addons/rendot/presentation/scene_view.gd")
const LayeredActor = preload("res://addons/rendot/presentation/layered_actor.gd")
const NativeComposition = preload("res://addons/rendot/presentation/composition.gd")
const SourceAppearance = preload("res://addons/rendot/presentation/source_appearance.gd")
const FrameAnimation = preload("res://addons/rendot/presentation/frame_animation.gd")
const StoryInteraction = preload("res://addons/rendot/presentation/story_interaction.gd")
const StoryWaitHost = preload("res://addons/rendot/presentation/story_wait_host.gd")
const ProgramRunner = preload("res://addons/rendot/runtime/program_runner.gd")
const NativeScreen = preload("res://addons/rendot/presentation/native_ui/screen.gd")
const DebugLaunch = preload("res://addons/rendot/runtime/debug_launch.gd")
const PersistentProfile = preload("res://addons/rendot/runtime/persistent_profile.gd")
const TextDecorators = preload("res://addons/rendot/extensions/text_decorators/text_decorators.gd")
const DecoratedLabel = preload("res://addons/rendot/extensions/text_decorators/decorated_label.gd")
const Achievements = preload("res://addons/rendot/extensions/achievements/achievements.gd")
const AchievementGallery = preload("res://addons/rendot/extensions/achievements/gallery.gd")
const CGGallery = preload("res://addons/rendot/extensions/gallery/gallery.gd")
const CGBrowser = preload("res://addons/rendot/extensions/gallery/browser.gd")
var achievements: Achievements
var text_decorators: TextDecorators
var debug_request: Dictionary = {}
var debug_launch_error := ""
var direct_debug_launch := false
const ConditionSwitch = preload("res://addons/rendot/presentation/condition_switch.gd")
const ATL = preload("res://addons/rendot/presentation/atl.gd")
const MovieView = preload("res://addons/rendot/presentation/movie_view.gd")
var movie_frames := MovieView.Frames.new()
var texture_cache = preload("res://addons/rendot/presentation/texture_cache.gd").new()
var upcoming_textures: Array[String] = []
@export var pause_movies_in_menus := true
var atl_sampler = ATL.new()
var dialogue_indicator := preload("res://addons/rendot/presentation/dialogue_indicator.gd").new()
const TextReveal = preload("res://addons/rendot/presentation/text_reveal.gd")
var reading := TextReveal.new()
var reading_plan: Array = []
var multiple_auto_characters := 0
var reading_auto := false
var voice_wait_remaining := 0.0
var story_wait_host: StoryWaitHost
var interaction_view: StoryInteraction:
	get: return story_wait_host.active if is_instance_valid(story_wait_host) else null
const PauseInteraction = preload("res://addons/rendot/presentation/pause_interaction.gd")
const CutsceneInteraction = preload("res://addons/rendot/presentation/cutscene_interaction.gd")
const InputInteraction = preload("res://addons/rendot/presentation/input_interaction.gd")
const PauseScene = preload("res://addons/rendot/presentation/pause_interaction.tscn")
const CutsceneScene = preload("res://addons/rendot/presentation/cutscene_interaction.tscn")
const InputScene = preload("res://addons/rendot/presentation/input_interaction.tscn")
const AnimationInteraction = preload("res://addons/rendot/presentation/animation_interaction.gd")
var window_preview: Control
var text_base_cps := 0.0
var director_panel: PanelContainer
var screen_layer: Control
var story_input = preload("res://addons/rendot/presentation/native_ui/story_input.gd").new()
var screen_focus = preload("res://addons/rendot/presentation/native_ui/default_focus.gd").new()
var input_panel: InputInteraction
var nvl_text: RichTextLabel
var nvl_background: TextureRect
var nvl_prefix := 0
var video: VideoStreamPlayer:
	get:
		var view := interaction_view as CutsceneInteraction
		return view.video if view != null else null
var mounted_screens: Dictionary = {}
var localized_files: Dictionary = {}
var mapped_media: Dictionary = {}
var media_revision := 0
var language_initialized := false
var language_styles := {}
var localized_resources: Dictionary = {}
const StageView = preload("res://addons/rendot/presentation/stage_view.gd")
const FilterCatalog = preload("res://addons/rendot/presentation/visual_filters/catalog.gd")
const FilterCalls = preload("res://addons/rendot/runtime/visual_filter_calls.gd")
const FilterSurface = preload("res://addons/rendot/presentation/visual_filters/stage_surface.gd")
const ScreenFilters = preload("res://addons/rendot/presentation/visual_filters/screen_layer.gd")
var filter_chains: Dictionary = {}
var rendered_filter_state := {}
var stage_filter: FilterSurface
var screen_filter: ScreenFilters
const TransitionTrack = preload("res://addons/rendot/presentation/transition_track.gd")
const StageFade = preload("res://addons/rendot/presentation/stage_fade.gd")
var stage_view: StageView
var actors: Dictionary:
	get: return stage_view.actors
var dialogue_rect: Rect2
var background_node: Control:
	get: return stage_view.background_node
var last_background: String:
	get: return stage_view.last_background
var environment_node: Control:
	get: return stage_view.environment_node
var last_environment: String:
	get: return stage_view.last_environment
var rendered_stage: Dictionary:
	get: return stage_view.rendered_stage
var ongoing_transitions := {}
var layer_transitions := {}
var retained_layer_frames: Array[SubViewport] = []
var transition_interrupted := false
var transition_hidden: Array[Control] = []
var transition_views: Array[SubViewport] = []
var transition_pictures: Array[TextureRect] = []
var leaving_actors: Array[Control] = []
var presentation_revision := -1
var restore_movies := false
var pending_wheel_rollback := 0
var persistent_signature := PackedByteArray()
var persistent_load_failed := false
var persistent_elapsed := 0.0
var menu_screen_return: Dictionary = {}
var deferred_menu_rollback := {}
# Title submenus suspend the title instead of starting a new screen lifecycle.
var title_screen_return: Dictionary = {}
var context_views: Array[Dictionary] = []
var pending_context: Dictionary = {}
var splash_active := false
var intro_label := ""
var intro_store_ready := false
var system_screens = preload("res://addons/rendot/presentation/system_screens.gd").new()
var native_ui_size := Vector2.ZERO
var screen_services = preload("res://addons/rendot/presentation/screen_services.gd").new()
var gallery_overlay: Control
const MenuTransition = preload("res://addons/rendot/presentation/menu_transition.gd")
var menu_transition: MenuTransition
var source_preferences = preload("res://addons/rendot/presentation/source_preferences.gd").new()
var file_actions = preload("res://addons/rendot/presentation/file_actions.gd").new()
var input_values = preload("res://addons/rendot/presentation/input_values.gd").new()
var replay = preload("res://addons/rendot/presentation/replay.gd").new()
var gamepad = preload("res://addons/rendot/presentation/gamepad.gd").new()
var optional_services = preload("res://addons/rendot/presentation/optional_services.gd").new()
var confirmation = preload("res://addons/rendot/presentation/confirmation.gd").new()

func _init() -> void:
	vm = ProgramRunner.new()
	vm.label_entered.connect(func(label: String, abnormal: bool): label_entered.emit(label, abnormal))
	vm.state_changed.connect(publish_story_fields)
	system_screens.player = self
	source_preferences.player = self
	screen_services.player = self
	file_actions.player = self
	input_values.player = self
	replay.player = self
	gamepad.player = self
	optional_services.player = self
	confirmation.player = self

func configure_game() -> void:
	super.configure_game()
	if game_config == null: return
	filter_chains = FilterCatalog.chains(game_config.visual_filter_blocks)
	vm.visual_filter_block_ids = FilterCatalog.block_ids(game_config.visual_filter_blocks)
	program_path = game_config.compiled_program
	storage_id = game_config.storage_id
	design_size = game_config.design_size
	ui_texture_aliases = game_config.ui_texture_aliases
	editable_source_root = game_config.source_root
	screen_variants = game_config.screen_variants
	vm.dialogue_voice_channel = game_config.dialogue_voice_channel
	vm.menu_screen_route = game_config.screen_route("choice")
	vm.nvl_menu_screen_route = game_config.screen_route("nvl")
	vm.history_limit = game_config.history_limit
	vm.rollback_limit = game_config.rollback_limit
	vm.instruction_budget = game_config.instruction_budget
	vm.stage_layers = Array(game_config.stage_layers)
	vm.parallax_defaults = game_config.parallax_settings()
	vm.native_image_names = PackedStringArray(game_config.stage_scenes.keys())
	vm.environment_names = PackedStringArray(game_config.environment_scenes.keys())
	for identifier in game_config.interaction_scenes:
		var scene: PackedScene = game_config.interaction_scenes[identifier]
		if scene == null: continue
		var version = preload("res://addons/rendot/runtime/story_method_host.gd").root_property(scene.get_state(), &"state_version")
		var definition := {"cancellable": true, "version": version if version != null else StoryInteraction.DEFAULT_STATE_VERSION}
		var clip := AnimationInteraction.declared_clip(scene)
		if not clip.is_empty(): definition["clip"] = clip
		vm.interaction_definitions[identifier] = definition
	pause_movies_in_menus = game_config.pause_movies_in_menus

func available_languages(languages: Array) -> Array:
	return super.available_languages(languages.duplicate()).filter(func(entry): return language_available(entry[1]))

func translated(text: String) -> String:
	if native_translation(prefs.language) != null: return str(translation_domain.translate(text))
	return translations.get(prefs.language, {}).get("strings", {}).get(text, text)

func localize_native_captions(screen: Control) -> void:
	if game_config == null: return
	var active := native_translation(prefs.language)
	var captions := game_config.GuiScene.caption_slots(screen, active.get_meta(&"rendot_native_captions", {})) if active != null else {}
	preload("res://addons/rendot/presentation/native_ui/screen.gd").apply_catalog_captions(screen, captions,
		func(source): return active.get_message(source))

func localized_data(field: String, fallback: Variant) -> Variant:
	var legacy = translations.get(prefs.language, {}).get(field, fallback)
	var catalog := native_translation(prefs.language)
	return catalog.get_meta("rendot_" + field, legacy) if catalog != null else legacy

func apply_language() -> void:
	update_language(false)

func update_language(force: bool) -> void:
	var changed: bool = vm.voice_locale != prefs.language
	var initialize := changed or force or not language_initialized
	var previous_files := localized_files
	vm.voice_locale = prefs.language
	vm.source_voice_enabled = prefs.language.is_empty()
	var media: Dictionary = compiled.get("localized_media", {})
	var replacements := preload("res://addons/rendot/runtime/localized_media.gd").path_replacements(assets, media, prefs.get("resource_path_translations", {}))
	var remapped := replacements != mapped_media
	mapped_media = replacements
	localized_files = media.get(prefs.language, {}).get("files", {}).merged(mapped_media, true)
	var voice_changed := changed
	if remapped:
		for key: String in previous_files.keys() + localized_files.keys():
			if key.get_extension().to_lower() in ["ogg", "mp3", "wav"] and previous_files.get(key) != localized_files.get(key):
				voice_changed = true
				break
	changed = changed or remapped
	if changed: media_revision += 1
	localized_resources.clear()
	gui_module_cache.clear()
	if voice_changed:
		vm.clear_dialogue_voice()
		mixer.stop_channel(vm.dialogue_voice_channel)
		voice_wait_remaining = 0.0
	if initialize:
		language_initialized = true
		language_styles = localized_data("styles", {})
		vm.language_profile = localized_data("gui", {})
		vm.language_assignments = localized_data("assignments", [])
		vm.language_commands = localized_data("dialogue_commands", {})
		vm.refresh_language_gui()
	super.apply_language()
	if changed:
		localize_tree(ui, true)
		var speech_files: Dictionary = compiled.get("localized_only_audio", {})
		for channel: String in mixer.players.keys():
			var spec: Dictionary = vm.audio.get(channel, {})
			var path := audio_path(spec.get("asset", ""))
			if speech_files.has(path) and previous_files.get(path, path) != localized_audio_path(path):
				mixer.stop_channel(channel)
				spec.position = 0.0
		if vm.running and is_instance_valid(stage_view) and vm.stage.has("background"):
			if voice_changed and vm.waiting.get("op") == "say": vm.automatic_voice(vm.waiting)
			draw_stage(vm.stage)
			if is_instance_valid(input_panel) and menu_name.is_empty() and menu_screen_return.is_empty(): show_wait(vm.waiting)
			sync_audio()
	if not embedded: DisplayServer.window_set_title(str(localized_data("window_title", game_config.title if game_config else ProjectSettings.get_setting("application/config/name", ""))))

func button_caption(text: String, context: Dictionary, control: Control = null, substitute := true, translate := true) -> String:
	var source := (translated(text) if substitute and translate else text).replace("{{", "\u0004")
	source = RegEx.create_from_string("\\{#[^}]*\\}").sub(source, "", true)
	var parsed := preload("res://addons/rendot/language/text_alternatives.gd").split(interpolate(source, context) if substitute else source)
	preload("res://addons/rendot/presentation/accessibility_text.gd").store_tags(control, parsed)
	if parsed.has("error"): vm.abort(parsed.error); return ""
	return parsed.visible.replace("\u0004", "{")

var live_dialogue := {}
var multiple_dialogue_view: RichTextLabel

func dialogue_translation(wait: Dictionary):
	var identifier = wait.get("identifier", "")
	var source := str(wait.get("text", ""))
	var prefix := str(wait.get("extend_prefix", ""))
	if wait.has("extend_from"):
		source = source.trim_prefix(prefix)
		prefix = ""
	if live_dialogue.has(wait.get("id")): return source
	var catalog: Dictionary = localized_data("dialogue", {})
	var story_id: String = wait.get("story_id", "")
	if story_id.is_empty() and wait.has("id"):
		var original: Dictionary = vm.source_instruction(wait.id)
		if original.get("identifier") == identifier: story_id = original.get("story_id", "")
	if not story_id.is_empty():
		var native_key := "dialogue/" + story_id
		var native_text := str(translation_domain.translate(native_key))
		if native_text != native_key: return prefix + native_text
		if catalog.has(story_id): return dialogue_segments(catalog[story_id])
	var key := "dialogue/" + str(identifier)
	var text := str(translation_domain.translate(key))
	if text != key: return text
	if not catalog.has(identifier):
		if not identifier is String or identifier.is_empty(): return null
		var message := source.trim_prefix(prefix)
		var translated_message := str(translation_domain.translate(message, key))
		return prefix + translated_message if translated_message != message else null
	return dialogue_segments(catalog[identifier])

func translation_reading(tlid: String, line: Dictionary, catalog: Translation, sequences: Dictionary) -> Variant:
	var ids := [tlid]
	if not line.get("story_id", "").is_empty(): ids.push_front(line.story_id)
	var reading: Variant
	for id in ids:
		var key: String = "dialogue/" + id
		var message := str(catalog.get_message(key)) if catalog != null else ""
		if not message.is_empty():
			reading = message
			break
		if sequences.has(id):
			reading = sequences[id]
			break
	if reading == null and catalog != null and not line.is_empty():
		var contextual := str(catalog.get_message(line.text, "dialogue/" + tlid))
		if not contextual.is_empty(): reading = contextual
	if reading is DialogueTranslation: reading = reading.segments
	if reading is String: reading = [{"text": reading, "who": line.get("who", ""), "interact": line.get("interact", true)}]
	return reading if reading is Array and not reading.is_empty() else null

func dialogue_map(language: String) -> Dictionary:
	var result := {}
	var catalog := native_translation(language)
	var sequences: Dictionary = translations.get(language, {}).get("dialogue", {})
	if catalog != null: sequences = catalog.get_meta("rendot_dialogue", sequences)
	if catalog == null and sequences.is_empty(): return result
	var ids: Dictionary = vm.program.get("dialogue_ids", {})
	for tlid in ids:
		var line := StoryProgram.instruction(vm.program, int(ids[tlid].address))
		if line.get("op") != "say" or line.get("text", "").is_empty(): continue
		var reading = translation_reading(tlid, line, catalog, sequences)
		if reading == null: continue
		var text: String = reading[0].get("text", "")
		if not text.is_empty(): result[line.text] = text
	return result

func translation_info(tlid: String, language: String, line: Dictionary) -> Variant:
	var catalog := native_translation(language)
	var sequences: Dictionary = translations.get(language, {}).get("dialogue", {})
	if catalog != null: sequences = catalog.get_meta("rendot_dialogue", sequences)
	var reading = translation_reading(tlid, line, catalog, sequences)
	if reading == null: return null
	var source := []
	for segment in reading:
		source.append(preload("res://addons/rendot/language/dialogue_code.gd").say(segment))
	# Translation resources have a path but no stable per-message line numbers.
	return {"language": language, "identifier": tlid, "filename": catalog.resource_path if catalog != null else null, "linenumber": null, "source": source}

func dialogue_segments(localized: Variant) -> Variant:
	if localized is DialogueTranslation:
		localized = localized.segments
	return null if localized is Array and localized.is_empty() else localized

func choice_source(wait: Dictionary, choice: Dictionary) -> String:
	if not wait.has("id") or not choice.has("target"): return translated(choice.text)
	var menu: Dictionary = vm.source_instruction(wait.id)
	var ids: Array = menu.get("choice_story_ids", [])
	for index in ids.size():
		if ids[index].is_empty() or menu.choices[index].target != choice.target: continue
		var key := "choice/" + str(ids[index])
		var localized := str(translation_domain.translate(key))
		if localized != key: return localized
	return translated(choice.text)

func dialogue_segment_index(wait: Dictionary, localized: Variant) -> int:
	return clampi(int(wait.get("translation_index", 0)), 0, localized.size() - 1) if localized is Array else 0

func dialogue_prefix(wait: Dictionary, segment: int) -> String:
	if not wait.has("extend_from"): return str(wait.get("extend_prefix", ""))
	if segment > 0: return ""
	var prefix := ""
	for fragment: Dictionary in wait.extend_from:
		var localized = dialogue_translation(fragment)
		var index := dialogue_segment_index(fragment, localized)
		# A later translation segment was displayed independently of its own prefix.
		if index > 0: prefix = ""
		var text := localized_dialogue_text(fragment, localized, index)
		prefix += (translated(text) if localized == null else text).replace("{nw}", "")
	return prefix

func dialogue_source(wait: Dictionary) -> String:
	return resolved_dialogue(wait, dialogue_translation(wait))

func resolved_dialogue(wait: Dictionary, translation: Variant) -> String:
	var source := str(wait.get("text", ""))
	var segment := dialogue_segment_index(wait, translation)
	var localized := localized_dialogue_text(wait, translation, segment)
	if wait.has("extend_from"): localized = dialogue_prefix(wait, segment) + (translated(localized) if translation == null else localized)
	if text_decorators != null and source != localized:
		return TextDecorators.Syntax.translate_span(source, localized, text_decorators.settings)
	return localized

func localized_dialogue_text(wait: Dictionary, translation: Variant, segment: int) -> String:
	if translation == null:
		var text := str(wait.get("text", ""))
		return text.trim_prefix(wait.get("extend_prefix", "")) if wait.has("extend_from") else text
	if not translation is Array: return str(translation)
	if not wait.has("multiple"): return str(translation[segment].text)
	var parts := PackedStringArray()
	for part in translation: parts.append(str(part.text))
	return "\n".join(parts)

func dialogue_character(entry: Dictionary) -> Dictionary:
	var character: Dictionary = compiled.characters.get(entry.get("who", ""), {})
	if entry.get("substitutions", {}).has("dynamic_name"):
		character = character.duplicate()
		character["name"] = entry.substitutions.dynamic_name
	var localized = dialogue_translation(entry)
	if localized is Array and not localized.is_empty():
		var segment = localized[clampi(int(entry.get("translation_index", 0)), 0, localized.size() - 1)]
		if segment is Dictionary and segment.get("name") is String:
			if character.is_empty(): character = compiled.characters.get("name_only", {"name": "", "color": "#ffffff", "properties": {}, "nvl": false})
			character = character.duplicate(true)
			character["name"] = segment.name
	return character

func read_story_program() -> Dictionary:
	if program_path.get_extension() != "res": return load_json(program_path)
	# Selected-resource exports can include the scripts and their .uid files
	# without registering them in the pack's UID cache.
	for dependency in [StoryProgram, StoryProgram.StoryModule, StoryProgram.StoryInstruction]:
		AssetCatalog.register_media_uid(dependency.resource_path)
	return StoryProgram.read(program_path, true)

func load_program() -> Dictionary:
	var result := read_story_program()
	vm.presentation_calls = presentation_call
	vm.localized_voice = localized_voice_path
	mixer.localized_audio = localized_audio_path
	var required := {
		TYPE_ARRAY: ["errors", "instructions", "native_initialization", "native_defaults"],
		TYPE_DICTIONARY: ["labels", "images", "transforms", "screens", "expressions", "characters", "defaults", "definitions", "default_expressions"],
		TYPE_STRING: ["hash"],
	}
	for type in required:
		for field in required[type]:
			if typeof(result.get(field)) != type:
				return {"screens": {}, "errors": ["Cannot load compiled story from %s. Rebuild the game." % program_path]}
	if game_config != null and game_config.use_source_canvas and result.has("design_size"):
		design_size = Vector2(result.design_size[0], result.design_size[1])
	for catalog in translations.values():
		if not catalog is Dictionary: continue
		if catalog.get("gui") is Dictionary: vm.language_gui_fields.merge(catalog.gui)
		vm.register_language_fields(catalog.get("assignments", []))
	if game_config != null:
		for option in game_config.translation_options().values():
			for field in option.fields: vm.language_gui_fields[field] = true
	vm.extensions = []
	if result.has("cg_gallery"): vm.extensions.append(CGGallery.new())
	vm.story_methods.clear()
	achievements = null
	text_decorators = TextDecorators.new(game_config.text_decorators) if game_config != null and game_config.text_decorators != null else null
	if game_config != null:
		if not game_config.ending_ids.is_empty():
			vm.extensions.append(preload("res://addons/rendot/extensions/endings/ending_progress.gd").new(game_config.ending_ids))
		if game_config.achievements != null:
			var steam_allowed := not persistent_load_failed and not direct_debug_launch and not EngineDebugger.is_active()
			achievements = Achievements.new(game_config.achievements, steam_allowed)
			achievements.translate = translated
			vm.extensions.append(achievements)
		for script in game_config.native_extensions: vm.extensions.append(script.new())
		var bindings := game_config.story_method_catalog()
		var errors: Array = result.get_or_add("errors", [])
		errors.append_array(Array(bindings.errors))
		if result.get("story_method_contract", "") != ProgramRunner.StoryMethod.fingerprint(bindings.methods):
			errors.append("Story method signatures changed. Rebuild this program.")
		var hosts := {}
		for binding in bindings.bindings:
			if binding == null or not bindings.methods.has(binding.call_name): continue
			var host: Node = self
			if bindings.owners.has(binding.call_name):
				var index: int = bindings.owners[binding.call_name]
				if not hosts.has(index):
					var node := game_config.story_method_scenes[index].instantiate()
					add_child(node)
					hosts[index] = node
				host = hosts[index]
			var target: Callable = binding.bind_to(host, vm.extensions)
			if not target.is_valid():
				errors.append("Missing target or mismatched script for story method: " + binding.call_name)
				continue
			vm.story_methods[binding.call_name] = {"signature": bindings.methods[binding.call_name], "target": target}
		vm.audio_channel_loops = game_config.audio_channel_loops.duplicate()
		vm.native_settings = {"defer_tl_scripts": game_config.defer_translation_loading, "auto_voice": game_config.automatic_voice_pattern, "afm_voice_delay": game_config.auto_forward_voice_delay, "overlay_screens": Array(game_config.overlay_scenes), "screen_width": int(game_config.design_size.x), "screen_height": int(game_config.design_size.y)}
		vm.native_settings["side_image_only_not_showing"] = game_config.side_image_only_not_showing
		vm.native_settings["perspective"] = StageView.StagePlane.defaults(design_size.x)
		if game_config.settings != null:
			var settings = game_config.settings
			if not settings.initialization_order.has("config.skip_delay"): vm.native_settings["skip_delay"] = settings.skip_delay
			if not settings.initialization_order.has("preferences.afm_after_click"): prefs.afm_after_click = settings.auto_forward_after_click
		var capture_size := super.thumbnail_size()
		var dimensions := {"thumbnail_width": capture_size.x, "thumbnail_height": capture_size.y}
		# Dynamic or order-sensitive declarations are applied by normal initialization.
		for record in result.get("native_initialization", []):
			var key := str(record.get("name", ""))
			if key in ["config.thumbnail_width", "config.thumbnail_height"]: dimensions.erase(key.get_slice(".", 1))
		vm.native_settings.merge(dimensions, true)
	vm.available_assets = assets
	mixer.channel_mixers.merge(result.get("audio_channels", {}), false)
	vm.channel_mixers = mixer.channel_mixers
	vm.screen_variants = Array(screen_variants)
	# Placement queries in initializers can sample named transforms before play.
	world_stream.worlds = result.get("world_catalog", {})
	if not result.has("world_catalog") and game_config:
		world_stream.worlds = preload("res://addons/rendot/runtime/world_catalog.gd").index(game_config, result.errors)
		if not result.errors.is_empty(): return result
	vm.world_views.clear()
	vm.world_layouts.clear()
	for id in world_stream.worlds:
		vm.world_layouts[id] = world_stream.worlds[id].get("layouts",{}).keys()
		vm.world_views[id] = world_stream.worlds[id].get("views", {}).keys()
	compiled = result
	atl_sampler.area = design_size
	atl_sampler.evaluate = raw_value
	atl_sampler.transforms = result.transforms
	if not vm.initialize(result):
		result.errors.append(vm.error)
		return result
	for entry in [["music_volume", "default_music_volume"], ["sound_volume", "default_sfx_volume"], ["voice_volume", "default_voice_volume"]]:
		if vm.variables.config.has(entry[1]): prefs[entry[0]] = clampf(float(vm.variables.config[entry[1]]), 0, 1)
	for entry in [["text_speed", "text_cps"], ["auto_time", "afm_time"]]:
		if vm.variables.preferences.has(entry[1]): prefs[entry[0]] = maxf(0, float(vm.variables.preferences[entry[1]]))
	for key in ["wait_voice", "voice_sustain"] + ProgramRunner.ReadingSettings.SWITCHES:
		if vm.variables.preferences.get(key) is bool: prefs[key] = vm.variables.preferences[key]
	var defaults: Dictionary = vm.variables.config
	if defaults.default_text_cps != null: prefs.text_speed = float(defaults.default_text_cps)
	if defaults.default_afm_time != null: prefs.auto_time = float(defaults.default_afm_time)
	if defaults.default_afm_enable == null or defaults.default_afm_enable: prefs.afm_enable = true
	if defaults.default_wait_for_voice != null: prefs.wait_voice = defaults.default_wait_for_voice
	if defaults.default_voice_sustain != null: prefs.voice_sustain = defaults.default_voice_sustain
	vm.variables["main_menu"] = true
	return result

func history_record(entry: Dictionary, fast_prefix := false, track_changes := true) -> Dictionary:
	# Older history rows retain the rendered text but have no captured field values.
	var display = entry.get("display")
	if not entry.has("substitutions") and display is Dictionary and display.get("who") is String and display.get("what") is String:
		return display
	var character: Dictionary = dialogue_character(entry)
	var properties: Dictionary = character.get("properties", {})
	var previous_count: int = entry.substitutions.size() if entry.has("substitutions") else -1
	var captures: Dictionary = entry.get_or_add("substitutions", {})
	var translation = dialogue_translation(entry)
	var source := resolved_dialogue(entry, translation)
	var prefix := str(properties.get("what_prefix", ""))
	var suffix := str(properties.get("what_suffix", ""))
	var full := prefix + source + suffix
	var localized := translated(full) if translation == null and not entry.has("extend_from") else full
	if localized != full:
		prefix = ""
		source = localized
		suffix = ""
	if fast_prefix and entry.has("extend_prefix"):
		var segment := dialogue_segment_index(entry, translation) if int(entry.get("translation_index", 0)) > 0 else 0
		var previous := dialogue_prefix(entry, segment)
		if not previous.is_empty() and source.begins_with(previous):
			source = previous + "{fast}" + source.substr(previous.length())
	var who := interpolate(translated(str(character.get("name", ""))), vm.variables, captures, "who")
	var what := interpolate(prefix, vm.variables, captures, "prefix")
	what += interpolate(source, vm.variables, captures, "what")
	what += interpolate(suffix, vm.variables, captures, "suffix")
	if track_changes and captures.size() != previous_count: vm.history_journal_dirty = true
	return {"who": who, "what": what, "rollback_identifier": entry.get("rollback_identifier"), "who_args": {"color": character.get("color", "#ffffff")}, "what_args": {}, "window_args": {}}

func speak_current() -> void:
	# The base display prepares its fallback before native screens are mounted.
	call_deferred("speak_text_current")

func speak_text_current() -> void:
	if is_inside_tree(): speak_text(spoken_current())

func spoken_current() -> String:
	if main_menu or not menu_name.is_empty() or not menu_screen_return.is_empty() or vm.waiting.get("op") != "say" or not vm.waiting.has("multiple_lines"): return spoken_active_line()
	var parts := PackedStringArray()
	for line: Dictionary in vm.waiting.multiple_lines + [vm.waiting]:
		var record := history_record(line)
		parts.append(". ".join([plain_spoken_text(record.who), plain_spoken_text(record.what)].filter(func(value): return not value.is_empty())))
	return ". ".join(parts).strip_edges()

func plain_spoken_text(text: String) -> String:
	return preload("res://addons/rendot/language/text_alternatives.gd").split(text).get("spoken", text)

func spoken_active_line() -> String:
	var accessible = preload("res://addons/rendot/presentation/accessibility_text.gd")
	if main_menu or not menu_name.is_empty() or vm.waiting.get("op") == "screen":
		for view in ordered_screens():
			if view.is_modal or main_menu or not menu_name.is_empty() or view.screen_name == vm.waiting.get("screen", ""): return accessible.text(view, self)
	if vm.waiting.get("op") == "say":
		for label in system_screens.current_texts:
			if not is_instance_valid(label) or not label.is_visible_in_tree(): continue
			var identifier: String = "who" + str(label.get_meta("rendot_id", "")).trim_prefix("what")
			var parts: Array[String] = []
			for control in screen_layer.find_children("*", "Control", true, false):
				if control.get_meta("rendot_id", "") == identifier and control.is_visible_in_tree(): parts.append(accessible.text(control, self)); break
			parts.append(accessible.text(label, self))
			return ". ".join(parts.filter(func(value): return not value.is_empty()))
		if nvl_text.visible:
			# The fallback NVL page displays the line prepared in the hidden ADV widgets.
			return ". ".join([accessible.text(speaker, self, true), accessible.text(dialogue_text, self, true)].filter(func(value): return not value.is_empty()))
	return super.spoken_current()

func screen_context() -> Dictionary:
	return {}

func screen_history() -> Array:
	var entries := []
	for entry in vm.history: entries.append(entry.display if entry.has("display") else history_record(entry))
	return entries

var measuring_images := {}

func presentation_call(name: String, args: Array, kwargs: Dictionary) -> Dictionary:
	if name == "stage.flush_cache_file":
		var file: String = args[0] if not args.is_empty() else kwargs.fn
		var path := gui_texture_path(str(ui_texture_aliases.get(file, file)))
		if not path.is_empty():
			texture_cache.invalidate(path)
			if localized_files.has(path) and localized_files[path] != path:
				texture_cache.invalidate(localized_files[path])
		return {"handled": true, "value": null}
	if name in ["rendot.story.quit", "rendot.story.full_restart"]:
		return exit_command(name.trim_prefix("rendot."), args, kwargs)
	if name == "stage.queue_transition":
		if transition_interrupted and not args[1]: return {"handled": true, "value": null}
		return {"handled": true, "value": (prefs.transitions or args[0]) and not skipping}
	if name == "stage.ongoing_transition":
		return {"handled": true, "value": ongoing_transitions[args[0]].duplicate(true) if ongoing_transitions.has(args[0]) else null}
	if name == "rendot.image_bounds":
		var tag: String = args[0]
		if measuring_images.has(tag): return {"handled": true, "value": null}
		var area := Vector2(design_size.x if args[1] == null else float(args[1]), design_size.y if args[2] == null else float(args[2]))
		measuring_images[tag] = true
		var bounds = stage_view.image_bounds(tag, area, self)
		measuring_images.erase(tag)
		return {"handled": true, "value": bounds}
	if name == "rendot.placement":
		var props := {}
		if args[0] is Dictionary:
			props = atl_sampler.normalize(transform_properties({"at": [args[0]]}))
		elif vm.program.images.has(args[0]):
			var definition: Dictionary = vm.program.images[args[0]]
			if definition.get("atl") != null: props = atl_initial(definition.atl).properties
			elif not vm.initializing and (definition.has("proxy") or definition.has("frame_animation") or definition.has("appearance")):
				var probe := displayable(args[0])
				if probe:
					props = preload("res://addons/rendot/presentation/stage_placement.gd").image_properties(probe, {})
					probe.free()
		return {"handled": true, "value": props}
	if name == "rendot.filter_effects":
		mixer.filter_effects(args[0], args[1])
		return {"handled": true}
	if name == "rendot.play_effect":
		bind_audio_sources()
		mixer.apply_preferences(prefs)
		mixer.play_effect(args[0], vm.audio_filters.get("audio", []))
		return {"handled": true}
	if name == "story.dialogue_map":
		var language = args[0] if not args.is_empty() else kwargs.language
		return {"handled":true, "value":{} if language == null else dialogue_map(language)}
	if name == "story.get_translation_info":
		return {"handled": true, "value": translation_info(args[0], args[1], args[2])}
	if name == "ui.queue_event":
		story_input.enqueue(name, args, kwargs)
		return {"handled": true, "value": null}
	if name == "ui.refresh_bindings":
		story_input.held_keys.clear()
		invalidate_ui()
		return {"handled": true, "value": null}
	if name == "story.stop_skipping":
		skipping = false
		suppress_held_skip = story_input.skip_down(key_bindings())
		return {"handled": true, "value": null}
	if name == "story.is_skipping": return {"handled": true, "value": skipping or holding_skip()}
	if name == "story.get_skipping": return {"handled": true, "value": skip_mode if skipping else "slow" if holding_skip() else null}
	if name == "rendot.story.choice_checkpoint":
		if not prefs.skip_after_choices: skipping = false
		if autosave_allowed() and vm.variables.config.get("autosave_on_choice", true): begin_autosave()
		return {"ok": true}
	if name == "rendot.storage.take_screenshot":
		capture_save_screenshot()
		screenshot_wait = ""
		return {"ok": true}
	if name == "rendot.storage.force_autosave":
		var issue := begin_autosave(args[0] if not args.is_empty() else kwargs.get("take_screenshot", false), args[1] if args.size() > 1 else kwargs.get("block", false))
		return {"ok": issue.is_empty(), "error": issue}
	if name == "rendot.storage.save":
		return {"ok": write_story_slot(args[0], false, 0, false, "", kwargs)}
	if name == "rendot.storage.load":
		return {"ok": load_slot(args[0])}
	if name in ["rendot.storage.copy_save", "rendot.storage.rename_save", "rendot.storage.cycle_saves"]:
		finish_manual_save()
		finish_autosave()
		var status := ERR_INVALID_PARAMETER
		if name == "rendot.storage.cycle_saves":
			if kwargs.get("count") is int: status = storage.cycle_slots(args[0], kwargs.count, vm.decode_save)
		elif kwargs.get("new") is String:
			status = storage.transfer_slot(args[0], kwargs.new, name == "rendot.storage.rename_save", vm.decode_save)
		refresh_slot_views()
		return {"ok": status == OK}
	if name == "rendot.storage.unlink_save":
		var deleted := delete_slot(args[0])
		if deleted: refresh_slot_views()
		return {"ok": deleted}
	if name == "media.list_files":
		var files := []
		for path: String in assets:
			if path.begins_with(asset_root + "/") and assets[path] == path:
				files.append(path.trim_prefix(asset_root + "/"))
		files.sort()
		return {"handled": true, "value": files}
	if name == "media.image_size":
		var image = args[0] if not args.is_empty() else kwargs.get("im")
		var filename: String = image.args[0] if image is Dictionary else image
		var path := resolve_asset(filename)
		var resource := cached_texture(path) as Texture2D if not path.is_empty() and ResourceLoader.exists(path, "Texture2D") else null
		if resource == null:
			vm.expressions.fail("Cannot measure image resource: " + filename)
			return {"handled": true, "value": null}
		return {"handled": true, "value": [resource.get_width(), resource.get_height()]}
	if name == "media.loadable":
		var directory = args[1] if args.size() > 1 else kwargs.get("directory")
		var localized = args[2] if args.size() > 2 else kwargs.get("tl", true)
		var filename := str(args[0]) if directory == null else str(directory).path_join(str(args[0]))
		var path := resolve_asset(filename)
		if path.is_empty(): path = audio_path(filename)
		if localized: path = localized_audio_path(path)
		return {"handled": true, "value": not path.is_empty() and (ResourceLoader.exists(path) or FileAccess.file_exists(path))}
	if name == "ui.known_languages":
		var languages := []
		for item in available_languages([]):
			if not str(item[1]).is_empty(): languages.append(item[1])
		languages.sort()
		return {"handled": true, "value": languages}
	if name == "text.variable_font_info":
		var path := resolve_asset(args[0] if not args.is_empty() else kwargs.font)
		var font := load(path) as Font if not path.is_empty() else null
		return {"handled":true, "value":preload("res://addons/rendot/runtime/font_information.gd").describe(font)}
	if name == "text.translate":
		var requested = args[1] if args.size() > 1 else kwargs.get("language", prefs.language)
		var language := "" if requested == null else str(requested)
		var catalog := native_translation(language)
		var result: String = catalog.get_message(args[0]) if catalog != null else translations.get(language, {}).get("strings", {}).get(args[0], "")
		return {"handled": true, "value": args[0] if result.is_empty() else result}
	if name == "ui.change_language":
		var requested = args[0] if not args.is_empty() else kwargs.language
		var language := "" if requested == null else str(requested)
		if not language_available(language): vm.expressions.fail("Unknown language: " + language)
		else:
			var force = args[1] if args.size() > 1 else kwargs.get("force", false)
			var rebuild = args[2] if args.size() > 2 else kwargs.get("rebuild", false)
			if language != prefs.language or force or rebuild:
				prefs.language = language
				update_language(force or rebuild)
				save_profile(true)
				source_preferences.sync_context()
		return {"handled": true, "value": null}
	if name == "rendot.audio_category":
		return {"handled": true, "available": mixer.category_buses.has(args[0])}
	if name == "rendot.audio_pump":
		bind_audio_sources()
		mixer.sync(vm.audio, prefs)
		mixer.sync_clock()
		players = mixer.players
		return {"handled": true}
	if name == "rendot.audio_clock":
		var channel: String = args[0]
		var player = mixer.players.get(channel)
		if not is_instance_valid(player) or player.command_serial != args[1]: return {"handled": false}
		var duration: float = player.stream.get_length() if player.stream else player.clip.get("to", 0.0)
		return {"handled": true, "position": mixer.playback_position(channel), "duration": duration}
	if name == "rendot.seek":
		var player = mixer.players.get(args[0])
		if is_instance_valid(player) and player.command_serial == args[1]:
			if player.stream_paused and player.stream != null: player.paused_seek = args[2]
			elif player.playing: player.seek(args[2])
		return {"handled": true}
	if name == "rendot.history_record": return {"handled": true, "value": history_record(args[0], false, false)}
	var result: Dictionary = screen_services.invoke(name, args, kwargs)
	return result if result.get("handled", false) else file_actions.invoke(name, args, kwargs)

func automatic_slot_count(kind: String) -> int:
	if not vm.variables.get("config", {}).get("has_autosave" if kind == "auto" else "has_quicksave", true): return 0
	var setting := "autosave_slots" if kind == "auto" else "quicksave_slots"
	# Restoring an older save must not re-enable a disabled save group.
	if game_config != null and game_config.settings != null and game_config.settings.get(setting) == 0: return 0
	return clampi(int(vm.variables.get("config", {}).get(setting, 10)), 0, 1000)

func thumbnail_size() -> Vector2i:
	var config: Dictionary = vm.variables.get("config", {})
	var fallback := preload("res://addons/rendot/presentation/native_ui/file_slots_panel.gd").DEFAULT_THUMBNAIL_SIZE
	return Vector2i(int(config.get("thumbnail_width", fallback.x)), int(config.get("thumbnail_height", fallback.y))).clampi(1, 8192)

func _ready() -> void:
	get_viewport().gui_focus_changed.connect(screen_services.focus_changed)
	get_window().focus_exited.connect(story_input.release_keys)
	autosaved.connect(on_autosaved)
	stage_view = stage_root as StageView
	if stage_view == null:
		stage_view = StageView.new()
		stage_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(stage_view)
	menu_transition = ui.get_node_or_null(view_paths.get("screen_transition", ^"ScreenTransition")) as MenuTransition
	if menu_transition == null:
		menu_transition = MenuTransition.new()
		add_child(menu_transition)
	menu_transition.failed.connect(func(message): vm.abort(message))
	select_audio_mixer()
	mixer.failed.connect(audio_mixer_failed)
	configure_game()
	if has_meta("rendot_debug_launch") and get_meta("rendot_debug_launch") is Dictionary: debug_request = get_meta("rendot_debug_launch").duplicate(true)
	var command := DebugLaunch.command_line(OS.get_cmdline_user_args())
	debug_launch_error = str(command.get("error", ""))
	if command.has("request"): debug_request = command.request
	direct_debug_launch = command.has("request") or not debug_request.is_empty() or not debug_launch_error.is_empty()
	if direct_debug_launch and debug_launch_error.is_empty():
		debug_launch_error = DebugLaunch.validate(debug_request, read_story_program(), OS.is_debug_build())
	var debug_profile := OS.is_debug_build() and (direct_debug_launch or EngineDebugger.is_active())
	storage = Storage.new(storage_id, debug_profile)
	if debug_launch_error.is_empty(): debug_launch_error = storage.lock_profile()
	if not debug_launch_error.is_empty():
		compiled = {"screens": {}, "errors": [debug_launch_error]}
		push_error(debug_launch_error)
		if embedded:
			hide()
		else:
			super.confirm(debug_launch_error, get_tree().quit)
		set_process(false)
		set_process_input(false)
		set_process_unhandled_input(false)
		return
	var persistent_data: Dictionary = storage.read("persistent", PersistentProfile.decode)
	persistent_load_failed = persistent_data.is_empty() and not storage.last_error.is_empty()
	vm.profiles.debug_profile = debug_profile
	vm.profiles.writer = write_persistent
	vm.profiles.local.load_snapshot(persistent_data)
	if not persistent_data.is_empty():
		vm.persistent = persistent_data.values
		persistent_signature = var_to_bytes(vm.persistent)
	if debug_request.has("persistent"): vm.persistent.merge(debug_request.persistent.duplicate(true), true)
	vm.presented.connect(func(_wait): flush_persistent())
	vm.finished.connect(flush_persistent)
	vm.context_entering.connect(suspend_context_view)
	vm.contexts_reset.connect(reset_context_views)
	vm.context_resolved.connect(resume_context_view)
	if mixer.get_parent() == null: add_child(mixer)
	mixer.playback_changed.connect(func(channel):
		if vm.fill_audio_queue(channel): sync_audio()
		update_voice_wait(0)
		ProgramRunner.MusicRoom.playback_changed(self, channel)
		invalidate_ui())
	if not embedded: DisplayServer.window_set_title(game_title + " — RenDot for Godot")
	super._ready()
	if not compiled.has("instructions"):
		set_process(false)
		set_process_input(false)
		set_process_unhandled_input(false)
		return
	if not embedded and game_config != null and game_config.mouse_cursors != null and game_config.mouse_cursors.active(Time.get_date_dict_from_system()):
		cursor_player = CursorPlayer.new(game_config.mouse_cursors)
	if self_voicing_enabled and not stored_preferences.has("voicing_mode") and prefs.voicing_mode.is_empty() and vm.variables.get("config", {}).get("auto_screenreader_voicing", true) and DisplayServer.accessibility_screen_reader_active():
		prefs.voicing_mode = "screenreader"
		self_voicing = true
	source_preferences.sync_context()
	gamepad.initialize()
	configure_canvas()
	mixer.assets = assets
	dialogue_rect = Rect2(dialogue_text.position, dialogue_text.size)
	screen_layer = Control.new()
	screen_layer.size = design_size
	screen_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(screen_layer)
	ui.move_child(screen_layer, ui.get_children().find(game_menu))
	input_panel = InputScene.instantiate()
	input_panel.position = design_size * Vector2(0.21875, 0.305556)
	input_panel.size = Vector2(design_size.x * 0.5625, 100)
	input_panel.completed.connect(func(result):
		if input_panel.visible and vm.running and vm.waiting.get("op") == "input": vm.submit(result))
	ui.add_child(input_panel)
	input_panel.hide()
	nvl_background = TextureRect.new()
	var nvl_texture := gui_texture_path("gui/nvl.png")
	if not nvl_texture.is_empty(): nvl_background.texture = cached_texture(nvl_texture)
	nvl_background.size = design_size
	nvl_background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(nvl_background)
	nvl_background.hide()
	nvl_text = RichTextLabel.new()
	nvl_text.bbcode_enabled = true
	nvl_text.visible_characters_behavior = TextServer.VC_CHARS_AFTER_SHAPING
	nvl_text.position = design_size * Vector2(0.0625, 0.055556)
	nvl_text.size = design_size * Vector2(0.875, 0.819444)
	nvl_text.add_theme_font_size_override("normal_font_size", 22)
	configure_text_links(nvl_text)
	ui.add_child(nvl_text)
	nvl_text.hide()
	for control in [choices, quick]: ui.move_child(control, ui.get_child_count() - 1)
	if is_instance_valid(nvl_background): nvl_background.hide()
	for control in [game_menu, modal, fade_view]: ui.move_child(control, ui.get_child_count() - 1)
	configure_text_links(dialogue_text)
	director_panel = preload("res://addons/rendot/presentation/director.gd").new()
	ui.add_child(director_panel)
	director_panel.setup(self)
	story_wait_host = ui.get_node_or_null(view_paths.get("story_wait", ^"StoryWaitHost")) as StoryWaitHost
	if story_wait_host == null:
		story_wait_host = StoryWaitHost.new()
		story_wait_host.name = "StoryWaitHost"
		story_wait_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ui.add_child(story_wait_host)
		story_wait_host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	story_wait_host.resolved.connect(finish_story_wait)
	if DisplayServer.get_name() != "headless":
		sync_frame_filters()
	if OS.is_debug_build() and EngineDebugger.is_active():
		var debugger := preload("res://addons/rendot/runtime/playtest_debugger.gd").new()
		debugger.name = "PlaytestDebugger"
		debugger.player = self
		add_child(debugger)
	flush_persistent()
	if direct_debug_launch:
		call_deferred("start_debug_launch")
		return
	if embedded:
		hide()
		return
	if compiled.has("native_initialization") and compiled.errors.is_empty():
		var has_splash: bool = vm.label_address("splashscreen") >= 0 or (game_config != null and game_config.splash_scene != null)
		queue_intro("splashscreen" if has_splash else main_menu_intro())
	if intro_label.is_empty(): mount_main_menu()

func start_debug_launch() -> void:
	var debugger := get_node_or_null("PlaytestDebugger")
	if debugger != null: await debugger.synchronize()
	if debug_launch_error.is_empty(): debug_launch_error = DebugLaunch.validate(debug_request, compiled, OS.is_debug_build())
	if not debug_launch_error.is_empty():
		show_error(debug_launch_error)
		return
	var prepared := DebugLaunch.prepare(debug_request, compiled)
	compiled = prepared.program
	vm.start_variables = debug_request.get("variables", {}).duplicate(true)
	start_game(prepared.label, debug_request.get("args", []), debug_request.get("kwargs", {}))
	if debug_request.has("screen"):
		main_menu = debug_request.get("main_menu", false)
		vm.variables.main_menu = main_menu
		refresh_screens()
	if debug_request.get("skip", false):
		prefs.skip_unseen = true
		prefs.skip_after_choices = false
		skipping = true
		build_quick_menu()

func main_menu_override() -> String:
	for label in ["main_menu", "main_menu_screen"]:
		if vm.label_address(label) >= 0: return label
	return ""

func main_menu_intro() -> String:
	return "before_main_menu" if vm.label_address("before_main_menu") >= 0 else main_menu_override()

func queue_intro(label: String) -> void:
	if label.is_empty(): return
	intro_label = label
	main_menu_view.hide()
	call_deferred("run_intro", label)

func run_intro(label: String) -> void:
	if not main_menu or intro_label != label: return
	splash_active = label == "splashscreen"
	intro_store_ready = true
	vm.start_variables["main_menu"] = not splash_active
	prepare_story()
	if splash_active and game_config != null and game_config.splash_scene != null:
		if not prefs.transitions:
			complete_intro.call_deferred(label)
			return
		var request := StoryWaitHost.Request.new()
		request.scene = game_config.splash_scene
		request.token = label
		request.view_size = design_size
		request.animation = true
		var problem := story_wait_host.mount(request)
		if not problem.is_empty(): vm.abort(problem)
		return
	vm.start(compiled, label)

func on_story_finished() -> void:
	if intro_label.is_empty():
		to_main_menu()
		return
	complete_intro.call_deferred(intro_label)

func complete_intro(label: String) -> void:
	if intro_label != label: return
	clear_story_wait()
	var next := ""
	if label == "splashscreen":
		begin_menu_transition("end_splash_transition")
		var visual_filters: Dictionary = vm.stage.get("visual_filters", {})
		vm.stage = {"background": "black", "sprites": {}}
		if not visual_filters.is_empty():
			vm.stage["visual_filters"] = visual_filters
		vm.character_attributes.clear()
		vm.screens.clear()
		vm.audio.erase("music")
		draw_stage(vm.stage)
		next = main_menu_intro()
	elif label == "before_main_menu":
		next = main_menu_override()
	else:
		start_game()
		return
	splash_active = false
	intro_label = next
	vm.variables["main_menu"] = true
	vm.checkpoints.clear()
	vm.future.clear()
	if not next.is_empty():
		vm.running = true
		vm.jump_to(next)
		return
	_story_active = false
	clear_screen_layer()
	draw_stage(vm.stage)
	sync_audio()
	for control in [input_panel, nvl_text, nvl_background]:
		if is_instance_valid(control): control.hide()
	reset_main_menu(true)

func configure_canvas() -> void:
	if game_config == null or not game_config.fit_canvas_to_viewport: return
	native_ui_size = stage_root.size
	if native_ui_size.x <= 0 or native_ui_size.y <= 0 or design_size.x <= 0 or design_size.y <= 0:
		vm.abort("The source and native GUI canvases must have positive dimensions.")
		return
	ui.set_anchors_preset(Control.PRESET_TOP_LEFT)
	ui.size = design_size
	for child in ui.get_children():
		if not child is Control: continue
		if child.name in ["Stage", "Transition", "Fade"]:
			child.size = design_size
			if child.name == "Stage":
				for part in child.get_children():
					if part is Control: part.size = design_size
		else:
			child.set_anchors_preset(Control.PRESET_TOP_LEFT)
			child.scale *= design_size / native_ui_size
			child.position *= design_size / native_ui_size
	resized.connect(fit_canvas)
	fit_canvas()

func fit_canvas() -> void:
	var available: Vector2 = size if size.x > 0 and size.y > 0 else get_viewport_rect().size
	var factor := minf(available.x / design_size.x, available.y / design_size.y)
	ui.scale = Vector2.ONE * factor
	ui.position = (available - design_size * factor) / 2

func mount_stage_filter() -> void:
	var parent: Control = stage_root.get_parent()
	var contents := Control.new()
	contents.size = design_size
	contents.theme = parent.theme
	contents.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage_filter = FilterSurface.new()
	stage_filter.configure(contents, filter_chains.stage, design_size)
	parent.add_child(stage_filter)
	parent.move_child(stage_filter, stage_root.get_index())
	stage_root.reparent(contents, false)
	var transition := ui.get_node_or_null(^"Transition") as Control
	if transition != null:
		transition.reparent(contents, false)

func sync_frame_filters() -> void:
	stage_view.world.filters = filter_chains.get("backgrounds", [])
	var stage_chain: Array = filter_chains.get("stage", [])
	if not stage_chain.is_empty():
		if not is_instance_valid(stage_filter):
			mount_stage_filter()
		else:
			stage_filter.update_filters(stage_chain)
	elif is_instance_valid(stage_filter):
		var parent := stage_filter.get_parent()
		var index := stage_filter.get_index()
		for child in stage_filter.source.get_children():
			child.reparent(parent, false)
			parent.move_child(child, index)
			index += 1
		parent.remove_child(stage_filter)
		stage_filter.queue_free()
		stage_filter = null
	var screen_chain: Array = filter_chains.get("screen", [])
	if is_instance_valid(screen_filter):
		screen_filter.update_filters(screen_chain)
	elif not screen_chain.is_empty():
		screen_filter = ScreenFilters.new()
		screen_filter.configure(self, ui, screen_chain, embedded)

func sync_visual_filters(state: Dictionary) -> void:
	var overrides := FilterCalls.render_state(state.get("visual_filters", {}))
	if rendered_filter_state == overrides:
		return
	rendered_filter_state = overrides.duplicate(true)
	var blocks: Array = game_config.visual_filter_blocks if game_config != null else []
	var previous := filter_chains
	filter_chains = FilterCalls.chains(blocks, overrides)
	if DisplayServer.get_name() == "headless" or previous == filter_chains:
		return
	sync_frame_filters()
	for displayable in [background_node] + actors.values():
		if not is_instance_valid(displayable):
			continue
		var scope: String = displayable.get_meta("rendot_filter_scope", "")
		var chain: Array = filter_chains.get(scope, [])
		if previous.get(scope, []) != chain:
			sync_stage_blur(displayable, true)

# Blur is local to one flattened displayable and precedes the project's filter chain.
func sync_stage_blur(displayable: Control, force := false) -> void:
	if not force and not displayable.has_meta("rendot_blur") and not displayable.has_meta("rendot_filter_blur"): return
	if DisplayServer.get_name() == "headless": return
	var radius: float = displayable.get_meta("rendot_blur", 0.0)
	if radius > 0 and not vm.variables.get("config", {}).get("blur_virtual_pixels", true):
		radius /= maxf(get_screen_transform().get_scale().abs().x, 0.001)
	if not force and is_equal_approx(radius, displayable.get_meta("rendot_filter_blur", 0.0)): return
	var chain: Array = filter_chains.get(displayable.get_meta("rendot_filter_scope", ""), [])
	if radius > 0:
		displayable.set_meta("rendot_filter_blur", radius)
		var blur := FilterCatalog.new_filter("gaussian_blur")
		blur.parameters.p0 = radius
		blur["transform_blur"] = true
		chain = [blur] + chain
	elif displayable.has_meta("rendot_filter_blur"):
		displayable.remove_meta("rendot_filter_blur")
	FilterSurface.sync_displayable(displayable, chain, design_size)

func story_persistent_value(key: String, fallback = null):
	return ProgramRunner.StoryMethod.detach(vm.persistent.get(key, fallback))

## Bind native controls to a story variable or a persistent.<key> profile value.
func observe_story_field(path: String) -> StoryFieldValue:
	if not path.trim_prefix("persistent.").is_valid_identifier(): return null
	var field := observed_story_fields.get(path) as StoryFieldValue
	if field == null:
		field = StoryFieldValue.new(path)
		observed_story_fields[path] = field
		field.update_from(vm.published_variables)
	return field

func publish_story_fields(roots: Array) -> void:
	for field in observed_story_fields.values():
		if field.root_key() in roots: field.update_from(vm.published_variables)
	ui_invalidated.emit(roots)

func publish_native_story_write() -> void:
	story_publication_queued = false
	if vm.program.has("instructions"): vm.publish_state_changes()

func set_story_persistent_value(key: String, value) -> bool:
	if key.is_empty() or not preload("res://addons/rendot/language/native_api.gd").state_value_valid(value) or not vm.ui_adjustments.references_valid(value, {"models": {}}): return false
	if not vm.assignment_error(vm.persistent, key, value).is_empty(): return false
	vm.persistent[key] = ProgramRunner.StoryMethod.detach(value)
	vm.events.append({"refresh": true})
	if is_inside_tree() and not story_publication_queued:
		story_publication_queued = true
		publish_native_story_write.call_deferred()
	return true

func flush_persistent() -> void:
	if persistent_load_failed: return
	var problem := write_persistent(vm.persistent)
	if not problem.is_empty(): notice(problem)

func save_profile(remember_language := false) -> Error:
	return super.save_profile(remember_language) if debug_launch_error.is_empty() else ERR_BUSY

func write_persistent(values: Dictionary, explicit := false) -> String:
	if vm.initializing_profile: return ""
	if not debug_launch_error.is_empty(): return debug_launch_error
	if persistent_load_failed: return "Cannot save persistent variables because the profile could not be read."
	var problem := PersistentProfile.values_error(values)
	if problem.is_empty(): problem = vm.field_values_error({}, values)
	if not problem.is_empty(): return problem
	# Include nested writes from extensions and distinguish exact numeric types.
	var signature := var_to_bytes(values)
	if not explicit and not signature.is_empty() and signature == persistent_signature: return ""
	problem = vm.profiles.local.commit(storage, values, func(fields): return vm.field_values_error({}, fields))
	if problem.is_empty(): persistent_signature = var_to_bytes(values)
	return problem

func _exit_tree() -> void:
	if cursor_player != null: cursor_player.release()
	if get_window().focus_exited.is_connected(story_input.release_keys):
		get_window().focus_exited.disconnect(story_input.release_keys)
	if get_viewport().gui_focus_changed.is_connected(screen_services.focus_changed):
		get_viewport().gui_focus_changed.disconnect(screen_services.focus_changed)
	super._exit_tree()
	world_stream.clear()
	texture_cache.clear()
	if menu_transition != null: menu_transition.cancel()
	confirmation.cancel()
	if compiled.has("instructions"):
		flush_persistent()
		var issue: String = vm.profiles.save_on_quit()
		if not issue.is_empty(): push_error(issue)
		flush_profile()
	storage.unlock_profile()
	vm.profiles.writer = Callable()
	vm.presentation_calls = Callable()
	vm.expressions.adapter = Callable()
	vm.expressions.story_method_adapter = Callable()
	vm.story_methods.clear()

func build_main_menu() -> void:
	if game_config != null and not game_config.screen_route("main_menu").is_empty():
		main_menu_view.hide()
	else:
		super.build_main_menu()
		main_menu_view.get_node("Edition").text = "RenDot for Godot"
	if not intro_label.is_empty(): main_menu_view.hide()
	elif is_instance_valid(screen_layer): mount_main_menu()

func mount_main_menu() -> void:
	if embedded or not main_menu or game_config == null or not intro_label.is_empty(): return
	var route: String = game_config.screen_route("main_menu")
	if route.is_empty() or not compiled.screens.has(route): return
	vm.variables["main_menu"] = true
	var title_state: Dictionary = title_screen_return.get(route, vm.screens.get(route, {}))
	title_screen_return.clear()
	vm.show_screen(route, [])
	if not title_state.is_empty(): vm.screens[route] = title_state
	main_menu_view.hide()
	screen_layer.show()
	refresh_screens()

func prepare_story() -> void:
	super.prepare_story()
	if vm.variables.get("config", {}).get("default_afm_enable", false) == null: auto_read = true
	source_preferences.sync_context()

func start_game(label := "start", args: Array = [], kwargs: Dictionary = {}) -> void:
	if not debug_launch_error.is_empty() or not vm.contexts.is_empty(): return
	story_input.reset()
	screen_services.reset_focus()
	deferred_menu_rollback.clear()
	if replay.active(): context_views.clear()
	var reuse_store := intro_store_ready and label != "splashscreen" and not replay.active()
	intro_store_ready = false
	intro_label = ""
	splash_active = label == "splashscreen"
	menu_transition.cancel()
	menu_screen_return.clear()
	title_screen_return.clear()
	close_gallery()
	vm.start_variables["main_menu"] = false
	if reuse_store:
		prepare_story()
		vm.start_with_arguments(compiled, label, args, kwargs, true)
	else: super.start_game(label, args, kwargs)

func finish_story(result = null) -> bool:
	sync_clock()
	return vm.finish(result)

func suspend_context_view() -> void:
	sync_clock()
	var focus := get_viewport().gui_get_focus_owner()
	var focus_screen := ""
	var focus_path := NodePath()
	var screen_context := {}
	for view in screen_layer.get_children():
		if not is_screen_view(view): continue
		if not vm.screens.has(view.screen_name): screen_context[view.screen_name] = view.capture_context()
		if is_instance_valid(focus) and (view == focus or view.is_ancestor_of(focus)):
			focus_screen = view.screen_name
			focus_path = view.get_path_to(focus)
	if is_instance_valid(focus):
		focus.release_focus()
	context_views.append({"main_menu": main_menu, "menu_name": menu_name, "menu_return": menu_screen_return, "title_return": title_screen_return.duplicate(true),
		"title_visible": main_menu_view.visible, "screen_visible": screen_layer.visible, "hidden_ui": hidden_ui,
		"auto": auto_read, "skip_mode": skip_mode,
		"screen_context": screen_context, "focus_screen": focus_screen, "focus_path": focus_path,
		"focus_id": focus.get_meta("rendot_state_id", "") if is_instance_valid(focus) else "",
		"focus": weakref(focus) if is_instance_valid(focus) else null})
	menu_screen_return = {}
	clear_context_view()
	main_menu = false
	menu_name = ""
	hidden_ui = false
	auto_read = false
	skipping = false
	main_menu_view.hide()
	game_menu.hide()

func clear_context_view() -> void:
	cancel_transition()
	menu_transition.cancel()
	clear_story_wait()
	clear_screen_layer()
	mounted_screens.clear()
	system_screens.states.clear()
	system_screens.current_texts.clear()

func reset_context_views(discarded: int) -> void:
	for index in discarded: context_views.pop_back()
	clear_context_view()
	menu_screen_return = {}
	title_screen_return = {}
	pending_context = {}
	story_input.reset()
	screen_services.reset_focus()
	intro_label = ""
	intro_store_ready = false
	splash_active = false
	mixer.stop_all()
	prepare_story()

func resume_context_view(outcome: Dictionary, request: Dictionary) -> void:
	for index in outcome.get("discard_contexts", 0): context_views.pop_back()
	if context_views.is_empty(): return
	var saved: Dictionary = context_views.pop_back()
	clear_context_view()
	if request.get("transition", false): begin_menu_transition("exit_replay_transition")
	main_menu = saved.main_menu
	menu_name = saved.menu_name
	menu_screen_return = saved.menu_return
	title_screen_return = saved.title_return
	hidden_ui = saved.hidden_ui
	auto_read = saved.auto
	skip_mode = "" if request.get("replay", false) else saved.skip_mode
	main_menu_view.visible = saved.title_visible
	game_menu.visible = not menu_name.is_empty()
	if outcome.status == "jumped":
		if not menu_screen_return.is_empty(): vm.screens = menu_screen_return.screens
		menu_screen_return = {}
		menu_name = ""
		game_menu.hide()
		if main_menu:
			vm.screens.erase(game_config.screen_route("main_menu") if game_config != null else "")
			title_screen_return.clear()
			vm.variables["main_menu"] = false
			prepare_story()
	if request.get("before_load", false) and outcome.status == "completed": return
	if not request.has("target") and not request.get("after_load", false) and outcome.status != "jumped":
		presentation_revision = vm.restore_revision
		sync_audio(true)
		restore_movies = true
		draw_stage(vm.stage)
		if main_menu or vm.waiting.is_empty():
			dialogue.hide()
			choices.hide()
			quick.hide()
			hide_dialogue_views()
			screen_layer.show()
			refresh_screens()
		else:
			show_wait(vm.waiting)
			prepare_upcoming_images()
			elapsed = float(vm.reading_state.get("auto_elapsed", 0.0))
			voice_wait_remaining = float(vm.reading_state.get("voice_wait_remaining", 0.0))
		screen_layer.visible = saved.screen_visible
		restore_context_focus.call_deferred(saved, vm.restore_revision)
	if request.get("replay", false): flush_persistent()
	if outcome.status == "failed": notice(outcome.error)
	if request.has("screen"):
		var result_callback: Callable = request.get("callback", Callable())
		if result_callback.is_valid(): result_callback.call_deferred(outcome)
		if outcome.status == "completed": resume_context_actions.call_deferred(request, outcome.value, vm.restore_revision)

func restore_context_focus(saved: Dictionary, revision: int) -> void:
	if vm.restore_revision != revision or not pending_context.is_empty(): return
	var focus = saved.focus.get_ref() if saved.focus != null else null
	for view in screen_layer.get_children():
		if not is_screen_view(view): continue
		var context: Dictionary = saved.screen_context.get(view.screen_name, {})
		if not context.is_empty(): view.restore_context(context)
		if is_instance_valid(focus) or view.screen_name != saved.focus_screen: continue
		focus = view.get_node_or_null(saved.focus_path)
		if not str(saved.focus_id).is_empty():
			for control in view.find_children("*", "Control", true, false):
				if control.get_meta("rendot_state_id", "") != saved.focus_id: continue
				focus = control
				break
	if is_instance_valid(focus) and focus.is_visible_in_tree(): focus.grab_focus()

## Start after the originating input event. The callback receives status, value and error.
func call_in_new_context(label: String, args: Array = [], kwargs: Dictionary = {}, callback := Callable()) -> bool:
	return schedule_context(label, args, kwargs, "", false, callback)

func schedule_context(label: Variant, args: Array, kwargs: Dictionary, screen: String, forwards_result: bool, callback := Callable()) -> bool:
	if not pending_context.is_empty() or not intro_label.is_empty() or confirmation.active(): return false
	if not ProgramRunner.NativeAPI.state_value_valid([args, kwargs]) or not label is String: return false
	pending_context = {"label": label, "args": args.duplicate(true), "kwargs": kwargs.duplicate(true), "screen": screen,
		"forward": forwards_result, "callback": callback, "after": [], "wait_id": vm.waiting.get("id", "")}
	get_viewport().set_input_as_handled()
	start_requested_context.call_deferred()
	return true

func start_requested_context() -> void:
	if pending_context.is_empty(): return
	var request := pending_context
	pending_context = {}
	var problem: String = vm.open_context(request.label, request.args, request.kwargs, request)
	if not problem.is_empty():
		notice(problem)
		if request.callback.is_valid(): request.callback.call_deferred({"status": "failed", "value": null, "error": problem})
		return
	vm.pump()

func resume_context_actions(request: Dictionary, result: Variant, revision: int) -> void:
	if vm.restore_revision != revision or not pending_context.is_empty(): return
	var after: Array = request.after.duplicate()
	if request.forward and result != null:
		after.append({"constructor": "ContextActionResult", "args": [result, request.wait_id], "kwargs": {}})
	if not after.is_empty(): screen_action(after, request.screen)

func gallery_button(spec: Dictionary) -> Control:
	var gallery: Dictionary = spec.args[0]
	var name: String = spec.args[1]
	var entries: Array = ProgramRunner.Gallery.unlocked(gallery, name, vm)
	var button := preload("res://addons/rendot/presentation/content_button.gd").new()
	button.disabled = entries.is_empty()
	button.flat = true
	button.set_meta("rendot_gallery_button", name)
	var locked = spec.kwargs.get("locked")
	if locked == null: locked = gallery.locked_button
	var thumbnail = spec.args[2] if not entries.is_empty() or locked == null else locked
	var visual := displayable(thumbnail)
	if visual:
		button.add_child(visual)
		button.custom_minimum_size = visual.size
		if entries.is_empty() and locked == null: visual.modulate.a = 0.35
		if not entries.is_empty() and spec.args[3] != null:
			var hover_visual := displayable(spec.args[3])
			if hover_visual:
				button.add_child(hover_visual)
				hover_visual.hide()
				var update := func():
					var active := button.is_hovered() or button.has_focus()
					visual.visible = not active
					hover_visual.visible = active
				button.mouse_entered.connect(update)
				button.mouse_exited.connect(update)
				button.focus_entered.connect(update)
				button.focus_exited.connect(update)
	if not entries.is_empty():
		for field in ["idle_border", "hover_border"]:
			var overlay = spec.kwargs.get(field)
			if overlay == null: overlay = gallery.get(field)
			if overlay == null: continue
			var border := displayable(overlay)
			if border == null: continue
			button.add_child(border)
			var refresh := func():
				var active := button.is_hovered() or button.has_focus()
				border.visible = active if field == "hover_border" else not active
			refresh.call()
			button.mouse_entered.connect(refresh)
			button.mouse_exited.connect(refresh)
			button.focus_entered.connect(refresh)
			button.focus_exited.connect(refresh)
	button.pressed.connect(open_album.bind(gallery, name))
	return button

func open_album(gallery: Dictionary, name: String) -> void:
	var album := ProgramRunner.Gallery.viewer(gallery, name, vm)
	if album.is_empty(): return
	open_gallery(album.entries, Callable(), album)

func open_gallery(entries: Array, after_close := Callable(), album := {}) -> void:
	if entries.is_empty(): return
	close_gallery()
	gallery_overlay = preload("res://addons/rendot/presentation/gallery_view.gd").new()
	gallery_overlay.player = self
	gallery_overlay.entries = entries
	gallery_overlay.gallery = album.get("gallery", {})
	gallery_overlay.pages = album.get("pages", [])
	gallery_overlay.index = album.get("start", 0)
	gallery_overlay.size = design_size
	var viewer := gallery_overlay
	gallery_overlay.closed = func():
		if not is_instance_valid(viewer) or gallery_overlay != viewer: return
		viewer.transition("exit_transition")
		close_gallery()
		if after_close.is_valid(): after_close.call()
	ui.add_child(gallery_overlay)

func close_gallery() -> void:
	if is_instance_valid(gallery_overlay):
		gallery_overlay.stop()
		gallery_overlay.hide()
		gallery_overlay.queue_free()
	gallery_overlay = null

func resolve_asset(name: String) -> String:
	return preload("res://addons/rendot/runtime/asset_catalog.gd").resolve(assets, name)

func audio_path(name: String) -> String:
	return compiled.get("bound_audio", {}).get(name, preload("res://addons/rendot/runtime/asset_catalog.gd").resolve_audio(assets, name))

func localized_audio_path(path: String) -> String:
	if prefs.language.is_empty(): return mapped_media.get(path, path)
	return localized_files.get(path, "" if compiled.get("localized_only_audio", {}).has(path) else path)

func localized_voice_path(wait: Dictionary, original: String) -> String:
	var index := int(wait.get("translation_index", 0))
	var media: Dictionary = compiled.get("localized_media", {}).get(prefs.language, {})
	for group: String in ["voice_overrides", "voices"]:
		var voices: Dictionary = media.get(group, {})
		for id: String in [str(wait.get("story_id", "")), str(wait.get("identifier", ""))]:
			if id.is_empty(): continue
			var segment_path: String = voices.get("%s--%d" % [id, index + 1], "")
			if not segment_path.is_empty(): return segment_path
			if index == 0 and voices.has(id): return voices[id]
	if index != 0: return ""
	return localized_files.get(audio_path(original), "")

func localized_resource(resource: Resource) -> Resource:
	if resource == null or localized_files.is_empty(): return resource
	var path: String = localized_files.get(resource.resource_path, "")
	if not path.is_empty():
		var replacement := cached_texture(path) if resource is Texture2D else ResourceLoader.load(path)
		return replacement if replacement != null else resource
	var key := resource.get_instance_id()
	if localized_resources.has(key):
		var cached: Resource = localized_resources[key].get_ref()
		if cached != null: return cached
	if resource is StyleBoxTexture:
		var texture := localized_resource(resource.texture) as Texture2D
		if texture != resource.texture:
			var style := resource.duplicate() as StyleBoxTexture
			style.texture = texture
			return style
	elif resource is AtlasTexture:
		var texture := localized_resource(resource.atlas) as Texture2D
		if texture != resource.atlas:
			var atlas := resource.duplicate() as AtlasTexture
			atlas.atlas = texture
			return atlas
	elif resource is Theme:
		var theme: Theme
		for type in resource.get_type_list():
			for item in resource.get_stylebox_list(type):
				var original: StyleBox = resource.get_stylebox(item, type)
				var style := localized_resource(original) as StyleBox
				if style == original: continue
				if theme == null: theme = resource.duplicate() as Theme
				theme.set_stylebox(item, type, style)
			for item in resource.get_icon_list(type):
				var original: Texture2D = resource.get_icon(item, type)
				var icon := localized_resource(original) as Texture2D
				if icon == original: continue
				if theme == null: theme = resource.duplicate() as Theme
				theme.set_icon(item, type, icon)
		if theme == null: theme = resource
		localized_resources[key] = weakref(theme)
		return theme
	return resource

func localize_property(node: Node, property: StringName, current: Resource, originals: Dictionary) -> void:
	var tracked: Array = originals.get(property, [])
	if not tracked.is_empty() and tracked[1] == current and tracked[2] == media_revision: return
	var source: Resource = tracked[0] if not tracked.is_empty() and tracked[1] == current else current
	var value := localized_resource(source)
	if source is AudioStream and not source.resource_path.is_empty() and localized_audio_path(source.resource_path).is_empty(): value = null
	if value != current: node.set(property, value)
	if source != value: originals[property] = [source, value, media_revision]
	else: originals.erase(property)

func localize_animated_texture(node: TextureRect) -> void:
	if localized_files.is_empty() and not node.has_meta("rendot_localized_properties"): return
	var originals: Dictionary = node.get_meta("rendot_localized_properties", {})
	localize_property(node, &"texture", node.texture, originals)
	if not originals.is_empty(): node.set_meta("rendot_localized_properties", originals)

func localize_tree(node: Node, restoring := false) -> void:
	if localized_files.is_empty() and compiled.get("localized_only_audio", {}).is_empty() and not restoring: return
	if not localized_files.is_empty() or not compiled.get("localized_only_audio", {}).is_empty() or node.has_meta("rendot_localized_properties"):
		var originals: Dictionary = node.get_meta("rendot_localized_properties", {})
		for property in node.get_property_list():
			if property.type != TYPE_OBJECT or not property.usage & PROPERTY_USAGE_STORAGE: continue
			var name: StringName = property.name
			var current = node.get(name)
			if not current is Texture2D and not current is AudioStream and not current is StyleBoxTexture and not current is Theme and not originals.has(name): continue
			localize_property(node, name, current, originals)
		if not originals.is_empty(): node.set_meta("rendot_localized_properties", originals)
		elif node.has_meta("rendot_localized_properties"): node.remove_meta("rendot_localized_properties")
	for child in node.get_children(): localize_tree(child, restoring)

func localized_scene_changed(node: Node) -> bool:
	var original: PackedScene = node.get_meta("rendot_original_scene", null) if node.has_meta("rendot_original_scene") else null
	return original != null and localized_resource(original) != node.get_meta("rendot_active_scene")

func bind_audio_sources() -> void:
	mixer.channel_levels = vm.audio_levels
	mixer.assets = assets
	mixer.bound_audio = compiled.get("bound_audio", {})
	mixer.localized_audio_files = compiled.get("localized_audio_paths", {})
	mixer.voice_preferences = vm.persistent

func sync_audio(force := false) -> void:
	bind_audio_sources()
	skip_dialogue_voice()
	mixer.sync(vm.audio, prefs, force)
	players = mixer.players
	if force: voice_wait_remaining = 0.0
	update_voice_wait(0)

func skip_dialogue_voice() -> void:
	var channel: String = vm.dialogue_voice_channel
	if not vm.audio.has(channel) or vm.audio[channel].get("completed", false): return
	if vm.waiting.get("op") != "say" or vm.waiting.has("choice_overlay"): return
	if not (skipping or holding_skip()) or not skip_sensitive(): return
	# Keep the recording available for replay without restarting it on a screen refresh.
	mixer.stop_channel(channel)
	vm.audio[channel]["completed"] = true
	voice_wait_remaining = 0.0

func update_voice_wait(delta: float) -> void:
	if mixer.channel_active(vm.dialogue_voice_channel):
		var delay = vm.variables.get("config", {}).get("afm_voice_delay", 0.5)
		if not ProgramRunner.Voice.time_valid(delay): vm.abort("Auto-forward voice delay must be a finite nonnegative number."); return
		voice_wait_remaining = float(delay)
	else: voice_wait_remaining = maxf(0, voice_wait_remaining - delta)

func auto_character_count() -> int:
	# Reading time starts after reveal, so the typewriter duration is already accounted for.
	if vm.waiting.get("op") == "say": return reading.auto_length() + multiple_auto_characters
	return super.auto_character_count()

func auto_forward_ready() -> bool:
	return not prefs.wait_voice or not mixer.channel_active(vm.dialogue_voice_channel) and voice_wait_remaining <= 0

func reading_snapshot() -> Dictionary:
	var state := reading.snapshot(reading_key())
	state["voice_wait_remaining"] = voice_wait_remaining
	state["auto_elapsed"] = elapsed
	return state

func apply_volume() -> void:
	mixer.voice_preferences = vm.persistent
	mixer.apply_preferences(prefs)
	mixer._process(0)
	for movie in find_children("*", "VideoStreamPlayer", true, false):
		if movie is MovieView: movie.bus = mixer.bus_for_channel(movie.channel)
	if is_instance_valid(video): video.bus = mixer.bus_for_channel("movie"); video.volume = mixer.volume_for_channel("movie")

func sync_clock() -> void:
	mixer.sync_clock()
	var stage_error := stage_view.capture(vm.stage)
	if not stage_error.is_empty(): vm.abort(stage_error); return
	if is_instance_valid(story_wait_host) and story_wait_host.matches(interaction_token(vm.waiting)):
		var payload: Dictionary = interaction_view.capture_state()
		if not ProgramRunner.NativeAPI.state_value_valid(payload): vm.abort("Interaction state must be serializable."); return
		var view_state := {"version": interaction_view.state_version, "data": payload}
		match vm.waiting.get("op"):
			"say", "menu": vm.interaction_state["story_view"] = view_state
			"interaction": vm.interaction_state = view_state
			_: vm.interaction_state = payload
	if is_instance_valid(screen_layer):
		for view in screen_layer.get_children():
			if is_screen_view(view) and vm.screens.has(view.screen_name):
				vm.screens[view.screen_name]["view_state"] = view.capture_context()
	if vm.waiting.get("op") == "say": vm.reading_state = reading_snapshot()
	for movie in find_children("*", "VideoStreamPlayer", true, false):
		if movie is MovieView: movie.sync_clock()

func reading_key() -> String:
	return str(vm.waiting.get("id", "")) + ":" + str(prefs.language) + ":" + str(vm.waiting.get("translation_index", 0))

func texture(path: String, required := true) -> Texture2D:
	var resolved := gui_texture_path(str(ui_texture_aliases.get(path, path)))
	var image := cached_texture(resolved) as Texture2D if not resolved.is_empty() else null
	if image == null and required: report_missing_media("UI texture", path)
	return image

func gui_texture_path(path: String) -> String:
	var resolved := resolve_asset(path)
	if resolved.is_empty() and path.begins_with("gui/") and path.get_extension() == "png":
		resolved = resolve_asset(path.get_basename() + ".svg")
	return resolved

func cached_texture(path: String) -> Resource:
	texture_cache.budget_bytes = (game_config.texture_cache_mib if game_config != null else 256) * 1024 * 1024
	return texture_cache.fetch(path)

func world_paths(state: Dictionary) -> Array[String]:
	var world: Dictionary = state.get("world3d", {})
	if game_config == null or world.is_empty(): return []
	return world_stream.paths(world.world, world.view, world.get("cues", {}))

func prepare_upcoming_images() -> void:
	texture_cache.budget_bytes = (game_config.texture_cache_mib if game_config != null else 256) * 1024 * 1024
	texture_cache.trim()
	var count: int = game_config.image_preload_instructions if game_config != null else 32
	var prediction := preload("res://addons/rendot/runtime/image_prediction.gd").new()
	upcoming_textures = prediction.upcoming(vm, assets, count)
	var paths := world_paths(vm.stage)
	var ahead := 0
	for record in prediction.upcoming_worlds:
		var extra := world_paths({"world3d": record})
		if extra.is_empty() or extra.all(func(path): return path in paths): continue
		paths.append_array(extra)
		ahead += 1
		if ahead >= 2: break
	world_stream.prefetch(paths)
	if count > 0:
		for path: String in StoryProgram.media_for_file(compiled, vm.waiting.get("file", "")):
			if upcoming_textures.size() >= mini(4, count): break
			if path.get_extension().to_lower() in ["png", "jpg", "jpeg", "webp", "svg", "bmp", "tga", "avif", "dds", "ktx"] and path not in upcoming_textures:
				upcoming_textures.append(path)
	texture_cache.prefetch(upcoming_textures)

func build_history() -> void:
	if show_authored_panel("history"): return
	var content := scroll_content()
	if vm.history.is_empty():
		var empty := Label.new()
		empty.text = translated("The dialogue history is empty.")
		content.add_child(empty)
	for entry in vm.history:
		if int(entry.get("translation_index", 0)) > 0 and not dialogue_translation(entry) is Array: continue
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 20)
		content.add_child(row)
		var character: Dictionary = dialogue_character(entry)
		var record := history_record(entry)
		var name := Label.new()
		name.text = button_caption(record.who, vm.variables, name, false)
		name.custom_minimum_size.x = 150
		name.add_theme_color_override("font_color", Color(str(character.get("color", "#ffffff"))))
		row.add_child(name)
		var text := RichTextLabel.new()
		text.bbcode_enabled = true
		text.fit_content = true
		text.scroll_active = false
		text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		text.custom_minimum_size = Vector2(740, 60)
		text.text = format_text(record.what, vm.variables, false, text)
		row.add_child(text)
	if not menu_context.has("history"): menu_context.history = {"scroll": 100000, "focus": ""}

func raw_value(source, context := {}):
	if source == null: return null
	if compiled.expressions.has(str(source)): return vm.value(compiled.expressions[str(source)], context)
	if str(source) == "0": return 0
	vm.abort("Uncompiled expression: " + str(source))
	return null

var reported_missing_media := {}

func report_missing_media(kind: String, asset: String) -> void:
	var message := "Missing %s: %s" % [kind, asset]
	if reported_missing_media.has(message): return
	reported_missing_media[message] = true
	push_error(message)

func missing_visual(asset: String, kind: StringName) -> Control:
	report_missing_media("image", asset)
	if kind == &"sprite" and backdrop_reference(asset): kind = &"backdrop"
	var visual: Control
	match kind:
		&"sprite":
			var sprite := TextureRect.new()
			sprite.texture = preload("res://addons/rendot/assets/missing_sprite.png")
			sprite.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			sprite.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			sprite.size = sprite.texture.get_size() * (design_size.y * 0.75 / sprite.texture.get_height())
			sprite.position = Vector2((design_size.x - sprite.size.x) / 2, design_size.y - sprite.size.y)
			visual = sprite
		&"backdrop":
			var backdrop := ColorRect.new()
			backdrop.color = Color.BLACK
			backdrop.size = design_size
			visual = backdrop
		_:
			visual = Control.new()
	visual.mouse_filter = Control.MOUSE_FILTER_IGNORE
	visual.set_meta("rendot_missing_visual", true)
	return visual

func backdrop_reference(reference: String) -> bool:
	var name := reference.to_lower()
	var tag := name.get_slice(" ", 0)
	return missing_backdrops.has(name) or tag in ["bg", "cg"] or tag.begins_with("bg_") or tag.begins_with("cg_") \
		or "/backgrounds/" in "/" + name or "/cg/" in "/" + name

func stage_visual(displayable: Control, image: String, backdrop: bool) -> Control:
	if displayable.has_meta("rendot_missing_visual") or DisplayServer.get_name() == "headless":
		return displayable
	var family := image.to_lower().get_slice(" ", 0)
	var path := resolve_asset(image).trim_prefix(asset_root + "/").to_lower()
	if family == "cg" or family.begins_with("cg_") or path.begins_with("cg/"):
		return displayable
	var scope := "characters"
	if backdrop or family == "bg" or family.begins_with("bg_") or path.begins_with("backgrounds/"):
		scope = "backgrounds"
	displayable.set_meta("rendot_filter_scope", scope)
	var chain: Array = filter_chains.get(scope, [])
	if chain.is_empty():
		return displayable
	var surface := FilterSurface.new()
	surface.configure(displayable, chain, design_size)
	return surface

func stage_displayable(spec, name: String, scene := false, canvas: Vector2 = design_size) -> Control:
	if spec is Dictionary and spec.has("text_image"):
		return preload("res://addons/rendot/presentation/stage_text.gd").create(self, spec)
	var backdrop := scene or backdrop_reference(name)
	return displayable(spec, 0, &"backdrop" if backdrop else &"sprite", canvas)

func displayable(spec, depth := 0, missing_kind: StringName = &"", canvas: Vector2 = design_size) -> Control:
	if depth > 20:
		vm.abort("Cyclic image definition.")
		return null
	if spec == null:
		return Control.new()
	if spec is Array:
		for candidate in spec:
			if candidate is String and (not resolve_asset(candidate).is_empty() or vm.image_catalog.has(candidate)):
				return displayable(candidate, depth + 1, missing_kind, canvas)
		return missing_visual(str(spec), missing_kind)
	if spec is String: return named_displayable(spec, depth, missing_kind, canvas)
	if not spec is Dictionary or not spec.has("constructor"):
		vm.abort("Invalid displayable descriptor.")
		return null
	return constructed_displayable(spec, depth, missing_kind, canvas)

func named_displayable(spec: String, depth: int, missing_kind: StringName, canvas: Vector2) -> Control:
	var family := flow_portrait_family(spec)
	var scene_name: String = compiled.native_appearances[family].flow_actor if not family.is_empty() else native_stage_scene(spec)
	if not scene_name.is_empty():
		var original: PackedScene = game_config.stage_scenes[scene_name]
		if original == null: return missing_visual(spec, missing_kind)
		var scene := localized_resource(original) as PackedScene
		var actor := StageScenes.instantiate(scene, canvas)
		actor.set_meta("rendot_original_scene", original)
		actor.set_meta("rendot_active_scene", scene)
		actor.set_meta("rendot_stage_scene", scene_name)
		bind_actor_story(actor)
		if not family.is_empty():
			actor.set_meta("rendot_flow_portrait", family)
			actor.get_meta("rendot_actor_root").as_portrait(actor)
			refresh_flow_portrait(actor, spec)
			return actor
		var problem := StageScenes.apply_attributes(actor, Array(str(spec).trim_prefix(scene_name).split(" ", false)), spec)
		if not problem.is_empty(): actor.free(); vm.abort(problem); return null
		return actor
	var appearance := ProgramRunner.ImageAttributes.appearance(vm.images_for(spec), spec)
	var definition: Dictionary = compiled.images.get(appearance.get("name", spec), {})
	if not definition.is_empty():
		return declared_image(definition, appearance, depth, missing_kind, canvas)
	if (spec == "black" and not assets.has(spec)) or spec.begins_with("#"):
		var color := ColorRect.new()
		color.color = Color.BLACK if spec == "black" else Color(spec)
		color.size = canvas
		color.mouse_filter = Control.MOUSE_FILTER_IGNORE
		return color
	var path := resolve_asset(spec)
	if path != "":
		var texture = cached_texture(path)
		if texture == null: return missing_visual(spec, missing_kind)
		if not texture is Texture2D:
			vm.abort("Image displayable requires a texture resource: " + spec)
			return null
		var picture := TextureRect.new()
		picture.texture = texture
		picture.set_meta("source_texture", picture.texture)
		picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		picture.size = picture.texture.get_size()
		picture.set_meta("rendot_source_visual", true)
		picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
		return picture
	return missing_visual(spec, missing_kind)

func constructed_displayable(spec: Dictionary, depth: int, missing_kind: StringName, canvas: Vector2) -> Control:
	var args: Array = spec.args
	var props: Dictionary = spec.kwargs
	var control: Control
	match spec.constructor:
		"NativeSaveScreenshot": return file_actions.screenshot(spec)
		"NativeGalleryButton": return gallery_button(spec)
		"ConditionSwitch", "ShowingSwitch":
			control = preload("res://addons/rendot/presentation/condition_switch.gd").new()
			control.player = self
			control.descriptor = spec
			control.depth = depth
			control.missing_kind = missing_kind
			control.refresh()
			place(control, props, canvas)
		"Image":
			control = displayable(args[0], depth + 1, missing_kind, canvas)
			if control:
				place(control, props, canvas)
				control.set_meta("intrinsic_properties", props.duplicate(true))
		"Transform", "At":
			control = displayable(args[0] if not args.is_empty() else null, depth + 1, missing_kind, canvas)
			if control:
				place(control, props, canvas)
				control.set_meta("intrinsic_properties", props.duplicate(true))
		"Solid":
			control = ColorRect.new()
			control.color = Color(args[0])
			control.size = canvas
			place(control, props, canvas)
		"Text":
			control = RichTextLabel.new()
			control.bbcode_enabled = true
			control.fit_content = true
			control.scroll_active = false
			control.autowrap_mode = TextServer.AUTOWRAP_OFF
			var text_props := style_properties(str(props.get("style", "text")), vm.variables)
			text_props.merge(props, true)
			text_style(control, text_props)
			control.text = format_text(str(args[0]), vm.variables, text_props.get("substitute", true), control)
		"Null":
			control = Control.new()
			control.size = Vector2(float(props.get("width", args[0] if args.size() > 0 else 0)), float(props.get("height", args[1] if args.size() > 1 else 0)))
		"HBox", "VBox", "Fixed":
			var fixed_layout: bool = spec.constructor == "Fixed"
			control = preload("res://addons/rendot/presentation/source_fixed.gd").new() if fixed_layout else preload("res://addons/rendot/presentation/source_box.gd").new()
			if fixed_layout:
				control.fit_x = props.get("xfit", false)
				control.fit_y = props.get("yfit", false)
			else:
				control.vertical = spec.constructor == "VBox"
				control.separation = float(props.get("spacing", 0))
			control.layout_child = func(child: Control, area: Rect2):
				var layout: Dictionary = child.get_meta("rendot_layout", {})
				child.size = child.get_combined_minimum_size().max(child.get_meta("rendot_intrinsic_size", Vector2.ZERO))
				if layout.get("xfill", false): child.size.x = area.size.x
				if layout.get("yfill", false): child.size.y = area.size.y
				child.position = Vector2.ZERO
				place(child, layout, area.size)
				child.position += area.position
			for argument in args:
				var child := displayable(argument, depth + 1, &"", canvas)
				if child == null: continue
				var layout: Dictionary = child.get_meta("intrinsic_properties", {}).duplicate(true)
				if argument is Dictionary: layout.merge(argument.get("kwargs", {}), true)
				var fills: bool = child is ColorRect or argument is Dictionary and argument.get("constructor") in ["Fixed", "HBox", "VBox"]
				var intrinsic := child.size
				for axis in 2:
					var dimension: String = "xsize" if axis == 0 else "ysize"
					var explicit_size = layout.get(dimension, layout.get("xysize", [null, null])[axis])
					if fills and explicit_size == null:
						layout["xfill" if axis == 0 else "yfill"] = true
						intrinsic[axis] = 0
				child.set_meta("rendot_layout", atl_sampler.normalize(layout))
				child.set_meta("rendot_intrinsic_size", intrinsic)
				child.mouse_filter = Control.MOUSE_FILTER_IGNORE
				control.add_child(child)
			if props.get("box_reverse", false):
				for child in control.get_children(): control.move_child(child, 0)
			control.size = canvas
			place(control, props, canvas)
			control.set_meta("intrinsic_properties", props.duplicate(true))
		"AlphaMask", "AlphaBlend", "Flatten":
			var contracts = preload("res://addons/rendot/language/call_contracts.gd")
			var problem: String = contracts.value_error(spec.constructor, args, props)
			if not problem.is_empty(): vm.abort(problem); return null
			var inputs: Array = contracts.composition_descriptor(spec.constructor, args, props).args
			control = preload("res://addons/rendot/presentation/alpha_composition.gd").new()
			if not control.compose(spec.constructor, inputs, self, depth, missing_kind, canvas):
				control.free()
				return null
		"Composite", "LiveComposite":
			control = Control.new()
			control.size = Vector2(args[0][0], args[0][1])
			for i in range(1, args.size(), 2):
				var child := displayable(args[i + 1], depth + 1, &"", control.size)
				if child:
					control.add_child(child)
					child.position = Vector2(args[i][0], args[i][1])
		"Frame":
			control = NinePatchRect.new()
			var image_node := displayable(args[0], depth + 1, &"", canvas)
			if image_node is TextureRect:
				control.texture = image_node.texture
				control.size = image_node.size
				for side in 4:
					var border := int(args[1].args[side]) if args.size() == 2 and args[1] is Dictionary and args[1].get("constructor") == "Borders" else int(args[side + 1]) if args.size() >= 5 else int(args[1 + side % 2]) if args.size() >= 3 else 0
					control.set_patch_margin(side, border)
				if props.get("tile", false):
					control.axis_stretch_horizontal = NinePatchRect.AXIS_STRETCH_MODE_TILE
					control.axis_stretch_vertical = NinePatchRect.AXIS_STRETCH_MODE_TILE
			if image_node: image_node.free()
		"Movie":
			var descriptor := MovieView.Options.normalize(props)
			if descriptor.has("error"):
				vm.abort(descriptor.error)
				return null
			control = MovieView.new()
			control.start_texture = movie_poster(props.get("start_image"))
			control.end_texture = movie_poster(props.get("image"))
			if props.get("start_image") != null and control.start_texture == null: report_missing_media("movie poster", str(props.start_image))
			if props.get("image") != null and control.end_texture == null: report_missing_media("movie poster", str(props.image))
			var path := resolve_asset(descriptor.play)
			if path.is_empty() or not ResourceLoader.exists(path):
				path = ""
				report_missing_media("movie", descriptor.play)
				if control.end_texture == null:
					control.free()
					return missing_visual(descriptor.play, missing_kind)
			if not control.configure(path, descriptor.play, props, resolve_asset):
				control.free()
				vm.abort("Movie requires a playable stream for each clip and an even width for a side mask: " + str(props.play))
				return null
			control.bus = mixer.bus_for_channel(control.channel)
			control.gain = mixer.volume_for_channel
			control.menu_pause = func(): return pause_movies_in_menus and (not menu_name.is_empty() or not menu_screen_return.is_empty() or modal.visible or is_instance_valid(gamepad.overlay))
			control.set_meta("intrinsic_properties", props.duplicate(true))
			place(control, props, canvas)
		_:
			for extension in vm.extensions:
				control = extension.create_displayable(spec, self)
				if control != null: return control
			vm.abort("No displayable adapter: " + spec.constructor)
			return null
	if control and not control.get_meta("rendot_input", false): control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if control is RichTextLabel: configure_text_links(control)
	return control

func declared_image(definition: Dictionary, appearance: Dictionary, depth: int, missing_kind: StringName, canvas: Vector2) -> Control:
	var resolver := func(name): return displayable(name, depth + 1, missing_kind, canvas)
	var visual: Control
	if definition.has("proxy"):
		var descriptor: Dictionary = definition.proxy.duplicate(true)
		var geometry = preload("res://addons/rendot/presentation/image_proxy.gd")
		if not geometry.Numbers.restore(descriptor, descriptor.get("integer_paths", [])):
			vm.abort("Invalid layered image proxy geometry.")
			return null
		var source: Control = resolver.call(descriptor.target)
		if source != null and source.has_meta("rendot_missing_visual"): return source
		if not source is LayeredActor:
			if source: source.free()
			vm.abort("Layered image proxy requires a layered image target.")
			return null
		var proxy := preload("res://addons/rendot/presentation/layered_actor_proxy.gd").new()
		var wrapped: Control = geometry.wrap(source, descriptor.transforms)
		proxy.add_child(wrapped)
		proxy.source_actor = proxy.get_path_to(source)
		proxy.size = wrapped.size
		proxy.set_meta("rendot_image_placement", geometry.placement(descriptor.transforms, source.get_meta("rendot_image_placement", {})))
		visual = proxy
	elif definition.has("appearance"):
		var actor := SourceAppearance.new()
		actor.configure(definition, resolver, canvas)
		visual = actor
	elif definition.has("composition"):
		var builder := preload("res://addons/rendot/presentation/image_composition.gd").new()
		visual = builder.visual(definition.composition, canvas, compiled.images, image_resources(), resolver)
		if visual == null: vm.abort(builder.error)
	elif definition.has("embedded_image"):
		visual = preload("res://addons/rendot/presentation/embedded_image.gd").visual(definition.embedded_image, image_resources())
	elif definition.has("frame_animation") or definition.has("movie"):
		var program := {"images": compiled.images, "design_size": [canvas.x, canvas.y]}
		if definition.has("frame_animation"):
			visual = preload("res://addons/rendot/presentation/image_frames.gd").frame_visual(definition.frame_animation, program, image_resources())
			if visual == null: return missing_visual(str(definition.frame_animation.frames), missing_kind)
		else:
			visual = preload("res://addons/rendot/presentation/image_movie.gd").visual(definition.movie, program, image_resources(), report_missing_media)
			var path := resolve_asset(definition.movie.play)
			if visual == null and (path.is_empty() or not ResourceLoader.exists(path)): return missing_visual(definition.movie.play, missing_kind)
	elif definition.get("expression") != null:
		visual = resolver.call(vm.value(definition.expression))
	elif definition.get("atl") != null:
		var initial := atl_initial(definition.atl)
		visual = resolver.call(initial.image)
		if visual and not visual.has_meta("rendot_missing_visual"):
			place(visual, initial.properties, canvas)
			visual.set_meta("atl", definition.atl)
			visual.set_meta("base_image", initial.image)
	if visual == null:
		if vm.error.is_empty(): vm.abort("Cannot display declared image at %s:%d." % [definition.file, definition.line])
		return null
	if visual.has_meta("rendot_missing_visual"): return visual
	visual.set_meta("rendot_source_visual", true)
	if visual is TextureRect and visual.texture:
		visual.set_meta("source_texture", visual.texture)
		if visual.texture.has_meta("rendot_logical_size") and not visual.has_method("native_image_properties"):
			visual.set_meta("rendot_intrinsic_size", visual.size)
	if not appearance.is_empty():
		visual.set_meta("rendot_image_family", appearance.name)
		bind_actor_story(visual)
		var problem := StageScenes.apply_attributes(visual, appearance.attributes)
		if not problem.is_empty(): visual.free(); vm.abort(problem); return null
	return visual

func image_resources():
	var resources := preload("res://addons/rendot/presentation/image_resources.gd").new()
	resources.assets = assets
	resources.fetch_texture = cached_texture
	return resources

func movie_poster(specification, depth := 0) -> Texture2D:
	if not specification is String or depth >= 32: return null
	var scene_name := native_stage_scene(specification)
	if not scene_name.is_empty(): return StageScenes.texture(localized_resource(game_config.stage_scenes[scene_name]) as PackedScene)
	return preload("res://addons/rendot/presentation/image_composition.gd").texture({"kind": "reference", "name": specification}, compiled, image_resources(), depth)

func atl_initial(block: Dictionary) -> Dictionary:
	return atl_sampler.sample(block, 0.0)

func applied_transforms(descriptor: Dictionary) -> Array:
	var placement: Array = descriptor.get("at", [])
	return placement + [descriptor.call_atl] if descriptor.has("call_atl") else placement

func transform_properties(descriptor: Dictionary, include_inline := true, origin := {}) -> Dictionary:
	var event := "replace" if descriptor.get("replacing", false) else "show"
	var props := origin.duplicate(true) if event == "replace" else {}
	for item in applied_transforms(descriptor):
		if item is Dictionary and item.has("transform"):
			match item.transform:
				"left": props.merge({"xalign": 0.0, "yalign": 1.0}, true)
				"center": props.merge({"xalign": 0.5, "yalign": 1.0}, true)
				"right": props.merge({"xalign": 1.0, "yalign": 1.0}, true)
				"truecenter": props.merge({"xalign": 0.5, "yalign": 0.5}, true)
				"offscreenleft": props.merge({"xpos": 0.0, "xanchor": 1.0, "yalign": 1.0}, true)
				"offscreenright": props.merge({"xpos": 1.0, "xanchor": 0.0, "yalign": 1.0}, true)
				_:
					if compiled.transforms.has(item.transform): props.merge(sample_transform(item, 0.0, props if event == "replace" else {}, 1, event).properties, true)
					elif item.transform in ProgramRunner.StageCalls.TOP_ALIGNMENTS: props.merge(ProgramRunner.StageCalls.TOP_ALIGNMENTS[item.transform], true)
		elif item is Dictionary and item.get("constructor") in ["Position", "Transform"]: props.merge(item.get("kwargs", {}), true)
		elif item is Dictionary:
			for extension in vm.extensions:
				var sampled: Dictionary = extension.sample_transform(item, 0.0, props)
				if sampled.get("handled", false): props.merge(sampled.get("properties", {}), true)
	if include_inline and descriptor.get("atl") != null:
		props.merge(atl_sampler.sample(descriptor.atl, 0.0, props if event == "replace" else {}, 1, 0, event).properties, true)
	return props

func sample_transform(item: Dictionary, time: float, initial: Dictionary, seed_value := 1, event := "show") -> Dictionary:
	var definition: Dictionary = compiled.transforms[item.transform]
	var context: Dictionary = vm.variables.duplicate()
	var args: Array = item.get("args", [])
	var kwargs: Dictionary = item.get("kwargs", {})
	var parameters: Array = definition.get("parameters", [])
	for i in parameters.size():
		var parameter: Dictionary = parameters[i]
		context[parameter.name] = args[i] if i < args.size() else kwargs[parameter.name] if kwargs.has(parameter.name) else vm.value(parameter.get("default"), context)
	var sampler := ATL.new()
	sampler.area = design_size
	sampler.transforms = compiled.transforms
	sampler.evaluate = func(source): return raw_value(source, context)
	var result: Dictionary
	if event in ["hide", "replaced"]:
		result = sampler.sample_exit(ProgramRunner.StageState.handlers(definition.atl), event, time, initial, seed_value)
	else:
		result = sampler.sample(definition.atl, time, initial, seed_value, 0, event)
	if not sampler.error.is_empty(): vm.abort(sampler.error)
	return result

func coordinate(value, extent: float) -> float:
	return preload("res://addons/rendot/presentation/stage_placement.gd").coordinate(value, extent)

func place(control: Control, props: Dictionary, area: Vector2) -> void:
	var helper = preload("res://addons/rendot/presentation/stage_placement.gd")
	var problem: String = helper.properties_error(props)
	if not problem.is_empty(): vm.abort(problem); return
	helper.place(control, props, area)

var menu_hidden_visuals: Array[Control] = []

# Keep the story snapshot intact for saves and rollback while a menu owns the display.
func show_menu_layers(active: bool) -> void:
	for visual in menu_hidden_visuals:
		if is_instance_valid(visual): visual.show()
	menu_hidden_visuals.clear()
	if not active or main_menu: return
	var layers: Array = vm.variables.get("config", {}).get("menu_clear_layers", [])
	if layers.is_empty(): return
	for tag in stage_view.visual_order(vm.stage, vm.image_layers):
		var leaving: bool = stage_view.retiring.has(tag)
		var layer: String = vm.stage.exits[tag].layer if leaving else vm.StageState.layer(vm.stage, tag)
		if layer not in layers: continue
		var actor: Control = stage_view.retiring[tag] if leaving else background_node if tag == vm.stage.get("background_tag") else actors.get(tag)
		var visual := StageView.StagePlane.root_for(actor)
		if is_instance_valid(visual) and visual.visible:
			menu_hidden_visuals.append(visual)
			visual.hide()

func draw_stage(state: Dictionary) -> void:
	if not menu_hidden_visuals.is_empty(): show_menu_layers(false)
	sync_visual_filters(state)
	stage_view.draw(state, self, restore_movies)
	if not menu_screen_return.is_empty() or not menu_name.is_empty(): show_menu_layers(true)
	localize_tree(stage_root)
	restore_movies = false

func stage_animation_paused() -> bool:
	return embedded and not is_visible_in_tree() or confirmation.active() or is_instance_valid(gamepad.overlay) or menu_transition.active or main_menu or busy or not menu_name.is_empty() or not menu_screen_return.is_empty() or modal.visible or is_instance_valid(gallery_overlay) or not vm.running

func bind_movies(node: Node, clocks: Dictionary, key: String, restore := false, tag_clocks: Dictionary = {}, tag := "") -> void:
	if node is SceneView and is_instance_valid(node.world_root): bind_movies(node.world_root, clocks, key + "world/", restore, tag_clocks, tag)
	if node is MovieView:
		node.frames = movie_frames
		node.bus = mixer.bus_for_channel(node.channel)
		node.gain = mixer.volume_for_channel
		node.menu_pause = func(): return pause_movies_in_menus and (not menu_name.is_empty() or not menu_screen_return.is_empty() or modal.visible or is_instance_valid(gamepad.overlay))
		node.bind_clock(clocks.get_or_add(key, {}), restore)
	if node is FrameAnimation: node.bind_clock(clocks.get_or_add(key, {}), self, tag_clocks, tag, restore)
	for child in node.get_children():
		var segment := str(child.name) if node is SourceAppearance else str(child.get_index())
		bind_movies(child, clocks, key + segment + "/", restore, tag_clocks, tag)

func native_stage_scene(image: String) -> String:
	if game_config == null: return ""
	if game_config.stage_scenes.has(image): return image
	var selected := ""
	for name in compiled.get("native_appearances", {}):
		if image.begins_with(str(name) + " ") and str(name).length() > selected.length() and game_config.stage_scenes.has(name): selected = name
	return selected

func flow_portrait_family(image: String) -> String:
	if not " " in image: return ""
	var family := image.get_slice(" ", 0) + " " + image.get_slice(" ", 1)
	return family if compiled.get("native_appearances", {}).get(family, {}).has("flow_actor") else ""

func refresh_flow_portrait(view: Control, image: String) -> bool:
	var family: String = view.get_meta("rendot_flow_portrait", "")
	if family.is_empty() or flow_portrait_family(image) != family: return false
	var actor: FlowActor = view.get_meta("rendot_actor_root")
	var problem := StageScenes.apply_attributes(view, Array(image.trim_prefix(family).split(" ", false)), image)
	if not problem.is_empty(): vm.abort(problem); return true
	var key: String = vm.flow_side_key(family)
	var restored: bool = view.get_meta("rendot_flow_revision", -1) != vm.restore_revision
	view.set_meta("rendot_flow_revision", vm.restore_revision)
	if not vm.stage_image(key).is_empty() and vm.stage_image(key).get_slice(" ", 0) == view.get_meta("rendot_stage_scene"):
		actor.bind_flow(vm.stage.get("flow", {}).get(key, {}), vm.stage.tag_clocks, key, restored)
	else:
		var state: Dictionary = vm.stage.get_or_add("flow_side", {}).get_or_add(key, {"family": family, "time": 0.0, "parameters": {}})
		actor.bind_flow(state, state, "time", restored)
	active_flow_portrait = actor
	return true

func refresh_native_appearance(view: Control, image: String) -> bool:
	if view.has_meta("rendot_flow_portrait"): return refresh_flow_portrait(view, image)
	var appearance := ProgramRunner.ImageAttributes.appearance(vm.images_for(image), image)
	if appearance.is_empty(): return false
	var name: String = appearance.name
	if name != view.get_meta("rendot_image_family", view.get_meta("rendot_stage_scene", "")): return false
	bind_actor_story(view)
	var problem := StageScenes.apply_attributes(view, appearance.attributes, image)
	if not problem.is_empty(): vm.abort(problem)
	return true

func presentation_copy(source: Node) -> Node:
	# Copy the live tree so Godot does not try to match runtime children by their anonymous names.
	var copy := source.duplicate(Node.DUPLICATE_SIGNALS | Node.DUPLICATE_GROUPS | Node.DUPLICATE_SCRIPTS)
	prepare_media_copy(source, copy)
	localize_tree(copy)
	return copy

func prepare_media_copy(source: Node, copy: Node) -> void:
	if source is SceneView and copy is SceneView:
		copy.make_preview(source.capture_texture())
		if source.picture_filter:
			copy.set_picture_filters(source.picture_filter.filters)
		return
	if source.has_meta("rendot_actor_root"):
		var actor: Node = source.get_meta("rendot_actor_root")
		# Godot sanitizes anonymous names while duplicating; child identity is stable.
		copy.set_meta("rendot_actor_root", copy.get_child(actor.get_index()))
	if source is FlowActor: copy.freeze_flow(source)
	if source is LayeredActor and copy is LayeredActor:
		copy.bind_story(source.story_context())
		copy.restore_actor_state(source.capture_actor_state())
	if source is ConditionSwitch:
		copy.player = self
		copy.preview = true
		copy.descriptor = source.descriptor.duplicate(true)
	if source is MovieView and copy is MovieView: copy.make_preview(source.stream_position, source.capture_texture())
	if source is FrameAnimation and copy is FrameAnimation: copy.make_preview(float(source.clock.get("position", 0.0)))
	for index in mini(source.get_child_count(), copy.get_child_count()):
		prepare_media_copy(source.get_child(index), copy.get_child(index))

func refresh_dynamic_displayables(node: Node) -> void:
	if node is ConditionSwitch: node.refresh()
	if node is LayeredActor:
		var problem: String = node.refresh_story(vm.variables)
		if not problem.is_empty(): vm.abort(problem)
	for child in node.get_children(): refresh_dynamic_displayables(child)

func bind_actor_story(node: Node) -> void:
	if node is NativeComposition:
		var problem: String = node.refresh_story(vm.variables)
		if not problem.is_empty(): vm.abort(problem)
	if node is LayeredActor: node.bind_story(vm.variables)
	for child in node.get_children(): bind_actor_story(child)

func _process(delta: float) -> void:
	movie_frames.expire()
	if not world_stream.pending.is_empty(): world_stream.poll()
	if cursor_player != null: cursor_player.update(self, delta)
	poll_slot_checks()
	poll_autosave()
	if pending_wheel_rollback > 0: flush_wheel_rollback()
	update_voice_wait(delta)
	if interaction_view is PauseInteraction:
		interaction_view.clock.paused = not pause_wait_active()
	if interaction_view is AnimationInteraction and vm.waiting.get("op") == "interaction":
		interaction_view.set_wait_paused(not pause_wait_active())
	if environment_node is SceneView and (stage_animation_paused() or not vm.stage.get("environment", {}).get("interactive", false)): environment_node.cancel_input()
	if is_instance_valid(dialogue_indicator.marker) and (hidden_ui or stage_animation_paused() or vm.waiting.get("op") != "say"): dialogue_indicator.clear()
	if embedded and not is_visible_in_tree(): return
	if not story_input.queue.is_empty() and not menu_transition.active and not is_instance_valid(gamepad.overlay) and not is_instance_valid(gallery_overlay):
		story_input.deliver(self)
		if is_queued_for_deletion() or not is_inside_tree(): return
	texture_cache.poll()
	if vm.running and not main_menu: texture_cache.continue_prefetch()
	if vm.waiting.get("op") == "pause" and pause_wait_active() and pending_context.is_empty():
		if vm.waiting.get("native_call", false):
			var immediate: bool = vm.waiting.timed and vm.waiting.seconds == 0
			if immediate or (vm.waiting.predict and texture_cache.pending.is_empty()) or ((skipping or holding_skip()) and skip_allowed()):
				sync_clock()
				vm.submit(false)
				return
		elif vm.waiting.seconds == 0 and vm.waiting.data.has("duration"):
			sync_clock()
			vm.advance()
			return
	if confirmation.active(): return
	if is_instance_valid(gamepad.overlay): return
	persistent_elapsed += delta
	if persistent_elapsed >= 1.0:
		persistent_elapsed = 0.0
		flush_persistent()
		if vm.seen != stored_profile.get("seen", {}) or not legacy_preferences.is_empty(): flush_profile()
	if menu_transition.active: return
	if suppress_held_skip and not story_input.skip_down(key_bindings()): suppress_held_skip = false
	if not stage_animation_paused() and intro_label.is_empty() and vm.context_depth() == 0 and not vm.waiting.is_empty() and vm.waiting.get("op") != "transition":
		vm.game_runtime += delta
	if not stage_animation_paused() and FilterCalls.tick(vm.stage.get("visual_filters", {}), delta):
		sync_visual_filters(vm.stage)
	if vm.waiting.has("auto_choice") and not stage_animation_paused() and not hidden_ui and not has_modal_screen(system_screens.choice_route()):
		var timer: Dictionary = vm.waiting.auto_choice
		timer.remaining = maxf(0, timer.remaining - delta)
		if timer.remaining <= 0:
			var index: int = timer.index
			if vm.in_fixed_rollback(): index = vm.checkpoints.back().get("chosen_index", index)
			if vm.choice_enabled(index):
				choose(index)
				return
	if skip_mode == "fast" and pause_wait_active() and pending_context.is_empty():
		if fast_skip_target(vm.waiting):
			advance_fast_skip()
			return
		dispatch("Skip")
	if not main_menu and not busy and menu_name.is_empty() and menu_screen_return.is_empty() and not modal.visible and not hidden_ui and not is_instance_valid(gallery_overlay) and vm.waiting.get("op") == "say":
		# Held skip can begin while the current line is already playing.
		if mixer.players.has(vm.dialogue_voice_channel): skip_dialogue_voice()
		var was_ready: bool = reading.complete or reading.awaiting_input()
		reading.tick(delta)
		vm.reading_state = reading_snapshot()
		dialogue_text.visible_characters = int(reading.visible)
		system_screens.reading_changed()
		if nvl_text.visible: nvl_text.visible_characters = nvl_prefix + int(reading.visible)
		dialogue_indicator.update(self)
		# A timed choice owns dismissal of the accompanying dialogue.
		if not vm.waiting.has("auto_choice"):
			if reading.complete and reading.no_wait:
				advance()
				return
			if reading.complete or reading.awaiting_input():
				# Timed pauses and reveal consume their own clock. Manual waits use AFM per passage.
				process_auto_advance(delta if was_ready else 0.0, false)
			elif (skipping or holding_skip()) and skip_sensitive():
				reading.advance(true)
	elif vm.waiting.get("op") != "pause" and menu_screen_return.is_empty() and not is_instance_valid(gallery_overlay): super._process(delta)
	if stage_animation_paused(): return
	if is_instance_valid(active_flow_portrait) and active_flow_portrait.is_visible_in_tree() and active_flow_portrait.controls.has("time"):
		active_flow_portrait.controls.time += delta
	stage_view.tick(vm.stage, delta, self)


func animate_node(node: Control, key: String, delta: float, state: Dictionary = {}, layer := false) -> void:
	var blocks := []
	if node.has_meta("atl"): blocks.append(node.get_meta("atl"))
	var descriptor: Dictionary = node.get_meta("stage_transform", {})
	if descriptor.get("atl") != null: blocks.append(descriptor.atl)
	if not blocks.is_empty() or descriptor.has("call_atl") or not descriptor.get("at", []).is_empty():
		if state.is_empty(): state = vm.stage
		var clocks: Dictionary = descriptor if layer else state.get_or_add("animation_clocks", {})
		var clock := "elapsed" if layer else key
		var time: float = clocks.get(clock, 0.0) + delta
		clocks[clock] = time
		var props: Dictionary = node.get_meta("origin_properties", {}).duplicate(true)
		# Inline ATL below needs the previous pose, not a second sample at time zero.
		var event := "replace" if descriptor.get("replacing", false) else "show"
		if not layer: props.merge(atl_sampler.normalize(transform_properties(descriptor, false, props)), true)
		for item in applied_transforms(descriptor):
			if not item is Dictionary: continue
			if item.has("transform") and compiled.transforms.has(item.transform): props.merge(sample_transform(item, time, props, key.hash(), event).properties, true)
			elif layer: props.merge(atl_sampler.normalize(transform_properties({"at": [item]})), true)
			else:
				for extension in vm.extensions:
					var sampled: Dictionary = extension.sample_transform(item, time, props)
					if sampled.get("handled", false): props.merge(sampled.get("properties", {}), true)
		for block in blocks:
			var sampled: Dictionary = atl_sampler.sample(block, time, props, key.hash(), 0, event if is_same(block, descriptor.get("atl")) else "show")
			props.merge(sampled.properties, true)
			if sampled.image != null and sampled.image is String and node is TextureRect:
				var path := resolve_asset(sampled.image)
				if path != "":
					node.texture = cached_texture(path)
					node.set_meta("source_texture", node.texture)
		if node.has_meta("base_position"): node.position = node.get_meta("base_position")
		place(node, props, node.get_parent().size if key.begins_with("screen/") and node.get_parent() is Control else design_size)
		if node is TextureRect: localize_animated_texture(node)
		if layer and key.begins_with("camera/") and vm.error.is_empty():
			var problem := StageView.StagePlane.camera(node, props, design_size, vm.variables.get("config", {}))
			if not problem.is_empty(): vm.abort(problem)
		if layer: descriptor["live"] = props
		elif not key.begins_with("screen/") and key.count("/") == 1:
			state.get_or_add("live_properties", {})[key.trim_suffix("/")] = props.duplicate(true)
		if atl_sampler.error != "": vm.abort(atl_sampler.error)
	if layer: return
	for child in node.get_children():
		if child is Control: animate_node(child, key + str(child.get_index()) + "/", delta, state)

# Run normal story instructions and checkpoints, but only render the final wait
# of a short batch. A frame boundary keeps long or looping scripts cancellable.
var batching_skip := false
var skipped_wait := false
var batch_screens := {}

func fast_skip_target(wait: Dictionary) -> bool:
	if not skip_allowed() or wait.has("choice_overlay"): return false
	if wait.get("op") == "say": return skip_sensitive()
	return wait.get("op") in ["pause", "transition"]

func advance_fast_skip() -> void:
	sync_clock()
	clear_story_wait()
	batch_screens = vm.screens.duplicate()
	var deadline := Time.get_ticks_usec() + 8000
	for step in 32:
		batching_skip = step < 31 and Time.get_ticks_usec() < deadline
		skipped_wait = false
		if vm.waiting.get("op") == "pause" and vm.waiting.get("native_call", false): vm.submit(false)
		else: vm.advance()
		batching_skip = false
		if not skipped_wait or not vm.running: break
	batch_screens.clear()

func present(wait: Dictionary) -> void:
	transition_interrupted = false
	if not skip_allowed() or skip_mode == "fast" and not fast_skip_target(wait): skipping = false
	if (batching_skip and skip_mode == "fast" and not vm.wait_restored and pending_context.is_empty()
			and vm.events.is_empty() and vm.screens == batch_screens and not stage_animation_paused()):
		skip_dialogue_voice()
		skipped_wait = true
		return
	dialogue_indicator.configure({})
	pending_wheel_rollback = 0
	if is_instance_valid(multiple_dialogue_view): multiple_dialogue_view.hide()
	var restored_wait: bool = vm.wait_restored
	if restored_wait or screenshot_pinned and not screenshot_wait.is_empty() and wait.get("id") != screenshot_wait: clear_save_screenshot()
	if screenshot_pinned: screenshot_wait = wait.get("id", "")
	if is_instance_valid(gallery_overlay) and gallery_overlay.has_meta("rendot_cg_wait"): close_gallery()
	clear_story_wait()
	process_screen_events()
	var restored: bool = presentation_revision != vm.restore_revision
	var queued: Dictionary = {}
	if not skipping and not restored_wait and not vm.transitions.is_empty() and vm.transitions.back().kind == "queued":
		for layer in vm.transitions.back().requests:
			var request: Dictionary = vm.transitions.back().requests[layer]
			if prefs.transitions or request.always: queued[layer] = request
	var retained: Array[SubViewport] = []
	if not restored and not restored_wait and not skipping:
		resume_layer_transitions(queued, retained)
	cancel_transition()
	retained_layer_frames = retained
	if restored:
		presentation_revision = vm.restore_revision
		restore_audio = true
		restore_movies = true
		clear_screen_layer()
		mounted_screens.clear()
	var token := epoch
	busy = true
	var required_world := world_paths(vm.stage)
	if prefs.transitions and not skipping:
		for transition in vm.transitions:
			if transition.has("stage"): required_world.append_array(world_paths(transition.stage))
	if not required_world.is_empty():
		world_stream.request(required_world)
		while world_stream.loading(required_world):
			await get_tree().process_frame
			if token != epoch or not is_inside_tree(): return
	if not texture_cache.pending.is_empty():
		# Wait only for outstanding loads used by this presentation. Guesses
		# about later dialogue must not delay this transition.
		var prediction := preload("res://addons/rendot/runtime/image_prediction.gd").new()
		var required := prediction.stage_paths(vm, assets, prefs.transitions and not skipping)
		while texture_cache.loading_any(required):
			await get_tree().process_frame
			if token != epoch or not is_inside_tree(): return
		texture_cache.poll()
	elapsed = 0
	reveal_count = 0
	sync_audio(restore_audio)
	restore_audio = false
	dialogue.hide()
	if vm.window_state.get("display") == "none": hide_dialogue_views()
	choices.hide()
	hide_overlay_controls()
	if prefs.transitions and not skipping:
		var checkpoint: Dictionary = {}
		for transition in vm.transitions:
			if transition.kind == "queued":
				if not checkpoint.is_empty() and not queued.is_empty(): draw_stage(checkpoint)
				continue
			if transition.kind == "checkpoint":
				checkpoint = transition.stage
				continue
			if transition.kind in ["graph", "target"] and not checkpoint.is_empty():
				var stage_keys := ["world3d", "background", "background_tag", "sprites", "draw_order", "transforms", "displayables", "origins", "visual_filters", "exits"]
				var environment_changed: bool = checkpoint.get("environment", {}).get("scene") != rendered_stage.get("environment", {}).get("scene")
				if environment_changed or stage_keys.any(func(key): return checkpoint.get(key) != rendered_stage.get(key)):
					draw_stage(checkpoint)
				checkpoint = {}
			if transition.kind == "graph" and not queued.is_empty() and TransitionTrack.Compound.error(transition.spec, true).is_empty():
				queued[null] = {"spec": transition.spec, "priority": 0}
				continue
			var target: String = transition.get("target", "stage")
			var layer = target.trim_prefix("layer:") if target.begins_with("layer:") else null
			if transition.kind in ["graph", "target"] and (target == "stage" or layer != null):
				ongoing_transitions[layer] = transition.spec
				if queued.has(layer) and queued[layer].priority <= 0: queued.erase(layer)
			if transition.kind == "window": await run_window_transition(transition, token)
			elif transition.kind == "target": await run_target_transition(transition, token)
			elif transition.kind == "screen":
				if DisplayServer.get_name() != "headless":
					await RenderingServer.frame_post_draw
					if token != epoch: return
				play_menu_transition(transition.spec, "screen")
				draw_stage(transition.stage)
				refresh_screens()
				while menu_transition.active and token == epoch: await menu_transition.finished
			else: await run_transition(transition.spec, transition.stage, token)
			if token != epoch: return
			ongoing_transitions.erase(layer)
	if queued.is_empty():
		clear_retained_frames()
		draw_stage(vm.stage)
	else:
		draw_queued_transitions(queued, token)
		if token == epoch and wait.get("op") == "transition" and ongoing_transitions.has(null):
			while token == epoch and ongoing_transitions.has(null): await get_tree().process_frame
	if token != epoch: return
	busy = false
	show_wait(wait)
	if token != epoch: return
	if restored and vm.reading_state.get("key") == reading_key():
		if vm.voice_info.filename != null: voice_wait_remaining = float(vm.reading_state.get("voice_wait_remaining", voice_wait_remaining))
		elapsed = float(vm.reading_state.get("auto_elapsed", 0.0))
	prepare_upcoming_images()
	if wait.get("op") == "transition":
		call_deferred("complete_source_transition", token, wait.id)
		return
	if not restored_wait and autosave_allowed() and autosave_job == null:
		var config: Dictionary = vm.variables.config
		var frequency = config.get("autosave_frequency", 200)
		var due := false
		if frequency is int and frequency > 0 and not skipping and not holding_skip():
			autosave_count += 1
			due = autosave_count >= frequency
		if due or wait.op == "menu" and config.get("autosave_on_choice", true) or wait.op == "input" and config.get("autosave_on_input", true):
			call_deferred("autosave_after_draw", token)
	invalidate_ui()

func complete_source_transition(token: int, identifier: String) -> void:
	if epoch == token and vm.waiting.get("op") == "transition" and vm.waiting.id == identifier and vm.running and menu_name.is_empty() and menu_screen_return.is_empty(): vm.advance()

func begin_menu_transition(property: String) -> void:
	play_menu_transition(vm.variables.get("config", {}).get(property), property)

func play_menu_transition(spec: Variant, property: String) -> void:
	if not prefs.transitions or skipping:
		menu_transition.cancel()
		return
	menu_transition.begin(spec, property, ui if embedded else null, design_size, displayable)

func audio_mixer_failed(message: String) -> void:
	vm.abort(message)

func clear_retained_frames() -> void:
	for frame in retained_layer_frames:
		if is_instance_valid(frame): frame.queue_free()
	retained_layer_frames.clear()

func cancel_transition() -> void:
	clear_retained_frames()
	layer_transitions.clear()
	ongoing_transitions.clear()
	if is_instance_valid(transition_copy): transition_copy.hide()
	super.cancel_transition()
	clear_transition_pictures()
	restore_transition_targets()
	clear_window_preview()
	clear_transition_views()
	for actor in leaving_actors:
		if is_instance_valid(actor):
			actor.hide()
			actor.queue_free()
	leaving_actors.clear()
	if is_instance_valid(ui):
		stage_view.cancel_motion(stage_root)
		if fade_view is StageFade: fade_view.cancel_fade()
		fade_view.color = Color.BLACK

func clear_transition_views() -> void:
	for view in transition_views:
		if is_instance_valid(view): view.queue_free()
	transition_views.clear()

func transition_view(copies: Array) -> SubViewport:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(design_size)
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	for copy in copies: viewport.add_child(copy)
	add_child(viewport)
	transition_views.append(viewport)
	return viewport

func transition_targets(target: String) -> Dictionary:
	var selected := {}
	if target == "stage": return {"stage": stage_root}
	if target == "layer:master" and is_instance_valid(stage_view.world.surface):
		selected["world3d"] = stage_view.world.surface
	if target == "environment":
		if is_instance_valid(environment_node): selected["environment"] = environment_node
		return selected
	if rendered_stage.is_empty(): return selected
	for tag in vm.StageState.ordered(rendered_stage, vm.image_layers):
		var node: Control = background_node if tag == rendered_stage.get("background_tag", "") else actors.get(tag)
		if not is_instance_valid(node): continue
		if target == "characters" and node != background_node or target == "actor:" + str(tag) or target == "layer:" + str(rendered_stage.get("layers", {}).get(tag, "master")): selected[tag] = StageView.StagePlane.root_for(node)
	return selected

func transition_slots(target: String) -> Dictionary:
	var selected := transition_targets(target)
	var nodes := selected.values()
	var slots := {}
	for tag in selected:
		var node: Control = selected[tag]
		if not node.visible: continue
		var parent := node.get_parent()
		var above := parent.get_children().slice(node.get_index() + 1).filter(func(sibling): return sibling not in nodes)
		slots[tag] = {"node": node, "parent": parent, "above": above}
	return slots

func transition_slot_group(groups: Dictionary, slot: Dictionary, incoming_nodes: Array, replacements := {}) -> Dictionary:
	var parent: Node = slot.parent
	if not is_instance_valid(parent) or parent.is_queued_for_deletion(): parent = sprite_layer
	for sibling in slot.above:
		if not is_instance_valid(sibling): continue
		var anchor: Node = replacements.get(sibling, sibling)
		if is_instance_valid(anchor) and anchor.get_parent() == parent and anchor not in incoming_nodes:
			return groups.get_or_add(anchor, {"parent": parent, "anchor": anchor, "copies": [], "incoming": []})
	return groups.get_or_add(parent, {"parent": parent, "anchor": null, "copies": [], "incoming": []})

func clear_transition_pictures() -> void:
	for picture in transition_pictures:
		if is_instance_valid(picture):
			picture.get_parent().remove_child(picture)
			picture.queue_free()
	transition_pictures.clear()

func restore_transition_targets() -> void:
	for node in transition_hidden:
		if is_instance_valid(node) and not node.visible: node.show()
	transition_hidden.clear()

func run_target_transition(step: Dictionary, token: int) -> void:
	sync_visual_filters(step.stage)
	var outgoing := capture_transition_slots(step.target, step.spec)
	var old_background := background_node
	var old_actors := actors.duplicate()
	draw_stage(step.stage)
	var views := transition_groups(step.target, outgoing, old_background, old_actors)
	await blend_views(step.spec, views, token, true)
	if token == epoch: restore_transition_targets()

func capture_transition_slots(target: String, spec: Dictionary) -> Dictionary:
	var outgoing := transition_slots(target)
	for slot in outgoing.values():
		slot["copy"] = presentation_copy(slot.node)
		if target == "stage" and TransitionTrack.needs_actors(spec):
			TransitionTrack.capture_actors(self, slot.node, slot.copy)
	return outgoing

func transition_groups(target: String, outgoing: Dictionary, old_background: Control, old_actors: Dictionary) -> Array:
	var incoming := transition_slots(target)
	var incoming_nodes := incoming.values().map(func(slot): return slot.node)
	var groups := {}
	var replacements := {}
	if is_instance_valid(old_background) and old_background != background_node: replacements[StageView.StagePlane.root_for(old_background)] = StageView.StagePlane.root_for(background_node)
	for tag in old_actors:
		if actors.has(tag) and old_actors[tag] != actors[tag]: replacements[StageView.StagePlane.root_for(old_actors[tag])] = StageView.StagePlane.root_for(actors[tag])
	# Keep each uninterrupted run of targets relative to its live foreground.
	for slot in outgoing.values():
		var group := transition_slot_group(groups, slot, incoming_nodes, replacements)
		group.copies.append(slot.copy)
	for slot in incoming.values():
		var group := transition_slot_group(groups, slot, incoming_nodes)
		group.incoming.append(slot.node)
		transition_hidden.append(slot.node)
		slot.node.hide()
	for group in groups.values(): group["old"] = transition_view(group.copies)
	return groups.values()

# Keep the outgoing displayables and the exact sample time. The next
# interaction can change the destination, even in the middle of a fade.
func resume_layer_transitions(queued: Dictionary, retained: Array[SubViewport]) -> void:
	for layer in layer_transitions:
		var running: Dictionary = layer_transitions[layer]
		if queued.has(layer) or not (prefs.transitions or running.always): continue
		var frames := []
		for view in running.views:
			var picture: TextureRect = view.picture
			var parent := picture.get_parent()
			var above := parent.get_children().slice(picture.get_index() + 1).filter(func(node): return node not in transition_pictures)
			frames.append({"parent": parent, "above": above, "old": view.old})
			transition_views.erase(view.old)
			retained.append(view.old)
		queued[layer] = {"spec": ongoing_transitions[layer], "always": running.always,
			"priority": 0, "frames": frames, "offset": running.views.front().track.playhead}

func retained_slots(frames: Array) -> Dictionary:
	var slots := {}
	for frame in frames:
		for copy in frame.old.get_children():
			frame.old.remove_child(copy)
			slots[copy] = {"copy": copy, "parent": frame.parent, "above": frame.above}
	return slots

# Unlike a blocking "with", these effects run while the new wait accepts input.
# Capture every old layer before drawing the new stage exactly once.
func draw_queued_transitions(requests: Dictionary, token: int) -> void:
	sync_visual_filters(vm.stage)
	var layers := requests.keys()
	if layers.has(null):
		layers.erase(null)
		layers.append(null) # Composite the layer surfaces into the whole stage last.
	var outgoing := {}
	for layer in layers:
		var target := "stage" if layer == null else "layer:" + str(layer)
		if requests[layer].has("frames"): outgoing[layer] = retained_slots(requests[layer].frames)
		else: outgoing[layer] = capture_transition_slots(target, requests[layer].spec)
	clear_retained_frames()
	var old_background := background_node
	var old_actors := actors.duplicate()
	draw_stage(vm.stage)
	var groups := {}
	for layer in layers:
		var target := "stage" if layer == null else "layer:" + str(layer)
		groups[layer] = transition_groups(target, outgoing[layer], old_background, old_actors)
	tween = create_tween().set_parallel()
	for layer in layers:
		var spec: Dictionary = requests[layer].spec
		var offset: float = requests[layer].get("offset", 0.0)
		var duration := 0.0
		for view in groups[layer]:
			var copies := []
			for node in view.incoming:
				var copy: Control = presentation_copy(node)
				if node == stage_root:
					if TransitionTrack.needs_actors(spec): TransitionTrack.capture_actors(self, node, copy)
					for key in layers:
						if key != null:
							for item in groups[key]: item.track.bind_composite(stage_root, copy)
				copy.show()
				copies.append(copy)
			var surface := TextureRect.new()
			surface.size = design_size
			surface.mouse_filter = Control.MOUSE_FILTER_IGNORE
			view.parent.add_child(surface)
			if is_instance_valid(view.anchor): view.parent.move_child(surface, view.anchor.get_index())
			transition_pictures.append(surface)
			view["picture"] = surface
			var track := TransitionTrack.new(self, surface)
			view["track"] = track
			if not track.build(spec, view.old, transition_view(copies)):
				if token == epoch: cancel_transition()
				return
			track.seek(offset)
			var remaining := maxf(0.0, track.duration - offset)
			duration = maxf(duration, remaining)
			tween.tween_method(track.seek, offset, track.duration, remaining)
		if duration > 0:
			ongoing_transitions[layer] = spec
			if layer != null:
				layer_transitions[layer] = {"views": groups[layer], "always": requests[layer].always}
			tween.tween_callback(finish_queued_layer.bind(layer, groups[layer], token)).set_delay(duration)
		else: finish_queued_layer(layer, groups[layer], token)
	if ongoing_transitions.is_empty():
		tween.kill()
		clear_transition_pictures()
		clear_transition_views()
		restore_transition_targets()
	else: tween.finished.connect(finish_queued_transitions.bind(token))

func finish_queued_layer(layer, views: Array, token: int) -> void:
	if token != epoch: return
	for view in views:
		view.picture.hide()
		for node in view.incoming:
			if is_instance_valid(node): node.show()
	layer_transitions.erase(layer)
	if ongoing_transitions.erase(layer): refresh_screens()

func finish_queued_transitions(token: int) -> void:
	if token != epoch: return
	clear_transition_pictures()
	clear_transition_views()
	restore_transition_targets()

func show_nvl(page: Array) -> void:
	var lines := []
	for entry in page:
		var character: Dictionary = dialogue_character(entry)
		var record := history_record(entry)
		var name := button_caption(record.who, vm.variables, null, false)
		var prefix: String = "[color=" + str(character.get("color", "#ffffff")) + "]" + name + "[/color]  " if not name.is_empty() else ""
		lines.append(prefix + format_text(record.what, vm.variables, false))
	nvl_text.text = "\n\n".join(lines)
	nvl_text.visible_characters = -1
	nvl_text.show()
	nvl_background.show()

func show_window_snapshot(state: Dictionary) -> void:
	clear_window_preview()
	dialogue.hide()
	nvl_text.hide()
	nvl_background.hide()
	var source := source_window_view(state, ui)
	if source != null:
		window_preview = source
		return
	match state.get("mode", "none"):
		"nvl": show_nvl(state.get("nvl", []))
		"adv":
			var entry: Dictionary = state.get("caption", {})
			var character: Dictionary = dialogue_character(entry)
			var record := history_record(entry)
			apply_character(character)
			if not character.is_empty(): speaker.text = button_caption(record.who, vm.variables, speaker, false)
			dialogue_text.text = format_text(record.what, vm.variables, false, dialogue_text)
			dialogue_text.visible_characters = -1
			dialogue.show()

func window_view(state: Dictionary) -> SubViewport:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(design_size)
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var frame := Control.new()
	frame.size = design_size
	# The transition viewport is outside the UI's theme hierarchy.
	frame.theme = ui.theme
	viewport.add_child(frame)
	add_child(viewport)
	if source_window_view(state, frame) == null:
		show_window_snapshot(state)
		for control in [dialogue, nvl_background, nvl_text]:
			if control.visible: frame.add_child(presentation_copy(control))
	transition_views.append(viewport)
	return viewport

func clear_window_preview() -> void:
	if is_instance_valid(window_preview):
		window_preview.hide()
		window_preview.queue_free()
	window_preview = null

func source_window_view(state: Dictionary, parent: Node) -> Control:
	var windows: Dictionary = system_screens.window_states(state)
	if windows.is_empty(): return null
	var holder := Control.new()
	holder.size = design_size
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(holder)
	if fade_view.get_parent() == parent: parent.move_child(holder, fade_view.get_index())
	var plan := reading_plan
	var auto_read := reading_auto
	for name in windows:
		var data: Dictionary = vm.interaction_state.get("system_screens", {}).get(name, {"locals": {}}).duplicate(true)
		data.locals.merge(windows[name].locals, true)
		data.merge({"widget_properties": windows[name].widget_properties, "current_text_id": "", "preview": true}, true)
		var view := create_screen_view(name)
		if view == null: continue
		holder.add_child(view)
		view.setup(self, name, data)
	reading_plan = plan
	reading_auto = auto_read
	return holder

func run_window_transition(step: Dictionary, token: int) -> void:
	draw_stage(step.stage)
	hide_dialogue_views()
	var kind: String = str(step.spec.args[0]) if step.spec.constructor == "BuiltinTransition" else step.spec.constructor
	if kind in ["fade", "Fade"]:
		show_window_snapshot(step.before)
		await run_fade(step.spec, kind, token, show_window_snapshot.bind(step.after))
		return
	var before := window_view(step.before)
	var after := window_view(step.after)
	show_window_snapshot({})
	await blend_views(step.spec, [{"old": before, "new": after, "parent": ui, "anchor": quick}], token)
	if token == epoch: show_window_snapshot(step.after)

func run_fade(spec: Dictionary, kind: String, token: int, swap: Callable) -> void:
	var times: Array = spec.args if kind == "Fade" else [0.5, 0.0, 0.5]
	fade_view.color = Color(str(spec.kwargs.get("color", "#000000")))
	fade_view.size = design_size
	fade_view.modulate.a = 0
	fade_view.show()
	if kind == "fade" and fade_view is StageFade and fade_view.play_fade(swap):
		while token == epoch and fade_view.timeline.is_playing(): await get_tree().process_frame
		if token == epoch:
			fade_view.swap_content()
			fade_view.hide()
		return
	tween = create_tween()
	tween.tween_property(fade_view, "modulate:a", 1.0, float(times[0]))
	tween.tween_callback(swap)
	tween.tween_interval(maxf(float(times[1]), 0.001))
	tween.tween_property(fade_view, "modulate:a", 0.0, float(times[2]))
	while token == epoch and tween.is_valid(): await get_tree().process_frame
	if token == epoch: fade_view.hide()

# A partial transform changes only its own coordinates. Preserve the other
# coordinates, including anchors, from the live actor at the transition boundary.
func motion_endpoint(node: Control, base: Dictionary, item: Dictionary) -> Vector2:
	var placement = preload("res://addons/rendot/presentation/stage_placement.gd")
	var delta: Dictionary = placement.normalize_properties(transform_properties({"at": [item]}))
	if delta.has("error"):
		vm.abort(delta.error)
		return node.position
	var extent: Vector2 = placement.transformed_size(node.size, base)
	var result := node.position
	for axis in 2:
		var prefix := "x" if axis == 0 else "y"
		var anchor := prefix + "anchor"
		var offset := prefix + "offset"
		var pos := prefix + "pos"
		var previous := coordinate(base.get(anchor, 0), extent[axis])
		if delta.has(pos):
			result[axis] = coordinate(delta[pos], design_size[axis]) - previous + (extent[axis] - node.size[axis]) / 2 + float(base.get(offset, 0))
		if delta.has(anchor): result[axis] += previous - coordinate(delta[anchor], extent[axis])
		if delta.has(offset): result[axis] += float(delta[offset]) - float(base.get(offset, 0))
	return result

func run_transition(spec: Dictionary, state: Dictionary, token: int) -> void:
	sync_visual_filters(state)
	if spec.constructor == "Pause":
		draw_stage(state)
		tween = create_tween()
		tween.tween_interval(maxf(0.001, float(spec.args[0] if not spec.args.is_empty() else spec.kwargs.get("delay", 0))))
		await tween.finished
		return
	var kind: String = str(spec.args[0]) if spec.constructor == "BuiltinTransition" else spec.constructor
	var duration := float(spec.args[0]) if spec.constructor == "Dissolve" else 0.5
	if kind in ["fade", "Fade"]:
		await run_fade(spec, kind, token, draw_stage.bind(state))
		return
	if kind == "MoveTransition" or kind.begins_with("move") or kind.begins_with("ease") or kind.begins_with("zoom"):
		var custom := kind == "MoveTransition"
		var layers: Array = spec.kwargs.get("layers", ["master"]) if custom else []
		if custom: duration = float(spec.args[0] if not spec.args.is_empty() else spec.kwargs.delay)
		var positions := {}
		var outgoing_order: Array = [] if rendered_stage.is_empty() else vm.StageState.ordered(rendered_stage, vm.image_layers)
		var outgoing := {}
		var entering: Array = state.sprites.keys().filter(func(tag): return not actors.has(tag))
		for tag in outgoing_order:
			if not actors.has(tag): continue
			var layer: String = vm.StageState.layer(rendered_stage, tag)
			if custom and layer not in layers: continue
			var replaced: bool = state.sprites.has(tag)
			var keep_old: bool = custom and replaced and spec.kwargs.get("old", false) and vm.StageState.layer(state, tag) == layer
			if keep_old or not replaced and (kind.contains("out") or custom and spec.kwargs.get("leave") != null):
				var copy: Control = presentation_copy(StageView.StagePlane.root_for(actors[tag]))
				outgoing[tag] = {"copy": copy, "layer": layer, "keep_old": keep_old}
				if custom and not replaced:
					outgoing[tag].target = motion_endpoint(actors[tag], rendered_stage.get("live_properties", {}).get(tag, {}), spec.kwargs.leave)
				leaving_actors.append(copy)
		for tag in actors: positions[tag] = actors[tag].position
		draw_stage(state)
		for tag in outgoing:
			var copy: Control = outgoing[tag].copy
			var layer: String = outgoing[tag].layer
			var parent: Control = stage_view.layer_nodes.get("layer/" + layer, stage_view.layer_nodes.get("camera/" + layer, sprite_layer))
			parent.add_child(copy)
			for following in outgoing_order.slice(outgoing_order.find(tag) + 1):
				var anchor: Control = background_node if following == state.get("background_tag", "") else actors.get(following)
				if not is_instance_valid(anchor): continue
				var sibling: Node = FilterSurface.drawn(anchor)
				while sibling != null and sibling.get_parent() != parent: sibling = sibling.get_parent()
				if sibling != null:
					parent.move_child(copy, sibling.get_index())
					break
		tween = create_tween().set_parallel()
		if kind.begins_with("ease"): tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		for tag in actors:
			var node: Control = actors[tag]
			if custom and vm.StageState.layer(state, tag) not in layers: continue
			var destination := node.position
			if outgoing.has(tag) and outgoing[tag].keep_old:
				var current := FilterSurface.drawn(node)
				if current.visible:
					transition_hidden.append(current)
					current.hide()
				outgoing[tag].target = destination
				continue
			if kind in ["zoomin", "zoominout"] and tag in entering:
				var end_scale := node.scale
				node.scale = Vector2(0.01, 0.01)
				tween.tween_property(node, "scale", end_scale, duration)
			if positions.has(tag): node.position = positions[tag]
			elif custom and spec.kwargs.get("enter") != null:
				node.position = motion_endpoint(node, state.get("live_properties", {}).get(tag, {}), spec.kwargs.enter)
			elif kind.contains("in"):
				if kind.ends_with("left"): node.position.x = -node.size.x
				elif kind.ends_with("right"): node.position.x = design_size.x
				elif kind.ends_with("top"): node.position.y = -node.size.y
				elif kind.ends_with("bottom"): node.position.y = design_size.y
			var movement := tween.tween_property(node, "position", destination, duration)
			if custom:
				var curve = spec.kwargs.get("time_warp" if positions.has(tag) else "enter_time_warp")
				if curve != null: movement.set_custom_interpolator(ATL.warp.bind(curve))
		for entry in outgoing.values():
			var visual: Control = entry.copy
			if visual.has_meta("rendot_plane"): visual = visual.get_child(0)
			var node: Control = visual.source if visual is FilterSurface else visual
			if custom:
				var movement := tween.tween_property(node, "position", entry.target, duration)
				var curve = spec.kwargs.get("time_warp" if entry.keep_old else "leave_time_warp")
				if curve != null: movement.set_custom_interpolator(ATL.warp.bind(curve))
			elif kind in ["zoomout", "zoominout"]: tween.tween_property(node, "scale", Vector2(0.01, 0.01), duration)
			else:
				var target := node.position
				if kind.ends_with("left"): target.x = -node.size.x
				elif kind.ends_with("right"): target.x = design_size.x
				elif kind.ends_with("top"): target.y = -node.size.y
				elif kind.ends_with("bottom"): target.y = design_size.y
				tween.tween_property(node, "position", target, duration)
		tween.tween_interval(duration)
		await tween.finished
		if token == epoch:
			if custom: restore_transition_targets()
			for node in leaving_actors:
				if is_instance_valid(node): node.queue_free()
			leaving_actors.clear()
		return
	if kind in ["vpunch", "hpunch"]:
		draw_stage(state)
		await stage_view.play_impact(StringName(kind), stage_root)
		return
	if kind.begins_with("slide") or kind.begins_with("push"):
		transition_copy = presentation_copy(stage_root)
		var transition_parent := stage_root.get_parent() if is_instance_valid(stage_filter) else ui
		transition_parent.add_child(transition_copy)
		transition_parent.move_child(transition_copy, 1)
		draw_stage(state)
		var direction := Vector2(-design_size.x, 0) if kind.ends_with("left") else Vector2(design_size.x, 0)
		if kind.ends_with("up"): direction = Vector2(0, -design_size.y)
		elif kind.ends_with("down"): direction = Vector2(0, design_size.y)
		tween = create_tween().set_parallel()
		if kind.contains("away") or kind.begins_with("push"): tween.tween_property(transition_copy, "position", direction, duration)
		if not kind.contains("away"):
			transition_parent.move_child(transition_copy, 0)
			stage_root.position = -direction
			tween.tween_property(stage_root, "position", Vector2.ZERO, duration)
		await tween.finished
		if token == epoch and is_instance_valid(transition_copy): transition_copy.queue_free()
		transition_copy = null
		return
	# Transparent incoming actors must not leak behind the transition surface.
	await run_target_transition({"target": "stage", "spec": spec, "stage": state}, token)

func transition_mask(spec) -> Dictionary:
	if spec is String and native_stage_scene(spec).is_empty():
		var path := resolve_asset(spec)
		if not path.is_empty():
			var texture = cached_texture(path)
			if not texture is Texture2D: vm.abort("Transition mask requires an image texture: " + spec); return {}
			return {"texture": texture}
	var node := displayable(spec)
	if node == null: return {}
	var viewport := SubViewport.new()
	viewport.size = Vector2i(design_size)
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	node.position = Vector2.ZERO
	viewport.add_child(node)
	add_child(viewport)
	transition_views.append(viewport)
	return {"texture": viewport.get_texture(), "view": viewport, "node": node}

func swing_backdrop(value) -> Texture2D:
	var node := displayable(value, 0, &"backdrop")
	if node == null: return null
	return transition_view([node]).get_texture()

func transition_material(spec: Dictionary) -> Dictionary:
	var kind: String = str(spec.args[0]) if spec.constructor == "BuiltinTransition" else spec.constructor
	var duration := float(spec.args[0]) if spec.constructor == "Dissolve" else 0.5
	var material := ShaderMaterial.new()
	material.shader = preload("res://addons/rendot/presentation/transition.gdshader")
	var effect := 0
	var mask_node: Control
	const Geometry = preload("res://addons/rendot/runtime/transition_geometry.gd")
	if kind in Geometry.FIELDS or kind.begins_with("slide") or kind in Geometry.PUSH:
		effect = 8
		duration = Geometry.configure(material, spec)
	elif kind.begins_with("wipe"):
		effect = 1
		material.set_shader_parameter("direction", Vector2(-1, 0) if kind == "wipeleft" else Vector2(1, 0) if kind == "wiperight" else Vector2(0, -1) if kind == "wipeup" else Vector2(0, 1))
	elif kind in ["irisout", "irisin"]:
		effect = 2
		material.set_shader_parameter("reverse_mask", kind == "irisin")
	elif kind == "blinds": effect = 3
	elif kind == "squares": effect = 4
	elif kind in ["pixellate", "Pixellate"]:
		effect = 5
		duration = 1.0
		if kind == "Pixellate":
			duration = float(spec.args[0] if not spec.args.is_empty() else spec.kwargs.time)
			material.set_shader_parameter("pixel_steps", float(spec.args[1] if spec.args.size() > 1 else spec.kwargs.steps))
	elif kind in ["Swing", "swing"]:
		effect = 9
		duration = preload("res://addons/rendot/runtime/swing_transition.gd").configure(material, spec, design_size, swing_backdrop)
		if duration < 0.0: return {}
	elif kind == "ImageDissolve":
		effect = 6
		duration = float(spec.args[1])
		var mask := transition_mask(spec.args[0])
		if mask.is_empty(): return {}
		material.set_shader_parameter("mask_frame", mask.texture)
		material.set_shader_parameter("reverse_mask", spec.kwargs.get("reverse", false))
		material.set_shader_parameter("mask_ramp", float(spec.args[2]) if spec.args.size() > 2 else float(spec.kwargs.get("ramplen", 8)))
	elif kind == "AlphaDissolve":
		effect = 7
		duration = float(spec.args[1] if spec.args.size() > 1 else spec.kwargs.get("delay", 1.0))
		material.set_shader_parameter("reverse_mask", spec.kwargs.get("reverse", false))
		var mask_view := SubViewport.new()
		mask_view.size = Vector2i(design_size)
		mask_view.transparent_bg = true
		mask_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		mask_node = displayable(spec.args[0])
		if mask_node == null:
			mask_view.free()
			return {}
		mask_view.add_child(mask_node)
		add_child(mask_view)
		transition_views.append(mask_view)
		material.set_shader_parameter("mask_frame", mask_view.get_texture())
	elif kind not in ["dissolve", "Dissolve"]:
		vm.abort("No transition adapter: " + kind)
		return {}
	material.set_shader_parameter("effect", effect)
	return {"material": material, "duration": duration, "curve": spec.kwargs.get("time_warp"), "mask": mask_node if effect == 7 and mask_node.has_meta("atl") else null}

func sample_transition_mask(node: Control, time: float) -> void:
	var sampled: Dictionary = atl_sampler.sample(node.get_meta("atl"), time)
	node.position = Vector2.ZERO
	place(node, sampled.properties, design_size)

func blend_views(spec: Dictionary, views: Array, token: int, capture_incoming := false) -> void:
	var compound: bool = spec.constructor in TransitionTrack.Compound.PARAMETERS or TransitionTrack.Compound.kind(spec) in ["Swing", "swing"]
	var plan := transition_material({"constructor": "Dissolve", "args": [0.0], "kwargs": {}} if compound else spec)
	if plan.is_empty():
		if token == epoch: clear_transition_views()
		return
	var materials: Array[ShaderMaterial] = []
	for view in views:
		var picture := TextureRect.new()
		var blend := plan.material.duplicate() as ShaderMaterial
		picture.texture = view.old.get_texture()
		blend.set_shader_parameter("next_frame", picture.texture)
		picture.material = blend
		picture.size = design_size
		picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
		view.parent.add_child(picture)
		if is_instance_valid(view.anchor): view.parent.move_child(picture, view.anchor.get_index())
		transition_pictures.append(picture)
		view["picture"] = picture
		materials.append(blend)
	if capture_incoming:
		# Keep the outgoing frame visible while the incoming native world renders.
		if DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			if token != epoch: return
		for view in views:
			var copies := []
			for node in view.incoming:
				var copy: Control = presentation_copy(node)
				if compound and node == stage_root: TransitionTrack.capture_actors(self, node, copy)
				copy.show()
				copies.append(copy)
			view["new"] = transition_view(copies)
	if compound:
		var tracks := []
		for view in views:
			var track := TransitionTrack.new(self, view.picture)
			if not track.build(spec, view.old, view.new):
				if token == epoch:
					clear_transition_pictures()
					clear_transition_views()
				return
			track.seek(0.0)
			tracks.append(track)
		tween = create_tween().set_parallel()
		for track in tracks: tween.tween_method(track.seek, 0.0, track.duration, maxf(0.001, track.duration))
		if tracks.is_empty(): tween.tween_interval(0.001)
	else:
		for index in views.size():
			materials[index].set_shader_parameter("next_frame", views[index].new.get_texture())
		tween = create_tween().set_parallel()
		tween.tween_method(func(amount: float):
			for blend in materials: blend.set_shader_parameter("progress", ATL.warp(amount, plan.curve)), 0.0, 1.0, plan.duration)
		if plan.mask != null: tween.tween_method(func(time: float): sample_transition_mask(plan.mask, time), 0.0, plan.duration, plan.duration)
	while token == epoch and tween.is_valid(): await get_tree().process_frame
	if token != epoch: return
	clear_transition_pictures()
	clear_transition_views()

func show_caption(wait: Dictionary) -> void:
	var character := dialogue_character(wait)
	var entry: Dictionary = vm.caption if wait.get("op") == "menu" and not wait.get("text", "").is_empty() and not vm.caption.get("interact", true) else wait
	var record := history_record(entry, wait.get("op") == "say")
	if not character.is_empty():
		speaker.text = button_caption(record.who, vm.variables, speaker, false)
	apply_character(character)
	var options := TextReveal.character_options(character.get("properties", {}))
	var issue := TextReveal.problem(options)
	if not issue.is_empty(): vm.abort(issue); return
	text_base_cps = TextReveal.speed(options, prefs.text_speed)
	dialogue_text.text = format_text(record.what, vm.variables, false, dialogue_text)
	if wait.get("op") == "say":
		reading.configure_dialogue(reading_plan, reading_auto, options, prefs.text_speed)
		multiple_auto_characters = 0
		for row: Dictionary in wait.get("multiple_lines", []):
			var plain: String = ProgramRunner.TextTags.apply("text.filter_tags", [history_record(row).what, []], {})
			multiple_auto_characters += maxi(1, plain.length())

func interaction_token(wait: Dictionary) -> String:
	return str(wait.get("op", "")) + ":" + str(wait.get("token", wait.get("id", "")))

func clear_story_wait() -> void:
	if is_instance_valid(story_wait_host): story_wait_host.clear()

func mount_story_wait(scene: PackedScene, wait: Dictionary, payload: Dictionary, state: Dictionary) -> void:
	var request := StoryWaitHost.Request.new()
	request.scene = scene
	request.token = interaction_token(wait)
	request.payload = payload
	request.state = state
	if wait.op in ["interaction", "say", "menu"] and not state.is_empty():
		request.version = int(state.get("version", 0))
		request.state = state.get("data", {})
	if wait.op in ["video", "say", "menu"]: request.view_size = design_size
	var problem := story_wait_host.mount(request)
	if not problem.is_empty(): vm.abort(problem)

func finish_story_wait(token: String, result: Variant, cancelled: bool) -> void:
	if splash_active and token == "splashscreen" and intro_label == token:
		if cancelled: vm.abort("Splash Scene requires a finite animation.")
		else: complete_intro.call_deferred(token)
		return
	if interaction_token(vm.waiting) != token or not vm.running: return
	match vm.waiting.op:
		"say":
			if not cancelled: advance_story(true)
		"menu":
			if not cancelled and result is int and not has_modal_screen(system_screens.choice_route()): super.choose(result)
		"interaction": vm.complete_interaction(vm.waiting.token, result, cancelled)
		"video": vm.submit(cancelled)
		"pause":
			sync_clock()
			if vm.waiting.get("native_call", false): vm.submit(false)
			else: vm.advance()

func pause_wait_active() -> bool:
	return (
		vm.running and not main_menu and not busy and menu_name.is_empty() and menu_screen_return.is_empty()
		and not modal.visible and not hidden_ui and not menu_transition.active and not confirmation.active()
		and not is_instance_valid(gamepad.overlay) and not is_instance_valid(gallery_overlay)
		and not (is_instance_valid(director_panel) and director_panel.visible)
		and (vm.waiting.get("op") == "pause" and vm.waiting.get("modal", true) == false or not has_modal_screen()) and (not embedded or is_visible_in_tree())
	)

func show_wait(wait: Dictionary) -> void:
	if not is_instance_valid(input_panel): return
	dialogue_indicator.configure(vm.dialogue_prompts(wait, dialogue_character(wait)) if wait.get("op") == "say" else {})
	if not story_wait_host.tracks(interaction_token(wait)): clear_story_wait()
	clear_window_preview()
	screen_layer.visible = not main_menu and menu_name.is_empty() and not hidden_ui
	if is_instance_valid(director_panel) and not vm.variables.get("_director_enable", false): director_panel.hide()
	input_panel.hide()
	nvl_text.hide()
	if is_instance_valid(nvl_background): nvl_background.hide()
	text_base_cps = float(prefs.text_speed)
	if wait.get("op") in ["say", "menu", "pause"]:
		super.show_wait(wait)
		var character: Dictionary = dialogue_character(wait)
		if (wait.get("op") == "say" and character.get("nvl", false)) or (wait.get("op") == "menu" and wait.get("nvl", character.get("nvl", false))):
			dialogue.hide()
			show_nvl(vm.nvl)
		if wait.get("op") == "pause":
			show_window_snapshot(vm.window_snapshot())
			if interaction_view == null and wait.seconds > 0.0:
				mount_story_wait(PauseScene, wait, {"seconds": wait.seconds}, vm.interaction_state)
		elif wait.get("op") == "menu" and wait.get("text", "").is_empty() and not wait.get("nvl", false): dialogue.hide()
	else:
		dialogue.hide()
		choices.hide()
		quick.show()
		match wait.get("op"):
			"checkpoint", "ui_interaction": show_window_snapshot(vm.window_snapshot())
			"cg_gallery":
				if not is_instance_valid(gallery_overlay):
					var source_id: String = wait.id
					open_gallery(CGGallery.slides(compiled.cg_gallery, wait.cg_id), func():
						if vm.waiting.get("op") == "cg_gallery" and vm.waiting.get("id") == source_id: vm.submit(null))
					gallery_overlay.set_meta("rendot_cg_wait", true)
			"interaction" when interaction_view == null:
				var packed: PackedScene = game_config.interaction_scenes.get(wait.interaction) if game_config else null
				if packed == null: vm.abort("No scene registered for interaction: " + str(wait.interaction)); return
				mount_story_wait(packed, wait, wait.payload, vm.interaction_state)
			"interaction":
				interaction_view.visible = screen_layer.visible and menu_screen_return.is_empty()
			"input":
				dialogue.show()
				dialogue_text.text = format_text(wait.text, vm.variables, true, dialogue_text)
				input_panel.show_input(self)
			"video" when interaction_view == null:
				quick.hide()
				var path := resolve_asset(wait.asset)
				if path.is_empty() or not ResourceLoader.exists(path):
					report_missing_media("cutscene", wait.asset)
					finish_story_wait.call_deferred(interaction_token(wait), null, true)
					return
				var stream := load(path) as VideoStream if ResourceLoader.exists(path, "VideoStream") else null
				if stream == null:
					vm.abort("Cannot play cutscene: " + str(wait.asset))
					return
				mount_story_wait(CutsceneScene, wait, {"stream": stream, "bus": mixer.bus_for_channel("movie"), "volume": mixer.volume_for_channel("movie")}, vm.interaction_state)
	if wait.get("op") == "say":
		reading.restore(vm.reading_state, reading_key())
		dialogue_text.visible_characters = int(reading.visible)
	if nvl_text.visible:
		nvl_prefix = maxi(0, nvl_text.get_total_character_count() - dialogue_text.get_total_character_count())
		nvl_text.visible_characters = nvl_prefix + int(reading.visible) if wait.get("op") == "say" else -1
		if wait.get("op") == "menu": choices.position.y = minf(480, nvl_text.position.y + nvl_text.get_content_height() + 18)
	quick.visible = quick.visible and vm.variables.get("quick_menu", true) and not overlays_suppressed()
	configure_text_links(dialogue_text)
	configure_text_links(nvl_text)
	var authored_wait := false
	if wait.get("op") in ["say", "menu"]:
		var expected := interaction_token(wait)
		story_wait_host.track(expected)
		authored_wait = show_authored_story_wait(wait)
		if not story_wait_host.tracks(expected): return
	if wait.has("choice_overlay"): show_choices(wait.choice_overlay)
	system_screens.prepare(wait, authored_wait)
	show_multiple_dialogue(wait, authored_wait)
	clear_window_preview()
	refresh_screens()
	if wait.get("op") == "say":
		reading.binding = false
		dialogue_text.visible_characters = int(reading.visible)
		if nvl_text.visible: nvl_text.visible_characters = nvl_prefix + int(reading.visible)
		system_screens.reading_changed()

func show_multiple_dialogue(wait: Dictionary, authored_wait: bool) -> void:
	if is_instance_valid(multiple_dialogue_view): multiple_dialogue_view.hide()
	if wait.get("op") != "say" or not wait.has("multiple_lines") or main_menu or hidden_ui or not menu_name.is_empty() or not menu_screen_return.is_empty(): return
	if authored_wait and game_config.story_wait_scenes.has("multiple_say"): return
	var rows := PackedStringArray()
	var reveal_plan := reading_plan
	var auto_advance := reading_auto
	var nvl_mode: bool = vm.window_state.mode == "nvl"
	for line: Dictionary in wait.multiple_lines:
		if nvl_mode and vm.nvl.any(func(entry): return entry.get("identifier") == line.identifier): continue
		var record := history_record(line)
		var caption_text: String = (record.who + ": " if not record.who.is_empty() else "") + record.what
		rows.append(format_text(caption_text, vm.variables, false))
	reading_plan = reveal_plan
	reading_auto = auto_advance
	if rows.is_empty(): return
	if not is_instance_valid(multiple_dialogue_view):
		multiple_dialogue_view = RichTextLabel.new()
		multiple_dialogue_view.name = "MultipleDialogue"
		multiple_dialogue_view.bbcode_enabled = true
		multiple_dialogue_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
		multiple_dialogue_view.scroll_active = false
		ui.add_child(multiple_dialogue_view)
		ui.move_child(multiple_dialogue_view, fade_view.get_index())
	var font_size := maxi(18, roundi(design_size.y * 0.032))
	multiple_dialogue_view.position = design_size * Vector2(0.075, 0.12)
	multiple_dialogue_view.size = design_size * Vector2(0.85, 0.50)
	multiple_dialogue_view.add_theme_font_size_override("normal_font_size", font_size)
	multiple_dialogue_view.add_theme_color_override("font_outline_color", Color.BLACK)
	multiple_dialogue_view.add_theme_constant_override("outline_size", maxi(4, roundi(font_size * 0.125)))
	multiple_dialogue_view.text = "\n\n".join(rows)
	multiple_dialogue_view.show()

func show_authored_story_wait(wait: Dictionary) -> bool:
	if game_config == null or wait.has("bubble"): return false
	var role := "choice" if wait.op == "menu" else "nvl" if dialogue_character(wait).get("nvl", false) else "say"
	if wait.has("multiple_lines") and game_config.story_wait_scenes.has("multiple_say"): role = "multiple_say"
	var scene: PackedScene = game_config.story_wait_scenes.get(role)
	if scene == null: return false
	dialogue.hide()
	choices.hide()
	nvl_text.hide()
	nvl_background.hide()
	if interaction_view == null:
		var lines := []
		if role == "multiple_say":
			for line: Dictionary in wait.multiple_lines: lines.append(history_record(line))
			lines.append(history_record(wait))
		elif role == "nvl" or wait.get("nvl", false):
			for entry in vm.nvl: lines.append(history_record(entry))
		elif not wait.get("text", "").is_empty():
			lines.append(history_record(vm.caption if wait.op == "menu" else wait))
		var options := []
		for index in wait.get("choices", []).size():
			var choice: Dictionary = wait.choices[index]
			options.append({"index": index, "text": button_caption(choice_source(wait, choice), vm.variables, null, true, false), "selectable": vm.choice_enabled(index), "chosen": vm.menu_choice_chosen(index)})
		mount_story_wait(scene, wait, {"role": role, "dialogue": lines, "choices": options}, vm.interaction_state.get("story_view", {}))
	if story_wait_host.matches(interaction_token(wait)):
		interaction_view.visible = not main_menu and not hidden_ui and menu_name.is_empty() and menu_screen_return.is_empty()
	return true

func overlays_suppressed() -> bool:
	return splash_active or busy or vm.waiting.get("op") in ["video", "transition", "cg_gallery"]

func overlay_screen_names() -> Array:
	var names: Array = vm.variables.get("config", {}).get("overlay_screens", []).duplicate()
	var quick_route: String = system_screens.route("quick_menu")
	if not quick_route.is_empty() and quick_route not in names: names.append(quick_route)
	return names

func hide_overlay_controls() -> void:
	quick.hide()
	if not is_instance_valid(screen_layer): return
	var names := overlay_screen_names()
	for view in screen_layer.get_children():
		if is_screen_view(view) and view.screen_name in names: view.hide()

func hide_dialogue_views() -> void:
	dialogue_indicator.clear()
	if is_instance_valid(multiple_dialogue_view): multiple_dialogue_view.hide()
	nvl_text.hide()
	nvl_background.hide()
	var names := [system_screens.route("say"), system_screens.route("bubble"), system_screens.route("nvl")]
	for view in screen_layer.get_children():
		if is_screen_view(view) and view.screen_name in names: view.hide()

func is_screen_view(view: Node) -> bool:
	return view is NativeScreen

func create_screen_view(screen_name: String, source := {}) -> Control:
	if source.is_empty() and game_config != null:
		source = game_config.screen_source(screen_name, game_config.gui_menu(vm.variables))
	if source.get("scene") != null:
		var original: PackedScene = source.scene
		var scene := localized_resource(original) as PackedScene
		if scene == null or not scene.can_instantiate():
			vm.abort("Cannot load registered native screen: " + screen_name)
			return null
		var instance: Node
		var path: NodePath = source.path
		if path.is_empty():
			instance = game_config.GuiScene.instantiate_view(scene)
		else:
			var modules: Dictionary = gui_module_cache.get_or_add(scene, {})
			if not modules.has(path): modules[path] = game_config.GuiScene.pack_module(scene, path)
			instance = game_config.GuiScene.instantiate_view(modules[path])
		if instance is NativeScreen:
			instance.set_meta("rendot_original_scene", original)
			instance.set_meta("rendot_active_scene", scene)
			if not path.is_empty(): instance.scene_file_path = scene.resource_path
			instance.set_meta("rendot_gui_module", path)
			return instance
		if instance != null: instance.free()
		vm.abort("Registered screen must inherit NativeScreen: " + screen_name)
		return null
	vm.abort("Missing native scene registration: " + screen_name)
	return null

func clear_screen_layer() -> void:
	title_screen_return.clear()
	if not is_instance_valid(screen_layer): return
	clear(screen_layer)

func refresh_screens() -> void:
	source_preferences.sync_context()
	var visible_screens: Dictionary = system_screens.states.duplicate()
	if main_menu or not menu_screen_return.is_empty(): visible_screens.clear()
	else:
		var overlays: Array = vm.variables.get("config", {}).get("overlay_screens", [])
		if not vm.contexts.is_empty() and "overlay" in vm.contexts.back().layers: overlays = []
		for name in overlays:
			if not compiled.screens.has(name):
				vm.abort("Missing configured overlay screen: " + str(name))
				return
			visible_screens[name] = vm.interaction_state.get_or_add("overlay_screens", {}).get_or_add(name, {"locals": {}})
	visible_screens.merge(vm.screens, true)
	if overlays_suppressed():
		for name in overlay_screen_names(): visible_screens.erase(name)
	var sources := {}
	if game_config != null:
		var catalog: Dictionary = game_config.screen_catalog()
		var menu_group: String = game_config.gui_menu(vm.variables)
		for name in visible_screens: sources[name] = game_config.screen_source(name, menu_group, catalog)
	var contexts := {}
	var retained := {}
	for old in screen_layer.get_children():
		if old.get_meta("rendot_retiring", false): continue
		if is_screen_view(old):
			if main_menu and title_screen_return.has(old.screen_name) and not visible_screens.has(old.screen_name):
				old.hide()
				continue
			var source: Dictionary = sources.get(old.screen_name, {})
			var same_module: bool = source.get("scene") == old.get_meta("rendot_original_scene", null) and source.get("path") == old.get_meta("rendot_gui_module", null)
			if visible_screens.has(old.screen_name) and same_module and not localized_scene_changed(old):
				retained[old.screen_name] = old
				continue
			if same_module: contexts[old.screen_name] = old.capture_context()
			if not visible_screens.has(old.screen_name):
				for action in old.hide_actions: call_deferred("screen_action", action, old.screen_name)
				if old.begin_hide(): continue
		screen_layer.remove_child(old)
		old.queue_free()
	system_screens.current_texts.clear()
	for name in visible_screens:
		var view: Control = retained.get(name)
		if view == null:
			view = create_screen_view(name, sources.get(name, {}))
			if view == null: continue
			screen_layer.add_child(view)
		view.visible = not (busy and vm.window_state.get("display") == "none" and name in [system_screens.route("say"), system_screens.route("bubble"), system_screens.route("nvl")])
		view.setup(self, name, visible_screens[name])
		if vm.inherited_context_screen(name):
			if not view.has_meta("rendot_context_process_mode"): view.set_meta("rendot_context_process_mode", view.process_mode)
			view.process_mode = Node.PROCESS_MODE_DISABLED
		elif view.has_meta("rendot_context_process_mode"):
			view.process_mode = view.get_meta("rendot_context_process_mode")
			view.remove_meta("rendot_context_process_mode")
		var context: Dictionary = contexts.get(name, visible_screens[name].get("view_state", {}))
		if not retained.has(name) and not context.is_empty(): view.call_deferred("restore_context", context)
	mounted_screens = visible_screens.duplicate()
	if screen_focus.previous_id != 0 or has_modal_screen(): screen_focus.schedule(self)
	system_screens.reading_changed()
	sync_audio()

func request_skip(fast: bool, ask: bool) -> void:
	if skipping:
		dispatch("Skip")
		return
	if not skip_sensitive() or not vm.running or confirmation.active() or modal.visible: return
	if ask:
		var message := "Are you sure you want to begin skipping?"
		if fast:
			message = "Are you sure you want to skip unseen dialogue to the next choice?" if prefs.skip_unseen else "Are you sure you want to skip to the next choice?"
		confirm(message, request_skip.bind(fast, false))
		return
	if fast and not fast_skip_target(vm.waiting): return
	skip_mode = "fast" if fast else "slow"
	if not menu_screen_return.is_empty() or not menu_name.is_empty():
		perform_screen_command({"constructor":"Return", "args":[], "kwargs":{}}, "")
	build_quick_menu()
	refresh_screens()

func dispatch(action: String) -> void:
	if action == "Main Menu":
		ProgramRunner.ExitActions.perform(self, "MainMenu", [], {})
		return
	if action == "Gallery" and compiled.has("cg_gallery"):
		screen_action({"constructor": "ShowMenu", "args": [CGGallery.MENU], "kwargs": {}}, "")
		return
	super.dispatch(action)
	if action in ["Auto", "Skip"] and is_instance_valid(screen_layer): refresh_screens()

func build_quick_menu() -> void:
	if system_screens.route("quick_menu").is_empty(): super.build_quick_menu()
	else: quick.hide()

func ordered_screens() -> Array:
	if not is_instance_valid(screen_layer) or not screen_layer.is_visible_in_tree(): return []
	var views := screen_layer.get_children().filter(func(view):
		return is_screen_view(view) and not vm.inherited_context_screen(view.screen_name) and not title_screen_return.has(view.screen_name) and not view.get_meta("rendot_retiring", false))
	views.sort_custom(func(a, b): return a.z_index > b.z_index if a.z_index != b.z_index else a.get_index() > b.get_index())
	return views

func has_modal_screen(except_screen := "") -> bool:
	if is_instance_valid(gamepad.overlay): return true
	if is_instance_valid(gallery_overlay): return true
	if not menu_screen_return.is_empty(): return true
	for view in ordered_screens():
		if view.is_modal and view.screen_name != except_screen: return true
	return false

func choose(index: int) -> void:
	if has_modal_screen(system_screens.choice_route() if not vm.active_menu().is_empty() else ""): return
	if vm.waiting.get("op") == "menu" and story_wait_host.tracks(interaction_token(vm.waiting)): story_wait_host.reply(index)
	else: super.choose(index)

func rollback() -> void:
	apply_rollback(1)

func request_screen_rollback(kind: String, args: Array, kwargs: Dictionary) -> void:
	var request := ProgramRunner.RollbackRequest.options(kind, args, kwargs)
	if request.has("error"): vm.abort(request.error); return
	if main_menu: return
	if not menu_name.is_empty() or not menu_screen_return.is_empty():
		if request.defer:
			deferred_menu_rollback = request
			return
		if ProgramRunner.RollbackRequest.destination(vm, request, false) < 0: return
		deferred_menu_rollback.clear()
		perform_screen_command({"constructor":"Return", "args":[], "kwargs":{}}, "")
	apply_screen_rollback(request)

func apply_screen_rollback(request: Dictionary) -> bool:
	if not vm.contexts.is_empty():
		vm.request_rollback(request)
		return false
	if ProgramRunner.RollbackRequest.destination(vm, request, false) < 0: return false
	auto_read = false
	skipping = false
	restore_audio = true
	return vm.request_rollback(request)

func resume_menu_rollback() -> bool:
	if deferred_menu_rollback.is_empty() or not menu_name.is_empty() or not menu_screen_return.is_empty(): return false
	var request := deferred_menu_rollback
	deferred_menu_rollback = {}
	return apply_screen_rollback(request)

func apply_rollback(steps: int, stop_at := Callable()) -> int:
	if main_menu or not menu_name.is_empty() or modal.visible or has_modal_screen(): return 0
	auto_read = false
	skipping = false
	restore_audio = true
	var moved: int = vm.rollback_steps(steps, stop_at)
	if moved == 0: restore_audio = false
	return moved

func flush_wheel_rollback() -> void:
	var steps := pending_wheel_rollback
	pending_wheel_rollback = 0
	if (embedded and not is_visible_in_tree()) or menu_transition.active: return
	var moved := apply_rollback(steps, wheel_rollback_boundary)
	if moved > 0 and vm.checkpoints.size() > 1: pending_wheel_rollback = steps - moved

func wheel_rollback_boundary(state: Dictionary) -> bool:
	# Check input ownership again after restoring an interaction or a different screen stack.
	if state.waiting.get("op") != "say" or state.screens.keys() != vm.screens.keys(): return true
	if state.get("window_state", {}).get("mode") != vm.window_state.get("mode"): return true
	return state.variables.get("config", {}).get("overlay_screens", []) != vm.variables.get("config", {}).get("overlay_screens", [])

static func is_wheel_rollback(event: InputEvent) -> bool:
	return event is InputEventMouseButton and event.button_index >= MOUSE_BUTTON_WHEEL_UP and event.button_index <= MOUSE_BUTTON_WHEEL_RIGHT and event.is_action("vn_rollback")

func rollforward() -> void:
	if vm.contexts.is_empty() and not has_modal_screen(): super.rollforward()

func screen_action(action, name: String, extra = null) -> void:
	if not pending_context.is_empty() or vm.inherited_context_screen(name): return
	var before: int = vm.failure_revision
	var previous_source = screen_services.action_source
	if extra is Control: screen_services.action_source = extra
	var changed := perform_screen_action(action, name, extra)
	screen_services.action_source = previous_source
	if vm.failure_revision != before: return
	if changed: refresh_screens()
	vm.publish_state_changes()
	flush_persistent()

func action_arguments(action: Dictionary, start: int) -> Array:
	var result := []
	var constant = preload("res://addons/rendot/language/expression_parser.gd")
	for item in action.args.slice(start): result.append([null, constant.constant(item)])
	for key in action.kwargs:
		if key not in ["transition", "_layer", "_zorder", "_tag", "_transient"]: result.append([key, constant.constant(action.kwargs[key])])
	return result

func perform_screen_action(action, name: String, _extra = null) -> bool:
	return preload("res://addons/rendot/runtime/screen_actions.gd").dispatch(self, action, name)

func perform_screen_command(action: Dictionary, name: String) -> bool:
	var args: Array = action.args
	if action.constructor == "Return" and is_instance_valid(gallery_overlay) and gallery_overlay.owns_screen(name):
		gallery_overlay.return_action(args[0] if not args.is_empty() else null)
		return false
	var voice = preload("res://addons/rendot/runtime/dialogue_voice.gd")
	match action.constructor:
		"QuickSave":
			var message = action.kwargs.get("message", args[0] if not args.is_empty() else "Quick save complete.")
			save_rotating("quick", message != null, true, str(message))
			return true
		"QuickLoad":
			if automatic_slot_count("quick") <= 0: return false
			file_actions.perform({"constructor": "FileLoad", "args": [1], "kwargs": {"page": "quick", "confirm": action.kwargs.get("confirm", args[0] if not args.is_empty() else true)}})
			return false
		"InvertSelected": return perform_screen_action(args[0], name)
		"Scroll":
			preload("res://addons/rendot/presentation/native_ui/scroll.gd").perform(self, action, name)
			return false
		"CaptureFocus", "ToggleFocus", "ClearFocus":
			return screen_services.capture(action.constructor, args[0] if not args.is_empty() else action.kwargs.get("name", "default"))
		"NativeMusicRoom": return ProgramRunner.MusicRoom.perform(self, args, name)
		"ChangeResourcePathTranslation":
			var source = args[0] if not args.is_empty() else action.kwargs.get("path")
			var destination = args[1] if args.size() > 1 else action.kwargs.get("translation")
			if not source is String or destination != null and not destination is String: return false
			var mappings: Dictionary = prefs.resource_path_translations.duplicate()
			if mappings.get(source) == destination: return false
			if destination == null: mappings.erase(source)
			else: mappings[source] = destination
			prefs.resource_path_translations = mappings
			apply_language()
			save_profile()
			source_preferences.sync_context()
			return true
		"Language":
			var language := "" if args[0] == null else str(args[0])
			if not language_available(language): return false
			prefs.language = language
			apply_language()
			save_profile(true)
			source_preferences.sync_context()
			return true
		"Confirm":
			var actions = preload("res://addons/rendot/presentation/native_ui/action_state.gd")
			var view: Dictionary = vm.screens.get(name, system_screens.states.get(name, vm.interaction_state.get("overlay_screens", {}).get(name, {})))
			var owner_screen := preload("res://addons/rendot/presentation/native_ui/scroll.gd").action_screen(self, name)
			if not actions.sensitive(action, self, view, owner_screen): return false
			if not voice.argument(args, action.kwargs, 3, "confirm_selected", false) and actions.selected(args[1], self, view):
				return perform_screen_action(args[1], name)
			var no = voice.argument(args, action.kwargs, 2, "no")
			var target = voice.argument(args, action.kwargs, 4, "screen")
			var parameters: Dictionary = action.kwargs.duplicate()
			for key in ["no", "confirm_selected", "screen"]: parameters.erase(key)
			var source: Control = screen_services.action_source
			var respond := func(choice): screen_action(choice, name, source if is_instance_valid(source) and source.is_inside_tree() else null)
			var accept := respond.bind(args[1])
			var reject := respond.bind(no) if no != null else Callable()
			if target == null and parameters.is_empty(): confirm(str(args[0]), accept, reject)
			elif not confirmation.open(str(args[0]), accept, reject, str(target) if target != null else "", parameters):
				vm.abort("Missing confirmation screen.")
			return false
		"NativeConfirmation":
			confirmation.respond(int(args[0]), bool(args[1]))
			return false
		"UploadSync", "DownloadSync":
			optional_services.perform(action)
			return false
		"GamepadCalibrate":
			gamepad.open()
			return false
		"NativeGalleryAction":
			open_album(args[0], args[1])
			return false
		"NativeGalleryNavigation":
			if is_instance_valid(gallery_overlay): gallery_overlay.navigate(args[0], args[1])
			return false
		"Replay":
			replay.begin(action)
			return false
		"EndReplay":
			replay.finish(bool(action.kwargs.get("confirm", args[0] if not args.is_empty() else true)))
			return false
		"SetMixer", "SetMute", "ToggleMute", "PauseAudio", "Preference": return source_preferences.perform(action)
		"DisableAllInputValues":
			input_values.disable_all()
			return false
		"InputValueEnabled":
			input_values.perform(args[0], args[1])
			return false
		"InputValueToggle":
			for input in screen_layer.find_children("*", "LineEdit", true, false):
				if input.get_meta("rendot_value", {}) == args[0] and page not in ["auto", "quick"]:
					input.editable = not input.editable
					input.mouse_filter = Control.MOUSE_FILTER_STOP if input.editable else Control.MOUSE_FILTER_IGNORE
					if input.editable: input.grab_focus()
			return false
		"RenDotChoose":
			choose(int(args[0]))
			return false
		"If":
			var index := 1 if vm.expressions.truth(args[0]) else 2
			return perform_screen_action(args[index], name) if args.size() > index else false
		"Start":
			start_game(str(args[0]) if not args.is_empty() and args[0] != null else str(action.kwargs.get("label", "start")))
			return false
		"ShowMenu":
			var target := str(args[0]) if not args.is_empty() else "save"
			if compiled.screens.has(target):
				begin_menu_transition("enter_transition" if current_menu_screen().is_empty() else "intra_transition")
				settle_transition_for_menu()
				if not main_menu and menu_screen_return.is_empty():
					sync_clock()
					if not screenshot_pinned: last_game_image = capture_current_frame()
					menu_screen_return = {"screens": vm.screens}
					show_menu_layers(true)
					vm.screens = {}
					dialogue.hide()
					choices.hide()
					nvl_text.hide()
					nvl_background.hide()
					quick.hide()
					if is_instance_valid(interaction_view) and vm.waiting.get("op") in ["say", "menu", "interaction"]: interaction_view.hide()
				var title_route: String = game_config.screen_route("main_menu") if main_menu and game_config != null else ""
				var title_state: Dictionary = vm.screens.get(title_route, {})
				vm.show_screen(target, action_arguments(action, 1))
				if vm.error.is_empty() and not title_route.is_empty():
					if target == title_route:
						if title_screen_return.has(title_route): vm.screens[title_route] = title_screen_return[title_route]
						title_screen_return.clear()
					elif not title_state.is_empty():
						title_screen_return[title_route] = title_state
						vm.screens.erase(title_route)
				main_menu_view.hide()
				screen_layer.show()
			else: open_menu(target)
		"MainMenu", "Quit":
			ProgramRunner.ExitActions.perform(self, action.constructor, args, action.kwargs)
			return false
		"RollForward":
			rollforward()
			return false
		"QueueEvent":
			var issue := story_input.value_error(action.constructor, args, action.kwargs)
			if not issue.is_empty(): vm.abort(issue); return false
			story_input.enqueue(action.constructor, args, action.kwargs)
			return false
		"RestartStatement", "Rollback":
			request_screen_rollback(action.constructor, args, action.kwargs)
			return false
		"RollbackToIdentifier":
			var steps = vm.identifier_checkpoints(args[0])
			if steps is int and steps > 0: request_screen_rollback("Rollback", [], {"checkpoints": steps})
			return false
		"Skip":
			var problem := preload("res://addons/rendot/language/call_contracts.gd").value_error("Skip", args, action.kwargs)
			if not problem.is_empty(): vm.abort(problem); return false
			request_skip(voice.argument(args, action.kwargs, 0, "fast", false), voice.argument(args, action.kwargs, 1, "confirm", false))
			return false
		"Return":
			if main_menu:
				begin_menu_transition("exit_transition")
				vm.screens.clear()
				build_main_menu()
				return true
			elif not menu_screen_return.is_empty():
				begin_menu_transition("exit_transition")
				vm.screens = menu_screen_return.screens
				menu_screen_return.clear()
				show_menu_layers(false)
				if resume_menu_rollback(): return false
				show_wait(vm.waiting)
				resume_transition_after_menu()
				return false
			elif not menu_name.is_empty(): close_menu()
			elif vm.waiting.get("op") in ["screen", "ui_interaction"]: vm.submit(args[0] if not args.is_empty() else action.get("kwargs", {}).get("value"))
			elif vm.waiting.has("menu_request") and name == system_screens.choice_route(): vm.submit(args[0] if not args.is_empty() else action.get("kwargs", {}).get("value"))
			else: vm.advance()
			return false
		"Hide": vm.screens.erase(str(args[0]))
		"Show", "ShowTransient", "ToggleScreen":
			var target := str(args[0])
			if action.constructor == "ToggleScreen" and vm.screens.has(target):
				vm.screens.erase(target)
				return true
			var first := 1 if action.constructor == "Show" or args.size() == 1 else 2
			vm.show_screen(target, action_arguments(action, first))
			if vm.screens.has(target) and (action.constructor == "ShowTransient" or action.kwargs.get("_transient", false)):
				vm.screens[target]["transient"] = true
		"Function":
			if args.is_empty() or not args[0] is Dictionary or not args[0].has("native_function"):
				vm.abort("Function requires an explicitly registered native callable.")
				return false
			var kwargs: Dictionary = action.kwargs.duplicate()
			kwargs.erase("_update_screens")
			if args[0].native_function == "story.rollback":
				request_screen_rollback("story.rollback", args.slice(1), kwargs)
				return false
			if args[0].native_function in ProgramRunner.NativeAPI.EXIT_COMMANDS:
				var response := exit_command(args[0].native_function, args.slice(1), kwargs)
				if not response.ok: vm.abort(response.error)
				return false
			if args[0].native_function == "story.call_replay":
				replay.begin({"constructor": "story.call_replay", "args": args.slice(1), "kwargs": kwargs})
				return false
			if args[0].native_function == "story.end_replay":
				replay.finish(false)
				return false
			if args[0].native_function == "story.call_in_new_context":
				if args.size() >= 2: schedule_context(args[1], args.slice(2), kwargs, name, true)
				return false
			var result: Dictionary = vm.call_adapter(args[0].native_function, args.slice(1), kwargs)
			if str(args[0].native_function) in voice.SERVICES or args[0].native_function == "audio.play_effect": sync_audio()
			if not result.get("handled", false): vm.abort("Native function was not handled: " + str(args[0].native_function))
			process_screen_events()
			return action.kwargs.get("_update_screens", true)
		"Play", "Queue", "Stop":
			vm.command_audio(action.constructor.to_lower(), str(args[0]), args[1] if args.size() > 1 else null, action.kwargs)
			sync_audio()
			return false
		"CopyToClipboard":
			if DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD): DisplayServer.clipboard_set(str(args[0]))
			return false
		"Notify":
			notice(translated(str(args[0])))
			return false
		"DismissNotice":
			if is_instance_valid(notice_timer): notice_timer.stop()
			hide_notice()
			return false
		"NullAction", "SelectedIf", "SensitiveIf": return false
		"CallInNewContext":
			if not args.is_empty(): schedule_context(args[0], args.slice(1), action.kwargs, name, false)
			return false
		"ContextActionResult":
			if vm.waiting.get("id", "") == args[1] and vm.waiting.get("op") in ["say", "screen", "menu"]:
				return perform_screen_action({"constructor": "Return", "args": [args[0]], "kwargs": {}}, name)
			return false
		"Jump", "Call":
			if action.constructor == "Call": vm.call_label(str(args[0]), name, args.slice(1), action.kwargs)
			elif args.size() == 1 and action.kwargs.is_empty(): vm.jump_to(str(args[0]), name)
			else: vm.abort("Jump takes one label name and no arguments.")
			return false
		"OpenURL":
			open_url(str(args[0]))
			return false
		_: vm.abort("No screen action adapter: " + action.constructor)
	return true

func set_character_voice_preference(tag: String, value, mute := false) -> void:
	var problem := preload("res://addons/rendot/runtime/dialogue_voice.gd").set_preference(vm.persistent, tag, value, mute)
	if not problem.is_empty(): vm.abort(problem); return
	apply_volume(); flush_persistent(); invalidate_ui()

func process_screen_events() -> void:
	var pending: Array = vm.events.duplicate()
	vm.events.clear()
	for event in pending:
		if event.has("action"): perform_screen_action(event.action, "")
		if event.get("refresh", false) and is_instance_valid(screen_layer): call_deferred("refresh_screens")

func on_autosaved() -> void:
	var action = vm.variables.config.get("autosave_callback")
	if action != null and vm.contexts.is_empty() and not replay.active(): screen_action(action, "")

func autosave_allowed() -> bool:
	return can_save_story() and vm.future.is_empty() and vm.variables.get("_autosave", true) and automatic_slot_count("auto") > 0 and not OS.get_cmdline_user_args().has("--qa")

func autosave_before_exit() -> void:
	if autosave_allowed() and not vm.waiting.is_empty() and vm.variables.config.get("autosave_on_quit", true):
		save_rotating("auto", false)

func request_quit() -> void:
	var action = vm.variables.get("config", {}).get("quit_action", ProgramRunner.ExitActions.DEFAULT_QUIT)
	# The host already owns confirmation when closing an embedded story.
	if action == null or embedded and action is Dictionary and action == ProgramRunner.ExitActions.DEFAULT_QUIT:
		exit_game()
	else:
		screen_action(action, "")

func exit_command(command: String, args: Array, kwargs: Dictionary) -> Dictionary:
	var issue := preload("res://addons/rendot/language/call_contracts.gd").value_error(command, args, kwargs)
	if not issue.is_empty(): return {"ok": false, "error": issue}
	var save = args[2] if args.size() > 2 else kwargs.get("save", false)
	if save and not save_exit_slot(): return {"ok": false, "error": "Could not write the exit slot."}
	if command == "story.quit":
		var status = args[1] if args.size() > 1 else kwargs.get("status", 0)
		var relaunch = args[0] if not args.is_empty() else kwargs.get("relaunch", false)
		begin_quit(status, relaunch)
	else:
		var transition = args[0] if not args.is_empty() else kwargs.get("transition", false)
		while vm.cancel_context(): pass
		return_to_title("end_game_transition", transition, true)
	return {"ok": true}

func save_exit_slot() -> bool:
	var slot = vm.variables.get("_quit_slot")
	if slot != null and not main_menu and vm.running and not replay.active() and vm.contexts.is_empty():
		if not Storage.valid_slot(slot) or not save_slot(slot, false):
			notice("Could not save before leaving the game.")
			return false
	return true

func commit_main_menu(save: bool) -> void:
	if main_menu or save and not save_exit_slot(): return
	autosave_before_exit()
	return_to_title("game_main_transition", false, true)

func exit_game() -> void:
	if not save_exit_slot(): return
	autosave_before_exit()
	begin_quit(0, false)

func begin_quit(status: int, relaunch: bool) -> void:
	if vm.program.has("labels") and vm.label_address("quit") >= 0 and not vm.contexts.any(func(frame): return frame.request.get("quit", false)):
		if call_in_new_context("quit", [], {}, finish_quit.bind(status, relaunch)):
			pending_context.quit = true
			return
	finish_quit({}, status, relaunch)

func finish_quit(outcome: Dictionary, status: int, relaunch: bool) -> void:
	if outcome.get("status", "completed") != "completed": return
	var problem := write_persistent(vm.persistent)
	if problem.is_empty(): problem = vm.profiles.save_on_quit()
	if not problem.is_empty():
		confirm(problem + "\nQuit without saving progress?", complete_quit.bind(status, relaunch))
		return
	complete_quit(status, relaunch)

func complete_quit(status: int, relaunch: bool) -> void:
	if embedded:
		super.exit_game()
		return
	save_profile()
	if relaunch and not OS.has_feature("editor"): OS.set_restart_on_exit(true)
	get_tree().quit(status)

func can_save_story() -> bool:
	return debug_launch_error.is_empty() and super.can_save_story() and vm.contexts.is_empty() and pending_context.is_empty() and not confirmation.active() and not replay.active() and intro_label.is_empty()

func refresh_slot_views() -> void:
	super.refresh_slot_views()
	if is_inside_tree(): ui_invalidated.emit([])

func load_slot(slot: String) -> bool:
	return debug_launch_error.is_empty() and vm.contexts.is_empty() and pending_context.is_empty() and not replay.active() and super.load_slot(slot)

func write_story_slot(slot: String, feedback: bool, rotation_count: int, background := false, message := "Saved.", metadata := {}) -> bool:
	if menu_screen_return.is_empty() or not can_save_story(): return super.write_story_slot(slot, feedback, rotation_count, background, message, metadata)
	var menu_screens: Dictionary = vm.screens
	var previous_menu := menu_name
	vm.screens = menu_screen_return.screens
	menu_name = "save"
	var saved := super.write_story_slot(slot, feedback, rotation_count, background, message, metadata)
	vm.screens = menu_screens
	menu_name = previous_menu
	return saved

func apply_slot(data: Dictionary) -> void:
	deferred_menu_rollback.clear()
	story_input.reset()
	screen_services.reset_focus()
	begin_menu_transition("after_load_transition")
	menu_screen_return = {}
	super.apply_slot(data)
	intro_label = ""
	intro_store_ready = false
	splash_active = false

func current_menu_screen() -> String:
	if not menu_name.is_empty(): return menu_name
	var main_route: String = game_config.screen_route("main_menu") if game_config else ""
	for name in vm.screens:
		if name != main_route and vm.screen_definition(name).get("tag") == "menu": return name
	return ""

func confirm(message: String, action: Callable, reject := Callable()) -> void:
	if not confirmation.open(message, action, reject): super.confirm(message, action, reject)

func confirm_screen_action(message: String, action, screen_name: String = "") -> void:
	# Screen Controls can be rebuilt while the prompt is open. Bind the deferred
	# descriptor to the player instead of a callback owned by a temporary Control.
	var captured = action.duplicate(true) if action is Dictionary or action is Array else action
	confirm(message, screen_action.bind(captured, screen_name))

func localized_style_value(style: String, key: String):
	var value = preload("res://addons/rendot/language/translated_style.gd").resolve(language_styles[style][key], key, vm.variables)
	if value == null: vm.abort("Invalid translated style value: " + style + "." + key)
	return value

func style_properties(name: String, context: Dictionary, depth := 0) -> Dictionary:
	if compiled.has("native_initialization"):
		if depth > 15: return {}
		var parent := name.substr(name.find("_") + 1) if name.contains("_") else "default"
		var definition: Dictionary = vm.initialized_styles.get(name, {})
		if definition.get("parent") != null: parent = str(definition.parent)
		var result := style_properties(parent, context, depth + 1) if name != "default" else {}
		result.merge(definition.get("properties", {}), true)
		for key in language_styles.get(name, {}): result[key] = localized_style_value(name, key)
		return result
	if depth > 15 or not compiled.has("styles") or name == "default" and not compiled.styles.has(name): return {}
	var fallback := name.substr(name.find("_") + 1) if name.contains("_") else "default"
	if not compiled.styles.has(name): return style_properties(fallback, context, depth + 1)
	var definition: Dictionary = compiled.styles[name]
	var parent_name := str(definition.parent) if definition.parent != null else fallback
	var result := style_properties(parent_name, context, depth + 1) if name != "default" else {}
	for key in definition.properties:
		var value = vm.value(definition.properties[key], context)
		if key == "properties" and value is Dictionary: result.merge(value, true)
		else: result[key] = value
	return result

func select_condition(spec: Dictionary):
	if spec.args.is_empty() or spec.args.size() % 2 != 0:
		vm.abort(str(spec.constructor) + " requires condition/displayable pairs.")
		return null
	for index in range(0, spec.args.size(), 2):
		var condition = spec.args[index]
		if condition == null: return spec.args[index + 1]
		if spec.constructor == "ShowingSwitch":
			vm.expressions.error = ""
			condition = vm.stage_call("stage.showing_prefix", [condition], {"layer": spec.kwargs.get("layer", "master")}).value
			if not vm.expressions.error.is_empty(): vm.abort(vm.expressions.error); return null
		elif condition is String: condition = raw_value(condition)
		if not vm.error.is_empty(): return null
		if vm.expressions.truth(condition): return spec.args[index + 1]
	vm.abort(str(spec.constructor) + " has no matching condition. Add an explicit fallback if needed.")
	return null

func native_style(spec, props: Dictionary) -> StyleBox:
	for _depth in 20:
		if not spec is Dictionary or spec.get("constructor") not in ["ConditionSwitch", "ShowingSwitch"]: break
		spec = select_condition(spec)
	var result: StyleBox
	if spec == null: result = StyleBoxEmpty.new()
	elif spec is String and spec.begins_with("#"):
		result = StyleBoxFlat.new()
		result.bg_color = Color(spec)
	elif spec is Dictionary and spec.get("constructor") == "RoundRect":
		result = StyleBoxFlat.new()
		result.bg_color = Color(str(spec.args[0]))
		result.set_corner_radius_all(int(spec.kwargs.get("radius", 10)))
	else:
		var visual := displayable(spec)
		if visual is TextureRect or visual is NinePatchRect:
			result = StyleBoxTexture.new()
			result.texture = visual.texture
			if visual is NinePatchRect:
				for side in 4: result.set_texture_margin(side, visual.get_patch_margin(side))
		elif visual is ColorRect:
			result = StyleBoxFlat.new()
			result.bg_color = visual.color
		else: result = StyleBoxEmpty.new()
		if visual: visual.free()
	var padding = props.get("padding")
	if not padding is Array: padding = [props.get("xpadding", 0), props.get("ypadding", 0)]
	for side in 4:
		var amount = padding[side % padding.size()] if not padding.is_empty() else 0
		result.set_content_margin(side, float(amount) if amount != null else 0.0)
	return result

func styled_font(props: Dictionary, prefix: String, control: Control = null) -> Font:
	const Bitmap = preload("res://addons/rendot/presentation/bitmap_family.gd")
	var font := ui.get_theme_default_font()
	if props.has(prefix + "font"):
		var path := resolve_asset(str(props[prefix + "font"]))
		if not path.is_empty(): font = load(path) as Font
	if control != null: Bitmap.bind(control, font as Bitmap, props, prefix)
	if font is Bitmap: return font.styled(props, prefix)
	if props.get(prefix + "bold", false) or props.get(prefix + "italic", false):
		var variant := FontVariation.new()
		variant.base_font = font
		if props.get(prefix + "bold", false): variant.variation_embolden = 0.8
		if props.get(prefix + "italic", false): variant.variation_transform = Transform2D(Vector2(1, 0), Vector2(-0.2, 1), Vector2.ZERO)
		return variant
	return font

func text_style(label: RichTextLabel, props: Dictionary, prefix := "") -> void:
	preload("res://addons/rendot/presentation/accessibility_text.gd").apply(label, props.get(prefix + "alt"))
	label.add_theme_font_override("normal_font", styled_font(props, prefix, label))
	label.add_theme_font_size_override("normal_font_size", int(props.get(prefix + "size", 22)))
	label.add_theme_color_override("default_color", Color(str(props.get(prefix + "color", "#ffffff"))))
	label.add_theme_constant_override("outline_size", 0)
	label.add_theme_constant_override("shadow_offset_x", 0)
	label.add_theme_constant_override("shadow_offset_y", 0)
	label.add_theme_color_override("font_shadow_color", Color.TRANSPARENT)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	if props.has(prefix + "textalign") or props.has(prefix + "text_align"):
		var alignment := float(props.get(prefix + "textalign", props.get(prefix + "text_align", 0)))
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if alignment < 0.25 else HORIZONTAL_ALIGNMENT_RIGHT if alignment > 0.75 else HORIZONTAL_ALIGNMENT_CENTER
	if props.has(prefix + "outlines"):
		for outline in props[prefix + "outlines"]:
			if int(outline[2]) != 0 or int(outline[3]) != 0:
				label.add_theme_constant_override("shadow_offset_x", int(outline[2]))
				label.add_theme_constant_override("shadow_offset_y", int(outline[3]))
				label.add_theme_color_override("font_shadow_color", Color(str(outline[1])))
			else:
				label.add_theme_constant_override("outline_size", int(outline[0]))
				label.add_theme_color_override("font_outline_color", Color(str(outline[1])))

func apply_character(character: Dictionary) -> void:
	if character.is_empty():
		speaker.hide()
		if dialogue_text.has_meta("rendot_bitmap"): text_style(dialogue_text, {}, "what_")
		return
	var props: Dictionary = character.get("properties", {})
	text_style(dialogue_text, props, "what_")
	dialogue_text.position = dialogue_rect.position
	dialogue_text.size = dialogue_rect.size
	if props.has("what_xalign"): dialogue_text.position.x = float(props.what_xalign) * (design_size.x - dialogue_rect.size.x)
	var background = props.get("window_background", "gui/textbox.png")
	dialogue.get_node("Textbox").visible = background != null
	if background != null:
		var path := gui_texture_path(str(background))
		if not path.is_empty(): dialogue.get_node("Textbox").texture = cached_texture(path)
	speaker.visible = not character.name.is_empty()
	preload("res://addons/rendot/presentation/accessibility_text.gd").apply(speaker, props.get("who_alt"))
	speaker.add_theme_font_override("font", styled_font(props, "who_"))
	speaker.add_theme_font_size_override("font_size", int(props.get("who_size", 30)))
	speaker.add_theme_color_override("font_color", Color(character.color))

func interpolate(text: String, context: Dictionary, captures = null, part := "") -> String:
	if not text.contains("["): return text
	var scanner := preload("res://addons/rendot/language/text_substitution.gd").new()
	var result := scanner.render(text, context if not context.is_empty() else vm.variables, vm.expressions, compiled.expressions, translated, captures, part)
	if not scanner.error.is_empty(): vm.abort(scanner.error); return ""
	return result

const DialogueEffect = preload("res://addons/rendot/presentation/dialogue_text_effect.gd")

func format_text(text: String, context: Dictionary, substitute := true, control: Control = null, translate := true) -> String:
	var content := (interpolate(translated(text) if translate else text, context) if substitute else text).replace("%%", "%")
	if control is RichTextLabel and (content.contains("{shader=") or content.contains("{rt}") or content.contains("{art}") or content.contains("【") or content.contains("{done}")):
		if not control.has_meta("rendot_dialogue_effect"):
			var effect := DialogueEffect.new()
			effect.label = weakref(control)
			control.install_effect(effect)
			control.set_meta("rendot_dialogue_effect", effect)
		content = DialogueEffect.ruby_tags(content.replace("{{", "\u0004"))
	var parsed := preload("res://addons/rendot/language/text_alternatives.gd").split(content, control is RichTextLabel)
	preload("res://addons/rendot/presentation/accessibility_text.gd").store_tags(control, parsed)
	if parsed.has("error"): vm.abort(parsed.error); return ""
	var source: String = parsed.visible
	var output := ""
	var count := 0
	var cps := text_base_cps
	# Absolute inline speeds stay fixed. Relative tags follow the widget rate.
	var factor: Variant = 1.0
	var rates := []
	const InlineText = preload("res://addons/rendot/presentation/inline_text.gd")
	var spans := InlineText.new(control) if source.contains("{") else null
	var reserved := -1
	reading_plan = []
	reading_auto = false
	var token := TextDecorators.Syntax.tags if text_decorators != null else RegEx.create_from_string("\\{([^}]+)\\}")
	var decorator_stack := []
	var shader_stack := []
	if text_decorators != null and control is RichTextLabel: text_decorators.install(control, cps)
	var cursor := 0
	for found in token.search_all(source):
		var plain := source.substr(cursor, found.get_start() - cursor)
		output += InlineText.fragment(plain, reserved >= 0)
		count += plain.length()
		cursor = found.get_end()
		var tag: String = found.get_string(1)
		if text_decorators != null:
			var decorator := text_decorators.format_tag(tag, decorator_stack)
			if decorator.has("text"):
				output += decorator.text
				count += int(decorator.get("count", 0))
				continue
		var key := tag.get_slice("=", 0)
		var argument := tag.substr(key.length() + 1) if tag.contains("=") else ""
		if key.begins_with("#"): continue
		if tag == "done":
			reserved = count
			continue
		if reserved >= 0 and key in ["w", "p", "nw", "fast", "cps", "/cps"]:
			if key == "p": output += "\n\n"
			continue
		if key.is_empty() and argument.is_valid_identifier():
			var type := InlineText.STYLE_PREFIX + argument
			if ui != null and ui.theme != null and ui.theme.get_type_list().has(type):
				output += spans.style(ui.theme, type)
				continue
		elif key == "/" and not spans.styles.is_empty():
			output += spans.end_style()
			continue
		if key.begins_with("feature:") or key.begins_with("axis:"):
			var opening := spans.font_option(key, argument)
			if not opening.is_empty():
				output += opening
				continue
		if control is RichTextLabel:
			if key == "shader":
				var converted := DialogueEffect.motion_tag(argument)
				shader_stack.append(not converted.is_empty())
				if not converted.is_empty():
					output += converted
					continue
			elif key == "/shader" and not shader_stack.is_empty() and shader_stack.pop_back():
				output += "[/rendot_fx]"
				continue
			elif key == "rd_ruby" and argument.contains("."):
				var alternate := argument.get_slice(".", 2) == "1"
				var leading: int = DialogueEffect.ruby_settings(control, alternate).height
				output += "[font top_spacing=%d][rendot_fx ruby=%s top=%s alternate=%d]" % [leading, argument.get_slice(".", 0), argument.get_slice(".", 1), int(alternate)]
				continue
			elif key == "/rd_ruby":
				output += "[/rendot_fx][/font]"
				continue
		match key:
			"w", "p":
				reading_plan.append({"end": count, "wait": argument.to_float() if argument != "" else -1.0, "cps": cps, "factor": factor, "boundary": true})
				if key == "p":
					output += "\n\n"
					count += 2
			"image":
				var picture := movie_poster(argument)
				if picture != null and picture.resource_path.begins_with("res://") and not picture.resource_path.contains("["):
					var extent := preload("res://addons/rendot/presentation/stage_placement.gd").texture_size(picture)
					var path := picture.resource_path if reserved < 0 else "res://addons/rendot/presentation/spacer.svg"
					output += "[img width=%d height=%d]%s[/img]" % [int(extent.x), int(extent.y), path]
					count += 1
				else:
					output += InlineText.fragment(found.get_string(), reserved >= 0)
					count += found.get_string().length()
			"space", "vspace":
				var pixels := maxi(0, argument.to_int())
				if key == "vspace":
					output += "\n"
					count += 1
				output += "[img width=%d height=%d]res://addons/rendot/presentation/spacer.svg[/img]" % [pixels if key == "space" else 1, pixels if key == "vspace" else 1]
				count += 1
				if key == "vspace":
					output += "\n"
					count += 1
			"nw":
				if argument.is_valid_float() and argument.to_float() > 0:
					reading_plan.append({"end": count, "wait": argument.to_float(), "cps": cps, "factor": factor})
				reading_auto = true
			"fast":
				reading_auto = false
				reading_plan = [{"end": count, "wait": 0.0, "cps": 0.0, "boundary": true}]
			"cps", "/cps":
				reading_plan.append({"end": count, "wait": 0.0, "cps": cps, "factor": factor})
				if key == "/cps":
					var prior: Array = rates.pop_back() if not rates.is_empty() else [text_base_cps, 1.0]
					cps = prior[0]
					factor = prior[1]
				else:
					rates.append([cps, factor])
					if argument.begins_with("*"):
						var multiple := argument.substr(1).to_float()
						cps *= multiple
						if factor != null: factor *= multiple
					else:
						cps = argument.to_float()
						factor = null
			"b", "i", "u", "s", "/b", "/i", "/u", "/s", "plain", "/plain", "k", "/k", "color", "font", "a", "size", "alpha", "outlinecolor", "/color", "/font", "/a", "/size", "/alpha", "/outlinecolor", "/feature", "/axis":
				if key == "font": argument = resolve_asset(argument)
				output += spans.span(key, argument)
			_:
				var handled := false
				for extension in vm.extensions:
					var replacement: Dictionary = extension.format_text_tag(key, argument)
					if replacement.get("handled", false):
						var fragment := str(replacement.get("text", ""))
						output += fragment
						if replacement.has("count"):
							count += maxi(0, int(replacement.count))
						elif "[" in fragment:
							var label := RichTextLabel.new()
							label.parse_bbcode(fragment)
							count += label.get_total_character_count()
							label.free()
						else:
							count += fragment.length()
						handled = true
						break
				if not handled:
					# Preserve unimplemented tags visibly; parsing is not rendering coverage.
					output += InlineText.fragment(found.get_string(), reserved >= 0)
					count += found.get_string().length()
	var tail := source.substr(cursor)
	output += InlineText.fragment(tail, reserved >= 0)
	count += tail.length()
	if reserved >= 0: count = reserved
	reading_plan.append({"end": count, "wait": 0.0, "cps": cps, "factor": factor})
	return output.replace("\u0004", "{").replace("%%", "%")

func markup(text: String, control: Control = null) -> String:
	return format_text(text, vm.variables, true, control)

func configure_text_links(label: RichTextLabel) -> void:
	if text_decorators != null and not label is DecoratedLabel:
		text_decorators.install(label, text_base_cps)
	if not label.has_meta("rendot_text_effects"):
		label.set_meta("rendot_text_effects", true)
		for extension in vm.extensions:
			for effect in extension.text_effects(): label.install_effect(effect)
	# RichTextLabel handles link hits; other clicks must continue to the story.
	label.mouse_filter = Control.MOUSE_FILTER_PASS if label.text.contains("[url") else Control.MOUSE_FILTER_IGNORE
	if label.has_meta("rendot_links"): return
	label.set_meta("rendot_links", true)
	label.meta_clicked.connect(link_action.bind(label))
	var link_style := style_properties("hyperlink_text", vm.variables)
	label.set_meta("hover_underline", link_style.get("hover_underline", true))
	if link_style.has("hover_underline"): label.meta_underlined = false
	label.meta_hover_started.connect(func(_meta): label.set_meta("rendot_link_hover", true); label.meta_underlined = label.get_meta("hover_underline", true))
	label.meta_hover_ended.connect(func(_meta): label.set_meta("rendot_link_hover", false); label.meta_underlined = false)

func link_action(link, source: Control = null) -> void:
	get_viewport().set_input_as_handled()
	var target := str(link)
	if not target.contains(":"): target = str(vm.variables.get("config", {}).get("hyperlink_protocol", "call_in_new_context")) + ":" + target
	var protocol := target.get_slice(":", 0)
	var destination := target.substr(protocol.length() + 1)
	var owner := ""
	var ancestor: Node = source
	while is_instance_valid(ancestor):
		if ancestor.has_meta("rendot_screen"):
			owner = str(ancestor.get_meta("rendot_screen"))
			break
		ancestor = ancestor.get_parent()
	if protocol in ["jump", "call", "show", "showmenu"]:
		sync_clock()
		var action: String = {"jump": "Jump", "call": "Call", "show": "Show", "showmenu": "ShowMenu"}[protocol]
		screen_action({"constructor": action, "args": [destination], "kwargs": {}}, owner)
	elif protocol == "call_in_new_context":
		screen_action({"constructor": "CallInNewContext", "args": [destination], "kwargs": {}}, owner)
	else: open_url(target)

func open_url(target: String) -> void:
	var error := OS.shell_open(target)
	if error != OK: notice("Could not open URL: " + error_string(error))

func advance() -> void:
	advance_story(false)

func advance_story(from_wait: bool) -> void:
	if not pending_context.is_empty(): return
	if splash_active and intro_label == "splashscreen" and interaction_view is AnimationInteraction:
		if not modal.visible and not confirmation.active(): interaction_view.advance_to_marker()
		return
	if not hidden_ui and (busy or vm.waiting.get("op") == "pause") and not vm.variables.get("_dismiss_pause", true): return
	if busy and vm.waiting.get("op") == "transition" and menu_name.is_empty() and not modal.visible:
		# The next presentation takes over any unfinished layer tracks.
		if layer_transitions.is_empty():
			cancel_transition()
			draw_stage(vm.stage)
		else: ongoing_transitions.erase(null)
		transition_interrupted = true
		if vm.waiting.get("with_result", false): vm.submit(true)
		else: vm.advance()
		transition_interrupted = false
		return
	if main_menu or not menu_name.is_empty() or modal.visible: return
	if is_instance_valid(director_panel) and director_panel.visible: return
	if has_modal_screen(): return
	if busy or hidden_ui:
		super.advance()
		return
	if vm.waiting.get("op") == "video":
		if is_instance_valid(interaction_view): interaction_view.cancelled.emit()
		return
	if vm.waiting.get("op") == "interaction" and interaction_view is AnimationInteraction and interaction_view.advance_on_input:
		interaction_view.advance_to_marker()
		return
	if not busy and not hidden_ui and vm.waiting.get("op") == "say" and reading.advance():
		elapsed = 0
		dialogue_text.visible_characters = int(reading.visible)
		return
	var localized = dialogue_translation(vm.waiting)
	if vm.waiting.get("op") == "say" and not vm.waiting.has("multiple") and localized is Array and int(vm.waiting.get("translation_index", 0)) + 1 < localized.size():
		sync_clock()
		vm.advance_translation()
		return
	if not from_wait and vm.waiting.get("op") == "say" and story_wait_host.tracks(interaction_token(vm.waiting)): story_wait_host.reply(null)
	else: super.advance()

func key_bindings() -> Dictionary:
	return vm.variables.get("config", {}).get("keymap", {})

func holding_skip() -> bool:
	if not story_input.skip_down(key_bindings()):
		suppress_held_skip = false
		return false
	return not suppress_held_skip and skip_allowed()

func _input(event: InputEvent) -> void:
	if not event.is_pressed(): story_input.track_skip(event, key_bindings())
	if suppress_held_skip and not story_input.skip_down(key_bindings()): suppress_held_skip = false
	if embedded and not is_visible_in_tree(): return
	screen_focus.input(event)
	if pending_wheel_rollback > 0 and (event.is_pressed() or event is InputEventMouseButton) and not is_wheel_rollback(event):
		while pending_wheel_rollback > 0: flush_wheel_rollback()
	if gamepad.input(event):
		get_viewport().set_input_as_handled()
		return
	if is_instance_valid(gamepad.overlay): return
	if menu_transition.active:
		if embedded and (event is InputEventMouse or event is InputEventScreenTouch or event is InputEventScreenDrag):
			if not Rect2(Vector2.ZERO, design_size).has_point(ui.get_global_transform_with_canvas().affine_inverse() * event.position): return
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT or event is InputEventKey and event.pressed and event.keycode in [KEY_ESCAPE, KEY_SPACE, KEY_ENTER]: menu_transition.cancel()
		get_viewport().set_input_as_handled()
		return
	if is_instance_valid(gallery_overlay):
		if gallery_overlay.handle_key(event):
			get_viewport().set_input_as_handled()
		elif event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
			gallery_overlay.closed.call()
			get_viewport().set_input_as_handled()
		return
	screen_services.input(event)
	var focused := get_viewport().gui_get_focus_owner()
	if event is InputEventKey and focused is Control and focused.is_visible_in_tree() and (focused is LineEdit or focused is TextEdit): return
	if event is InputEventKey and event.pressed and event.keycode == KEY_D and vm.variables.get("_director_enable", false):
		director_panel.toggle()
		get_viewport().set_input_as_handled()
		return
	if is_instance_valid(director_panel) and director_panel.visible: return
	var bindings := key_bindings()
	if event.is_pressed(): story_input.track_skip(event, bindings)
	var mapped: InputEvent = story_input.map_action(event, bindings)
	if not route_screen_key(event, mapped) and mapped != null: super._input(mapped)

func route_screen_key(event: InputEvent, mapped: InputEvent) -> bool:
	if is_instance_valid(screen_layer) and screen_layer.visible and menu_name.is_empty() and not modal.visible:
		for view in ordered_screens():
			if confirmation.active() and view.screen_name != confirmation.screen: continue
			if view.handle_key(event) or view.is_modal: return true
	if mapped == null: return true
	if not menu_screen_return.is_empty() and not modal.visible and not confirmation.active() and mapped.is_action_pressed("vn_menu"):
		get_viewport().set_input_as_handled()
		screen_action({"constructor": "Return", "args": [], "kwargs": {}}, "")
		return true
	if is_instance_valid(input_panel) and input_panel.visible: return true
	if vm.variables.get("config", {}).get("fast_skipping", false) and InputMap.has_action("vn_fast_skip") and mapped.is_action_pressed("vn_fast_skip", false, true):
		request_skip(true, true)
		get_viewport().set_input_as_handled()
		return true
	return false

func _unhandled_input(event: InputEvent) -> void:
	if embedded and not is_visible_in_tree(): return
	if menu_transition.active: return
	if is_instance_valid(gallery_overlay):
		get_viewport().set_input_as_handled()
		return
	if not modal.visible and not confirmation.active() and story_input.command(self, event, key_bindings()):
		get_viewport().set_input_as_handled()
		return
	event = story_input.map_action(event, key_bindings())
	if event == null: return
	if replay.active() and event.is_action_pressed("vn_menu") and not modal.visible and menu_name.is_empty() and menu_screen_return.is_empty():
		var menu = vm.variables.get("_game_menu_screen", "preferences")
		if menu is String and not menu.is_empty(): open_menu(menu)
		get_viewport().set_input_as_handled()
		return
	if intro_label == "splashscreen" and not modal.visible and (event.is_action("vn_menu") or event.is_action("vn_quicksave") or event.is_action("vn_quickload")):
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		var hovered := get_viewport().gui_get_hovered_control()
		if hovered is RichTextLabel and hovered.get_meta("rendot_link_hover", false):
			# Godot activates text links on release; do not advance the story on press.
			get_viewport().set_input_as_handled()
			return
	if is_instance_valid(director_panel) and director_panel.visible:
		if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE: director_panel.toggle()
		get_viewport().set_input_as_handled()
		return
	if not stage_animation_paused() and environment_node is SceneView and vm.stage.get("environment", {}).get("interactive", false) and not event.is_action("vn_menu") and not event.is_action("vn_rollback"):
		var stage_event := event.xformed_by(stage_filter.get_global_transform_with_canvas().affine_inverse()) if is_instance_valid(stage_filter) else event
		if environment_node.route_input(stage_event):
			get_viewport().set_input_as_handled()
			return
	if is_wheel_rollback(event) and event.pressed:
		pending_wheel_rollback += 1
		get_viewport().set_input_as_handled()
		return
	if skipping and event is InputEventMouseButton and event.is_action_pressed("vn_advance"):
		if not main_menu and menu_name.is_empty() and not modal.visible and not has_modal_screen():
			dispatch("Skip")
			get_viewport().set_input_as_handled()
			return
	super._unhandled_input(event)

func auxiliary_controls() -> Array:
	return [screen_layer, input_panel, nvl_text, nvl_background, interaction_view, multiple_dialogue_view]

func toggle_interface() -> void:
	super.toggle_interface()
	if hidden_ui:
		for control in auxiliary_controls():
			if is_instance_valid(control): control.hide()
	else:
		screen_layer.show()
		show_wait(vm.waiting)

func menu_background_texture(path: String) -> Texture2D:
	if not (menu_name == Achievements.MENU and achievements != null or menu_name == CGGallery.MENU and compiled.has("cg_gallery")):
		return super.menu_background_texture(path)
	var resolved := gui_texture_path(str(ui_texture_aliases.get(path, path)))
	return cached_texture(resolved) if not resolved.is_empty() else game_menu.get_node("Background").texture

func open_menu(name: String) -> void:
	if game_config != null and compiled.screens.has(name):
		screen_action({"constructor": "ShowMenu", "args": [name], "kwargs": {}}, "")
		return
	begin_menu_transition("enter_transition" if current_menu_screen().is_empty() else "intra_transition")
	settle_transition_for_menu()
	sync_clock()
	if menu_name.is_empty():
		menu_auxiliary_visibility.clear()
		for control in [dialogue, choices, quick] + auxiliary_controls():
			if is_instance_valid(control): menu_auxiliary_visibility[control] = control.visible
	super.open_menu(name)
	if not menu_name.is_empty(): show_menu_layers(true)
	if name == CGGallery.MENU and menu_name == name and compiled.has("cg_gallery"):
		game_menu.get_node("Heading").text = translated("Gallery")
		var browser := CGBrowser.new()
		game_menu.get_node("Content").add_child(browser)
		browser.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		browser.populate(self)
	if name == Achievements.MENU and menu_name == name and achievements != null:
		var problem := Achievements.profile_error(vm.persistent)
		if problem.is_empty(): problem = achievements.registered.get("error", "")
		if problem.is_empty():
			var gallery := AchievementGallery.new()
			game_menu.get_node("Content").add_child(gallery)
			gallery.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			gallery.refresh(achievements, vm.persistent, translated)
			achievements.changed.connect(gallery.refresh.bind(achievements, vm.persistent, translated))
		else: notice(problem)
	for control in auxiliary_controls():
		if is_instance_valid(control): control.hide()
	if is_instance_valid(video): video.paused = true

func close_menu() -> void:
	begin_menu_transition("exit_transition")
	super.close_menu()
	show_menu_layers(false)
	for control in menu_auxiliary_visibility:
		if is_instance_valid(control): control.visible = menu_auxiliary_visibility[control]
	menu_auxiliary_visibility.clear()
	if is_instance_valid(video): video.paused = false
	if not resume_menu_rollback(): resume_transition_after_menu()

func settle_transition_for_menu() -> void:
	if not busy: return
	cancel_transition()
	draw_stage(vm.stage)
	show_wait(vm.waiting)

func resume_transition_after_menu() -> void:
	if vm.waiting.get("op") == "transition":
		call_deferred("complete_source_transition", epoch, vm.waiting.id)

func cancel_session() -> void:
	if not pending_context.is_empty():
		var callback: Callable = pending_context.callback
		pending_context = {}
		if callback.is_valid(): callback.call_deferred({"status": "cancelled", "value": null, "error": ""})
	# Returning to the title normally closes only the innermost conversation.
	while not vm.contexts.is_empty() or replay.active():
		if not vm.cancel_context(): replay.finish(false)
	to_main_menu()

func to_main_menu() -> void:
	return_to_title("end_game_transition")

func return_to_title(transition: String, effect = false, restart := false) -> void:
	if vm.cancel_context(): return
	if is_instance_valid(gamepad.overlay): gamepad.close()
	deferred_menu_rollback.clear()
	story_input.reset()
	screen_services.reset_focus()
	if is_instance_valid(multiple_dialogue_view): multiple_dialogue_view.hide()
	close_gallery()
	clear_story_wait()
	splash_active = false
	if replay.active():
		replay.finish(false)
		return
	intro_label = ""
	intro_store_ready = false
	if not embedded and not direct_debug_launch and compiled.has("native_initialization") and compiled.errors.is_empty():
		queue_intro(main_menu_intro())
	if not embedded:
		if effect is bool: begin_menu_transition(transition if vm.variables.get("config", {}).has(transition) else "end_game_transition")
		else: play_menu_transition(effect, transition)
	process_screen_events()
	clear_screen_layer()
	vm.screens.clear()
	menu_screen_return.clear()
	for control in auxiliary_controls():
		if is_instance_valid(control): control.hide()
	stage_view.world.clear()
	stage_view.clear_environment()
	if restart:
		title_screen_return.clear()
		vm.reset_execution_state()
		vm.start_variables.clear()
		if not vm.initialize(compiled): return
		vm.reset_interaction_state("")
		vm.variables["main_menu"] = true
		source_preferences.sync_context()
	super.to_main_menu()
	vm.stage.erase("visual_filters")
	sync_visual_filters({})
