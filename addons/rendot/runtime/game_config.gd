@tool
extends Resource
## Shared game registration for runtime data and native editor tools.
const StoryMethod = preload("res://addons/rendot/runtime/story_method.gd")
const StoryMethodHost = preload("res://addons/rendot/runtime/story_method_host.gd")
const StoryState = preload("res://addons/rendot/runtime/story_state.gd")
const Characters = preload("res://addons/rendot/runtime/character_catalog.gd")
const State = preload("res://addons/rendot/runtime/state_catalog.gd")
const MouseCursors = preload("res://addons/rendot/runtime/mouse_cursors.gd")
const Settings = preload("res://addons/rendot/runtime/playback_settings.gd")
const TextDecoratorSettings = preload("res://addons/rendot/extensions/text_decorators/settings.gd")
const AchievementCatalog = preload("res://addons/rendot/extensions/achievements/catalog.gd")
const CGCatalog = preload("res://addons/rendot/extensions/gallery/catalog.gd")
const LocalizedMedia = preload("res://addons/rendot/runtime/localized_media.gd")
const GuiScene = preload("res://addons/rendot/presentation/native_ui/gui_scene.gd")
const ExpressionParser = preload("res://addons/rendot/language/expression_parser.gd")
const Expressions = preload("res://addons/rendot/language/expressions.gd")
@export var settings: Settings
@export var characters: Characters
@export var initial_state: State
@export var title := "Visual Novel"
@export var version := "1.0"
@export var author := ""
## Native projects hide duplicate portraits by default. Source import uses Ren'Py's default.
@export var side_image_only_not_showing := true
## Optional previous/current portrait clips for changes of speaker or expression.
@export var portrait_transitions: AnimationLibrary
## Optional pointer artwork for a standalone window. Embedded games leave the host cursor alone.
@export var mouse_cursors: MouseCursors
@export var automatic_voice_pattern := ""
@export_range(0, 30, 0.05, "suffix:s") var auto_forward_voice_delay := 0.5
@export var overlay_scenes: PackedStringArray = []
@export var stage_scenes: Dictionary[String, PackedScene] = {}
## Direct registrations for existing projects. Manage lazy scene and camera aliases
## in the 3D Scenes and Cameras catalog.
@export var worlds_3d: Dictionary[String, PackedScene] = {}
@export_group("3D Parallax", "parallax_")
## Enable mouse-driven camera movement for every scene3d by default.
@export var parallax_enabled := false
## Total horizontal sweep. At 360 the camera turns continuously.
@export_range(0, 360, 0.1, "degrees") var parallax_yaw := 6.0
## Total vertical sweep.
@export_range(0, 180, 0.1, "degrees") var parallax_pitch := 3.0
## Active outer fraction of each half of the viewport.
@export_range(0.01, 1, 0.01) var parallax_edge := 0.2
@export_range(0.1, 360, 0.1, "or_greater", "suffix:°/s") var parallax_speed := 45.0
@export_group("")
@export var environment_scenes: Dictionary[String, PackedScene] = {}
@export var stage_layers: PackedStringArray = ["master"]
@export_storage var visual_filter_blocks: Array[Dictionary] = [{"scope": "characters", "filters": []}]
## Optional authored still frame for the Visual Filters editor.
@export var visual_filter_preview: Dictionary = {}
@export_storage var defer_translation_loading := false
var _catalogs: Dictionary[String, Translation] = {}
var _translation_index := {}
## The editor can inspect all catalogs. The player requests individual languages.
@export var translation_catalogs: Dictionary[String, Translation]:
	get:
		var complete := true
		for key in _translation_index:
			if translation_for(key) == null: complete = false
		if complete: _translation_index.clear()
		return _catalogs
	set(value):
		_translation_index.clear()
		_catalogs = value
@export_storage var deferred_translation_index: Dictionary:
	get: return translation_options() if can_defer_translations() else {}
	set(value): _translation_index = value
## Optional per-language resource overrides. Folder conventions are indexed by Build.
@export var localized_media: Dictionary[String, LocalizedMedia] = {}
## Source audio paths whose spoken content requires a replacement outside the source language.
@export var localized_only_audio: PackedStringArray = []
@export var interaction_scenes: Dictionary[String, PackedScene] = {}
## Optional StoryInteraction scenes for say, nvl and choice waits.
@export var story_wait_scenes: Dictionary[String, PackedScene] = {}
## Optional finite Animation Interaction shown at standalone launch.
@export var splash_scene: PackedScene
@export_storage var history_limit := -1
@export_range(1, StoryState.MAX_ROLLBACK_LIMIT) var rollback_limit := 128
@export_range(100, 1000000) var instruction_budget := 10000
@export var native_screens: Dictionary[String, PackedScene] = {}
## Scene documents containing named, editable NativeScreen modules.
@export var gui_scenes: Dictionary[String, PackedScene] = {}
## Listed scenes can supply alternatives for the same menu route. The first available scene is the default.
@export var gui_menu_scenes: PackedStringArray = ["menus"]
## Optional pure expression returning the key of a registered menu scene.
@export var gui_menu_selection := ""
## Optional context states and read-only service samples for the localization canvas.
@export var interface_preview_samples: Dictionary = {}
@export_file("*.tscn") var main_scene: String
@export_file("*.rds") var entry_script: String
@export_dir var source_root: String
@export_dir var asset_root: String
## Optional output and fallback catalog for older game registrations.
@export_file("*.json") var translation_path: String
@export_dir var gui_directory: String
@export_file("*.tres") var gui_theme: String
@export_file("*.res", "*.json") var compiled_program: String
## Verified mappings from legacy save contracts to the corresponding story contract.
@export_storage var legacy_save_contracts: Dictionary[String, String] = {}
## Stable namespace generated when the game is created, including embedded games.
@export_storage var storage_id := ""
@export var design_size := Vector2(1280, 720)
@export var use_source_canvas := false
@export var fit_canvas_to_viewport := false
@export var ui_texture_aliases: Dictionary = {}
@export var screen_variants: PackedStringArray = []
@export var audio_bus_layout: AudioBusLayout
@export var audio_category_buses: Dictionary = {"music": "Music", "sound": "Sound", "voice": "Voice"}
@export var audio_master_bus: StringName = &"RenDot"
@export var dialogue_voice_channel := "voice"
@export var audio_channel_mixers: Dictionary = {"music": "music", "sound": "sound", "voice": "voice", "movie": "music"}
## Default loop policy per channel when play or queue omits loop/noloop.
@export var audio_channel_loops: Dictionary[String, bool] = {}
## Optional player scene per named audio channel. Inherit RenDot's AudioChannel scene.
@export var audio_channel_scenes: Dictionary[String, PackedScene] = {}
@export var pause_movies_in_menus := true
@export var native_extensions: Array[Script] = []
@export_group("Extensions")
## Nonempty catalogs enable the optional Endings extension.
@export var ending_ids: PackedStringArray = []
@export var text_decorators: TextDecoratorSettings
@export var achievements: AchievementCatalog
@export var cg_gallery: CGCatalog
@export_group("")
@export var story_methods: Array[StoryMethod] = []
@export var story_method_scenes: Array[PackedScene] = []
## Additional asset aliases or UIDs used at runtime, keyed by path relative to source_root.
@export var story_media: Dictionary[String, PackedStringArray] = {}
## Selected exports use discovered and declared story media instead of the whole asset folder.
@export var story_media_complete := false
## Initial story variables normally supplied by a native Start action.
@export_storage var story_check_start_variables: Dictionary = {}
## Text-check cases for choices made in native setup screens.
@export_storage var story_check_cases: Array[Dictionary] = []
@export var gui_screen_routes: Dictionary = {}
@export_range(0, 2048, 16, "suffix:MiB") var texture_cache_mib := 256
@export_range(0, 128, 1) var image_preload_instructions := 32

func parallax_settings() -> Dictionary:
	return {"enabled": parallax_enabled, "yaw": parallax_yaw, "pitch": parallax_pitch,
		"edge": parallax_edge, "speed": parallax_speed}

func can_defer_translations() -> bool:
	if not defer_translation_loading: return false
	# An embedded or not-yet-saved Translation needs a real resource reference.
	for catalog in _catalogs.values():
		if catalog == null or catalog.is_built_in() or not catalog.resource_path.begins_with("res://"): return false
	return true

func _validate_property(property: Dictionary) -> void:
	if property.name == "translation_catalogs" and can_defer_translations():
		property.usage &= ~PROPERTY_USAGE_STORAGE

func has_translation(language: String) -> bool:
	if _catalogs.get(language) != null: return true
	return _translation_index.has(language) and ResourceLoader.exists(_translation_index[language].path, "Translation")

func translation_for(language: String) -> Translation:
	if not _catalogs.has(language) and _translation_index.has(language):
		var path: String = _translation_index[language].path
		if not ResourceLoader.exists(path, "Translation"): return null
		var catalog := ResourceLoader.load(path, "Translation") as Translation
		if catalog == null: return null
		_catalogs[language] = catalog
	return _catalogs.get(language)

func translation_options() -> Dictionary:
	if not _translation_index.is_empty(): return _translation_index
	var result := {}
	for key in _catalogs:
		var catalog: Translation = _catalogs[key]
		if catalog == null: continue
		result[key] = translation_option(catalog, catalog.resource_path)
	return result

static func translation_option(catalog: Translation, path: String) -> Dictionary:
	var gui = catalog.get_meta(&"rendot_gui", {})
	var fields := {}
	if gui is Dictionary:
		for field in gui: fields[field] = true
	preload("res://addons/rendot/runtime/dialogue_translation.gd").collect_gui_fields(catalog.get_meta(&"rendot_assignments", []), fields)
	var populated := catalog.get_class() != "Translation" or catalog.get_script() != null or catalog.get_message_count() > 0 or catalog.has_meta("rendot_dialogue") or not fields.is_empty() or catalog.has_meta("rendot_window_title") or catalog.has_meta("rendot_assignments") or catalog.has_meta("rendot_styles")
	return {"path": path, "locale": catalog.locale, "populated": populated, "fields": fields.keys()}

func story_method_catalog(reserved := PackedStringArray()) -> Dictionary:
	var bindings := story_methods.duplicate()
	var owners := {}
	var errors := PackedStringArray()
	for index in story_method_scenes.size():
		var declared := StoryMethodHost.declared_methods(story_method_scenes[index])
		if declared.has("error"):
			errors.append(declared.error)
			continue
		for binding in declared.bindings:
			bindings.append(binding)
			if binding != null: owners[binding.call_name] = index
	var result := StoryMethod.catalog(bindings, reserved, native_extensions)
	result.errors.append_array(errors)
	result["bindings"] = bindings
	result["owners"] = owners
	return result

## Conventional roles resolve to their named scene. Assign a route to select another screen.
func screen_route(role: String) -> String:
	if gui_screen_routes.has(role): return gui_screen_routes[role]
	if native_screens.has(role): return role
	for scene in gui_scenes.values():
		if GuiScene.module_paths(scene).has(role): return role
	return ""

func screen_catalog() -> Dictionary:
	var result := {}
	for name in native_screens:
		result[name] = {"": {"scene": native_screens[name], "path": NodePath("")}}
	for group in gui_scenes:
		var scene := gui_scenes[group]
		var paths := GuiScene.module_paths(scene)
		for name in paths:
			result.get_or_add(name, {})[group] = {"scene": scene, "path": paths[name]}
	return result

func gui_menu(context: Dictionary) -> String:
	if not gui_menu_selection.strip_edges().is_empty():
		var parser := ExpressionParser.new()
		var expression := parser.parse(gui_menu_selection)
		if parser.error.is_empty():
			var selected = Expressions.new().eval_node(expression, context)
			if selected is String and selected in gui_menu_scenes and gui_scenes.has(selected): return selected
	for group in gui_menu_scenes:
		if gui_scenes.has(group): return group
	return ""

func screen_source(name: String, menu_group = null, catalog := {}) -> Dictionary:
	var options: Dictionary = (screen_catalog() if catalog.is_empty() else catalog).get(name, {})
	var group_key: String = gui_menu({}) if menu_group == null else menu_group
	if options.has(group_key): return options[group_key]
	for group in options:
		if group not in gui_menu_scenes: return options[group]
	if menu_group == null:
		for group in gui_menu_scenes:
			if options.has(group): return options[group]
	return {}

func screen_names() -> Array:
	return screen_catalog().keys()

func screen_scene(name: String) -> PackedScene:
	var source := screen_source(name)
	return null if source.is_empty() else GuiScene.pack_module(source.scene, source.path)

func instantiate_screen(name: String) -> Node:
	return GuiScene.instantiate_view(screen_scene(name))

## A host can supply its own inherited theme for a game without a configured Theme resource.
func interface_theme(inherited: Theme = null) -> Theme:
	var shared := inherited
	if not gui_theme.is_empty() and ResourceLoader.exists(gui_theme, "Theme"):
		shared = load(gui_theme) as Theme
	if settings == null or (shared != null and shared.default_font == settings.game_font()): return shared
	var result := shared.duplicate() as Theme if shared != null else Theme.new()
	result.default_font = settings.game_font()
	return result

func dialogue_scene() -> PackedScene:
	var route: String = screen_route("say")
	var scene := screen_scene(route)
	if scene != null: return scene
	var fallback := gui_directory.path_join("dialogue.tscn")
	return load(fallback) as PackedScene if ResourceLoader.exists(fallback) else null

static func for_source(path: String, registrations: Array) -> Resource:
	var match_config: Resource
	var longest := -1
	for registration in registrations:
		var config = load(registration)
		if config == null or config.get_script() != load("res://addons/rendot/runtime/game_config.gd"): continue
		var prefix: String = config.source_root.trim_suffix("/") + "/"
		if path.begins_with(prefix) and prefix.length() > longest:
			match_config = config
			longest = prefix.length()
	return match_config
