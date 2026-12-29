extends "res://addons/rendot/runtime/story_state.gd"

const TextTags = preload("res://addons/rendot/language/text_tags.gd")
const Continuations = preload("res://addons/rendot/runtime/save_continuations.gd")
const StoryProgram = preload("res://addons/rendot/runtime/story_program.gd")
const StateField = preload("res://addons/rendot/runtime/state_field.gd")
signal state_field_changed(path: String, value: Variant)
const Gallery = preload("res://addons/rendot/runtime/gallery.gd")
const MusicRoom = preload("res://addons/rendot/runtime/music_room.gd")
const CGGallery = preload("res://addons/rendot/extensions/gallery/gallery.gd")
const NativeAPI = preload("res://addons/rendot/language/native_api.gd")
const AssetCatalog = preload("res://addons/rendot/runtime/asset_catalog.gd")
const BUILTIN_TRANSITIONS := ["dissolve", "swing", "fade", "move", "pixellate", "vpunch", "hpunch", "blinds", "squares", "wipeleft", "wiperight", "wipeup", "wipedown", "slideleft", "slideright", "slideup", "slidedown", "slideawayleft", "slideawayright", "slideawayup", "slideawaydown", "irisout", "irisin", "pushleft", "pushright", "pushup", "pushdown", "moveinleft", "moveinright", "moveintop", "moveinbottom", "moveoutleft", "moveoutright", "moveouttop", "moveoutbottom", "ease", "easeinleft", "easeinright", "easeintop", "easeinbottom", "easeoutleft", "easeoutright", "easeouttop", "easeoutbottom", "zoomin", "zoomout", "zoominout"]
const BUILTIN_POSITIONS := preload("res://addons/rendot/runtime/stage_calls.gd").FIXED_POSITIONS + ["topleft", "top", "topright"]
const ExitActions = preload("res://addons/rendot/runtime/exit_actions.gd")
const ReadingSettings = preload("res://addons/rendot/runtime/reading_settings.gd")
const BUILTIN_CONFIG := {"nvl_paged_rollback": false, "nvl_page_ctc": null, "nvl_page_ctc_position": "nestled", "nvl_layer": "screens",
		"window": "auto", "window_functions_set_auto": false, "window_show_transition": null, "window_hide_transition": null, "adv_nvl_transition": null, "nvl_adv_transition": null,
		"lint_ignore_redefine": ["gui.about"], "defer_tl_scripts": false, "blur_virtual_pixels": true,
		"side_image_prefix_tag": "side", "side_image_tag": null, "side_image_null": null, "side_image_only_not_showing": true,
		"side_image_requires_attributes": true, "say_attributes_use_side_image": true, "speaking_attribute": null, "conditionswitch_predict_all": false,
		"quit_action": ExitActions.DEFAULT_QUIT, "autosave_callback": null, "autosave_frequency": 200, "autosave_on_choice": true, "autosave_on_input": true, "autosave_on_quit": true,
		"volume_db_range": 40.0, "preserve_volume_when_muted": true, "quadratic_volumes": false,
		"replay_scope": {"_game_menu_screen": "preferences"}, "no_replay_seen": false, "enter_replay_transition": null, "exit_replay_transition": null,
		"hyperlink_protocol": "call_in_new_context", "context_clear_layers": ["screens", "top", "bottom"],
		"rollback_enabled": true, "auto_screenreader_voicing": true, "overlay_screens": [], "character_id_prefixes": ["who", "what", "window"], "has_sound": true, "has_music": true, "has_voice": true, "sample_sound": null, "sample_voice": null, "has_autosave": true, "has_quicksave": true, "has_sync": true, "window_auto_show": ["say", "say-nvl", "menu-with-caption", "nvl-menu", "nvl-menu-with-caption"], "window_auto_hide": ["scene", "call screen", "menu", "say-centered", "say-bubble"]}
const LabelAddresses = preload("res://addons/rendot/language/label_addresses.gd")
const StageState = preload("res://addons/rendot/runtime/stage_state.gd")
const ReplayScope = preload("res://addons/rendot/runtime/replay_scope.gd")
var replay_stack: Array[Dictionary] = []
var replay_base := {}
var game_runtime := 0.0
var current_statement := {}
var session_seen := {}
var session_read := false
var newly_read := {}
var seen_count := -1
const Flow = preload("res://addons/rendot/extensions/vnccs_flow/state.gd")
const StageEnvironment = preload("res://addons/rendot/runtime/stage_environment.gd")
const Voice = preload("res://addons/rendot/runtime/dialogue_voice.gd")
var voice_info := Voice.info()
var last_voice: Dictionary = {}
var voice_sustain_requested := false
const WorldState = preload("res://addons/rendot/runtime/world_state.gd")
var world_views := {}
var world_layouts := {}
var parallax_defaults := WorldState.PARALLAX.duplicate()
var environment_names: PackedStringArray = []
var menu_screen_route := ""
var nvl_menu_screen_route := ""
const ImageAttributes = preload("res://addons/rendot/runtime/image_attributes.gd")
const StageCalls = preload("res://addons/rendot/runtime/stage_calls.gd")
const AudioFilters = preload("res://addons/rendot/runtime/audio_filters.gd")
var audio_filters := {}
var audio_levels := {}
var audio_queue_methods := {}
var filling_audio_queue := false
const FilterCalls = preload("res://addons/rendot/runtime/visual_filter_calls.gd")
var visual_filter_block_ids := PackedStringArray()
const SaveReferences = preload("res://addons/rendot/runtime/save_references.gd")
const SHARED_CHECKPOINT_LIST_SIZE := 256
var save_references := SaveReferences.new()
var character_stage_tags := {}
var stage_layers: Array = ["master"]
var image_layers: Array:
	get: return StageState.image_layers(stage_layers)
var label_overrides: Dictionary = {}
var entry_label := "start"
var save_rebase_index := {}
var story_random := preload("res://addons/rendot/runtime/story_random.gd").new()
var ui_adjustments := preload("res://addons/rendot/runtime/ui_adjustments.gd").new()
static var dynamic_name_pattern := RegEx.create_from_string("^[A-Za-z_][A-Za-z_0-9]*(?:\\.[A-Za-z_][A-Za-z_0-9]*)*$")
var presentation_calls: Callable
var script_save_point := {}
var pending_menu := {}
const ScreenKey = preload("res://addons/rendot/presentation/native_ui/screen_key.gd")
const RollbackRequest = preload("res://addons/rendot/runtime/rollback_request.gd")
var rollback_suspended := false
var rollback_sequence := 0
var statement_random_origin := {}
var suppress_rollback_effects := false
const StoryMethod = preload("res://addons/rendot/runtime/story_method.gd")
var story_methods := {}
signal label_entered(label: String, abnormal: bool)
signal context_entering
signal contexts_reset(discarded: int)
signal context_resolved(outcome: Dictionary, request: Dictionary)
const MAX_CONTEXT_DEPTH := 32
const CONTEXT_LOCALS := ["main_menu", "_return", "_last_say_who", "_window", "_window_auto"]
var contexts: Array[Dictionary] = []
var _label_entry_abnormal := false
## Executes the portable source graph. Each interaction owns a serializable continuation.
const Expressions = preload("res://addons/rendot/language/expressions.gd")
var expressions = Expressions.new()
var screens: Dictionary = {}
var nvl: Array = []
var caption: Dictionary = {}
var window_mode := "auto"
var window_state: Dictionary = {}
var events: Array = []
var reading_state: Dictionary = {}
var interaction_state: Dictionary = {}
var restore_revision := 0
var wait_restored := false
var screen_variants: Array = []
var persistent: Dictionary = {}
var profiles := preload("res://addons/rendot/runtime/shared_profiles.gd").new()
var available_assets: Dictionary = {}
var channel_mixers: Dictionary = preload("res://addons/rendot/runtime/mixer_actions.gd").DEFAULT_CHANNELS.duplicate()
var native_image_names: PackedStringArray = []
var image_catalog: Dictionary = {}
var images_by_tag := {}
var extensions: Array = []
var start_variables: Dictionary = {}
## Host-owned native objects are available to registered extensions, never story snapshots.
var host_context: Dictionary = {}
var initialized_styles: Dictionary = {}
var text_templates := {}
var language_assignments: Array = []
var language_commands: Dictionary = {}
var language_profile: Dictionary = {}
var language_gui: Dictionary = {}
var language_gui_fields := {}
var base_gui: Dictionary = {}
var captured_style_calls: Array = []
var language_gui_active := false
var initializing := false
var character_attributes: Dictionary = {}
var temporary_attributes_restore: Dictionary = {}
var label_entries: Dictionary = {}
var native_settings: Dictionary = {}
## Current player preferences made available to source expressions.
var player_preferences := {}
var queued_transitions := {}
var dialogue_voice_channel := "voice"
var audio_channel_loops: Dictionary = {}
var source_voice_enabled := true
var voice_locale := ""
var localized_voice: Callable
var interaction_definitions: Dictionary = {}
var history_limit := -1
var instruction_budget := 10000
var interaction_generation := 0
var dynamic_scopes: Array = [{}]
var label_call_values := {}
var _entry_arguments := {}
## Debug-only observers stay outside saved execution state.
var instruction_observer: Callable
var stage_observer: Callable
var dialogue_observer: Callable
var random_observer: Callable
var check_random_seed = null
var initialization_guards := {}
var initializing_profile := false
var restoring_profile_defaults := false


## Supply a pure (older, newer, current) callback from a registered extension.
func register_persistent_merge(field: String, callback: Callable, shared_name := "") -> bool:
	return profiles.register(field, callback, shared_name)

static func persistent_error(values: Dictionary) -> String:
	if not Voice.preferences_valid(values): return "Invalid character voice preference data."
	var problem := preload("res://addons/rendot/runtime/menu_request.gd").history_error(values)
	if not problem.is_empty(): return problem
	problem = preload("res://addons/rendot/extensions/achievements/achievements.gd").profile_error(values)
	if not problem.is_empty(): return problem
	var gallery = values.get(CGGallery.PROFILE, {})
	if not gallery is Dictionary or not gallery.values().all(func(value): return value is bool):
		return "CG gallery progress requires a dictionary of Boolean markers."
	problem = preload("res://addons/rendot/runtime/stage_calls.gd").seen_error(values)
	if not problem.is_empty(): return problem
	var heard = values.get(MusicRoom.SEEN, {})
	if not heard is Dictionary or not heard.values().all(func(value): return value is bool and value): return "Heard audio history requires Boolean markers."
	var labels = values.get("_rendot_seen_labels", {})
	if not labels is Dictionary: return "Seen label history requires a dictionary."
	for label in labels:
		if not labels[label] is bool: return "Seen label history requires Boolean markers."
	if not preload("res://addons/rendot/runtime/ui_adjustments.gd").references_valid(values, {"models": {}}):
		return "Persistent variables cannot contain story adjustment handles."
	return ""

func clear_persistent(progress: bool) -> void:
	if initializing_profile or restoring_profile_defaults:
		expressions.fail("Clear persistent data from a running story, outside initialization and defaults.")
		return
	var original := persistent
	var reset := {}
	for key in original:
		if not key.begins_with("_"): continue
		if progress and key in ["_rendot_seen_labels", "_rendot_seen_images", MusicRoom.SEEN, preload("res://addons/rendot/runtime/menu_request.gd").HISTORY]: continue
		reset[key] = original[key].duplicate(true) if original[key] is Dictionary or original[key] is Array else original[key]
	# Defaults can refer to earlier values. Keep the live dictionary intact until all defaults succeed.
	restoring_profile_defaults = true
	persistent = reset
	var scope := variables.duplicate()
	scope.persistent = reset
	for record in program.native_defaults:
		if record.kind != "default" or not record.name.begins_with("persistent."): continue
		if record.get("guards", []).any(func(identifier): return not initialization_guards.get(identifier, false)): continue
		apply_initial_value(record, scope)
		if not expressions.error.is_empty(): break
	persistent = original
	restoring_profile_defaults = false
	if not expressions.error.is_empty(): return
	if not NativeAPI.state_value_valid(reset):
		expressions.fail("Persistent defaults require serializable values.")
		return
	var problem := persistent_error(reset)
	if problem.is_empty(): problem = field_values_error(variables, reset)
	if not problem.is_empty():
		expressions.fail(problem)
		return
	persistent.clear()
	persistent.merge(reset)
	if progress:
		seen.clear()
		session_seen.clear()
		newly_read.clear()
		seen_count = -1

func initialize(compiled: Dictionary) -> bool:
	var committed := persistent
	persistent = committed.duplicate(true)
	initializing_profile = true
	var initialized := initialize_program(compiled)
	initializing_profile = false
	if not initialized:
		persistent = committed
		variables["persistent"] = committed
		failed.emit(error)
	return initialized

func abort(message: String) -> void:
	if initializing_profile or not contexts.is_empty() or not replay_stack.is_empty(): failure_revision += 1
	if initializing_profile:
		error = message
		running = false
	elif not contexts.is_empty():
		if not error.is_empty(): return
		error = message
		running = false
		resolve_failed_context.call_deferred(restore_revision, contexts.size(), message)
	elif not replay_stack.is_empty():
		if not error.is_empty(): return
		error = message
		running = false
		resolve_failed_replay.call_deferred(restore_revision, message)
	else:
		super.abort(message)

func resolve_failed_replay(revision: int, message: String) -> void:
	if restore_revision == revision and not replay_stack.is_empty() and error == message:
		close_replay(false, message)

func resolve_failed_context(revision: int, depth: int, message: String) -> void:
	if restore_revision == revision and contexts.size() == depth and error == message:
		close_context("failed", null, message)

func initialize_program(compiled: Dictionary) -> bool:
	audio_filters = {}
	audio_levels = {}
	audio_queue_methods = {}
	current_statement = {}
	seen_count = -1
	program = compiled
	rollback_suspended = false
	rollback_sequence = 0
	pending_menu = {}
	var profile_error := persistent_error(persistent)
	if not profile_error.is_empty(): abort(profile_error); return false
	ui_adjustments.state = {"next_id": 1, "models": {}}
	story_random.generator.randomize()
	if check_random_seed != null: story_random.generator.seed = check_random_seed
	label_overrides = {}
	error = ""
	var appearances = program.get("native_appearances", {})
	if not appearances is Dictionary: abort("Compiled native appearances require a dictionary."); return false
	for name in appearances:
		if not name is String or name.is_empty() or not appearances[name] is Dictionary: abort("Compiled native appearances require named profiles."); return false
		var appearance_error := ImageAttributes.Profile.data_error(appearances[name])
		if not appearance_error.is_empty(): abort(appearance_error); return false
	var layers_error := StageState.layer_error(stage_layers)
	if not layers_error.is_empty(): abort(layers_error); return false
	index_program()
	expressions.adapter = call_adapter
	expressions.story_method_adapter = call_story_method
	expressions.registered_method = has_story_method
	expressions.assignment_guard = assignment_error
	expressions.adjustment_model = ui_adjustments.model
	expressions.read_history = story_history
	variables = {"nvl": "nvl", "nvl_menu": "nvl_menu", "_return": null, "_last_say_who": null, "_in_replay": null, "_game_menu_screen": "save", "director_readonly": not OS.has_feature("editor"), "director": {"state": {"show_director": false}}}
	variables["_scene_show_hide_transition"] = null
	variables["_side_image_tag"] = null
	variables["_side_image_prefix_tag"] = null
	variables["store"] = {"native_store_reference": "store"}
	variables["adv"] = {"constructor": "Character", "args": [null], "kwargs": {"who_color": "#ffffff"}}
	variables["name_only"] = variables.adv.duplicate(true)
	variables["bubble"] = {}
	variables["build"] = {}
	variables["gui"] = {}
	variables["audio"] = {}
	variables["preferences"] = {}
	variables["nvl_narrator"] = {"constructor": "Character", "args": [null], "kwargs": {"kind": "nvl"}}
	variables["persistent"] = persistent
	variables["config"] = BUILTIN_CONFIG.duplicate(true)
	variables.config.merge(ReadingSettings.CONFIG)
	variables.config.merge(StageState.TAG_DEFAULTS.duplicate(true))
	variables.config.layers = stage_layers + StageState.INTERFACE_LAYERS
	for kind in BUILTIN_TRANSITIONS:
		variables[kind] = {"constructor": "BuiltinTransition", "args": [kind], "kwargs": {}}
	for position in BUILTIN_POSITIONS:
		variables[position] = {"transform": position}
	variables.config.merge(compiled.get("game_identity", {}), true)
	variables.config.merge(native_settings, true)
	variables.config.get_or_add("afm_voice_delay", 0.5)
	variables.config.get_or_add("menu_include_disabled", false)
	for key in program.transforms:
		variables[key] = {"transform": key}
	for extension in extensions:
		for name in extension.call_names(): variables[name] = {"native_function": name}
		extension.initialize(self)
		if not error.is_empty(): return false
	initializing = true
	var initialized := initialize_native()
	initializing = false
	if not initialized: return false
	initialize_reading_flags()
	var layer_problem := stage_settings_error(variables.config)
	if not layer_problem.is_empty(): abort(layer_problem); return false
	var binding_error := ScreenKey.map_error(variables.config.get("keymap", {}))
	if not binding_error.is_empty(): abort(binding_error); return false
	var exit_error := ExitActions.state_error(variables)
	if not exit_error.is_empty(): abort(exit_error); return false
	var reading_error := ReadingSettings.state_error(variables)
	if not reading_error.is_empty(): abort(reading_error); return false
	var state_error := field_values_error(variables, persistent)
	if not state_error.is_empty(): abort(state_error); return false
	profile_error = persistent_error(persistent)
	if not profile_error.is_empty(): abort(profile_error); return false
	var replay_error := ReplayScope.scope_error(variables.config.replay_scope)
	if not replay_error.is_empty(): abort(replay_error); return false
	if not variables.config.no_replay_seen is bool: abort("config.no_replay_seen requires a Boolean."); return false
	if not variables.config.menu_include_disabled is bool: abort("Menu disabled-choice policy requires a Boolean value."); return false
	var voice_delay = variables.config.afm_voice_delay
	if not Voice.time_valid(voice_delay):
		abort("Auto-forward voice delay must be a finite nonnegative number."); return false
	for key in ["wait_voice", "voice_sustain"]:
		if variables.preferences.has(key) and not variables.preferences[key] is bool:
			abort("Voice reading preferences require Boolean values: " + key); return false
	program.characters = {}
	for key in variables:
		var value = variables[key]
		if value is Dictionary and value.get("constructor") == "Character":
			program.characters[key] = character(value)
	if not program.characters.has("nvl"): program.characters.nvl = character({"args": [null], "kwargs": {"kind": "nvl"}})
	for key in program.get("literal_names", {}):
		if not program.characters.has("name_only"):
			abort("Literal speakers require a native name_only Character template."); return false
		var named: Dictionary = program.characters.get("name_only", {"name": "", "color": "#ffffff", "properties": {}, "nvl": false}).duplicate(true)
		named.name = program.literal_names[key]
		program.characters[key] = named
	character_stage_tags = StageCalls.character_tags(program)
	var mapping = variables.config.get("label_overrides", {})
	var mapping_error := LabelAddresses.map_error(mapping, program.labels)
	if not mapping_error.is_empty(): abort(mapping_error); return false
	label_overrides = mapping.duplicate()
	program.defaults = variables.duplicate(true)
	return true

func label_address(label) -> int:
	var mapping = variables.get("config", {}).get("label_overrides", {}) if initializing else label_overrides
	if not mapping is Dictionary: return -1
	return LabelAddresses.address(program.labels, mapping, label)

func continuation(address: int):
	var labels: Array = label_entries.get(address, [])
	return labels[0] if not labels.is_empty() else address

func apply_initial_value(record: Dictionary, scope: Dictionary) -> bool:
	if record.name == "persistent": expressions.fail(NativeAPI.PERSISTENT_ROOT_ERROR)
	var parts := str(record.name).split(".")
	var owner := scope
	for index in parts.size() - 1:
		if not owner.get(parts[index]) is Dictionary:
			expressions.fail("Missing initialization namespace: " + record.name)
			break
		owner = owner[parts[index]]
	if record.kind == "default" and parts.size() > 1 and not parts[0] in ["preferences", "gui", "config", "audio", "build", "bubble"] and expressions.error.is_empty() and owner.has(parts[-1]): return false
	var result = expressions.eval_node(record.value, scope)
	if expressions.error.is_empty() and not NativeAPI.state_value_valid(result, 0, owner):
		expressions.fail("Story state requires serializable values without cycles.")
	if record.name.begins_with("persistent.") and not ui_adjustments.references_valid(result, {"models": {}}): expressions.fail("Persistent variables cannot contain story adjustment handles.")
	if expressions.error.is_empty(): owner[parts[-1]] = result
	return true

func initialize_native() -> bool:
	text_templates.clear()
	initialized_styles = {}
	captured_style_calls = []
	language_gui_active = false
	initialization_guards = {}
	replay_base = {}
	var records: Array = program.native_initialization + program.native_defaults
	if not initialize_records(records, 0, records.size(), {"left":Expressions.Operations.MAX_ITEMS}): return false
	if replay_base.is_empty(): capture_replay_base()
	base_gui = variables.get("gui", {}).duplicate(true)
	refresh_language_gui()
	return error.is_empty()

func initialize_records(records: Array, index: int, end: int, budget: Dictionary) -> bool:
	var guards := initialization_guards
	while index < end:
		var record: Dictionary = records[index]
		index += 1
		if record.kind == "default" and replay_base.is_empty(): capture_replay_base()
		if record.get("guards", []).any(func(identifier): return not guards.get(identifier, false)): continue
		if record.kind == "default" and record.name.begins_with("persistent.") and persistent.has(record.name.substr(11)): continue
		expressions.error = ""
		match record.kind:
			"for":
				# A loop owns the contiguous records guarded by its header, including nested branches.
				var first := index
				while index < end and record.iteration_id in records[index].get("guards", []): index += 1
				var source = expressions.eval_node(record.value, variables)
				var items := Expressions.Operations.builtin("list", [source], {})
				if items.has("error"): expressions.fail("Initialization loops require a collection or string.")
				if expressions.error.is_empty():
					guards[record.iteration_id] = true
					for item in items.value:
						budget.left -= 1
						if budget.left < 0: expressions.fail("Initialization exceeds the native iteration limit."); break
						expressions.assign(record.target, item, variables)
						if not expressions.error.is_empty(): break
						if not initialize_records(records, first, index, budget): return false
			"branch":
				guards[record.branch_id] = not record.previous.any(func(identifier): return guards.get(identifier, false)) and expressions.truth(expressions.eval_node(record.test, variables))
			"set":
				var result = expressions.eval_node(record.value, variables)
				if not NativeAPI.state_value_valid(result): expressions.fail("Native initialization values must be serializable.")
				if expressions.call_name(record.target).begins_with("persistent.") and not ui_adjustments.references_valid(result, {"models": {}}): expressions.fail("Persistent variables cannot contain story adjustment handles.")
				if expressions.error.is_empty(): expressions.assign(record.target, result, variables)
			"augment": expressions.augment(record.target, record.operator, record.value, variables, record.get("rebind", false))
			"invoke":
				var result = expressions.eval_node(record.call, variables)
				if expressions.call_name(record.call.get("func", {})) in ["ui.capture_style", "ui.capture_style_block"]: captured_style_calls.append(record.call)
				if not NativeAPI.state_value_valid(result): expressions.fail("Native initializer calls must return serializable values.")
				if not record.target.is_empty() and expressions.call_name(record.target).begins_with("persistent.") and not ui_adjustments.references_valid(result, {"models": {}}): expressions.fail("Persistent variables cannot contain story adjustment handles.")
				if expressions.error.is_empty() and not record.target.is_empty(): expressions.assign(record.target, result, variables)
			"call": expressions.eval_node(record.value, variables)
			"define", "default":
				if not apply_initial_value(record, variables): continue
			"style":
				if record.value.get("variant") != null:
					var variant = expressions.eval_node(record.value.variant, variables)
					var selected := variant_matches(variant) if expressions.error.is_empty() else false
					if not expressions.error.is_empty():
						abort("%s:%d: Initialization failed: %s" % [record.file, record.line, expressions.error])
						return false
					if not selected: continue
				var current: Dictionary = initialized_styles.get_or_add(record.name, {"parent": null, "properties": {}})
				if record.value.parent != null: current.parent = record.value.parent
				for key in record.value.properties:
					var result = expressions.eval_node(record.value.properties[key], variables)
					if key == "properties" and result is Dictionary: current.properties.merge(result, true)
					else: current.properties[key] = result
			"image_copy":
				if text_templates.has(record.source): text_templates[record.name] = text_templates[record.source].duplicate(true)
				else: text_templates.erase(record.name)
			"image":
				if record.value.has("text_template"):
					var options := {}
					for keyword in record.value.text_template:
						options[keyword.arg] = expressions.eval_node(keyword.value, variables)
						if not expressions.error.is_empty(): break
					if expressions.error.is_empty():
						var problem := preload("res://addons/rendot/presentation/stage_text.gd").options_error(options)
						if not problem.is_empty(): expressions.fail(problem)
						else: text_templates[record.name] = options.duplicate(true)
			"transform", "screen": pass # The compiler resolves ordered registrations into their declarative catalogs.
			"append":

				var target = expressions.eval_node(record.target, variables)
				var item = expressions.eval_node(record.value, variables)
				if target is Array: target.append(item)
				else: expressions.fail("Initialization append requires a list.")
		if record.kind in ["define", "set", "augment", "default"]:
			var name: String = record.get("name", "") if record.has("name") else expressions.call_name(record.target)
			if name in ["config.rollback_enabled", "config.auto_screenreader_voicing"] and not variables.config[name.substr(7)] is bool:
				expressions.fail(name + " requires a Boolean.")
			if name in ["config.overlay_screens", "config.character_id_prefixes", "config.lint_ignore_redefine"]:
				var names = variables.config[name.substr(7)]
				if not names is Array or not names.all(func(item): return item is String):
					expressions.fail(name + " requires a list of strings.")
		if not expressions.error.is_empty():
			abort("%s:%d: Initialization failed: %s" % [record.file, record.line, expressions.error])
			return false
		if not error.is_empty(): return false
	return error.is_empty()

func register_language_fields(commands: Array) -> void:
	preload("res://addons/rendot/runtime/dialogue_translation.gd").collect_gui_fields(commands, language_gui_fields)

func refresh_language_gui() -> void:
	language_gui = language_profile.duplicate(true)
	if not language_assignments.is_empty() and not apply_language_assignments(): return
	if language_gui.is_empty() and not language_gui_active: return
	if not variables.get("gui") is Dictionary: return
	language_gui_active = not language_gui.is_empty()
	language_gui_fields.merge(language_gui)
	apply_language_gui_values(variables.gui)
	var previous := initializing
	initializing = true
	var captured := initialized_styles.duplicate(true)
	for invocation in captured_style_calls:
		expressions.eval_node(invocation, variables)
		if not expressions.error.is_empty(): abort("Language GUI initialization failed: " + expressions.error); break
	copy_font_fields(captured, initialized_styles)
	initialized_styles = captured
	initializing = previous

# Evaluate the profile against current story values before publishing any writes.
# This evaluator has no adapters or access to game services.
func apply_language_assignments() -> bool:
	var scope := variables.duplicate()
	scope.gui = base_gui.merged(language_profile, true)
	scope.preferences = scope.get("preferences", {}).merged(player_preferences, true)
	scope.preferences.language = voice_locale
	var evaluator := Expressions.new()
	var writes := {}
	evaluate_assignments(language_assignments, scope, evaluator, writes)
	if evaluator.error.is_empty():
		for key: String in writes:
			if key.begins_with("gui."): continue
			var problem := field_type_error(key, scope[key])
			if not problem.is_empty():
				evaluator.fail(problem)
				break
	if not evaluator.error.is_empty():
		abort("Language initialization failed: " + evaluator.error)
		return false
	for key: String in writes:
		if key.begins_with("gui."):
			var field := key.trim_prefix("gui.")
			language_gui[field] = scope.gui[field]
		else:
			variables[key] = scope[key]
	return true

func evaluate_assignments(commands: Array, scope: Dictionary, evaluator: Expressions, writes: Dictionary) -> void:
	for command: Dictionary in commands:
		match command.type:
			"If":
				var enabled := evaluator.truth(evaluator.eval_node(command.test, scope))
				if evaluator.error.is_empty(): evaluate_assignments(command.body if enabled else command.orelse, scope, evaluator, writes)
			"Assign":
				var result = evaluator.eval_node(command.value, scope)
				for target in command.targets:
					evaluator.assign(target, result, scope)
					writes[evaluator.call_name(target)] = true
			"AugAssign":
				evaluator.augment(command.target, command.op.type, command.value, scope, true)
				writes[evaluator.call_name(command.target)] = true
		if not evaluator.error.is_empty(): return

func apply_language_gui_values(gui: Dictionary) -> void:
	for key in language_gui_fields:
		if language_gui.has(key): gui[key] = language_gui[key]
		elif base_gui.has(key): gui[key] = base_gui[key]
		else: gui.erase(key)

func copy_font_fields(target: Dictionary, current: Dictionary) -> void:
	for key in target:
		if not current.has(key): continue
		if str(key).ends_with("font"): target[key] = current[key]
		elif target[key] is Dictionary and current[key] is Dictionary: copy_font_fields(target[key], current[key])

func character(value: Dictionary) -> Dictionary:
	var spec: Dictionary = value.kwargs.duplicate(true)
	var base = spec.get("kind")
	var inherited := character(base) if base is Dictionary else {"name": "", "color": "#c8ffc8", "nvl": base == "nvl", "properties": {}}
	var properties: Dictionary = inherited.properties.duplicate(true)
	properties.merge(spec, true)
	if inherited.properties.get("kind") is String and inherited.properties.kind == "bubble": properties.kind = "bubble"
	return {"name": str(value.args[0]) if value.args.size() > 0 and value.args[0] != null else inherited.name,
		"color": spec.get("who_color", spec.get("color", inherited.color)), "nvl": inherited.nvl, "properties": properties}

func start_with_arguments(compiled: Dictionary, label: String, args: Array = [], kwargs: Dictionary = {}, reuse_store := false) -> void:
	if not NativeAPI.state_value_valid([args, kwargs]): abort("Story entry arguments require finite serializable data."); return
	_entry_arguments = {"args": args.duplicate(true), "kwargs": kwargs.duplicate(true)}
	if reuse_store: start_entry(compiled, label, true)
	else: start(compiled, label)

func start(compiled: Dictionary, label := "start") -> void:
	start_entry(compiled, label, false)

func start_entry(compiled: Dictionary, label: String, reuse_store: bool) -> void:
	replay_stack.clear()
	game_runtime = 0.0
	var arguments := _entry_arguments
	_entry_arguments = {}
	if not NativeAPI.state_value_valid([arguments, start_variables]):
		abort("Story entry arguments and variables require finite serializable data."); return
	character_attributes = {}
	temporary_attributes_restore = {}
	dynamic_scopes = [{}]
	label_call_values = arguments
	_label_entry_abnormal = true
	if not reuse_store and not initialize(compiled): return
	var address := label_address(label)
	if (not arguments.get("args", []).is_empty() or not arguments.get("kwargs", {}).is_empty()) and address >= 0 and StoryProgram.instruction(compiled, address).get("op") != "label":
		abort("Parameterized entry requires current label instructions. Rebuild this program."); return
	variables.merge(start_variables, true)
	var state_error := field_values_error(variables, persistent)
	if not state_error.is_empty(): abort(state_error); return
	if not player_preferences.is_empty():
		if not variables.get("preferences") is Dictionary:
			abort("Story preferences must be a dictionary."); return
		variables.preferences.merge(player_preferences, true)
	program.defaults = variables.duplicate(true)
	start_variables.clear()
	reset_interaction_state(label)
	super.start(compiled, label)

func reset_interaction_state(label: String) -> void:
	suppress_rollback_effects = false
	statement_random_origin = {}
	queued_transitions = {}
	restore_revision += 1
	screens = {}
	nvl = []
	caption = {}
	window_mode = "auto"
	window_state = {"mode": "adv", "display": "none", "visible": variables.config.window == "show", "auto": variables.config.window == "auto", "last_mode": ""}
	events = []
	reading_state = {}
	interaction_state = {}
	voice_info = Voice.info(); last_voice = {}; voice_sustain_requested = false
	entry_label = label

func value(node, scope := {}):
	expressions.error = ""
	var result = expressions.eval_node(node, variables if scope.is_empty() else scope)
	if not expressions.error.is_empty(): abort(expressions.error)
	return result

func resolve_label_arguments(arguments: Array) -> Dictionary:
	var args := []
	var kwargs := {}
	for argument in arguments:
		var resolved = value(argument[1])
		if not error.is_empty(): return {}
		match argument[0]:
			null: args.append(resolved)
			"*":
				if not resolved is Array: abort("Label * arguments require a list or tuple."); return {}
				args.append_array(resolved)
			"**":
				if not resolved is Dictionary or not resolved.keys().all(func(key): return key is String): abort("Label ** arguments require a dictionary with string keys."); return {}
				for key in resolved:
					if kwargs.has(key): abort("Duplicate label keyword: " + key); return {}
					kwargs[key] = resolved[key]
			_:
				if kwargs.has(argument[0]): abort("Duplicate label keyword: " + str(argument[0])); return {}
				kwargs[argument[0]] = resolved
	return {"args": args, "kwargs": kwargs}

func bind_label(op: Dictionary) -> bool:
	var args: Array = label_call_values.get("args", [])
	var kwargs: Dictionary = label_call_values.get("kwargs", {}).duplicate()
	label_call_values = {}
	var assigned := {}
	var index := 0
	for parameter in op.get("parameters", []):
		var name: String = parameter.name
		match parameter.kind:
			"rest": assigned[name] = args.slice(index); index = args.size()
			"keywords": assigned[name] = kwargs.duplicate(); kwargs.clear()
			_:
				if parameter.kind != "keyword_only" and index < args.size():
					if parameter.kind != "positional_only" and kwargs.has(name): abort_at(op, "Multiple values for label parameter: " + name); return false
					assigned[name] = args[index]
					index += 1
				elif parameter.kind != "positional_only" and kwargs.has(name): assigned[name] = kwargs[name]; kwargs.erase(name)
				elif not parameter.required:
					assigned[name] = value(parameter.default)
					if not error.is_empty(): return false
				else: abort_at(op, "Missing label parameter: " + name); return false
	if index < args.size(): abort_at(op, "Too many positional label arguments."); return false
	if not kwargs.is_empty(): abort_at(op, "Unexpected label keywords: " + ", ".join(kwargs.keys())); return false
	if not NativeAPI.state_value_valid(assigned): abort_at(op, "Label parameters require serializable values."); return false
	for name: String in assigned:
		var problem := assignment_error(variables, name, assigned[name])
		if not problem.is_empty(): abort_at(op, problem); return false
	var scope: Dictionary = dynamic_scopes.back()
	for name in assigned:
		if not scope.has(name):
			scope[name] = {"exists": variables.has(name), "order": scope.size()}
			if variables.has(name): scope[name]["value"] = variables[name]
		variables[name] = assigned[name]
	return true

func restore_dynamic_scope() -> void:
	var scope: Dictionary = dynamic_scopes.pop_back() if not stack.is_empty() else dynamic_scopes.back().duplicate()
	var names := preload("res://addons/rendot/runtime/save_continuations.gd").ordered_dynamic_names(scope)
	names.reverse()
	for name in names:
		var target := dynamic_target(name)
		if target.is_empty(): return
		if scope[name].exists: target.owner[target.key] = scope[name].value
		else: target.owner.erase(target.key)
	if stack.is_empty(): dynamic_scopes[0].clear()

func dynamic_target(name: String) -> Dictionary:
	if not dynamic_name_pattern.search(name):
		expressions.fail("Dynamic variable requires a dotted state name: " + name)
		return {}
	var parts := name.split(".")
	var owner: Dictionary = variables
	for index in parts.size() - 1:
		if not owner.get(parts[index]) is Dictionary:
			expressions.fail("Dynamic variable namespace is missing: " + name)
			return {}
		owner = owner[parts[index]]
	return {"owner": owner, "key": parts[-1]}

func make_dynamic(args: Array, kwargs: Dictionary, whole_context := false) -> void:
	var proposed := {}
	for name in args + kwargs.keys():
		if not name is String: expressions.fail("Dynamic variable names must be strings."); return
		var normalized: String = name.trim_prefix("store.")
		var target := dynamic_target(normalized)
		if target.is_empty(): return
		proposed[normalized] = {"exists": true, "value": target.owner[target.key]} if target.owner.has(target.key) else {"exists": false}
		if whole_context:
			# A caller or label parameter may already shadow the context's value.
			for frame in dynamic_scopes:
				if frame.has(normalized):
					proposed[normalized] = frame[normalized].duplicate()
					break
	if not NativeAPI.state_value_valid(proposed) or not NativeAPI.state_value_valid(kwargs): expressions.fail("Dynamic variables require serializable state."); return
	var written := []
	for name in kwargs:
		var target := dynamic_target(str(name).trim_prefix("store."))
		if not target.is_empty():
			var previous := {"owner": target.owner, "key": target.key, "exists": target.owner.has(target.key), "value": target.owner.get(target.key)}
			expressions.assign_member(target.owner, target.key, kwargs[name])
			if expressions.error.is_empty():
				written.append(previous)
				continue
		for index in range(written.size() - 1, -1, -1):
			var previous: Dictionary = written[index]
			if previous.exists: previous.owner[previous.key] = previous.value
			else: previous.owner.erase(previous.key)
		return
	var scope: Dictionary = dynamic_scopes.front() if whole_context else dynamic_scopes.back()
	for name in proposed:
		if not scope.has(name):
			proposed[name]["order"] = scope.size()
			scope[name] = proposed[name]

func return_stack() -> Array:
	var result := []
	for address in stack:
		result.append(address if address is String else {"program": program.hash, "instruction": int(address)})
	return result

func return_address(entry) -> int:
	if entry is String: return label_address(entry)
	if entry is Dictionary and entry.size() == 2 and entry.get("program") == program.hash and entry.get("instruction") is int and entry.instruction >= 0 and entry.instruction < StoryProgram.instruction_count(program): return entry.instruction
	return -1

func set_return_stack(values: Array) -> void:
	if not running or initializing: expressions.fail("Return stacks require live story execution."); return
	var proposed: Array = []
	for entry in values:
		var address := return_address(entry)
		if address < 0: expressions.fail("Return stack entries require a current label or a reference from this compiled program."); return
		proposed.append(entry if entry is String else address)
	# Shortening retains registrations until the remaining call/root returns.
	# Parent captures win because they own the earliest value to restore.
	while dynamic_scopes.size() > proposed.size() + 1:
		var removed: Dictionary = dynamic_scopes.pop_back()
		preload("res://addons/rendot/runtime/save_continuations.gd").merge_dynamic_scope(dynamic_scopes.back(), removed)
	while dynamic_scopes.size() < proposed.size() + 1: dynamic_scopes.append({})
	stack = proposed

func jump_to(label: String, dismiss_screen := "") -> bool:
	return enter_label(label, false, dismiss_screen)

func call_label(label: String, dismiss_screen := "", args: Array = [], kwargs: Dictionary = {}) -> bool:
	return enter_label(label, true, dismiss_screen, args, kwargs)

func enter_label(label: String, return_after: bool, dismiss_screen: String, args: Array = [], kwargs: Dictionary = {}) -> bool:
	if not running or not error.is_empty(): return false
	var address := label_address(label)
	if address < 0:
		abort("Unknown label: " + label)
		return false
	future.clear()
	if return_after:
		stack.append(continuation(ip))
		dynamic_scopes.append({})
	label_call_values = {"args": args, "kwargs": kwargs}
	_label_entry_abnormal = true
	ip = address
	if not dismiss_screen.is_empty(): screens.erase(dismiss_screen)
	interaction_state.clear()
	reading_state.clear()
	pump()
	return error.is_empty()

func context_depth() -> int:
	var depth := contexts.size() + replay_stack.size()
	for frame in replay_stack: depth += frame.contexts.size()
	return depth

func seen_allowed() -> bool:
	return replay_stack.is_empty() or not variables.get("config", {}).get("no_replay_seen", false)

func initialize_reading_flags() -> void:
	variables.get_or_add("_confirm_quit", true)
	variables.get_or_add("_quit_slot", null)
	variables.get_or_add("_skipping", true)
	variables.get_or_add("_dismiss_pause", true)
	variables.get_or_add("_window", variables.config.window == "show")
	variables.get_or_add("_window_auto", variables.config.window == "auto")

func capture_replay_base() -> void:
	var roots := variables.duplicate()
	roots.erase("persistent")
	replay_base = {"variables": roots.duplicate(true), "links": SaveReferences.new().capture({"variables": roots}, [["variables"]]),
		"adjustments": ui_adjustments.state.duplicate(true)}

func open_replay(label: Variant, scope: Variant, request: Dictionary) -> String:
	if initializing or not error.is_empty() or context_depth() >= MAX_CONTEXT_DEPTH: return "Cannot open another replay context."
	if not label is String or label_address(label) < 0: return "Unknown replay label: " + str(label)
	var configured: Variant = variables.config.get("replay_scope", BUILTIN_CONFIG.replay_scope)
	for values in [configured, scope]:
		var problem := ReplayScope.scope_error(values)
		if not problem.is_empty(): return problem
	if replay_base.is_empty(): return "Replay requires an initialized story."
	context_entering.emit()
	var frame := {"state": snapshot(), "running": running, "contexts": contexts, "checkpoints": checkpoints, "future": future,
		"session_read": session_read, "entry": entry_label, "sequence": rollback_sequence, "transitions": transitions, "queued": queued_transitions, "events": events, "request": request}
	replay_stack.append(frame)
	contexts = []
	prepare_entry(program, label)
	rollback_sequence = 0
	rollback_suspended = false
	pending_menu = {}
	variables = replay_base.variables.duplicate(true)
	SaveReferences.restore({"variables": variables}, replay_base.links)
	variables["persistent"] = persistent
	for option in ["no_replay_seen", "replay_scope", "enter_replay_transition", "exit_replay_transition"]:
		var setting = frame.state.variables.config.get(option, BUILTIN_CONFIG[option])
		variables.config[option] = setting.duplicate(true) if setting is Dictionary or setting is Array else setting
	ui_adjustments.state = replay_base.adjustments.duplicate(true)
	character_attributes = {}
	temporary_attributes_restore = {}
	dynamic_scopes = [{}]
	label_call_values = {}
	_label_entry_abnormal = true
	# Re-evaluate defaults against the current persistent profile without rerunning init code.
	var problem := ""
	initializing = true
	expressions.error = ""
	for record in program.native_defaults:
		if record.get("guards", []).any(func(identifier): return not initialization_guards.get(identifier, false)): continue
		if record.kind != "default" or record.name.begins_with("persistent."): continue
		apply_initial_value(record, variables)
		if not expressions.error.is_empty():
			problem = expressions.error
			break
	initializing = false
	initialize_reading_flags()
	for values in [configured, scope]:
		if not problem.is_empty(): break
		problem = ReplayScope.apply(variables, values)
	if problem.is_empty(): problem = field_values_error(variables, persistent)
	if not problem.is_empty():
		close_replay(false, problem)
		return problem
	variables["main_menu"] = false
	variables["_in_replay"] = label
	variables.preferences.merge(player_preferences, true)
	apply_language_gui_values(variables.gui)
	reset_interaction_state(label)
	return ""

func close_replay(inside_pump := false, diagnostic := "") -> bool:
	if replay_stack.is_empty(): return false
	var frame: Dictionary = replay_stack.pop_back()
	var request: Dictionary = frame.request
	var discarded := contexts.size()
	contexts = frame.contexts
	restore_story_state(frame.state, {})
	session_read = frame.session_read
	entry_label = frame.entry
	rollback_sequence = frame.sequence
	running = frame.running
	checkpoints = frame.checkpoints
	future = frame.future
	transitions = frame.transitions
	queued_transitions = frame.queued
	events = frame.events
	var resume := request.has("target") and diagnostic.is_empty() and running
	if resume and not request.target.is_empty():
		expressions.error = ""
		expressions.assign(request.target, null, variables)
		diagnostic = expressions.error
	context_resolved.emit({"status": "completed" if diagnostic.is_empty() else "failed", "value": null,
		"error": diagnostic, "discard_contexts": discarded}, request)
	if not diagnostic.is_empty():
		if request.has("target"): abort(diagnostic)
		return false
	if resume:
		if inside_pump: return true
		resume_context_pump.call_deferred(restore_revision)
	return false

func context_layer_list(option: Variant) -> Dictionary:
	var layers = option
	if option is bool:
		layers = variables.get("config", {}).get("context_clear_layers", BUILTIN_CONFIG.context_clear_layers) if option else []
	if not layers is Array or layers.size() > 64: return {"error": "_clear_layers requires True, False or a list of layer names."}
	for layer in layers:
		if not layer is String or layer not in image_layers and layer not in ["screens", "overlay", "top", "bottom"]:
			return {"error": "Unknown context layer: " + str(layer)}
	return {"layers": layers}

func open_context(label: Variant, args: Array, kwargs: Dictionary, request: Dictionary) -> String:
	if initializing or not error.is_empty() or context_depth() >= MAX_CONTEXT_DEPTH: return "Cannot open another story context."
	var address := label_address(label)
	if address < 0: return "Unknown context label: " + str(label)
	if not NativeAPI.state_value_valid([args, kwargs]): return "Context arguments require serializable values."
	var named := kwargs.duplicate()
	var clear := context_layer_list(named.get("_clear_layers", true))
	if clear.has("error"): return clear.error
	named.erase("_clear_layers")
	context_entering.emit()
	var frame := {"state": snapshot(), "session_read": session_read, "scopes": dynamic_scopes, "screens": screens, "running": running, "checkpoints": checkpoints, "future": future,
		"transitions": transitions, "queued": queued_transitions, "events": events, "request": request, "layers": clear.layers, "inherited_screens": {}}
	contexts.append(frame)
	queued_transitions = {}
	pending_menu = {}
	screens = {} if "screens" in clear.layers else screens.duplicate(true)
	for name in screens: frame.inherited_screens[name] = screens[name]
	# A child context gets a fresh list of one-interaction tags.
	stage.erase("transient_tags")
	clear_transient_images()
	for layer in clear.layers: StageState.clear_layer(stage, layer, variables.config.scene_clears_layer_at_list)
	clear_dialogue_voice()
	variables["main_menu"] = false
	variables.erase("_return")
	stack = []
	dynamic_scopes = [{}]
	checkpoints = []
	future = []
	waiting = {}
	reading_state = {}
	interaction_state = {}
	nvl = []
	caption = {}
	if not window_state.has("auto"):
		window_state = {"mode": "adv", "display": "none", "visible": false,
			"auto": variables.get("config", {}).get("window", "auto") == "auto", "last_mode": ""}
	transitions = []
	events = []
	label_call_values = {"args": args, "kwargs": named}
	_label_entry_abnormal = true
	ip = address
	running = true
	return ""

func inherited_context_screen(name: String) -> bool:
	return not contexts.is_empty() and screens.has(name) and is_same(contexts.back().inherited_screens.get(name), screens[name])

func cancel_context() -> bool:
	if contexts.is_empty(): return false
	close_context("cancelled")
	return true

func unwind_context_scope() -> bool:
	expressions.error = ""
	while not stack.is_empty():
		restore_dynamic_scope()
		if not expressions.error.is_empty(): return false
		stack.pop_back()
	restore_dynamic_scope()
	return expressions.error.is_empty()

func reset_all_contexts(op: Dictionary) -> bool:
	# The instruction pointer already addresses the next statement. A replay
	# owns a separate store and keeps its caller outside this context stack.
	var discarded := contexts.size()
	for depth in range(discarded, -1, -1):
		if depth < discarded:
			var frame: Dictionary = contexts[depth]
			dynamic_scopes = frame.scopes.duplicate()
			stack = frame.state.stack.duplicate()
		if not unwind_context_scope():
			abort_at(op, expressions.error)
			return false
	contexts.clear()
	reset_execution_state()
	character_attributes = {}
	temporary_attributes_restore = {}
	dynamic_scopes = [{}]
	label_call_values = {}
	pending_menu = {}
	rollback_suspended = false
	audio_filters = {}
	audio_levels = {}
	_label_entry_abnormal = true
	variables["main_menu"] = false
	variables["_last_say_who"] = null
	variables["_return"] = null
	reset_interaction_state(entry_label)
	contexts_reset.emit(discarded)
	return true

func unchanged_load_store(before: Dictionary, after: Dictionary) -> bool:
	if before.get("collection_references", {}) != after.get("collection_references", {}): return false
	if before.variables.size() != after.variables.size(): return false
	# The context reinserts _return. Ignore root order but keep each value's exact types and key order.
	for key in before.variables:
		if not after.variables.has(key) or var_to_bytes(before.variables[key]) != var_to_bytes(after.variables[key]): return false
	return true

func close_context(status: String, result: Variant = null, diagnostic := "", jump := "", inside_pump := false) -> bool:
	var frame: Dictionary = contexts.pop_back()
	var state: Dictionary = frame.state
	var loading := status == "completed" and frame.has("apply_load")
	var keep_changes := not loading and status in ["completed", "jumped"]
	var request: Dictionary = frame.request
	var preserve_future: bool = status == "completed" and request.get("after_load", false) and not frame.future.is_empty() \
		and not request.get("block_loaded_rollback", false) and state.history == history \
		and state.random_state == story_random.state() and state.ui_adjustments == ui_adjustments.state
	var retained := {}
	if keep_changes:
		for key in CONTEXT_LOCALS:
			if state.variables.has(key): variables[key] = state.variables[key]
			else: variables.erase(key)
		retained = {"variables": variables, "scopes": frame.scopes, "screens": frame.screens}
		state.random_state = story_random.state()
		state.ui_adjustments = ui_adjustments.state
		state.history = history
	restore_story_state(state, retained)
	session_read = frame.session_read
	running = frame.running
	checkpoints = frame.checkpoints
	future = [] if keep_changes else frame.future
	if keep_changes and request.get("block_loaded_rollback", false):
		checkpoints = checkpoints.slice(-1)
	transitions = frame.transitions
	queued_transitions = frame.queued
	events = frame.events
	if request.has("target") and status != "jumped" and not request.target.is_empty():
		expressions.error = ""
		expressions.assign(request.target, result, variables)
		if not expressions.error.is_empty():
			context_resolved.emit({"status": "failed", "value": null, "error": expressions.error}, request)
			abort(expressions.error)
			return false
	if keep_changes and not request.has("target") and not request.has("deferred_rollback") and not waiting.is_empty() and not checkpoints.is_empty():
		var updated := snapshot(true)
		if preserve_future and unchanged_load_store(state, updated):
			# The loaded checkpoint owns the fixed choice and its recorded continuation.
			future = frame.future
		else:
			checkpoints[-1] = updated
	publish_state_changes()
	context_resolved.emit({"status": status, "value": result, "error": diagnostic}, request)
	if loading:
		frame.apply_load.call()
		return false
	if status == "completed" and request.has("deferred_rollback") and request_rollback(request.deferred_rollback):
		return false
	if request.get("after_load", false) and status != "jumped":
		if consume_save_point():
			if inside_pump: return true
			resume_context_pump.call_deferred(restore_revision)
			return false
		presented.emit(waiting)
		return false
	if status == "jumped":
		running = true
		ip = label_address(jump)
		_label_entry_abnormal = true
		screens.erase(request.get("screen", ""))
		if waiting.get("op") == "screen": screens.erase(waiting.screen)
		clear_transient_images()
		waiting = {}
		interaction_state = {}
		reading_state = {}
	if (status == "jumped" or request.has("target")) and running:
		if inside_pump: return true
		resume_context_pump.call_deferred(restore_revision)
	return false

func resume_context_pump(revision: int) -> void:
	if running and restore_revision == revision: pump()

func pump() -> void:
	run_until_interaction()

func run_until_interaction(repeating := {}) -> void:
	if not waiting.is_empty() and waiting.get("op") != "transition":
		for name in screens.keys():
			if screens[name].get("transient", false): screens.erase(name)
	# Saves and rollback own story variables, never the independent persistent store.
	variables["persistent"] = persistent
	transitions = []
	events = []
	finish_dialogue(waiting)
	if not error.is_empty(): return
	if not waiting.is_empty(): clear_transient_images()
	var budget := 0
	var multiple_lines: Array[Dictionary] = []
	var pending_visual := {}
	var source: StoryProgram = program.get("instruction_source")
	while running and ip >= 0 and ip < StoryProgram.instruction_count(program):
		budget += 1
		if budget > instruction_budget:
			abort("Instruction budget exceeded.")
			return
		var module := source.read_module(instruction_address.x) if source != null else null
		var entry := StoryProgram.entry_at(program, instruction_address, module)
		if entry == null:
			abort("Cannot load story instruction %d. Rebuild the game." % ip)
			return
		var operation := entry.operation
		if not pending_visual.is_empty():
			# Stop on the last visual instruction so the next one runs once
			# after the effect, even when it belongs to another story module.
			if operation not in ["show", "scene", "hide", "transition"] and entry.operands.get("command") not in ["window show", "window hide", "window auto"]:
				if automatic_stage_transition(pending_visual): return
			pending_visual = {}
		var first_index := source.module_start(instruction_address.x) if source != null else 0
		var op: Dictionary
		if operation in ["jump", "call"] and not instruction_observer.is_valid():
			# Transfer targets and arguments can query their own statement.
			op = {"op": operation, "file": entry.source_file, "line": entry.source_line}
		else:
			op = module.global_record(entry.to_record(), first_index, instruction_address.y) if module != null else program.instructions[instruction_address.y]
		current_statement = op
		if instruction_observer.is_valid(): instruction_observer.call(op)
		if not running or not error.is_empty(): return
		if (program.get("story_random_required", false) or variables.config.get("auto_choice_delay") != null) and operation in ["say", "menu", "invoke", "statement"]:
			if operation != "say" or multiple_lines.is_empty(): statement_random_origin = story_random.state()
		var abnormal := _label_entry_abnormal
		_label_entry_abnormal = false
		if seen_allowed():
			for label in label_entries.get(ip, []): persistent.get_or_add("_rendot_seen_labels", {})[label] = true
		ip = first_index + entry.next_index if module != null and module.local_addresses and entry.next_index >= 0 else entry.next_index
		if entry.operands.get("transition_checkpoint", false): transition_checkpoint()
		if variables._window_auto and operation == "scene": auto_window("scene")
		match operation:
			"noop": pass
			"label":
				if not bind_label(op): return
				label_entered.emit(str(op.name), abnormal)
				if not running or not error.is_empty(): return
			"augment":
				expressions.error = ""
				expressions.augment(op.target, op.operator, op.value, variables)
				if not expressions.error.is_empty(): abort_at(op, expressions.error); return
			"set":
				var assigned = value(op.value)
				if not error.is_empty(): return
				if not NativeAPI.state_value_valid(assigned): abort_at(op, "Story state requires serializable values."); return
				expressions.assign(op.target, assigned, variables)
				if not expressions.error.is_empty(): abort_at(op, expressions.error); return
			"invoke":
				if execute_native_call(op, entry.expression): return
			"initialization":
				abort_at(op, "Initialization code reached during story execution.")
				return
			"say":
				var speech := op.duplicate(true)
				if repeating.get("id") == op.id and repeating.has("translation_index"):
					speech["translation_index"] = repeating.translation_index
				if not language_commands.is_empty():
					translated_media(speech)
					if not error.is_empty(): return
				if not prepare_speaker(speech):
					if not error.is_empty(): return
					continue
				apply_say_attributes(speech)
				if not error.is_empty(): return
				if speech.has("transition"):
					var transition = value(speech.transition)
					if transition is Dictionary and not transition.has("constructor"):
						if not queue_statement_transition(transition, op): return
					elif transition != null: transitions.append({"kind": "graph", "spec": transition, "stage": stage.duplicate(true)})
				if not program.get("literal_names", {}).has(speech.who) and (speech.who.begins_with('"') or speech.who.begins_with("'")):
					var name: String = speech.who.substr(1, speech.who.length() - 2)
					program.characters[speech.who] = {"name": name, "color": "#ffffff", "properties": {}, "nvl": false}
				if speech.who == "extend":
					voice_sustain_requested = true
					speech.who = caption.get("who", "")
					if expressions.truth(variables.get("_history", true)) and not history.is_empty() and history.back().id == caption.get("id", ""): pop_history()
					var prefix: String = caption.get("text", "").replace("{nw}", "")
					speech["extend_prefix"] = prefix
					speech["extend_from"] = extend_fragments()
					speech.text = prefix + speech.text
				if speech.who.is_empty() and program.characters.has("narrator"): speech.who = "narrator"
				var speaker: Dictionary = program.characters.get(speech.who, {})
				if speaker.get("properties", {}).get("kind") is String and speaker.properties.kind == "bubble":
					if not program.screens.has("bubble"): abort_at(op, "Register a bubble(who, what) screen."); return
					var issue := preload("res://addons/rendot/runtime/speech_bubble.gd").prepare(speech, speaker, variables.bubble)
					if not issue.is_empty(): abort_at(op, issue); return
				automatic_voice(speech)
				if not error.is_empty(): return
				begin_dialogue("nvl" if speaker.get("nvl", false) else "adv", speech.has("bubble"))
				variables._last_say_who = speech.who
				if entry.speaker == "extend":
					speech["substitutions"] = caption.get("substitutions", {}).duplicate()
					if program.characters.get(speech.who, {}).get("nvl", false) and not nvl.is_empty(): nvl.pop_back()
				capture_dialogue(speech)
				if dialogue_observer.is_valid(): dialogue_observer.call(op)
				var multiple: int = speech.get("multiple", 0)
				if multiple > 0:
					var index: int = speech.get("multiple_index", 0)
					if index != multiple_lines.size() + 1 or index > multiple:
						abort_at(op, "Cannot enter in the middle of multiple dialogue."); return
					if index == multiple: speech["multiple_lines"] = multiple_lines
				if entry.waits_for_advance and (multiple == 0 or speech.multiple_index == multiple):
					interact(speech)
					return
				if seen_allowed(): record_seen(seen_key(speech))
				record_dialogue_history(speech)
				if multiple > 0:
					var line := dialogue_record(speech)
					line.erase("id")
					multiple_lines.append(line)
				finish_dialogue(speech)
			"menu":
				var menu := op.duplicate(true)
				menu.choices = []
				menu["who"] = caption.get("who", "")
				menu["text"] = caption.get("text", "") if not caption.get("interact", true) else ""
				if not menu.text.is_empty(): menu["substitutions"] = caption.get("substitutions", {}).duplicate()
				menu["nvl"] = uses_nvl_menu(variables)
				if not variables.config.get("menu_include_disabled", false) is bool: abort_at(op, "Menu disabled-choice policy requires a Boolean value."); return
				if branch_menu_has_inputs(op) or variables.config.get("menu_include_disabled", false):
					if not prepare_branch_menu(menu, op): return
				else:
					begin_menu_dialogue(menu)
					for choice in op.choices:
						var selectable := expressions.truth(value(choice.condition))
						if not running: return
						if selectable: menu.choices.append(choice.duplicate(true))
				if not running: return
				if menu.choices.is_empty(): continue
				interact(menu)
				return
			"branch":
				for branch in op.branches:
					var matches := expressions.truth(value(branch[0]))
					if not running: return
					if matches:
						ip = int(branch[1])
						break
			"jump", "call":
				var target = value(entry.transfer_target())
				if not error.is_empty(): return
				if target is String and target.begins_with("."): target = entry.transfer_scope() + target
				var address := label_address(target)
				if address < 0:
					abort(entry.diagnostic("Unknown label: " + str(target)))
					return
				label_call_values = resolve_label_arguments(entry.transfer_arguments())
				if not error.is_empty(): return
				if operation == "call":
					stack.append(continuation(ip))
					dynamic_scopes.append({})
				_label_entry_abnormal = true
				ip = address
			"return":
				var returned = value(op.value)
				if not error.is_empty(): return
				restore_dynamic_scope()
				if not expressions.error.is_empty(): abort_at(op, expressions.error); return
				variables._return = returned
				if stack.is_empty():
					if not contexts.is_empty():
						if not NativeAPI.state_value_valid(returned): abort_at(op, "Context return requires serializable data."); return
						if close_context("completed", returned, "", "", true): continue
						return
					if not replay_stack.is_empty():
						if close_replay(true): continue
						return
					end()
					return
				var address = stack.pop_back()
				ip = label_address(address) if address is String else int(address)
				if ip < 0: abort_at(op, "Unknown return label: " + str(address)); return
			"scene", "show", "hide":
				update_stage(op)
				if variables.get("_scene_show_hide_transition") != null: pending_visual = op
			"transition":
				var transition = value(entry.expression)
				if not error.is_empty(): return
				if transition is Dictionary and not transition.has("constructor") and op.get("kind", "graph") == "graph":
					if not queue_statement_transition(transition, op): return
					if transition.get(null) != null and op.get("blocking", false):
						interact(op)
						return
				elif transition == null: transition_checkpoint()
				else:
					transitions.append({"kind": op.get("kind", "graph"), "spec": transition, "stage": stage.duplicate(true)})
					if op.get("blocking", false):
						interact(op)
						return
			"statement":
				if statement(op): return
			_:
				abort_at(op, "Unknown instruction: " + op.op)
				return
	if running: end()

func clear_dialogue_voice() -> void:
	audio.erase(dialogue_voice_channel)
	last_voice = {}
	voice_info = Voice.info()
	voice_sustain_requested = false

func automatic_voice(speech: Dictionary) -> void:
	var info := Voice.info()
	var tag = program.characters.get(speech.get("who", ""), {}).get("properties", {}).get("voice_tag")
	if not Voice.tag_valid(tag): abort("Character voice_tag requires a string or None."); return
	info.tag = tag
	var current: Dictionary = audio.get(dialogue_voice_channel, {})
	var pending: bool = current.get("pending_dialogue", false)
	var pattern = variables.config.get("auto_voice")
	var identifier = speech.get("story_id") if speech.has("voice_asset") else speech.get("identifier")
	var path: String = speech.get("voice_asset", "")
	if not speech.has("voice_asset") and pattern is String and not pattern.is_empty() and identifier != null:
		path = pattern.replace("{id}", str(identifier))
	if pending:
		speech["source_voice"] = current.get("original_asset", current.asset)
		if current.get("voice_tag") != null: info.tag = current.voice_tag
	if not source_voice_enabled:
		var original: String = speech.get("source_voice", path)
		var replacement: String = localized_voice.call(speech, original) if localized_voice.is_valid() else ""
		if variables.config.get("has_voice", true) and not replacement.is_empty():
			if not pending or current.get("stopped", false) or current.asset != replacement:
				command_audio("play", dialogue_voice_channel, replacement, {"loop": false, "localized": true})
				current = audio[dialogue_voice_channel]
			current.erase("pending_dialogue")
			current["voice_tag"] = info.tag
			last_voice = current.duplicate(true)
			info.filename = replacement
		elif (voice_sustain_requested or variables.preferences.get("voice_sustain", false)) and not last_voice.is_empty() and not current.get("stopped", false):
			info.filename = last_voice.asset
			info.tag = last_voice.get("voice_tag")
			info.sustain = true
		else:
			clear_dialogue_voice()
		voice_info = info
		voice_sustain_requested = false
		return
	if not pending and speech.has("source_voice") and variables.config.get("has_voice", true):
		command_audio("play", dialogue_voice_channel, speech.source_voice, {"loop": false})
		current = audio[dialogue_voice_channel]
		pending = true
	if not pending and not path.is_empty(): info.auto_filename = path
	if not variables.config.get("has_voice", true):
		audio.erase(dialogue_voice_channel); last_voice = {}; voice_info = info; voice_sustain_requested = false; return
	if pending:
		current.erase("pending_dialogue")
		current["voice_tag"] = current.get("voice_tag") if current.get("voice_tag") != null else tag
		info.tag = current.voice_tag; info.filename = current.asset
	elif not path.is_empty() and not preload("res://addons/rendot/runtime/asset_catalog.gd").resolve(available_assets, path).is_empty():
		if current.get("automatic", false) and current.get("identifier") == identifier and not last_voice.is_empty():
			info.filename = last_voice.asset; info.tag = last_voice.get("voice_tag"); info.sustain = true
		else:
			command_audio("play", dialogue_voice_channel, path, {"loop": false})
			current = audio[dialogue_voice_channel]; current.erase("pending_dialogue")
			current["automatic"] = true; current["identifier"] = identifier; current["voice_tag"] = tag; info.filename = path
	elif (voice_sustain_requested or variables.preferences.get("voice_sustain", false)) and not last_voice.is_empty():
		info.filename = last_voice.asset; info.tag = last_voice.get("voice_tag"); info.sustain = true
	else: audio.erase(dialogue_voice_channel)
	if info.filename != null and not info.sustain: last_voice = audio[dialogue_voice_channel].duplicate(true)
	elif info.filename == null: last_voice = {}
	voice_info = info; voice_sustain_requested = false

func replay_voice() -> void:
	if last_voice.is_empty(): return
	audio_revision += 1
	var spec := last_voice.duplicate(true); spec.serial = audio_revision; spec.position = 0.0
	spec.erase("completed"); spec.erase("stopped"); spec.erase("pending_dialogue"); spec.queue = []
	audio[dialogue_voice_channel] = spec

func images_for(name: String) -> Dictionary:
	return images_by_tag.get(name.get_slice(" ", 0), {})

func index_program() -> void:
	save_rebase_index.clear()
	label_entries = {}
	for label in program.labels: label_entries.get_or_add(int(program.labels[label]), []).append(label)
	image_catalog = program.images.duplicate()
	for name in program.get("automatic_images", []): image_catalog.get_or_add(name, {})
	for name in native_image_names: image_catalog.get_or_add(name, {})
	for name in program.get("native_appearances", {}): image_catalog[name] = {"appearance": program.native_appearances[name]}
	images_by_tag.clear()
	for name: String in image_catalog:
		images_by_tag.get_or_add(name.get_slice(" ", 0), {})[name] = image_catalog[name]
	for name in program.get("native_appearances", {}):
		if not " " in name and program.native_appearances[name].has("flow"):
			images_by_tag[name] = {name: image_catalog[name]}

func missing_stage_sprite(name: String) -> bool:
	return name != "black" and not image_catalog.has(name) and StageCalls.is_optional_sprite(name, character_stage_tags, images_for(name)) and AssetCatalog.resolve(available_assets, name).is_empty()

func resolve_image_attributes(requested: String, current := "", allow_missing_image := false, motions := []) -> String:
	var images := images_for(requested)
	var selected := ImageAttributes.select(images, requested, current)
	if selected.has("motions"): motions.append_array(selected.motions)
	if not selected.error.is_empty(): abort(selected.error)
	elif selected.image.is_empty():
		if allow_missing_image and ImageAttributes.appearance(images, requested).is_empty():
			if not current.is_empty() and missing_stage_sprite(current):
				var previous := ImageAttributes.select({current: {}}, requested, current)
				if not previous.image.is_empty(): return previous.image
			return requested
		if selected.known: abort("No image matches attributes: " + requested)
	return selected.image if not selected.image.is_empty() else requested

func character_image_key(who: String) -> String:
	var properties: Dictionary = program.characters.get(who, {}).get("properties", {})
	var tag = properties.get("image", "")
	if tag == null or tag == "": return ""
	var layer_name = properties.get("image_layer")
	if layer_name == null and tag is String: layer_name = default_stage_layer(tag)
	if not tag is String or not tag.is_valid_identifier() or not layer_name is String or layer_name not in image_layers:
		abort("Character image requires an image tag and a configured image_layer: " + who)
		return ""
	return StageState.key(tag, layer_name)

func flow_side_key(family: String) -> String:
	var tag := family.get_slice(" ", 1)
	var speaker := character_image_key(str(variables.get("_last_say_who", "")))
	if speaker == tag or speaker.ends_with("::" + tag): return speaker
	return StageState.key(tag, default_stage_layer(tag))

func flow_side_appearance(family: String, key: String, requested: Array = []) -> Dictionary:
	var profile: Dictionary = program.get("native_appearances", {}).get(family, {})
	if not profile.has("flow_actor"): return {}
	var prior: String = character_attributes.get(key, stage_image(key))
	var selected := Flow.portrait_selection(profile, prior, requested)
	if not selected.error.is_empty():
		abort(selected.error)
		return {}
	return {"name": family, "profile": profile, "attributes": selected.attributes, "motions": selected.motions}

func sync_flow_side(key: String) -> void:
	var state: Dictionary = stage.get("flow_side", {}).get(key, {})
	if not state.is_empty(): Flow.change_costume(state, flow_side_appearance(state.family, key))

func stage_image(key: String) -> String:
	return stage.background if key == stage.get("background_tag", "") else str(stage.sprites.get(key, ""))

func set_say_image(key: String, image: String, speech: Dictionary) -> void:
	var layer_name := key.get_slice("::", 0) if key.contains("::") else "master"
	var tag := key.get_slice("::", 1) if key.contains("::") else key
	update_stage({"op": "show", "image": image, "tag": tag, "layer": layer_name, "image_expression": null, "zorder": null, "at": [], "atl": null, "behind": [], "id": speech.get("id", "say_attributes"), "file": speech.get("file", ""), "line": speech.get("line", 1)}, true)

func apply_say_attributes(speech: Dictionary) -> void:
	var attributes: Array = speech.attributes if speech.get("attributes") is Array else []
	var temporary: Array = speech.get("temporary_attributes", [])
	var speaking = variables.config.get("speaking_attribute") if speech.get("interact", true) else null
	if attributes.is_empty() and temporary.is_empty() and speaking == null: return
	var who: String = speech.who
	if who == "extend": who = caption.get("who", "")
	if who.is_empty(): who = "narrator"
	var key := character_image_key(who)
	if not error.is_empty(): return
	if key.is_empty():
		if not attributes.is_empty() or not temporary.is_empty(): abort_at(speech, "Dialogue attributes require Character(image=...).")
		return
	if speaking != null:
		if not speaking is String or not speaking.is_valid_identifier():
			abort_at(speech, "config.speaking_attribute requires a single attribute or None.")
			return
		# Keep source attributes intact for translation IDs and saved statement matching.
		speech["speaking_attribute"] = speaking
		temporary = [speaking] + temporary
	# Keep the contribution of this one line reversible across a speaker or
	# expression edit. The rest of the scene belongs to the saved snapshot.
	if not attributes.is_empty():
		speech["prior_appearance"] = {"key": key, "image": stage_image(key), "attributes": character_attributes.get(key)}
	apply_character_attributes(key, attributes, speech)
	if not error.is_empty() or temporary.is_empty(): return
	temporary_attributes_restore = {"key": key, "image": stage_image(key), "attributes": character_attributes.get(key)}
	var controls = stage.get("flow_side" if stage_image(key).is_empty() else "flow", {}).get(key)
	if controls != null: temporary_attributes_restore.flow = controls.duplicate(true)
	apply_character_attributes(key, temporary, speech)

func apply_character_attributes(key: String, attributes: Array, speech: Dictionary) -> void:
	if attributes.is_empty(): return
	var tag := key.get_slice("::", 1) if key.contains("::") else key
	var current := stage_image(key)
	if not current.is_empty():
		# An alias identifies the actor; its currently displayed name identifies the image family.
		var motions := []
		var image := resolve_image_attributes(current.get_slice(" ", 0) + " " + " ".join(attributes), current, true, motions)
		if error.is_empty() and not image.is_empty():
			set_say_image(key, image, speech)
			if not motions.is_empty(): Flow.play(stage, key, ImageAttributes.appearance(images_for(image), image), motions)
		return
	var prior := str(character_attributes.get(key, tag))
	if not variables.config.get("say_attributes_use_side_image", true):
		character_attributes[key] = tag + " " + " ".join(attributes)
		sync_flow_side(key)
		return
	var prefix = variables.config.get("side_image_prefix_tag", "side")
	if not prefix is String or not prefix.is_valid_identifier():
		abort_at(speech, "Expected an image tag in config.side_image_prefix_tag."); return
	var portrait := flow_side_appearance(prefix + " " + tag, key, attributes)
	if not error.is_empty(): return
	if not portrait.is_empty():
		character_attributes[key] = " ".join([tag] + portrait.attributes)
		Flow.play(stage, key, portrait, portrait.motions)
		sync_flow_side(key)
		return
	var selected := ImageAttributes.select(images_for(prefix), prefix + " " + tag + " " + " ".join(attributes), prefix + " " + prior, false)
	if not selected.error.is_empty(): abort_at(speech, selected.error); return
	if not selected.image.is_empty(): character_attributes[key] = selected.image.trim_prefix(prefix + " "); return
	if not ImageAttributes.appearance(images_for(prior), prior).is_empty():
		var resolved := resolve_image_attributes(prior.get_slice(" ", 0) + " " + " ".join(attributes), prior)
		if error.is_empty(): character_attributes[key] = resolved
		return
	var parts := ImageAttributes.words(prior)
	if not parts.is_empty(): parts.pop_front()
	var change := ImageAttributes.changes(parts, attributes)
	var result: Array = change.required.duplicate()
	for attribute in change.optional:
		if attribute not in result: result.append(attribute)
	character_attributes[key] = tag + (" " + " ".join(result) if not result.is_empty() else "")

func finish_dialogue(speech: Dictionary) -> void:
	if speech.get("op") == "say" and clears_nvl(speech): nvl.clear()
	if temporary_attributes_restore.is_empty(): return
	var record := temporary_attributes_restore
	temporary_attributes_restore = {}
	if not record.image.is_empty() and not stage_image(record.key).is_empty(): set_say_image(record.key, record.image, waiting)
	if record.attributes == null: character_attributes.erase(record.key)
	else: character_attributes[record.key] = record.attributes
	Flow.restore_temporary(stage, record)
	sync_flow_side(record.key)

func seen_key(op: Dictionary) -> String:
	var identifier = op.get("identifier")
	if op.get("op") == "say" and identifier is String and not identifier.is_empty(): return "dialogue/" + identifier
	return "interaction/%s/%s" % [program.get("hash", ""), op.id]

func record_seen(key: String) -> void:
	if key.begins_with("dialogue/"):
		var tlid := key.trim_prefix("dialogue/")
		if not translation_seen(tlid):
			newly_read[tlid] = true
			seen_count = -1
		seen.erase("translation/" + tlid)
	seen[key] = true
	session_seen[key] = true

# Translation overrides do not change the skip history of a statement.
func translation_seen(tlid: String) -> bool:
	return seen.get("translation/" + tlid, seen.has("dialogue/" + tlid))

func dialogue_count(read_only: bool) -> int:
	var ids = program.get("dialogue_ids", [])
	if not read_only: return ids.size()
	if seen_count < 0:
		seen_count = 0
		for tlid in ids:
			if translation_seen(tlid): seen_count += 1
	return seen_count

func translation_identifier() -> Variant:
	if initializing or not running: return null
	if current_statement.get("op") == "say": return current_statement.get("identifier")
	if current_statement.get("op") == "menu" and not caption.get("interact", true): return caption.get("identifier")
	return null

func translation_info(identifier: Variant, language: Variant) -> Variant:
	if identifier == null: identifier = translation_identifier()
	if identifier == null: return null
	var tlid: String = identifier.replace(".", "_")
	var ids = program.get("dialogue_ids", {})
	var location: Dictionary = ids.get(tlid, {}) if ids is Dictionary else {}
	var line := {}
	if not location.is_empty():
		line = StoryProgram.instruction(program, int(location.address))
	elif current_statement.get("op") == "say" and current_statement.get("identifier") == tlid:
		line = current_statement
	if language != null:
		if not presentation_calls.is_valid(): return null
		var localized: Dictionary = presentation_calls.call("story.get_translation_info", [tlid, language, line], {})
		return localized.get("value")
	if line.is_empty() or line.get("identifier") != tlid: return null
	var code := preload("res://addons/rendot/language/dialogue_code.gd").statement(line, location.get("explicit", false))
	return {"identifier": tlid, "language": null, "filename": line.file, "linenumber": line.line, "source": [code]}

func statement_value(name: String) -> Variant:
	var op := current_statement
	if op.is_empty() or initializing or not running: return null
	var say: bool = op.get("op") == "say"
	var properties: Dictionary = program.characters.get(op.get("who", ""), {}) if say else {}
	match name:
		"story.get_statement_info":
			return {"filename": op.get("file"), "linenumber": op.get("line"), "tlid": op.get("identifier") if say else null}
		"story.get_statement_name":
			if say and properties.get("nvl", false): return "say-nvl"
			if op.get("op") in ["set", "augment", "invoke"]: return "python"
			return op.get("command", op.get("op"))
		"story.get_say_attributes":
			if say and not op.get("attributes", []).is_empty(): return op.attributes.duplicate()
	return null

func interact(op: Dictionary, continuing_translation := false) -> void:
	if suppress_rollback_effects:
		transitions = []
		queued_transitions = {}
		suppress_rollback_effects = false
	wait_restored = false
	if op.op == "pause":
		window_state.display = window_state.mode if variables._window and not window_state.get("shown", false) else "none"
		window_state["text"] = false
	window_state.erase("shown")
	window_state.visible = variables._window
	window_state.auto = variables._window_auto
	if op.get("op") not in ["say", "transition"]:
		automatic_voice({})
		if not error.is_empty(): return
	interaction_state = {}
	waiting = op.duplicate(true)
	if not pending_menu.is_empty() and op.op != "transition":
		if op.op != "menu": waiting["choice_overlay"] = pending_menu
		pending_menu = {}
	if not active_menu().is_empty() and not continuing_translation:
		var delay = variables.config.get("auto_choice_delay")
		if delay != null and delay > 0:
			var candidates := []
			var items: Array = active_menu().choices
			for index in items.size():
				if items[index].get("selectable", true): candidates.append(index)
			if not candidates.is_empty():
				# Draw once at entry. The checkpoint retains both the choice and the RNG state.
				waiting["auto_choice"] = {"index": story_random.invoke("choice", [candidates], {}), "remaining":float(delay)}
	if contexts.is_empty():
		rollback_sequence += 1
		waiting["rollback_identifier"] = rollback_sequence
	if op.has("substitutions"): waiting.substitutions = op.substitutions
	var key := seen_key(op)
	waiting["seen_before"] = op.get("seen_before", false) if continuing_translation else seen.has(key)
	# A translated line may be marked as read independently of the statement.
	if not continuing_translation and key.begins_with("dialogue/") and seen.get("translation/" + op.identifier, false):
		waiting["translation_seen_before"] = true
	current_statement = waiting
	if not continuing_translation: session_read = session_seen.has(key)
	if seen_allowed(): record_seen(key)
	# Menu captions were already recorded by their non-interacting say instruction.
	if op.get("op") != "menu" or caption.get("interact", true): record_dialogue_history(waiting)
	if not error.is_empty(): return
	if not queued_transitions.is_empty():
		# A simultaneous "with" supplies a default-priority whole-stage effect.
		if not transitions.is_empty() and transitions.back().kind == "graph":
			var spec: Dictionary = transitions.back().spec
			if preload("res://addons/rendot/language/compound_transition.gd").error(spec, true).is_empty():
				transitions.pop_back()
				if not queue_statement_transition(spec, op): return
		transitions.append({"kind": "queued", "requests": queued_transitions})
		queued_transitions = {}
	# Only a statement that drew randomness needs its initial generator state on re-entry.
	if not continuing_translation and not statement_random_origin.is_empty() and statement_random_origin != story_random.state():
		waiting["restart_random"] = statement_random_origin
	statement_random_origin = {}
	if not audio_queue_methods.is_empty():
		for channel in audio_queue_methods.keys():
			fill_audio_queue(channel)
			if not error.is_empty(): return
	var checkpoint := snapshot(true)
	# A mid-page save can restore this line until the player advances.
	if not checkpoints.is_empty() and intermediate_nvl_line(checkpoints.back()): checkpoints.pop_back()
	checkpoints.append(checkpoint)
	if checkpoints.size() > rollback_limit: checkpoints.pop_front()
	publish_state_changes(checkpoint.variables)
	presented.emit(waiting)

func extend_fragments() -> Array:
	if not caption.has("text"): return []
	var prefix: String = caption.get("extend_prefix", "")
	var fragments: Array = caption.get("extend_from", []).duplicate()
	if not caption.has("extend_from") and not prefix.is_empty(): fragments.append({"text": prefix})
	fragments.append({"text": str(caption.text).trim_prefix(prefix), "id": caption.get("id", ""),
		"identifier": caption.get("identifier", ""), "story_id": caption.get("story_id", ""),
		"translation_index": caption.get("translation_index", 0)})
	if caption.has("multiple"): fragments.back()["multiple"] = caption.multiple
	return fragments

func prepare_speaker(speech: Dictionary) -> bool:
	var speaker: String = speech.who
	if speaker.is_empty(): speaker = "narrator"
	var descriptor: Dictionary = program.characters.get(speaker, {})
	var properties: Dictionary = descriptor.get("properties", {})
	var condition = properties.get("condition")
	if condition != null:
		if not program.expressions.has(condition):
			abort_at(speech, "Uncompiled character condition for " + speaker)
			return false
		if not expressions.truth(value(program.expressions[condition])):
			if speech.has("multiple") and error.is_empty():
				abort_at(speech, "A conditional speaker cannot be omitted from multiple dialogue.")
			return false
	if properties.get("dynamic", false):
		if not program.expressions.has(descriptor.name):
			abort_at(speech, "Uncompiled dynamic character name for " + speaker)
			return false
		var name = value(program.expressions[descriptor.name])
		if not error.is_empty(): return false
		if name != null and not name is String:
			abort_at(speech, "A dynamic character name must be a string or None.")
			return false
		speech.get_or_add("substitutions", {})["dynamic_name"] = "" if name == null else name
	return true

func clears_nvl(speech: Dictionary) -> bool:
	var speaker: Dictionary = program.characters.get(speech.get("who", ""), {})
	return speaker.get("nvl", false) and speaker.properties.get("clear", false)

func nvl_page_end(speech: Dictionary, position: int) -> bool:
	if clears_nvl(speech): return true
	# Inspect upcoming instructions without evaluating expressions or running stage actions.
	for _step in 10:
		var op := StoryProgram.instruction(program, position)
		match op.get("op"):
			"statement":
				if op.command == "nvl clear": return true
				if op.command in ["call screen", "pause"]: return false
			"jump":
				if op.target.get("type") != "Constant" or not op.target.value is String: return false
				var target: String = op.target.value
				if target.begins_with("."): target = op.get("global_label", "") + target
				position = label_address(target)
				continue
			"say":
				if op.interact: return false
			"scene", "show", "hide", "label", "noop", "transition": pass
			_: return false
		position = op.next
	return false

func dialogue_prompts(speech: Dictionary, speaker: Dictionary) -> Dictionary:
	var properties: Dictionary = speaker.get("properties", {})
	if not speaker.get("nvl", false): return properties
	var marker = properties.get("page_ctc")
	if marker == null: marker = variables.config.get("nvl_page_ctc")
	if marker == null or not nvl_page_end(speech, ip): return properties
	var result := properties.duplicate()
	result.ctc = marker
	result.ctc_position = properties.get("page_ctc_position")
	if result.ctc_position == null: result.ctc_position = variables.config.get("nvl_page_ctc_position", "nestled")
	return result

func capture_dialogue(speech: Dictionary) -> void:
	var substitutions: Dictionary = speech.get_or_add("substitutions", {})
	caption = speech.duplicate(true)
	caption.substitutions = substitutions
	if program.characters.get(speech.get("who", ""), {}).get("nvl", false):
		var entry := {"who": speech.who, "text": speech.text, "id": speech.id, "identifier": speech.get("identifier"), "translation_index": speech.get("translation_index", 0), "substitutions": substitutions}
		for key in ["story_id", "extend_prefix", "extend_from", "multiple"]:
			if speech.has(key): entry[key] = speech[key]
		nvl.append(entry)
		var limit = variables.config.get("nvl_list_length")
		if limit != null and int(limit) > 0:
			while nvl.size() > int(limit): nvl.pop_front()

func dialogue_record(op: Dictionary) -> Dictionary:
	var entry := {"who": op.get("who", ""), "text": op.text, "id": op.id, "identifier": op.get("identifier"), "translation_index": op.get("translation_index", 0)}
	for key in ["story_id", "extend_prefix", "extend_from", "multiple", "substitutions"]:
		if op.has(key): entry[key] = op[key]
	return entry

func story_history() -> Array:
	# Read detached rows from the current timeline, including after rollback.
	var rows := []
	for item in history:
		if item.has("display"):
			rows.append(item.display.duplicate(true))
		else:
			var speaker: Dictionary = program.characters.get(item.who, {})
			var name: String = item.get("substitutions", {}).get("dynamic_name", speaker.get("name", ""))
			rows.append({"who": name, "what": item.text, "who_args": {"color": speaker.get("color", "#ffffff")}, "what_args": {}, "window_args": {}})
		rows.back()["rollback_identifier"] = item.get("rollback_identifier")
	return rows

func record_dialogue_history(op: Dictionary) -> void:
	if op.get("text", "") != "" and expressions.truth(variables.get("_history", true)):
		var entry := dialogue_record(op)
		entry["rollback_identifier"] = op.get("rollback_identifier")
		if presentation_calls.is_valid():
			var record: Dictionary = presentation_calls.call("rendot.history_record", [entry], {})
			if record.get("handled", false): entry["display"] = record.value
		if preload("res://addons/rendot/language/text_alternatives.gd").has_done(entry.get("display", {}).get("what", op.text)): return
		var limit = history_limit if history_limit >= 0 else variables.config.get("history_length", 250)
		append_history(entry, -1 if limit == null else maxi(0, int(limit)))

func stage_transforms(op: Dictionary, items: Array) -> Array:
	var transforms := []
	for item in items:
		var transform = value(item)
		if not error.is_empty(): return []
		var problem := stage_transform_error(transform)
		if not problem.is_empty(): abort_at(op, problem); return []
		transforms.append(transform)
	return transforms

func update_layer(op: Dictionary) -> void:
	var data: Dictionary = op.data
	if data.layer not in image_layers: abort_at(op, "Unknown stage layer: " + data.layer); return
	var key: String = ("camera/" if op.command == "camera" else "layer/") + data.layer
	var records: Dictionary = stage.get_or_add("layer_transforms", {})
	if data.at.is_empty() and data.atl == null:
		records.erase(key)
		return
	var transforms := stage_transforms(op, data.at)
	if not error.is_empty(): return
	var origin: Dictionary = {} if data.get("reset", false) else records.get(key, {}).get("live", {})
	records[key] = {"id": op.id, "at": transforms, "atl": data.atl, "elapsed": 0.0, "origin": origin, "live": origin}

func default_stage_layer(tag: String) -> String:
	return StageState.default_layer(variables.config, stage.get("sticky_tags", {}), tag)

func stage_settings_error(settings: Dictionary) -> String:
	if settings.has("layers") and StageState.stage_list(settings.layers) != stage_layers: return "Configure the layer order in GameConfig.stage_layers."
	if settings.get("default_tag_layer", "master") not in image_layers: return "config.default_tag_layer requires a configured stage layer."
	for field in ["sticky_positions", "preserve_zorder", "scene_clears_layer_at_list"]:
		if settings.has(field) and not settings[field] is bool: return "config." + field + " requires a Boolean."
	for field in ["sticky_layers", "menu_clear_layers", "transient_layers"]:
		var names = settings.get(field, [])
		if not names is Array or not names.all(func(layer): return layer in image_layers): return "config." + field + " requires a list of configured stage layers."
	for field in ["tag_layer", "tag_zorder", "tag_transform"]:
		var entries = settings.get(field, {})
		if not entries is Dictionary: return "config." + field + " requires a tag dictionary."
		for tag in entries:
			if not tag is String or tag.is_empty(): return "config." + field + " requires nonempty tag names."
			var item = entries[tag]
			if field == "tag_layer" and item not in image_layers: return "Unknown stage layer for " + tag + " in config.tag_layer."
			if field == "tag_zorder" and not item is int: return "config.tag_zorder requires integer priorities."
			if field != "tag_transform" or item == null: continue
			for transform in (item if item is Array else [item]):
				if not transform is Dictionary or not (transform.has("transform") or transform.get("constructor") in ["Transform", "Position"]): return "config.tag_transform requires stage transforms."
				var problem := stage_transform_error(transform)
				if not problem.is_empty(): return problem
	return ""

func clear_image_layer(layer_name: String, op: Dictionary) -> void:
	if layer_name == "master": stage.erase("world3d")
	StageState.clear_layer(stage, layer_name, variables.config.scene_clears_layer_at_list)
	for key in stage.get("flow_side", {}).keys():
		if (key.get_slice("::", 0) if key.contains("::") else "master") == layer_name: stage.flow_side.erase(key)
	if stage_observer.is_valid(): stage_observer.call(op, layer_name, "", "")
	for key in character_attributes.keys():
		if (str(key).get_slice("::", 0) if str(key).contains("::") else "master") == layer_name: character_attributes.erase(key)

func clear_transient_images() -> void:
	for layer_name in variables.config.transient_layers:
		clear_image_layer(layer_name, {})
	for key in stage.get("transient_tags", {}):
		if not stage.sprites.has(key) and key != stage.get("background_tag"): continue
		var layer_name := StageState.layer(stage, key)
		StageState.erase(stage, key)
		character_attributes.erase(key)
		if stage_observer.is_valid(): stage_observer.call({}, layer_name, key, "")
	stage.erase("transient_tags")

# Only event blocks on a stage transform receive stage lifecycle events.
# Never save executable handler bodies in a retiring visual.
func stage_handlers(descriptor: Dictionary, event: String) -> Dictionary:
	var selected := {}
	var items: Array = descriptor.get("at", [])
	if descriptor.has("call_atl"): items = items + [descriptor.call_atl]
	for item in items:
		if not item is Dictionary or not program.transforms.has(item.get("transform")): continue
		var handlers := StageState.handlers(program.transforms[item.transform].atl)
		if handlers.has(event) or event == "replace" and handlers.has("show"): selected.get_or_add("at", []).append(item)
	if descriptor.has("event_source"):
		var handlers := StageState.handlers(descriptor.atl)
		if handlers.has(event) or event == "replace" and handlers.has("show"): selected["event_source"] = descriptor.event_source
	return selected

func retire_stage_image(tag: String, image: String, event: String) -> void:
	var handlers := stage_handlers(stage.transforms.get(tag, {}), event)
	if handlers.is_empty(): return
	var key := event + "/" + tag
	var layer := StageState.layer(stage, tag)
	var record := {
		"tag": tag, "layer": layer, "event": event, "image": image, "elapsed": 0.0,
		"origin": stage.live_properties.get(tag, {}).duplicate(true), "handlers": handlers,
		"background": tag == stage.get("background_tag") or stage.get("scene_tags", {}).has(tag),
		"zorder": stage.get("zorders", {}).get(tag, 0), "index": stage.draw_order.find(tag)
	}
	if stage.get("visual_overrides", {}).has(tag): record["visual"] = stage.visual_overrides[tag]
	elif stage.get("displayables", {}).has(image): record["visual"] = stage.displayables[image]
	stage.get_or_add("exits", {})[key] = record

func update_stage(op: Dictionary, resolved_image := false) -> void:
	var settings: Dictionary = variables.config
	var layer_name := StageState.op_layer(settings, stage.get("sticky_tags", {}), op)
	if layer_name not in image_layers: abort_at(op, "Unknown stage layer: " + layer_name + ". Configure GameConfig.stage_layers."); return
	var name: String = op.image
	var displayable_value = null
	if op.image_expression != null:
		displayable_value = value(op.image_expression)
		if not error.is_empty(): return
		if op.has("text_image"):
			if not displayable_value.args[0] is String:
				abort_at(op, op.text_image + " requires a string.")
				return
			if text_templates.has(op.text_image): displayable_value.kwargs = text_templates[op.text_image].duplicate(true)
			displayable_value["text_image"] = op.text_image
			displayable_value["substitutions"] = {}
			if displayable_value.kwargs.get("substitute", true):
				var scanner := preload("res://addons/rendot/language/text_substitution.gd").new()
				scanner.render(translated_string(displayable_value.args[0]), variables, expressions, program.expressions, translated_string, displayable_value.substitutions)
				if not scanner.error.is_empty(): abort_at(op, scanner.error); return
		name = displayable_value if displayable_value is String else "@" + str(op.id)
	var tag: String = op.tag if op.tag != null else name.get_slice(" ", 0)
	var plain_tag := tag
	tag = StageState.key(tag, layer_name)
	var zorder = value(op.zorder) if op.get("zorder") is Dictionary else op.get("zorder")
	if not error.is_empty(): return
	if zorder != null and not zorder is int: abort_at(op, "Stage zorder requires a native integer."); return
	var transforms := stage_transforms(op, op.at)
	if not error.is_empty(): return
	var call_atl = op.get("call_atl")
	if call_atl != null:
		if not program.transforms.has(call_atl.transform): abort_at(op, "Expected a declared ATL transform for stage.show."); return
		var problem := stage_transform_error(call_atl)
		if not problem.is_empty(): abort_at(op, problem); return
	if not stage.has("order"): stage["order"] = stage.sprites.keys()
	if not stage.has("draw_order"): stage["draw_order"] = StageState.ordered(stage, image_layers)
	if op.op == "scene": clear_image_layer(layer_name, op)
	if not stage.has("transforms"): stage["transforms"] = {}
	if not stage.has("order"): stage["order"] = []
	if not stage.has("animation_clocks"): stage["animation_clocks"] = {}
	if not stage.has("live_properties"): stage["live_properties"] = {}
	if not stage.has("origins"): stage["origins"] = {}
	if name.is_empty(): return
	var current_image := stage_image(tag)
	var visual = op.get("what")
	var motions := []
	if op.op != "hide" and op.image_expression == null and visual == null and not resolved_image:
		name = resolve_image_attributes(name, current_image if not current_image.is_empty() else str(character_attributes.get(tag, "")), true, motions)
		if name.is_empty() or not error.is_empty(): return
	if op.op != "hide":
		var exits: Dictionary = stage.get("exits", {})
		exits.erase("hide/" + tag)
		exits.erase("replaced/" + tag)
	if not current_image.is_empty():
		retire_stage_image(tag, current_image, "hide" if op.op == "hide" else "replaced")
	if displayable_value != null and not displayable_value is String: stage.get_or_add("displayables", {})[name] = displayable_value
	var appearance := ImageAttributes.appearance(images_for(name), name)
	var prior_appearance := ImageAttributes.appearance(images_for(current_image), current_image)
	var visual_changed: bool = visual != stage.get("visual_overrides", {}).get(tag)
	if visual != null: stage.get_or_add("visual_overrides", {})[tag] = visual.duplicate(true) if visual is Dictionary else visual
	else: stage.get("visual_overrides", {}).erase(tag)
	var reused_appearance: bool = not visual_changed and visual == null and not appearance.is_empty() and prior_appearance.get("name") == appearance.name
	if op.op == "hide": stage.get("flow_side", {}).erase(tag)
	else: Flow.show(stage, tag, appearance if visual == null else {}, reused_appearance, motions)
	var actors: Dictionary = stage.get("native_actors", {})
	if reused_appearance and actors.has(tag):
		actors[tag].asset = name
		actors[tag].state["data"] = {"attributes": appearance.attributes.duplicate()}
	elif current_image != name or visual_changed: actors.erase(tag)
	if op.op == "hide" or visual_changed or current_image != name and not reused_appearance:
		var clocks: Dictionary = stage.get("media_clocks", {})
		for key in clocks.keys():
			if key.begins_with(tag + "/"): clocks.erase(key)
	if visual_changed or stage.sprites.get(tag) != name or not op.at.is_empty() or op.atl != null or call_atl != null:
		stage.origins[tag] = stage.live_properties.get(tag, {}).duplicate(true)
		for key in stage.animation_clocks.keys():
			if key.begins_with(tag + "/"): stage.animation_clocks.erase(key)
	if op.op == "hide":
		StageState.erase(stage, tag)
		character_attributes.erase(tag)
		if stage_observer.is_valid(): stage_observer.call(op, layer_name, tag, "")
		return
	if op.get("transient", false): stage.get_or_add("transient_tags", {})[tag] = true
	if layer_name in settings.sticky_layers:
		stage.get_or_add("sticky_tags", {})[plain_tag] = layer_name
	if zorder == null:
		if not settings.preserve_zorder: zorder = 0
		elif current_image.is_empty(): zorder = settings.tag_zorder.get(plain_tag)
	stage.get_or_add("tag_clocks", {}).get_or_add(tag, 0.0)
	if tag == stage.get("background_tag", "") or op.op == "scene" and layer_name == "master":
		stage.background = name
		stage["background_tag"] = tag
	else:
		stage.sprites[tag] = name
	if current_image != name: StageState.release_displayable(stage, current_image)
	stage.get_or_add("layers", {})[tag] = layer_name
	character_attributes[tag] = name
	if zorder != null: stage.get_or_add("zorders", {})[tag] = zorder
	var draw: Array = stage.draw_order
	if tag not in draw: draw.append(tag)
	var insertion := -1
	var priority: int = stage.get("zorders", {}).get(tag, 0)
	for other in op.behind:
		other = StageState.key(str(other), layer_name)
		if other == tag or other not in draw or stage.get("zorders", {}).get(other, 0) != priority: continue
		var index := draw.find(other)
		if insertion < 0 or index < insertion: insertion = index
	if insertion >= 0:
		var prior := draw.find(tag)
		draw.erase(tag)
		draw.insert(insertion - (1 if prior < insertion else 0), tag)
	stage.order = draw.filter(func(actor): return stage.sprites.has(actor))
	if op.op == "scene" and layer_name != "master": stage.get_or_add("scene_tags", {})[tag] = true
	if seen_allowed(): persistent.get_or_add("_rendot_seen_images", {})[name] = true
	var transform: Dictionary = stage.transforms.get(tag, {})
	if transform.has("call_atl"): transform.erase("call_atl")
	var sticky_position: bool = settings.sticky_positions and not transform.get("inherited", false) and not transform.get("at", []).is_empty()
	if transforms.is_empty() and not sticky_position:
		var placement = settings.tag_transform.get(plain_tag)
		if placement != null: transforms = (placement if placement is Array else [placement]).duplicate(true)
	if not transforms.is_empty(): transform = {"at": transforms}
	elif not sticky_position and not transform.get("at", []).is_empty(): transform["inherited"] = true
	if call_atl != null:
		transform.erase("atl")
		transform.erase("event_source")
		transform["call_atl"] = call_atl.duplicate(true)
	if op.atl != null:
		transform = transform.duplicate()
		transform["atl"] = op.atl
		transform.erase("event_source")
		if not StageState.handlers(op.atl).is_empty(): transform["event_source"] = op.id
	if not current_image.is_empty() and not stage_handlers(transform, "replace").is_empty():
		transform["replacing"] = true
		stage.origins[tag] = stage.live_properties.get(tag, {}).duplicate(true)
		stage.animation_clocks[tag + "/"] = 0.0
	stage.transforms[tag] = transform
	if stage_observer.is_valid(): stage_observer.call(op, layer_name, tag, name)

func stage_transform_error(transform) -> String:
	if not transform is Dictionary or not NativeAPI.state_value_valid(transform): return "Stage transforms require finite native descriptors."
	var problem := preload("res://addons/rendot/runtime/stage_calls.gd").transform_error(transform)
	if not problem.is_empty(): return problem
	if transform.get("transform") is String:
		var name: String = transform.transform
		if name in StageCalls.FIXED_POSITIONS: return ""
		if name in StageCalls.TOP_ALIGNMENTS and not program.transforms.has(name):
			if not transform.get("args", []).is_empty() or not transform.get("kwargs", {}).is_empty(): return "Built-in stage positions take no arguments."
			return ""
		if not program.transforms.has(name): return "Unknown native transform: " + name
		var arguments: Array = transform.get("args", []).map(func(value): return [null, value])
		for key in transform.get("kwargs", {}): arguments.append([key, transform.kwargs[key]])
		return preload("res://addons/rendot/runtime/screen_inputs.gd").error(program.transforms[name].get("parameters", []), arguments)
	return ""

func statement(op: Dictionary) -> bool:
	var data = op.data
	if op.command in ["show screen", "call screen", "hide screen"] and data.has("expression"):
		var target = value(data.expression)
		if not error.is_empty(): return true
		if not target is String or not target.is_valid_identifier():
			abort_at(op, "Screen expression must return a screen name.")
			return true
		data = {"name": target}
	var words: PackedStringArray = op.command.split(" ")
	if op.get("screen_transition") != null:
		var transition = value(op.screen_transition)
		if transition != null: transitions.append({"kind": "screen", "spec": transition, "stage": stage.duplicate(true)})
	match words[0]:
		"parallax":
			WorldState.change_parallax(stage, parallax_defaults, data)
		"scene3d", "camera3d":
			var current: Dictionary = stage.get("world3d", {})
			var identifier: String = data.world if words[0] == "scene3d" else current.get("world", "")
			if identifier.is_empty() or not world_views.get(identifier, []).has(data.view):
				abort_at(op, "Unknown 3D world or view: " + identifier + "/" + data.view)
				return true
			if words[0] == "scene3d":
				if variables._window_auto: auto_window("scene")
				clear_image_layer("master", op)
			if current.get("world") != identifier:
				stage["world_generation"] = stage.get("world_generation", 0) + 1
			stage["world3d"] = WorldState.select(current, identifier, data.view)
			stage.world3d["generation"] = stage.get("world_generation", 0)
			if words[0] == "scene3d":
				stage.world3d.layout = stage.get("world_layouts",{}).get(identifier,"")
				WorldState.apply_look(stage, parallax_defaults, data.get("parallax", {}))
		"notify": events.append({"action": {"constructor": "Notify", "args": [value(op.arguments[0][1])], "kwargs": {}}})
		"dismiss_notice": events.append({"action": {"constructor": "DismissNotice", "args": [], "kwargs": {}}})
		"show", "hide", "camera":
			if op.command in ["show layer", "camera"]: update_layer(op)
			elif op.command == "hide screen": screens.erase(data.name)
			elif op.command == "show screen": show_screen(data.name, op.arguments)
			else: abort_at(op, "No statement adapter: " + op.command)
		"call":
			auto_window("call screen")
			show_screen(data.name, op.arguments)
			if not error.is_empty(): return true
			var wait := op.duplicate(true)
			wait.merge({"op": "screen", "screen": data.name}, true)
			interact(wait)
			return true
		"window", "nvl": execute_window(op, words)
		"voice": voice_sustain_requested = true
		"pause":
			var wait := op.duplicate(true)
			var seconds = value(data.duration) if data.has("duration") else str(data.get("delay", "0")).to_float()
			if not error.is_empty(): return true
			if not Voice.time_valid(seconds): abort_at(op, "Pause duration must be finite and nonnegative."); return true
			wait.merge({"op": "pause", "seconds": float(seconds)}, true)
			interact(wait)
			return true
		"play", "queue", "stop":
			var channel: String = words[1] if words.size() > 1 else str(value(op.audio.channel))
			if not error.is_empty(): return true
			if data.get("dialogue_voice", false): channel = dialogue_voice_channel
			if words[0] == "stop":
				if audio.has(channel):
					var fadeout = value(op.audio.fadeout)
					if error.is_empty(): command_audio("stop", channel, null, {"fadeout": fadeout}, op)
			else:
				var expression: Dictionary = op.audio.file
				var name: String = expression.get("id", "") if expression.get("type") == "Name" else ""
				var file
				if not name.is_empty() and variables.audio.has(name): file = variables.audio[name]
				elif not name.is_empty() and not variables.has(name) and not AssetCatalog.resolve_audio(available_assets, name).is_empty(): file = name
				else: file = value(expression)
				if not error.is_empty(): return true
				var options := {"loop": data.get("loop") if data.get("loop") != null else audio_channel_loops.get(channel, channel == "music")}
				for field in ["fadeout", "fadein", "volume"]:
					options[field] = value(op.audio[field])
					if not error.is_empty(): return true
				command_audio(words[0], channel, file, options, op)
		_:
			abort_at(op, "No statement adapter: " + op.command)
	return not running

func window_snapshot() -> Dictionary:
	return {"mode": window_state.get("display", "none"), "nvl": nvl.duplicate(true), "caption": caption.duplicate(true) if window_state.get("text", false) else {}}

func queue_window(before: Dictionary, spec) -> void:
	if spec == null or (spec is bool and not spec): return
	if not spec is Dictionary or not spec.has("constructor"):
		abort("Window transitions require a transition descriptor.")
		return
	transitions.append({"kind": "window", "spec": spec, "stage": stage.duplicate(true), "before": before, "after": window_snapshot()})

func auto_window(statement_name: String) -> void:
	if not variables._window_auto: return
	var showing: bool = statement_name in variables.config.window_auto_show
	if not showing and statement_name not in variables.config.window_auto_hide: return
	var before := window_snapshot()
	var changed: bool = variables._window != showing
	variables._window = showing
	window_state.display = window_state.mode if showing else "none"
	if not showing: window_state["text"] = false
	if changed: queue_window(before, variables.config.window_show_transition if showing else variables.config.window_hide_transition)

func begin_dialogue(mode: String, bubble := false) -> void:
	var before := window_snapshot()
	var previous: String = window_state.last_mode
	window_state.mode = mode
	auto_window("say-bubble" if bubble else "say-nvl" if mode == "nvl" else "say")
	window_state.display = mode
	window_state.last_mode = mode
	window_state["text"] = true
	if previous in ["adv", "nvl"] and previous != mode:
		# The incoming line is appended after the mode transition.
		var previous_caption := caption
		caption = {}
		queue_window(before, variables.config.adv_nvl_transition if mode == "nvl" else variables.config.nvl_adv_transition)
		caption = previous_caption

func window_expression(op: Dictionary, key: String, fallback = null):
	if op.get("data") == null and key == "transition": return fallback
	if op.get("window", {}).has(key): return value(op.window[key])
	# Older compiled programs retain source expressions in the expression table.
	var source = op.get("data")
	if source is Dictionary: source = source.get(key)
	if source == null: return fallback
	if program.expressions.has(str(source)): return value(program.expressions[str(source)])
	abort_at(op, "Uncompiled window expression: " + str(source))
	return null

func execute_window(op: Dictionary, words: PackedStringArray) -> void:
	if words[0] == "nvl" and words[1] == "clear":
		nvl.clear()
		return
	var action: String = words[1]
	var auto_mode: bool = action == "auto"
	if auto_mode:
		variables._window_auto = bool(window_expression(op, "auto", true))
		if op.data.has("show") or op.get("window", {}).has("show"): action = "show"
		elif op.data.has("hide") or op.get("window", {}).has("hide"): action = "hide"
		else:
			window_mode = "auto" if variables._window_auto else "manual"
			return
	if action not in ["show", "hide"]:
		abort_at(op, "No window action adapter: " + op.command)
		return
	if words[0] == "window" and not auto_mode: variables._window_auto = false
	var spec = window_expression(op, action if auto_mode else "transition", false)
	if error.is_empty(): apply_window(action, spec, words[0] == "nvl")

func apply_window(action: String, spec, nvl_command := false) -> void:
	var before := window_snapshot()
	var showing: bool = action == "show"
	var changed: bool = variables._window != showing
	variables._window = showing
	window_state.last_mode = ""
	if not nvl_command:
		if showing:
			var last_who = variables.get("_last_say_who")
			window_state.mode = "nvl" if last_who == "nvl" or program.characters.get(last_who, {}).get("nvl", false) else "adv"
	else:
		window_state.mode = "nvl"
		variables._last_say_who = "nvl" if showing else null
	window_mode = "auto" if variables._window_auto else action
	window_state.display = window_state.mode if showing else "none"
	window_state["text"] = false
	if spec is bool and not spec:
		spec = (variables.config.window_show_transition if showing else variables.config.window_hide_transition) if not nvl_command else null
	if changed or nvl_command: queue_window(before, spec)

func active_variants() -> Array:
	if not screen_variants.is_empty(): return screen_variants
	var variants := []
	if OS.has_feature("web"): variants.append("web")
	if OS.has_feature("mobile"): variants.append_array(["mobile", "touch", "small"])
	else: variants.append_array(["pc", "large"])
	return variants

func screen_definition(name: String) -> Dictionary:
	var definitions: Array = program.screens.get(name, [])
	for variant in active_variants() + [null]:
		for index in range(definitions.size() - 1, -1, -1):
			if value(definitions[index].get("variant")) == variant: return definitions[index]
	abort("No matching screen variant: " + name)
	return {}

func show_screen(name: String, arguments: Array) -> void:
	if not program.screens.has(name):
		abort("Unknown screen: " + name)
		return
	var definition := screen_definition(name)
	if definition.is_empty(): return
	var argument_error := preload("res://addons/rendot/runtime/screen_inputs.gd").error(definition.parameters, arguments)
	if not argument_error.is_empty(): abort(name + ": " + argument_error); return
	var locals := {}
	var position := 0
	for arg in arguments:
		var key = arg[0]
		if key == null:
			if position >= definition.parameters.size():
				abort("Too many arguments for screen " + name)
				return
			key = definition.parameters[position].name
			position += 1
		locals[key] = value(arg[1])
		if not error.is_empty(): return
	for parameter in definition.parameters:
		if not locals.has(parameter.name):
			if parameter.required:
				abort("Missing screen argument: " + parameter.name)
				return
			locals[parameter.name] = value(parameter.default)
			if not error.is_empty(): return
	var tag = definition.get("tag")
	if tag != null:
		for other in screens.keys():
			if screens[other].get("tag") == tag: screens.erase(other)
	screens[name] = {"locals": locals, "tag": tag}

func source_instruction(identifier: String) -> Dictionary:
	# Native IDs carry the instruction index.
	var suffix := identifier.get_slice(":", identifier.get_slice_count(":") - 1)
	if suffix.is_valid_int():
		var index := suffix.to_int()
		var op := StoryProgram.instruction(program, index)
		if op.get("id") == identifier: return op
	return {}

func execute_native_call(op: Dictionary, invocation: Dictionary) -> bool:
	var service_name := expressions.call_name(invocation.func)
	if service_name == "story.reset_all_contexts":
		if not invocation.args.is_empty() or not invocation.keywords.is_empty() or not op.target.is_empty():
			abort_at(op, "A context reset takes no arguments and returns no value.")
			return true
		return not reset_all_contexts(op)
	if service_name == "stage.with_transition":
		var problem := preload("res://addons/rendot/language/call_contracts.gd").count_error(service_name, invocation.args.size(), invocation.keywords.map(func(option): return option.arg))
		if not problem.is_empty(): abort_at(op, problem); return true
		var options := {"trans": null, "always": false}
		for index in invocation.args.size(): options[["trans", "always"][index]] = value(invocation.args[index])
		for keyword in invocation.keywords: options[keyword.arg] = value(keyword.value)
		if not error.is_empty(): return true
		if not options.always is bool:
			abort_at(op, "stage.with_transition requires a Boolean always option.")
			return true
		var effect = options.trans
		var result = false
		if effect == null or not transition_enabled(options.always):
			transition_checkpoint()
		else:
			if not queue_statement_transition(effect, op, options.always): return true
			var targets := StageCalls.transition_targets(effect, null)
			if targets.get(null) != null:
				var wait := op.duplicate(true)
				wait.merge({"op": "transition", "native_call": true, "who": "", "with_result": true}, true)
				interact(wait)
				return true
			if not targets.has(null): result = null
			else: transition_checkpoint()
		if not op.target.is_empty(): expressions.assign(op.target, result, variables)
		if not expressions.error.is_empty(): abort_at(op, expressions.error)
		return not error.is_empty()
	if service_name == "story.pause":
		var options := {"delay": null, "predict": false, "hard": false, "modal": true}
		if not invocation.args.is_empty(): options.delay = value(invocation.args[0])
		for keyword in invocation.keywords: options[keyword.arg] = value(keyword.value)
		if not error.is_empty(): return true
		if options.delay != null and not Voice.time_valid(options.delay):
			abort_at(op, "Pause duration must be finite and nonnegative or None.")
			return true
		if not options.predict is bool or not options.hard is bool or not options.modal is bool:
			abort_at(op, "Pause options predict, hard and modal require Boolean values.")
			return true
		var wait := op.duplicate(true)
		wait.merge({"op": "pause", "native_call": true, "seconds": 0.0 if options.delay == null else float(options.delay),
			"timed": options.delay != null, "predict": options.predict, "hard": options.hard, "modal": options.modal}, true)
		interact(wait)
		return true
	if service_name == "story.checkpoint":
		var data = value(invocation.args[0]) if not invocation.args.is_empty() else null
		var hard = true
		for keyword in invocation.keywords:
			if keyword.arg == "data": data = value(keyword.value)
			elif keyword.arg == "hard": hard = value(keyword.value)
		if not running or not error.is_empty(): return true
		if not hard is bool or not NativeAPI.state_value_valid(data):
			abort_at(op, "Checkpoint data must be serializable and hard must be a Boolean.")
			return true
		if contexts.is_empty():
			var state := snapshot(true)
			rollback_sequence += 1
			state.waiting = {"id": op.id, "op": "checkpoint", "rollback_identifier": rollback_sequence, "call": op.call, "target": op.target, "native_call": true,
				"data": data.duplicate(true) if data is Array or data is Dictionary else data, "hard": hard}
			state.interaction_state = {}
			state.reading_state = {}
			checkpoints.append(state)
			if checkpoints.size() > rollback_limit: checkpoints.pop_front()
		return false
	if service_name == "story.choice_checkpoint" and invocation.args.is_empty() and invocation.keywords.is_empty() and op.target.is_empty():
		if contexts.is_empty() and presentation_calls.is_valid():
			script_save_point = {"id": op.id, "call": op.call, "target": op.target, "op": "save_point", "native_call": true}
			presentation_calls.call("rendot.story.choice_checkpoint", [], {})
			script_save_point = {}
		return false
	if service_name == "story.rollback":
		var args := []
		var kwargs := {}
		for argument in invocation.args: args.append(value(argument))
		for keyword in invocation.keywords: kwargs[keyword.arg] = value(keyword.value)
		if not error.is_empty() or not running: return true
		var request := RollbackRequest.options(service_name, args, kwargs)
		if request.has("error") or not op.target.is_empty():
			abort_at(op, request.get("error", "Rollback has no result target."))
			return true
		return request_rollback(request, true)
	if service_name in NativeAPI.EXIT_COMMANDS:
		if not op.target.is_empty() or not presentation_calls.is_valid():
			abort_at(op, "Exit commands require a story player and have no result target.")
			return true
		var args := []
		var kwargs := {}
		for argument in invocation.args: args.append(value(argument))
		for keyword in invocation.keywords: kwargs[keyword.arg] = value(keyword.value)
		if not error.is_empty() or not running: return true
		script_save_point = {"id": op.id, "call": op.call, "target": op.target, "op": "save_point", "native_call": true}
		var response: Dictionary = presentation_calls.call("rendot." + service_name, args, kwargs)
		script_save_point = {}
		if not response.get("ok", false): abort_at(op, response.get("error", "Could not exit the story."))
		return true
	if service_name in NativeAPI.SLOT_COMMANDS:
		if service_name == "storage.force_autosave" and not contexts.is_empty(): return false
		if service_name == "storage.unlink_save" and not replay_stack.is_empty(): return false
		if not contexts.is_empty() or not presentation_calls.is_valid():
			abort_at(op, "Slot operations require the primary story player.")
			return true
		var args := []
		var kwargs := {}
		for argument in invocation.args: args.append(value(argument))
		for keyword in invocation.keywords: kwargs[keyword.arg] = value(keyword.value)
		if not running or not error.is_empty(): return true
		if service_name in ["storage.force_autosave", "storage.take_screenshot"]:
			var issue := preload("res://addons/rendot/language/call_contracts.gd").value_error(service_name, args, kwargs)
			if not issue.is_empty(): abort_at(op, issue); return true
			if service_name == "storage.force_autosave":
				if not replay_stack.is_empty() or not future.is_empty(): return false
				script_save_point = {"id": op.id, "call": op.call, "target": op.target, "op": "save_point", "native_call": true}
			var response: Dictionary = presentation_calls.call("rendot." + service_name, args, kwargs)
			script_save_point = {}
			if not response.get("ok", true):
				abort_at(op, response.get("error", "Could not complete " + service_name + "."))
				return true
			return false
		var old_name := "filename"
		if service_name == "storage.cycle_saves": old_name = "name"
		elif service_name in ["storage.copy_save", "storage.rename_save"]: old_name = "old"
		var key = args[0] if not args.is_empty() else kwargs.get(old_name)
		if not preload("res://addons/rendot/runtime/storage.gd").valid_slot(key):
			abort_at(op, "Invalid save slot name.")
			return true
		if service_name == "storage.save":
			var title = args[1] if args.size() > 1 else kwargs.get("extra_info", "")
			var extra = kwargs.get("extra_json")
			if extra == null: extra = {}
			if not title is String or not extra is Dictionary or not NativeAPI.state_value_valid(extra):
				abort_at(op, "Saving requires a string title and serializable metadata.")
				return true
			script_save_point = {"id": op.id, "call": op.call, "target": op.target, "op": "save_point", "native_call": true}
			kwargs = {"save_name": title, "extra_json": extra.duplicate(true)}
		elif old_name != "filename":
			var field := "count" if old_name == "name" else "new"
			kwargs = {field: args[1] if args.size() > 1 else kwargs.get(field)}
		var response: Dictionary = presentation_calls.call("rendot." + service_name, [key], kwargs)
		script_save_point = {}
		if not response.get("ok", false):
			abort_at(op, "Cannot complete %s for slot %s." % [service_name, key])
			return true
		return service_name == "storage.load"
	if service_name in ["story.call_replay", "story.end_replay"]:
		var args := []
		var named := {}
		for argument in invocation.args: args.append(value(argument))
		for keyword in invocation.keywords: named[keyword.arg] = value(keyword.value)
		if not running or not error.is_empty(): return true
		var options := ReplayScope.arguments(service_name, args, named)
		if options.has("error"): abort_at(op, options.error); return true
		if service_name == "story.end_replay":
			if not replay_stack.is_empty(): return not close_replay(true)
			if not op.target.is_empty(): expressions.assign(op.target, null, variables)
			if not expressions.error.is_empty(): abort_at(op, expressions.error)
			return not error.is_empty()
		var problem := open_replay(options.label, options.get("scope", {}), {"replay": true, "target": op.target})
		if not problem.is_empty() and error.is_empty(): abort_at(op, problem)
		return not problem.is_empty()
	if service_name == "story.call_in_new_context":
		if invocation.args.is_empty(): abort_at(op, "A context call requires a label."); return true
		var label = value(invocation.args[0])
		var arguments := []
		var named := {}
		for expression in invocation.args.slice(1): arguments.append(value(expression))
		for keyword in invocation.keywords: named[keyword.arg] = value(keyword.value)
		if not running or not error.is_empty(): return true
		var problem := open_context(label, arguments, named, {"target": op.target})
		if not problem.is_empty(): abort_at(op, problem)
		return not problem.is_empty()
	if service_name == "story.jump_out_of_context":
		if contexts.is_empty() or invocation.args.size() != 1 or not invocation.keywords.is_empty() or not op.target.is_empty():
			abort_at(op, "A context jump requires an active parent context and one label."); return true
		var label = value(invocation.args[0])
		if not running or not error.is_empty(): return true
		if label_address(label) < 0: abort_at(op, "Unknown context jump label: " + str(label)); return true
		if not unwind_context_scope(): abort_at(op, expressions.error); return true
		return not close_context("jumped", null, "", label, true)
	if service_name in FilterCalls.PARAMETERS and not op.target.is_empty():
		abort_at(op, "Visual filter commands have no result target.")
		return true
	if service_name in [CGGallery.SHOW, CGGallery.UNLOCK] and program.has("cg_gallery"):
		if invocation.args.size() != 1 or not invocation.keywords.is_empty() or not op.target.is_empty():
			abort_at(op, "Use invoke " + service_name + "(id) with one CG ID and no result target.")
			return true
		var id = value(invocation.args[0])
		if not error.is_empty(): return true
		var problem := CGGallery.entry_error(id, self)
		if not problem.is_empty(): abort_at(op, problem); return true
		CGGallery.unlock(self, id)
		if not expressions.error.is_empty(): abort_at(op, expressions.error); return true
		if service_name == CGGallery.UNLOCK: return false
		var wait := op.duplicate(true)
		wait.merge({"op": "cg_gallery", "native_call": true, "cg_id": id, "who": ""}, true)
		interact(wait)
		return true
	if service_name == "story.wait_ui":
		var wait := op.duplicate(true)
		wait.merge({"op": "ui_interaction", "native_call": true, "who": ""}, true)
		interact(wait)
		return true
	if service_name == "story.menu":
		var wait := op.duplicate(true)
		wait.merge({"op": "menu", "native_call": true, "who": ""}, true)
		if not prepare_menu_request(wait, invocation, op): return true
		if not wait.menu_request.get("interact", true):
			pending_menu = wait
			if not op.target.is_empty(): expressions.assign(op.target, null, variables)
			if not expressions.error.is_empty(): abort_at(op, expressions.error)
			return not error.is_empty()
		interact(wait)
		return true
	if service_name == "stage.transition":
		if not op.target.is_empty(): abort_at(op, "stage.transition has no result target."); return true
		var result = value(invocation)
		if not error.is_empty(): return true
		var wait := op.duplicate(true)
		wait.merge({"op": "transition", "native_call": true, "who": "", "transition": result}, true)
		interact(wait)
		return true
	if service_name == "story.exit":
		if invocation.args.size() > 1 or not invocation.keywords.is_empty() or not op.target.is_empty(): abort_at(op, "Use invoke story.exit([value]) without a result target."); return true
		var result = value(invocation.args[0]) if not invocation.args.is_empty() else null
		if not contexts.is_empty() and error.is_empty() and running:
			if not NativeAPI.state_value_valid(result): abort_at(op, "Context return requires serializable data."); return true
			if not unwind_context_scope(): abort_at(op, expressions.error); return true
			return not close_context("completed", result, "", "", true)
		if error.is_empty(): finish(result)
		return true
	if service_name == "story.interact":
		if invocation.args.size() != 2 or not invocation.keywords.is_empty(): abort_at(op, "story.interact requires an ID and a payload."); return true
		var identifier = value(invocation.args[0])
		var payload = value(invocation.args[1])
		if not identifier is String or not interaction_definitions.has(identifier) or not payload is Dictionary or not NativeAPI.state_value_valid(payload):
			abort_at(op, "Unknown interaction or invalid serializable payload: " + str(identifier)); return true
		interaction_generation += 1
		var wait := op.duplicate(true)
		wait.merge({"op": "interaction", "native_call": true, "interaction": identifier, "payload": payload, "who": "", "token": str(interaction_generation) + ":" + str(op.id)}, true)
		interaction_state = {}
		interact(wait)
		return true
	if service_name in NativeAPI.SUSPENDING:
		if service_name == "media.cutscene" and (invocation.args.size() != 1 or not invocation.keywords.is_empty()):
			abort_at(op, "Suspending services require one positional argument.")
			return true
		var wait := op.duplicate(true)
		var is_input := service_name == "story.input"
		wait.merge({"op": "input" if is_input else "video", "native_call": true, "who": ""}, true)
		if is_input:
			if not prepare_input_request(wait, invocation, op): return true
			if expressions.truth(variables.config.get("disable_input", false)):
				if not op.target.is_empty(): expressions.assign(op.target, wait.input_request.default, variables)
				variables._return = wait.input_request.default
				if not expressions.error.is_empty(): abort_at(op, expressions.error)
				return not error.is_empty()
		else:
			var argument = value(invocation.args[0])
			if not argument is String or not error.is_empty(): abort_at(op, "Cutscene paths must be strings."); return true
			wait.asset = argument
		interact(wait)
		return true
	expressions.error = ""
	var result = expressions.eval_node(invocation, variables, true)
	if not expressions.error.is_empty(): abort_at(op, expressions.error); return true
	if not error.is_empty(): return true
	if not NativeAPI.state_value_valid(result): abort_at(op, "Native calls must return serializable values."); return true
	if not op.target.is_empty(): expressions.assign(op.target, result, variables)
	if not expressions.error.is_empty(): abort_at(op, expressions.error)
	return not error.is_empty()

func finish(result = null) -> bool:
	if initializing or not running or not error.is_empty(): return false
	if not NativeAPI.state_value_valid(result): abort("Story exit requires finite serializable data."); return false
	variables["_return"] = result
	end()
	return true

func end() -> void:
	if not contexts.is_empty():
		var result = variables.get("_return")
		if not NativeAPI.state_value_valid(result): abort("Context return requires serializable data."); return
		if not unwind_context_scope(): abort(expressions.error); return
		close_context("completed", result)
		return
	if not replay_stack.is_empty():
		close_replay()
		return
	publish_state_changes()
	super.end()

func prepare_menu_request(wait: Dictionary, invocation: Dictionary, op: Dictionary) -> bool:
	var contract = preload("res://addons/rendot/runtime/menu_request.gd")
	var parsed: Dictionary = contract.evaluate(invocation, expressions, variables)
	if parsed.has("error"): abort_at(op, parsed.error); return false
	var request: Dictionary = parsed.value
	var screen_name: String = contract.screen_route(request, menu_screen_route, nvl_menu_screen_route, program.screens)
	var role := "nvl" if contract.page_menu(request) else "choice"
	var parameters: Array = contract.fallback_parameters(role)
	if program.screens.has(screen_name):
		var definition := screen_definition(screen_name)
		if definition.is_empty(): return false
		parameters = definition.parameters
	elif screen_name != role: abort_at(op, "Unknown menu screen: " + screen_name); return false
	var arguments: Dictionary = contract.screen_arguments(request, parameters)
	if arguments.has("error"): abort_at(op, arguments.error); return false
	wait.merge(contract.wait_fields(parsed, screen_name, arguments.value), true)
	if variables._window_auto: auto_window("nvl-menu" if wait.nvl else "menu")
	if wait.nvl: begin_dialogue("nvl")
	return true

func saved_menu_matches(wait: Dictionary, invocation: Dictionary, scope: Dictionary) -> bool:
	var contract = preload("res://addons/rendot/runtime/menu_request.gd")
	if not contract.matches_saved(wait.get("menu_request"), invocation, scope): return false
	var request: Dictionary = wait.menu_request
	var screen_name: String = contract.screen_route(request, menu_screen_route, nvl_menu_screen_route, program.screens)
	var role := "nvl" if contract.page_menu(request) else "choice"
	if wait.get("menu_screen") != screen_name or wait.get("menu_role", "choice") != role: return false
	var parsed: Dictionary = contract.parse([], request)
	if parsed.has("error") or wait.get("who") != "": return false
	var definitions: Array = program.screens.get(screen_name, [{"parameters": contract.fallback_parameters(role)}] if screen_name == role else [])
	for definition in definitions:
		var arguments: Dictionary = contract.screen_arguments(request, definition.parameters)
		if arguments.has("value"):
			var expected: Dictionary = contract.wait_fields(parsed, screen_name, arguments.value)
			if expected.keys().all(func(key): return wait.has(key) and wait[key] == expected[key]): return true
	return false

func branch_menu_has_inputs(op: Dictionary) -> bool:
	return op.has("set") or op.has("arguments") or op.choices.any(func(choice): return choice.has("arguments"))

func begin_menu_dialogue(menu: Dictionary) -> void:
	if variables._window_auto: auto_window("nvl-menu-with-caption" if menu.nvl and menu.text != "" else "nvl-menu" if menu.nvl else "menu-with-caption" if menu.text != "" else "menu")
	if menu.nvl: begin_dialogue("nvl")

func evaluate_menu_arguments(arguments: Array) -> Dictionary:
	var values := []
	for argument in arguments:
		values.append(value(argument[1]))
		if not error.is_empty(): return {"error": error}
	var result: Dictionary = preload("res://addons/rendot/runtime/menu_request.gd").resolve_arguments(arguments, values)
	result["values"] = values.duplicate(true)
	return result

static func uses_nvl_menu(scope: Dictionary) -> bool:
	# Switching back to story.menu stores a native callable descriptor.
	var handler = scope.get("menu")
	return handler is String and handler == "nvl_menu"

func branch_menu_route(request: Dictionary) -> Dictionary:
	return preload("res://addons/rendot/runtime/menu_request.gd").branch_route(request, menu_screen_route, nvl_menu_screen_route, program.screens)

func prepare_branch_menu(wait: Dictionary, op: Dictionary) -> bool:
	var contract = preload("res://addons/rendot/runtime/menu_request.gd")
	var supplied := evaluate_menu_arguments(op.get("arguments", []))
	if supplied.has("error"): abort_at(op, supplied.error); return false
	var parsed: Dictionary = contract.branch_options(supplied.args, supplied.kwargs, wait.nvl)
	if parsed.has("error"): abort_at(op, parsed.error); return false
	var request: Dictionary = parsed.value
	var route := branch_menu_route(request)
	wait.menu_presentation = request
	wait.menu_values = supplied.values
	wait.menu_screen = route.name
	wait.menu_role = route.role
	wait.nvl = request.nvl
	var include_disabled: bool = variables.config.get("menu_include_disabled", false)
	if include_disabled: wait.menu_include_disabled = true
	begin_menu_dialogue(wait)
	# Source menu arguments precede all item arguments; conditions run afterward.
	var candidates := []
	for choice in op.choices:
		var item := evaluate_menu_arguments(choice.get("arguments", []))
		if item.has("error"): abort_at(op, item.error); return false
		var candidate: Dictionary = choice.duplicate(true)
		candidate.merge({"args": item.args, "kwargs": item.kwargs, "choice_values": item.values})
		candidates.append(candidate)
	var visited := []
	if op.has("set"):
		var path: Array = contract.set_path(op.set, expressions, variables)
		if not expressions.error.is_empty(): abort_at(op, expressions.error); return false
		if not contract.set_path_matches(op.set, path, variables): abort_at(op, "Menu set indices require saved string or integer keys."); return false
		var collection: Dictionary = contract.set_collection(path, variables)
		if collection.has("error"): abort_at(op, collection.error); return false
		visited = collection.value.duplicate(true)
		wait.menu_set = {"path": path, "values": visited}
	for choice in candidates:
		if choice.text in visited: continue
		var selectable: bool = expressions.truth(value(choice.condition))
		if not running: return false
		if include_disabled: choice.selectable = selectable
		if selectable or include_disabled: wait.choices.append(choice)
	if wait.choices.is_empty(): return true
	var parameters: Array = contract.fallback_parameters(route.role)
	if program.screens.has(route.name):
		var definition := screen_definition(route.name)
		if definition.is_empty(): return false
		parameters = definition.parameters
	elif route.name != route.role: abort_at(op, "Unknown menu screen: " + route.name); return false
	var inputs: Dictionary = contract.screen_arguments(request, parameters, ["dialogue"] if route.role == "nvl" else [])
	if inputs.has("error"): abort_at(op, inputs.error); return false
	wait.menu_arguments = inputs.value
	return true

func saved_branch_menu_matches(wait: Dictionary, op: Dictionary, state: Dictionary) -> bool:
	var contract = preload("res://addons/rendot/runtime/menu_request.gd")
	if wait.has("menu_include_disabled") and (not wait.menu_include_disabled is bool or not wait.menu_include_disabled): return false
	var include_disabled: bool = wait.get("menu_include_disabled", false)
	if not branch_menu_has_inputs(op) and not include_disabled: return false
	var visited := []
	if op.has("set"):
		var collection = wait.get("menu_set")
		if not collection is Dictionary or collection.keys().size() != 2 or not contract.set_path_matches(op.set, collection.get("path"), state.variables): return false
		if not collection.get("values") is Array or collection.values.size() > contract.LIMIT or not NativeAPI.state_value_valid(collection.values): return false
		visited = collection.values
	elif wait.has("menu_set"): return false
	if not wait.get("menu_presentation") is Dictionary or not wait.get("menu_arguments") is Dictionary or not wait.get("nvl") is bool: return false
	for key in ["menu_screen", "menu_role", "who", "text"]:
		if not wait.get(key) is String: return false
	var scope: Dictionary = state.variables
	var raw: Array = op.get("arguments", [])
	if not contract.arguments_match(raw, wait.get("menu_values"), scope): return false
	var supplied: Dictionary = contract.resolve_arguments(raw, wait.menu_values)
	var parsed: Dictionary = contract.branch_options(supplied.args, supplied.kwargs, uses_nvl_menu(scope))
	if parsed.has("error") or wait.get("menu_presentation") != parsed.value: return false
	var request: Dictionary = parsed.value
	var route := branch_menu_route(request)
	if wait.get("menu_screen") != route.name or wait.get("menu_role") != route.role or wait.get("nvl") != request.nvl: return false
	var captured: Dictionary = state.get("caption", {})
	if wait.get("who") != captured.get("who", "") or wait.get("text") != (captured.get("text", "") if not captured.get("interact", true) else ""): return false
	var definitions: Array = program.screens.get(route.name, [{"parameters": contract.fallback_parameters(route.role)}] if route.name == route.role else [])
	var matched := false
	for definition in definitions:
		var inputs: Dictionary = contract.screen_arguments(request, definition.parameters, ["dialogue"] if route.role == "nvl" else [])
		if inputs.has("value") and wait.get("menu_arguments") == inputs.value: matched = true; break
	if not matched or not wait.get("choices") is Array or wait.choices.is_empty(): return false
	if include_disabled and wait.choices.size() != op.choices.filter(func(choice): return choice.text not in visited).size(): return false
	var last := -1
	for choice in wait.choices:
		if not choice is Dictionary or not choice.get("args") is Array or not choice.get("kwargs") is Dictionary: return false
		var source := Continuations.choice_source(choice)
		if include_disabled and not choice.get("selectable") is bool or not include_disabled and choice.has("selectable"): return false
		var found: int = op.choices.find(source, last + 1)
		if found < 0: return false
		last = found
		if source.text in visited: return false
		if not saved_choice_condition_valid(source, scope, choice.get("selectable", true)): return false
		var arguments: Array = source.get("arguments", [])
		if not contract.arguments_match(arguments, choice.get("choice_values"), scope): return false
		var item: Dictionary = contract.resolve_arguments(arguments, choice.choice_values)
		if choice.get("args") != item.args or choice.get("kwargs") != item.kwargs: return false
	return true

func saved_choice_condition_valid(choice: Dictionary, scope: Dictionary, selectable := true) -> bool:
	if not preload("res://addons/rendot/runtime/menu_request.gd").literal(choice.condition): return true
	var evaluator := Expressions.new()
	var condition = evaluator.eval_node(choice.condition, scope)
	return evaluator.error.is_empty() and evaluator.truth(condition) == selectable

func prepare_input_request(wait: Dictionary, invocation: Dictionary, op: Dictionary) -> bool:
	var parsed := preload("res://addons/rendot/runtime/input_request.gd").evaluate(invocation, expressions, variables)
	if parsed.has("error"): abort_at(op, parsed.error); return false
	var request: Dictionary = parsed.value
	if request.screen != "input" and not expressions.truth(variables.config.get("disable_input", false)):
		if not program.screens.has(request.screen): abort_at(op, "Unknown input screen: " + request.screen); return false
		var arguments: Dictionary = request.screen_arguments.duplicate()
		arguments.prompt = request.prompt
		var named_arguments := []
		for key in arguments: named_arguments.append([key, arguments[key]])
		var definition := screen_definition(request.screen)
		if definition.is_empty(): return false
		var invalid := preload("res://addons/rendot/runtime/screen_inputs.gd").error(definition.parameters, named_arguments)
		if not invalid.is_empty(): abort_at(op, invalid); return false
	wait.text = request.prompt
	wait.input_request = request
	return true

func saved_input_request_matches(wait: Dictionary, invocation: Dictionary, scope: Dictionary) -> bool:
	return preload("res://addons/rendot/runtime/input_request.gd").matches_wait(wait, invocation, scope)

func has_story_method(name: String) -> bool:
	return story_methods.has(name)

func call_story_method(name: String, args: Array, keywords: Dictionary, direct_invoke := false) -> Dictionary:
	if not story_methods.has(name): return {"handled": false}
	var entry: Dictionary = story_methods[name]
	var signature: Dictionary = entry.signature
	var target: Callable = entry.target
	if signature.command and (initializing or not direct_invoke):
		expressions.fail(name + " requires a live scenario invoke statement.")
		return {"handled": true}
	if not target.is_valid() or target.get_object() is Node and not target.get_object().is_inside_tree():
		expressions.fail("Story method target is unavailable: " + name)
		return {"handled": true}
	var bound := StoryMethod.arguments(signature, args, keywords)
	if bound.has("error"):
		expressions.fail(name + ": " + bound.error)
		return {"handled": true}
	var result = target.callv(StoryMethod.detach(bound.values))
	if not StoryMethod.accepts(signature.return_type, result):
		expressions.fail(name + " must return a serializable value matching its declared type.")
		return {"handled": true}
	return {"handled": true, "value": StoryMethod.detach(result)}

func translated_string(source: String) -> String:
	if not presentation_calls.is_valid(): return source
	return presentation_calls.call("text.translate", [source], {}).get("value", source)

func call_adapter(name: String, args: Array, _kwargs: Dictionary) -> Dictionary:
	if name in NativeAPI.SHARED:
		var result := profiles.invoke(name, args, _kwargs, initializing_profile)
		if result.has("error"): expressions.fail(result.error)
		return {"handled":true, "value":result.get("value")}
	# Native screen controllers can call services directly with computed values.
	if name in StageCalls.TRANSITIONS or name in ["stage.image_bounds", "stage.placement", "media.image_size", "stage.flush_cache_file"]:
		var problem: String = preload("res://addons/rendot/language/call_contracts.gd").value_error(name, args, _kwargs)
		if not problem.is_empty():
			expressions.fail(problem)
			return {"handled": true, "value": null}
	if story_methods.has(name): return call_story_method(name, args, _kwargs)
	if name in FilterCalls.PARAMETERS:
		if initializing:
			expressions.fail(name + " belongs to live story execution.")
			return {"handled": true}
		var options := FilterCalls.parse(name, args, _kwargs)
		var filter_state: Dictionary = stage.get("visual_filters", {})
		var problem: String = options.error if options.has("error") else FilterCalls.apply(filter_state, name, options, visual_filter_block_ids)
		if not problem.is_empty():
			expressions.fail(problem)
		else:
			stage["visual_filters"] = filter_state
		return {"handled": true, "value": null}
	if name in NativeAPI.names():
		var contract_error := preload("res://addons/rendot/language/call_contracts.gd").value_error(name, args, _kwargs)
		if not contract_error.is_empty(): expressions.fail(contract_error); return {"handled": true, "value": null}
	if name in ["ui.queue_event", "ui.refresh_bindings"] and (initializing or not presentation_calls.is_valid()):
		return {"handled": true, "value": null}
	if name in ["music.channel_defined", "music.get_all_mixers"]:
		var channels := channel_mixers.merged(program.get("audio_channels", {}), false)
		return {"handled": true, "value": preload("res://addons/rendot/runtime/mixer_actions.gd").catalog(name, args, _kwargs, channels)}
	if name == "audio.mixer":
		var mixers = preload("res://addons/rendot/runtime/mixer_actions.gd")
		return {"handled": true, "value": mixers.read(player_preferences, variables.get("config", {}), mixers.options(name, args, _kwargs))}
	if name in ["audio.seen", "audio.mark_seen", "audio.mark_unseen"]:
		var filename = args[0] if not args.is_empty() else _kwargs.filename
		if not filename is String or filename.is_empty(): expressions.fail("Audio history requires a filename.")
		elif name == "audio.seen": return {"handled": true, "value": persistent.get(MusicRoom.SEEN, {}).has(filename)}
		elif name == "audio.mark_seen": persistent.get_or_add(MusicRoom.SEEN, {})[filename] = true
		else: persistent.get(MusicRoom.SEEN, {}).erase(filename)
		return {"handled": true, "value": null}
	if name.count(".") == 1 and name.get_slice(".", 1) in Gallery.NAVIGATION:
		var album = variables.get(name.get_slice(".", 0))
		if album is Dictionary and album.get("constructor") == "Gallery":
			return {"handled": true, "value": Gallery.navigation(name.get_slice(".", 1), args, _kwargs, self)}
	if name.count(".") == 1 and name.get_slice(".", 1) in MusicRoom.METHODS:
		var owner := name.get_slice(".", 0)
		if variables.get(owner) is Dictionary and variables[owner].get("constructor") == "MusicRoom":
			return {"handled": true, "value": MusicRoom.invoke(owner, name.get_slice(".", 1), args, _kwargs, self)}
	if name == AudioFilters.SET:
		var request := AudioFilters.options(name, args, _kwargs)
		if request.has("error"): expressions.fail(request.error)
		else:
			AudioFilters.apply(audio_filters, audio, request)
			if request.channel == "audio" and request.replace and not initializing and presentation_calls.is_valid():
				presentation_calls.call("rendot.filter_effects", [request.audio_filter, request.duration], {})
		return {"handled": true, "value": null}
	if name in AudioClip.CHANNEL_CALLS: return channel_call(name, args, _kwargs)
	match name:
		"story.get_translation_identifier": return {"handled": true, "value": translation_identifier()}
		"story.get_translation_info":
			var identifier = args[0] if not args.is_empty() else _kwargs.get("identifier")
			var language = args[1] if args.size() > 1 else _kwargs.get("language")
			return {"handled": true, "value": translation_info(identifier, language)}
		"story.is_init_phase": return {"handled": true, "value": initializing}
		"story.get_menu_args":
			# The previous wait remains attached while the selected branch starts.
			var menu: Dictionary = waiting.get("menu_presentation", {}) if running and is_same(waiting, current_statement) else {}
			return {"handled": true, "value": [menu.get("args", []), menu.get("kwargs", {})].duplicate(true)}
		"story.get_game_runtime": return {"handled": true, "value": game_runtime}
		"story.clear_game_runtime":
			game_runtime = 0.0
			return {"handled": true, "value": null}
		"story.get_statement_name", "story.get_statement_info", "story.get_say_attributes":
			return {"handled": true, "value": statement_value(name)}
		"story.is_seen":
			var ever = args[0] if not args.is_empty() else _kwargs.get("ever", true)
			var read: bool = waiting.get("seen_before", false) if ever else session_read
			return {"handled": true, "value": not waiting.is_empty() and is_same(waiting, current_statement) and read}
		"story.seen_translation", "story.mark_translation_seen", "story.mark_translation_unseen":
			var tlid: String = args[0] if not args.is_empty() else _kwargs.tlid
			if name == "story.seen_translation": return {"handled": true, "value": translation_seen(tlid)}
			seen["translation/" + tlid] = name == "story.mark_translation_seen"
			seen_count = -1
			return {"handled": true, "value": null}
		"story.count_dialogue_blocks", "story.count_seen_dialogue_blocks":
			return {"handled": true, "value": dialogue_count(name == "story.count_seen_dialogue_blocks")}
		"story.count_newly_seen_dialogue_blocks": return {"handled": true, "value": newly_read.size()}
		"story.show_window", "story.hide_window":
			if variables.config.get("window_functions_set_auto", false):
				variables._window_auto = expressions.truth(args[1] if args.size() > 1 else _kwargs.get("auto", false))
			var showing := name == "story.show_window"
			if variables._window != showing:
				apply_window("show" if showing else "hide", args[0] if not args.is_empty() else _kwargs.get("trans", false))
			return {"handled": true, "value": null}
		"story.shown_window":
			window_state["shown"] = true
			return {"handled": true, "value": null}
		"story.get_skipping", "story.is_skipping", "story.stop_skipping":
			if not presentation_calls.is_valid(): return {"handled": true, "value": false if name == "story.is_skipping" else null}
	if name == "story.last_say":
		var speaker: String = caption.get("who", "")
		var who = variables.get(speaker, program.get("literal_names", {}).get(speaker))
		var kwargs := {}
		if caption.has("multiple"): kwargs["multiple"] = caption.multiple
		if not caption.get("interact", true): kwargs["interact"] = false
		return {"handled": true, "value": {"who": who, "what": caption.get("text"), "args": [], "kwargs": kwargs}}
	if name == "story.context_nesting_level": return {"handled": true, "value": context_depth()}
	if name == "story.is_seen_allowed": return {"handled": true, "value": seen_allowed()}
	if name == "story.context_dynamic":
		if initializing: expressions.fail("Context variables belong to live story execution.")
		else: make_dynamic(args, {}, true)
		return {"handled": true, "value": null}
	if name in ["ui.start_predict_screen", "ui.stop_predict_screen"]:
		var problem: String = preload("res://addons/rendot/runtime/image_prediction.gd").update_screen(self, args, _kwargs, name == "ui.start_predict_screen")
		if not problem.is_empty(): expressions.fail(problem)
		return {"handled": true, "value": null}
	if name == "stage.flush_cache_file":
		if presentation_calls.is_valid(): presentation_calls.call(name, args, _kwargs)
		return {"handled": true, "value": null}
	if name in ["stage.start_predict", "stage.stop_predict"]:
		var problem: String = preload("res://addons/rendot/runtime/image_prediction.gd").update_requests(self, args, name == "stage.start_predict")
		if not problem.is_empty(): expressions.fail(problem)
		return {"handled": true, "value": null}
	if name in preload("res://addons/rendot/runtime/stage_calls.gd").PARAMETERS: return stage_call(name, args, _kwargs)
	if name == "story.choice": return {"handled": true, "value": preload("res://addons/rendot/runtime/menu_request.gd").choice(args, _kwargs)}
	if name == "collections.unique": return {"handled": true, "value": preload("res://addons/rendot/language/value_operations.gd").unique(args, _kwargs).value}
	if name == "story.menu": expressions.fail("Use invoke story.menu(items) as a scenario statement."); return {"handled": true, "value": null}
	if name in Voice.SERVICES:
		if not Voice.preferences_valid(persistent): expressions.fail("Invalid character voice preference data."); return {"handled": true, "value": null}
		if name == "audio.character_volume": return {"handled": true, "value": Voice.volume(persistent, Voice.argument(args, _kwargs, 0, "voice_tag"))}
		if name == "audio.voice_can_replay": return {"handled": true, "value": not last_voice.is_empty()}
		if name == "audio.voice_info":
			if waiting.get("op") != "say": expressions.fail("Voice information requires a current dialogue.")
			return {"handled": true, "value": voice_info.duplicate(true)}
		if initializing: expressions.fail("Voice playback belongs to live story execution."); return {"handled": true, "value": null}
		match name:
			"audio.voice":
				command_audio("play", dialogue_voice_channel, Voice.argument(args, _kwargs, 0, "filename"), {"loop": false})
				audio[dialogue_voice_channel]["voice_tag"] = Voice.argument(args, _kwargs, 1, "tag")
			"audio.voice_sustain": voice_sustain_requested = true
			"audio.voice_replay": replay_voice(); events.append({"refresh": true})
		return {"handled": true, "value": null}
	if name in Flow.NAMES:
		if initializing: expressions.fail(name + " requires a live scenario.")
		else:
			var layer: String = _kwargs.get("layer", default_stage_layer(args[0]))
			var key := StageState.key(args[0], layer)
			var active := stage_image(key)
			var appearance := ImageAttributes.appearance(images_for(active), active)
			if active.is_empty() and layer in image_layers:
				var prefix := str(variables.config.get("side_image_prefix_tag", "side"))
				var family: String = program.get("native_appearances", {}).get(args[0], {}).get("flow_side", prefix + " " + args[0])
				var tag := family.get_slice(" ", 1)
				key = StageState.key(tag, layer)
				active = stage_image(key)
				appearance = flow_side_appearance(family, key) if active.is_empty() else ImageAttributes.appearance(images_for(active), active)
			var problem := Flow.command(stage, key, appearance, name, args)
			if not problem.is_empty(): expressions.fail(problem)
		return {"handled": true, "value": null}
	if name in ["world3d.play", "world3d.parallax", "world3d.layout"]:
		if initializing: expressions.fail(name + " requires a live scenario.")
		elif not stage.has("world3d"): expressions.fail(name + " requires an active scene3d.")
		elif name == "world3d.layout":
			var world: String = stage.world3d.world
			if args[0] != "" and args[0] not in world_layouts.get(world,[]):
				expressions.fail("Unknown object layout in " + world + ": " + args[0])
			else:
				stage.world3d.layout = args[0]
				if _kwargs.get("scope","scene") == "story":
					if args[0] == "": stage.get("world_layouts",{}).erase(world)
					else: stage.get_or_add("world_layouts",{})[world] = args[0]
		else: WorldState.command(stage.world3d, name, args, _kwargs)
		return {"handled": true, "value": null}
	if name == "stage.environment":
		if initializing: expressions.fail("stage.environment is a scenario operation, not an initializer.")
		elif args[0] == null: stage.erase("environment")
		elif args[0] not in environment_names: expressions.fail("Unknown environment scene: " + str(args[0]))
		else:
			var record: Dictionary = stage.get("environment", {})
			if record.get("scene") != args[0]: record = {"scene": args[0]}
			record["interactive"] = _kwargs.get("interactive", false)
			stage["environment"] = record
		return {"handled": true, "value": null}
	if name == "stage.transition":
		var target: String = _kwargs.get("target", "stage")
		var problem := StageEnvironment.target_error(target, image_layers)
		if initializing: expressions.fail("stage.transition is a scenario operation, not an initializer.")
		elif not problem.is_empty(): expressions.fail(problem)
		else: transitions.append({"kind": "target", "target": target, "spec": args[0], "stage": stage.duplicate(true)})
		return {"handled": true, "value": {"target": target, "spec": args[0]}}
	if name.begins_with("random.") and name in NativeAPI.names():
		var mode := name.get_slice(".", 1)
		var result = story_random.invoke(mode, args, _kwargs)
		if random_observer.is_valid(): random_observer.call(mode, args, _kwargs)
		return {"handled": true, "value": result}
	if name in ["ui.adjustment", "ui.adjustment_get", "ui.adjustment_set", "ui.adjustment_change"]:
		var result: Dictionary
		match name:
			"ui.adjustment": result = ui_adjustments.create(args, _kwargs)
			"ui.adjustment_get": result = ui_adjustments.get_member(args[0], str(args[1]))
			"ui.adjustment_set": result = ui_adjustments.set_member(args[0], str(args[1]), args[2])
			"ui.adjustment_change": result = ui_adjustments.change(args[0], args[1])
		if result.has("error"): expressions.fail(result.error)
		return {"handled": true, "value": result.get("value")}
	if name == "audio.play_effect":
		var filename = args[0] if not args.is_empty() else _kwargs.filename
		var channel = args[1] if args.size() > 1 else _kwargs.get("channel")
		if channel == null: channel = variables.get("config", {}).get("play_channel", "audio")
		if filename != null:
			if not channel is String or channel.is_empty(): expressions.fail("config.play_channel requires a nonempty channel name.")
			elif channel != "audio": command_audio("play", channel, filename, {"loop": false})
			else:
				var clip := AudioClip.parse(filename)
				if not clip.has("silence"):
					if not initializing and seen_allowed(): persistent.get_or_add(MusicRoom.SEEN, {})[clip.file] = true
					if presentation_calls.is_valid(): presentation_calls.call("rendot.play_effect", [clip], {})
		return {"handled": true, "value": null}
	if name.begins_with("rendot.gallery."):
		return {"handled": true, "value": Gallery.invoke(name.get_slice(".", 2), args[0], args.slice(1), _kwargs, self)}
	if presentation_calls.is_valid():
		var presented_result: Dictionary = presentation_calls.call(name, args, _kwargs)
		if presented_result.get("handled", false): return presented_result
	for extension in extensions:
		if name in extension.call_names():
			var result: Dictionary = extension.invoke(name, args, _kwargs, self)
			if result.get("handled", false): return result
	match name:
		"OS.has_environment": return {"handled": true, "value": OS.has_environment(args[0])}
		"platform.user_age":
			for extension in extensions:
				if not extension.has_method("user_age_range"): continue
				var bounds = extension.user_age_range()
				if bounds is Array and bounds.size() == 2 and bounds[0] is int and bounds[1] is int and -1 <= bounds[0] and bounds[0] <= bounds[1] and bounds[1] <= 150:
					return {"handled": true, "value": bounds.duplicate()}
			return {"handled": true, "value": [-1, 150]}
		"platform.is_target": return {"handled": true, "value": NativeAPI.platform_matches(args[0])}
		"ui.capture_style_block":
			if not initializing or args.size() != 3 or not args[0] is String or not args[1] is String or not args[2] is Dictionary or not _kwargs.is_empty() or not NativeAPI.state_value_valid(args[2]):
				expressions.fail("ui.capture_style_block requires an initializer, a style name, a block identifier and serializable property values.")
				return {"handled": true, "value": null}
			var values := {}
			for key in args[2]:
				if key == "properties":
					if not args[2][key] is Dictionary:
						expressions.fail("Style properties must be a dictionary.")
						return {"handled": true, "value": null}
					values.merge(args[2][key], true)
				else: values[key] = args[2][key]
			initialized_styles.get_or_add(args[0], {"parent": null, "properties": {}}).properties[args[1]] = values
		"ui.capture_style":
			if not initializing or args.size() not in [2, 3] or not args[0] is String or not args[1] is Dictionary or args.size() == 3 and not args[2] is String or not _kwargs.is_empty() or not NativeAPI.state_value_valid(args[1]):
				expressions.fail("ui.capture_style requires an initializer, a style name and serializable property values.")
				return {"handled": true, "value": null}
			var style: Dictionary = initialized_styles.get_or_add(args[0], {"parent": null, "properties": {}})
			style.properties.merge(args[1], true)
			if args.size() == 3: style.parent = args[2]
		"ui.register_overlay": variables.config.overlay_screens.append(args[0])
		"dialogue.register_id_prefix": variables.config.character_id_prefixes.append(args[0])
		"ui.preference": return {"handled": true, "value": gui_preference(args, _kwargs)}
		"story.suspend_rollback":
			var flag = args[0] if not args.is_empty() else _kwargs.get("flag")
			if not flag is bool: expressions.fail("Suspending rollback requires a Boolean flag.")
			else: rollback_suspended = flag
		"story.rollback_identifier": return {"handled": true, "value": waiting.get("rollback_identifier") if rollback_allowed() else null}
		"story.identifier_checkpoints": return {"handled": true, "value": identifier_checkpoints(args[0])}
		"story.can_rollback": return {"handled": true, "value": can_rollback()}
		"story.in_rollback": return {"handled": true, "value": not future.is_empty()}
		"story.roll_forward_info":
			var data = waiting.get("data") if waiting.get("op") == "checkpoint" and not future.is_empty() else null
			return {"handled": true, "value": data.duplicate(true) if data is Array or data is Dictionary else data}
		"story.fix_rollback":
			for checkpoint in checkpoints: checkpoint["fixed_rollback"] = true
		"story.in_fixed_rollback": return {"handled": true, "value": in_fixed_rollback()}
		"story.block_rollback":
			checkpoints.clear()
			future.clear()
			if not contexts.is_empty() and contexts.back().request.get("after_load", false):
				contexts.back().request["block_loaded_rollback"] = true
		"storage.has_persistent":
			return {"handled": true, "value": persistent.has(args[0] if not args.is_empty() else _kwargs.field_name)}
		"storage.clear_persistent":
			clear_persistent(args[0] if not args.is_empty() else _kwargs.get("progress", false))
		"storage.flush", "ui.refresh":
			if name == "storage.flush" and not initializing_profile and profiles.writer.is_valid():
				var problem: String = profiles.writer.call(persistent, true)
				if not problem.is_empty(): expressions.fail(problem)
			events.append({"refresh": true})
		"ui.notify": events.append({"action": {"constructor": "Notify", "args": args, "kwargs": _kwargs}})
		"sound.play", "music.play", "sound.stop", "music.stop", "sound.queue", "music.queue":
			var command := name.get_slice(".", 1)
			var options := _kwargs.duplicate()
			var channel_index := 0 if command == "stop" else 1
			var channel = args[channel_index] if args.size() > channel_index else options.get("channel", name.get_slice(".", 0))
			if name in AudioClip.PLAY_ARGUMENTS:
				var parameters: Array = AudioClip.PLAY_ARGUMENTS[name]
				for index in range(2, mini(args.size(), parameters.size())): options[parameters[index]] = args[index]
			if options.has("relative_volume"): options.volume = options.relative_volume
			if command == "queue":
				if not options.has("clear_queue"): options.clear_queue = true
				if name == "sound.queue" and not options.has("loop"): options.loop = false
			if command == "stop" and args.size() > 1: options.fadeout = args[1]
			var asset = args[0] if command != "stop" and not args.is_empty() else options.get("filenames", options.get("filename"))
			command_audio(command, str(channel), asset, options)
		"platform.variant": return {"handled": true, "value": variant_matches(args[0])}
		"GamepadExists": return {"handled": true, "value": not Input.get_connected_joypads().is_empty()}
		"text.substitute":
			var scanner := preload("res://addons/rendot/language/text_substitution.gd").new()
			var rendered := scanner.substitute(args, _kwargs, variables, expressions, program.get("expressions", {}), translated_string)
			if not scanner.error.is_empty(): expressions.fail(scanner.error)
			return {"handled": true, "value": rendered}
		"text.filter_tags", "text.check_tags", "text.transform":
			if name == "text.transform":
				var method: String = TextTags.options(name, args, _kwargs).function
				if method not in TextTags.CONVERSIONS and (not story_methods.has(method) or story_methods[method].signature.command):
					expressions.fail("Text transforms require a registered query: " + method)
					return {"handled": true}
			return {"handled": true, "value": TextTags.apply(name, args, _kwargs, transform_run)}
		"SideImage": return {"handled": true, "value": side_image(args, _kwargs)}
		"ui.text_properties", "ui.button_text_properties", "ui.button_properties":
			var helper = preload("res://addons/rendot/runtime/gui_properties.gd")
			var button := name == "ui.button_properties"
			var arguments_error: String = helper.arguments_error(button, args, _kwargs)
			if not arguments_error.is_empty():
				expressions.fail(arguments_error)
				return {"handled": true, "value": null}
			var kind = args[0] if not args.is_empty() else _kwargs.get("kind")
			var accent = args[1] if args.size() > 1 else _kwargs.get("accent", false)
			var result: Dictionary = helper.button_properties(variables.gui, kind, "small" in active_variants()) if button else helper.text_properties(variables.gui, kind, accent, variables.config.get("gui_text_position_properties", true))
			return {"handled": true, "value": result}
		"story.choice_checkpoint": pass # A menu checkpoint records the decision below.
		"story.pop_call":
			if not stack.is_empty():
				restore_dynamic_scope()
				stack.pop_back()
		"story.dynamic": make_dynamic(args, _kwargs)
		"story.return_stack": return {"handled": true, "value": [] if initializing else return_stack()}
		"story.set_return_stack": set_return_stack(args[0] if not args.is_empty() else _kwargs.stack)
		"story.call_stack_depth":
			if not _kwargs.is_empty(): expressions.fail("call_stack_depth takes no keywords.")
			return {"handled": true, "value": stack.size()}
		"story.labels":
			if not _kwargs.is_empty(): expressions.fail("labels takes no keywords.")
			return {"handled": true, "value": program.labels.keys()}
		"story.has_label", "story.seen_label", "story.mark_label_seen", "story.mark_label_unseen":
			if not _kwargs.is_empty(): expressions.fail("Label queries and markers take no keywords."); return {"handled": true, "value": null}
			var seen_labels: Dictionary = persistent.get_or_add("_rendot_seen_labels", {})
			match name:
				"story.has_label": return {"handled": true, "value": return_address(args[0]) >= 0}
				"story.seen_label": return {"handled": true, "value": seen_labels.has(args[0])}
				"story.mark_label_seen": seen_labels[args[0]] = true
				"story.mark_label_unseen": seen_labels.erase(args[0])
		"ui.dispatch": events.append({"action": args[0]})
		_:
			if program.characters.has(name):
				caption = {"who": name, "text": str(args[0]) if not args.is_empty() else "", "interact": _kwargs.get("interact", true)}
				return {"handled": true, "value": null}
			if program.transforms.has(name): return {"handled": true, "value": {"transform": name, "args": args, "kwargs": _kwargs}}
			return {"handled": false}
	return {"handled": true, "value": null}

func attribute_sort_key(item: String, method: String):
	if not expressions.error.is_empty(): return null
	match method:
		"len": return item.length()
		"str": return item
		"str.lower": return item.to_lower()
		"str.upper": return item.to_upper()
	if story_methods.has(method): return call_story_method(method, [item], {}).get("value")
	for extension in extensions:
		if method in extension.call_names(): return extension.invoke(method, [item], {}, self).get("value")
	expressions.fail("Unknown image attribute sort key: " + method)
	return null

func transition_enabled(always: bool, force := false):
	# None means the reader interrupted a blocking effect. A suppressed
	# request leaves an existing queue intact, while a disabled one clears it.
	if not presentation_calls.is_valid(): return true
	return presentation_calls.call("stage.queue_transition", [always, force], {}).get("value", true)

func automatic_stage_transition(op: Dictionary) -> bool:
	var effect = variables._scene_show_hide_transition
	if not expressions.truth(effect): return false
	if not transition_enabled(false):
		transition_checkpoint()
		return false
	if not queue_statement_transition(effect, op): return true
	if StageCalls.transition_targets(effect, null).get(null) == null: return false
	var wait := op.duplicate()
	wait.merge({"op": "transition", "automatic": true}, true)
	interact(wait)
	return true

func transition_checkpoint() -> void:
	# A queued effect retains its outgoing frame across "with None".
	if queued_transitions.is_empty(): transitions.append({"kind": "checkpoint", "stage": stage.duplicate(true)})
	clear_transient_images()

func queue_statement_transition(spec: Variant, op: Dictionary, always := false) -> bool:
	expressions.error = ""
	call_adapter("stage.queue_transition", [spec], {"always": always})
	if expressions.error.is_empty(): return true
	abort_at(op, expressions.error)
	return false

func transition_request(name: String, args: Array, kwargs: Dictionary):
	var layer = StageCalls.argument(name, args, kwargs, "layer")
	var targets := StageCalls.transition_targets(StageCalls.argument(name, args, kwargs, "trans"), layer)
	for key in targets:
		if key != null and key not in image_layers:
			expressions.fail("Unknown stage layer: " + str(key))
			return null
	if name == "stage.queued_transition":
		return queued_transitions[layer].spec.duplicate(true) if queued_transitions.has(layer) else null
	if name == "stage.ongoing_transition":
		# Whole-stage effects end when the reader resumes the script.
		if layer == null and not is_same(current_statement, waiting): return null
		return presentation_calls.call(name, [layer], {}).get("value") if presentation_calls.is_valid() else null
	var priority = StageCalls.argument(name, args, kwargs, "priority", 0)
	var always: bool = StageCalls.argument(name, args, kwargs, "always", false)
	var force: bool = StageCalls.argument(name, args, kwargs, "force", false)
	var enabled = transition_enabled(always, force)
	if enabled == null: return null
	for key in targets:
		if queued_transitions.has(key) and priority < queued_transitions[key].priority: continue
		if not enabled or targets[key] == null: queued_transitions.erase(key)
		else: queued_transitions[key] = {"spec": targets[key].duplicate(true), "priority": priority, "always": always}
	return null

func stage_call(name: String, args: Array, kwargs: Dictionary) -> Dictionary:
	var calls = StageCalls
	if initializing and name not in calls.INITIAL:
		expressions.fail(name + " belongs to live story execution."); return {"handled": true, "value": null}
	if name in ["stage.show", "stage.seen_image", "stage.mark_image_seen", "stage.mark_image_unseen"]:
		var seen_error: String = calls.seen_error(persistent)
		if not seen_error.is_empty(): expressions.fail(seen_error); return {"handled": true, "value": null}
	if name in calls.TRANSITIONS:
		return {"handled": true, "value": transition_request(name, args, kwargs)}
	var image: String = calls.image_name(calls.argument(name, args, kwargs, "name", ""))
	var tag: String = calls.argument(name, args, kwargs, "tag", image.get_slice(" ", 0)) if calls.argument(name, args, kwargs, "tag") != null else image.get_slice(" ", 0)
	if name == "stage.image_bounds": tag = tag.strip_edges().get_slice(" ", 0)
	var layer_name = calls.argument(name, args, kwargs, "layer")
	if layer_name == null: layer_name = "master" if tag.is_empty() else default_stage_layer(tag)
	if "layer" in calls.PARAMETERS[name] and layer_name not in image_layers:
		expressions.fail("Unknown stage layer: " + layer_name); return {"handled": true, "value": null}
	var key := StageState.key(tag, layer_name)
	var result = null
	match name:
		"stage.show", "stage.hide", "stage.clear":
			var op: Dictionary = calls.operation(name, args, kwargs, "stage_call/" + str(ip))
			if name == "stage.show":
				for transform in calls.argument(name, args, kwargs, "at_list", []):
					if transform.has("transform") and (not variables.get(str(transform.transform)) is Dictionary or variables[str(transform.transform)].get("transform") != transform.transform):
						expressions.fail("Unknown native transform: " + str(transform.transform)); return {"handled": true, "value": null}
			if name == "stage.clear" and variables._window_auto: auto_window("scene")
			update_stage(op)
		"stage.show_layer_at":
			var camera: bool = calls.argument(name, args, kwargs, "camera", false)
			var reset = calls.argument(name, args, kwargs, "reset")
			var items: Array = calls.layer_placement(calls.argument(name, args, kwargs, "at_list"))
			var data := {"layer": layer_name, "reset": not camera if reset == null else reset, "atl": null,
				"at": items.map(func(item): return {"type":"Constant", "value":item.duplicate(true)})}
			update_layer({"command":"camera" if camera else "show layer", "data":data, "id":name, "file":"", "line":1})
		"stage.image_bounds":
			if not stage_image(key).is_empty() and presentation_calls.is_valid():
				var size := [calls.argument(name, args, kwargs, "width"), calls.argument(name, args, kwargs, "height")]
				result = presentation_calls.call("rendot.image_bounds", [key] + size, {}).get("value")
		"stage.placement":
			var props := displayable_placement(calls.argument(name, args, kwargs, "d"))
			result = preload("res://addons/rendot/presentation/stage_placement.gd").placement_record(props)
		"stage.at_list":
			if not stage_image(key).is_empty():
				var placement: Dictionary = stage.get("transforms", {}).get(key, {})
				result = [] if placement.get("inherited", false) else placement.get("at", []).duplicate(true)
		"stage.showing", "stage.showing_prefix":
			var shown := stage_image(key)
			if name == "stage.showing_prefix": result = null if shown.is_empty() else ImageAttributes.showing_prefix(shown, image)
			else:
				var requested := ImageAttributes.words(image).slice(1)
				var attributes := ImageAttributes.words(shown).slice(1)
				result = not shown.is_empty() and requested.all(func(attribute): return attribute in attributes)
		"stage.has_side_image": result = selected_portrait() != null
		"stage.side_image":
			var portrait = find_portrait(calls.argument(name, args, kwargs, "prefix_tag"), calls.argument(name, args, kwargs, "image_tag"),
					calls.argument(name, args, kwargs, "not_showing"), calls.argument(name, args, kwargs, "layer"))
			if portrait != null: result = ImageAttributes.words(portrait)
		"stage.check_attributes", "stage.ordered_attributes":
			var filters: Array = calls.argument(name, args, kwargs, "attributes", [])
			var query: Dictionary
			if name == "stage.check_attributes":
				query = ImageAttributes.check_attributes(images_for(tag), filters)
			else:
				var method = calls.argument(name, args, kwargs, "sort")
				if method is Dictionary: method = method.native_function
				query = ImageAttributes.ordered_attributes(images_for(tag), filters, Callable() if method == null else attribute_sort_key.bind(method))
			if query.has("error"): expressions.fail(query.error)
			else: result = query.value
		"stage.clear_attributes":
			var shown := stage_image(key)
			var prior := str(character_attributes.get(key, shown))
			var family := str(variables.config.get("side_image_prefix_tag", "side")) + " " + tag
			if shown.is_empty() and program.get("native_appearances", {}).get(family, {}).has("flow_actor"):
				character_attributes.erase(key)
				sync_flow_side(key)
			elif ImageAttributes.words(prior).size() > 1:
				var base := prior.get_slice(" ", 0)
				var selected := ImageAttributes.select(images_for(base), base)
				if not selected.error.is_empty(): expressions.fail(selected.error)
				elif not selected.image.is_empty():
					character_attributes[key] = selected.image
					if not shown.is_empty(): set_say_image(key, selected.image, current_statement)
		"stage.set_tag_attributes":
			var family := str(variables.config.get("side_image_prefix_tag", "side")) + " " + tag
			var portrait := flow_side_appearance(family, key, ImageAttributes.words(image).slice(1)) if stage_image(key).is_empty() else {}
			if not portrait.is_empty():
				character_attributes[key] = " ".join([tag] + portrait.attributes)
				Flow.play(stage, key, portrait, portrait.motions)
			else:
				var selected := ImageAttributes.select(images_for(image), image, str(character_attributes.get(key, stage_image(key))))
				if not selected.error.is_empty(): expressions.fail(selected.error)
				elif selected.known and not selected.image.is_empty(): character_attributes[key] = selected.image
			sync_flow_side(key)
		"stage.attributes":
			var selected: String = str(character_attributes.get(key, stage_image(key)))
			result = calls.argument(name, args, kwargs, "if_hidden") if selected.is_empty() else ImageAttributes.words(selected).slice(1)
		"stage.showing_tags", "stage.zorders":
			result = []
			for actor in StageState.ordered(stage, image_layers):
				if StageState.layer(stage, actor) != layer_name: continue
				var actor_tag: String = actor.get_slice("::", 1) if actor.contains("::") else actor
				result.append([actor_tag, stage.get("zorders", {}).get(actor, 0)] if name == "stage.zorders" else actor_tag)
		"stage.set_zorder": StageState.change_zorder(stage, image_layers, key, calls.argument(name, args, kwargs, "zorder"))
		"stage.hidden_tags":
			result = []
			for actor in character_attributes:
				var owner: String = actor.get_slice("::", 0) if actor.contains("::") else "master"
				if owner == layer_name and stage_image(actor).is_empty(): result.append(actor.get_slice("::", 1) if actor.contains("::") else actor)
		"stage.can_show":
			var selected := ImageAttributes.select(images_for(image), image, stage_image(key) if not stage_image(key).is_empty() else str(character_attributes.get(key, "")))
			result = ImageAttributes.words(selected.image) if selected.known and not selected.image.is_empty() and selected.error.is_empty() else null
		"stage.registered_image": result = image if image_catalog.has(image) else null
		"stage.has_image":
			var parts := ImageAttributes.words(image)
			result = false
			while not parts.is_empty():
				if image_catalog.has(" ".join(parts)): result = true; break
				if calls.argument(name, args, kwargs, "exact", false): break
				parts.pop_back()
		"stage.images": result = image_catalog.keys().duplicate()
		"stage.image_tags": result = images_by_tag.keys()
		"stage.speaking_tag": result = program.characters.get(waiting.get("who", ""), {}).get("properties", {}).get("image") if waiting.get("op") == "say" else null
		"stage.seen_image": result = persistent.get("_rendot_seen_images", {}).has(image)
		"stage.mark_image_seen": persistent.get_or_add("_rendot_seen_images", {})[image] = true
		"stage.mark_image_unseen": persistent.get_or_add("_rendot_seen_images", {}).erase(image)
	return {"handled": true, "value": result}

func displayable_placement(subject, depth := 0) -> Dictionary:
	if depth > 20:
		expressions.fail("Cyclic image placement.")
		return {}
	if subject is String or subject is Array:
		var image := StageCalls.image_name(subject)
		var definition: Dictionary = program.images.get(image, {})
		if definition.get("expression") != null: return displayable_placement(value(definition.expression), depth + 1)
		if presentation_calls.is_valid(): return presentation_calls.call("rendot.placement", [image], {}).get("value", {})
		return {}
	if not subject is Dictionary: return {}
	if subject.has("transform"):
		var problem := stage_transform_error(subject)
		if not problem.is_empty(): expressions.fail(problem); return {}
		if presentation_calls.is_valid(): return presentation_calls.call("rendot.placement", [subject], {}).get("value", {})
		return {}
	var placement = preload("res://addons/rendot/presentation/stage_placement.gd")
	var problem: String = placement.properties_error(subject.get("kwargs", {}))
	if not problem.is_empty(): expressions.fail(problem); return {}
	var props: Dictionary = placement.normalize_properties(subject.get("kwargs", {}))
	if props.has("error"): expressions.fail(props.error); return {}
	if subject.get("constructor") == "Transform":
		var args: Array = subject.get("args", [])
		var child = subject.kwargs.get("child") if args.is_empty() else args[0]
		if child != null:
			var inherited := displayable_placement(child, depth + 1)
			for field in ["xoffset", "yoffset"]: props[field] = props.get(field, 0) + inherited.get(field, 0)
			props["subpixel"] = props.get("subpixel", false) or inherited.get("subpixel", false)
			props.merge(inherited)
	return props

func variant_matches(value) -> bool:
	if value is String: return value in active_variants()
	if value is Array and value.all(func(item): return item is String): return value.any(func(item): return item in active_variants())
	expressions.fail("Variant selection requires a name or a list of names.")
	return false

func gui_preference(args: Array, kwargs: Dictionary):
	var parameters := ["name", "default"]
	if args.size() > 2 or kwargs.keys().any(func(key): return key not in parameters or parameters.find(key) < args.size()): return expressions.fail("GUI preference accepts a name and an optional default.")
	var preference_name = args[0] if not args.is_empty() else kwargs.get("name")
	if not preference_name is String: return expressions.fail("GUI preference requires a string name.")
	var values = persistent.get_or_add("_gui_preference", {})
	var defaults = persistent.get_or_add("_gui_preference_default", {})
	if not values is Dictionary or not defaults is Dictionary: return expressions.fail("GUI preference storage must contain dictionaries.")
	if args.size() == 2 or kwargs.has("default"):
		var default_value = args[1] if args.size() == 2 else kwargs.default
		if not NativeAPI.state_value_valid(default_value): return expressions.fail("GUI preference defaults must be serializable.")
		if not defaults.has(preference_name) or defaults[preference_name] != default_value:
			values[preference_name] = default_value.duplicate(true) if default_value is Array or default_value is Dictionary else default_value
			defaults[preference_name] = default_value.duplicate(true) if default_value is Array or default_value is Dictionary else default_value
	if not values.has(preference_name): return expressions.fail("GUI preference needs a default on its first use: " + preference_name)
	return values[preference_name]

func transform_run(method: String, run: String) -> String:
	if not expressions.error.is_empty(): return ""
	var result := call_story_method(method, [run], {})
	if not result.get("value") is String:
		expressions.fail("Text transform must return a string: " + method)
		return ""
	return result.value

func side_image(args: Array, kwargs: Dictionary):
	var prefix = args[0] if not args.is_empty() else kwargs.get("prefix_tag")
	var portrait = selected_portrait(prefix, kwargs.get("not_showing", args[1] if args.size() > 1 else null))
	return portrait if portrait != null else variables.config.get("side_image_null")

func selected_portrait(prefix = null, hidden_only = null):
	if prefix == null: prefix = variables.get("_side_image_prefix_tag")
	if prefix == null: prefix = variables.config.get("side_image_prefix_tag", "side")
	var tag = variables.get("_side_image_tag")
	if tag == null: tag = variables.config.get("side_image_tag")
	return find_portrait(prefix, tag, hidden_only, null)

# The screen displayable may have a fallback. Queries only describe real matches.
func find_portrait(prefix, image_tag, hidden_only, layer):
	if not prefix is String or not prefix.is_valid_identifier() or image_tag != null and (not image_tag is String or not image_tag.is_valid_identifier()):
		abort("Expected a single side image prefix and character tag."); return null
	var key := character_image_key(str(variables.get("_last_say_who", ""))) if image_tag == null else StageState.key(image_tag, default_stage_layer(image_tag) if layer == null else layer)
	if key.is_empty(): return null
	var tag := key.get_slice("::", 1) if key.contains("::") else key
	if hidden_only == null: hidden_only = variables.config.get("side_image_only_not_showing", true)
	if hidden_only and not stage_image(key if layer == null else StageState.key(tag, layer)).is_empty(): return null
	var attributes := ImageAttributes.words(str(character_attributes.get(key, stage_image(key))))
	if image_tag != null and attributes.size() < 2 and variables.config.get("side_image_requires_attributes", true): return null
	var portrait := flow_side_appearance(prefix + " " + tag, key)
	if not portrait.is_empty():
		var actor_key := StageState.key(portrait.profile.flow_actor, key.get_slice("::", 0) if key.contains("::") else "master")
		if hidden_only and not stage_image(actor_key).is_empty(): return null
		return " ".join([portrait.name] + portrait.attributes)
	if attributes.is_empty(): attributes.append(tag)
	else: attributes[0] = tag
	var selected := ImageAttributes.side(images_for(prefix), prefix, attributes)
	if not selected.error.is_empty(): abort(selected.error); return null
	return selected.image if not selected.image.is_empty() else null

const AudioClip = preload("res://addons/rendot/runtime/audio_clip.gd")

# Only named zero-argument queries cross saves. Native targets stay bound to this player.
func valid_queue_method(method) -> bool:
	if not method is String or not story_methods.has(method): return false
	var signature: Dictionary = story_methods[method].signature
	return not signature.command and signature.return_type in [TYPE_STRING, TYPE_ARRAY, TYPE_NIL] and not StoryMethod.arguments(signature, [], {}).has("error")

func fill_audio_queue(channel: String) -> bool:
	if not running or filling_audio_queue or not audio_queue_methods.has(channel): return false
	var spec: Dictionary = audio.get(channel, {})
	if not spec.get("queue", []).is_empty() or spec.get("track", 0) + 1 < spec.get("playlist", []).size(): return false
	filling_audio_queue = true
	var next = call_story_method(audio_queue_methods[channel], [], {}).get("value")
	filling_audio_queue = false
	if not expressions.error.is_empty():
		abort(expressions.error)
		return false
	if next == null or next == "" or next is Array and next.is_empty(): return false
	var paused: bool = spec.get("paused", false)
	var queued := command_audio("queue", channel, next, {"loop": false})
	if paused: spec.paused = true
	return queued

func channel_call(name: String, args: Array, kwargs: Dictionary) -> Dictionary:
	var method := name.get_slice(".", 1)
	var index := AudioClip.channel_index(name)
	var channel: String = args[index] if args.size() > index else kwargs.get("channel", name.get_slice(".", 0))
	var spec: Dictionary = audio.get(channel, {})
	var active: bool = not spec.is_empty() and not spec.get("stopped", false) and not spec.get("completed", false)
	var result = null
	match method:
		"get_state":
			if active: result = "paused" if spec.get("paused", false) else "playing"
			else: result = "ended" if spec.get("completed", false) else "idle"
		"set_queue_empty_callback":
			var method_name = args[0] if not args.is_empty() else kwargs.callback
			if method_name == null: audio_queue_methods.erase(channel)
			elif valid_queue_method(method_name): audio_queue_methods[channel] = method_name
			else: expressions.fail("Register a zero-argument Story Method query returning a filename or playlist: " + str(method_name))
		"set_mixer":
			var category: String = args[1] if args.size() > 1 else kwargs.mixer
			var fallback: bool = args[2] if args.size() > 2 else kwargs.get("default", false)
			if category == "sfx": category = "sound"
			if not initializing: expressions.fail("Assign a channel mixer during initialization.")
			elif not fallback or not channel_mixers.has(channel):
				if presentation_calls.is_valid() and presentation_calls.call("rendot.audio_category", [category], {}).get("available", true) == false:
					expressions.fail("Add a category bus in Game Config for " + category)
				else: channel_mixers[channel] = category
		"pump":
			if initializing: expressions.fail("Pump audio during playback.")
			elif presentation_calls.is_valid(): presentation_calls.call("rendot.audio_pump", [], {})
		"is_playing": result = active
		"get_playing": result = spec.asset if active else null
		"get_pause": result = spec.get("paused", false)
		"get_loop":
			var last: Dictionary = spec.queue.back() if active and not spec.queue.is_empty() else spec
			if active and last.loop: result = last.get("playlist", [last.asset]).duplicate()
		"set_pan", "set_volume":
			var key := method.trim_prefix("set_")
			var value: float = args[0] if not args.is_empty() else kwargs[key]
			var delay: float = args[1] if args.size() > 1 else kwargs.get("delay", 0.0)
			var levels: Dictionary = audio_levels.get_or_add(channel, {})
			var initial: float = levels[key].value if levels.has(key) else (1.0 if key == "volume" else 0.0)
			levels[key] = {"value": initial if delay > 0 else value, "target": value, "remaining": delay}
		"set_pause":
			if active: spec["paused"] = args[0] if not args.is_empty() else kwargs.value
		"seek":
			if active:
				spec.position = maxf(0.0, float(args[0] if not args.is_empty() else kwargs.position))
				spec["started"] = true
				if presentation_calls.is_valid(): presentation_calls.call("rendot.seek", [channel, spec.serial, spec.position], {})
		"get_pos", "get_duration":
			var clock := {}
			if active and presentation_calls.is_valid(): clock = presentation_calls.call("rendot.audio_clock", [channel, spec.serial], {})
			if method == "get_duration": result = clock.get("duration", 0.0)
			elif active: result = clock.get("position", spec.position)
	return {"handled": true, "value": result}

static func audio_options_error(options: Dictionary) -> String:
	for field in ["volume", "fadein", "fadeout"]:
		if options.get(field) != null and not Voice.time_valid(options[field]):
			return "Audio " + field + " requires a finite nonnegative number."
	return ""

func command_audio(command: String, channel: String, asset, options := {}, source := {}) -> bool:
	var problem := audio_options_error(options)
	var playlist := []
	var filenames := PackedStringArray()
	if problem.is_empty() and command != "stop":
		if asset is Array and not asset.is_empty() and asset.all(func(track): return track is String):
			playlist = asset.duplicate()
			asset = playlist.front()
		if not (asset is String or asset is StringName): problem = "Audio requires a filename or a nonempty list of filenames."
		elif options.get("loop") != null and not options.loop is bool: problem = "Audio loop requires a Boolean value."
		elif not options.get("clear_queue", false) is bool: problem = "Audio clear_queue requires a Boolean value."
		elif playlist.size() > 1 and channel == dialogue_voice_channel: problem = "Dialogue voice requires a single filename."
		else:
			for track in [asset] if playlist.is_empty() else playlist:
				var clip := AudioClip.parse(track)
				if clip.has("error"):
					problem = clip.error
					break
				if clip.has("file") and not clip.has("silence"): filenames.append(clip.file)
	if not problem.is_empty():
		if source.is_empty(): abort(problem)
		else: abort_at(source, problem)
		return false
	if asset is StringName: asset = str(asset)
	if not initializing and seen_allowed():
		for filename in filenames: persistent.get_or_add(MusicRoom.SEEN, {})[filename] = true
	if command == "play" and options.get("if_changed", false):
		var active: Dictionary = audio.get(channel, {})
		var tracks: Array = [asset] if playlist.is_empty() else playlist
		if active.get("asset") in tracks and not active.get("stopped", false) and not active.get("completed", false):
			active.queue.clear()
			active.loop = options.loop if options.get("loop") != null else audio_channel_loops.get(channel, channel == "music")
			if playlist.is_empty():
				active.erase("playlist")
				active.erase("track")
			else:
				active["playlist"] = tracks
				active["track"] = tracks.find(active.asset)
			return true
	var original = asset
	if command != "stop" and channel == dialogue_voice_channel and not source_voice_enabled and not options.get("localized", false):
		asset = localized_voice.call({}, str(asset)) if localized_voice.is_valid() else ""
		if asset.is_empty():
			if options.get("sample", false): return false
			# Remember the original command for the following line and language changes.
			audio_revision += 1
			audio[dialogue_voice_channel] = {"asset": original, "serial": audio_revision, "position": 0.0, "loop": false, "queue": [], "pending_dialogue": true, "stopped": true, "fadeout": 0.0, "volume": null, "locale": voice_locale}
			return false
	audio_revision += 1
	if command == "stop":
		var stopped := {"stopped": true, "serial": audio_revision, "fadeout": options.get("fadeout", 0.0), "position": 0.0}
		var current: Dictionary = audio.get(channel, {})
		if current.has("voice_tag"): stopped["voice_tag"] = current.voice_tag
		audio[channel] = stopped
		return true
	var spec := {"asset": asset, "serial": audio_revision, "position": 0.0, "loop": options.loop if options.get("loop") != null else audio_channel_loops.get(channel, channel == "music"), "options": "", "queue": [], "fadeout": options.get("fadeout"), "fadein": options.get("fadein"), "volume": options.get("volume")}
	if source.has("audio") and source.has("id") and source.audio.file.get("type") == "Constant" and source.audio.file.get("value") == asset:
		spec["source_id"] = source.id
	if audio_filters.has(channel): AudioFilters.assign(spec, audio_filters[channel])
	if playlist.size() > 1:
		spec["playlist"] = playlist
		spec["track"] = 0
	if channel == dialogue_voice_channel:
		spec["pending_dialogue"] = true
		if not source_voice_enabled:
			spec["locale"] = voice_locale
			if not options.get("localized", false): spec["original_asset"] = original
	if command == "queue" and audio.has(channel) and not audio[channel].get("stopped", false) and not audio[channel].get("completed", false):
		if options.get("clear_queue", false):
			audio[channel].queue.clear()
			audio[channel].erase("playlist")
			audio[channel].erase("track")
		if audio[channel].has("paused"): audio[channel].paused = false
		audio[channel].queue.append(spec)
	else: audio[channel] = spec
	return true

func complete_interaction(token: String, result, cancelled := false) -> bool:
	if not running or waiting.get("op") != "interaction" or waiting.get("token") != token: return false
	if not NativeAPI.state_value_valid(result): return false
	if cancelled and not interaction_definitions.get(waiting.interaction, {}).get("cancellable", true): return false
	submit(null if cancelled else result)
	return error.is_empty()

func submit(result) -> void:
	if in_fixed_rollback(): rollforward(); return
	if waiting.has("menu_request") and not NativeAPI.state_value_valid(result): abort("Menu results require finite serializable data."); return
	future.clear()
	if waiting.get("native_call", false):
		var source := source_instruction(waiting.id)
		if not source.target.is_empty(): expressions.assign(source.target, result, variables)
		if not expressions.error.is_empty(): abort_at(source, expressions.error); return
	elif waiting.op == "screen":
		screens.erase(waiting.screen)
	if waiting.op not in ["pause", "transition"]: variables._return = result
	pump()

# Execute only on entry. Repainting, loading and rollback use the saved stage and audio.
func translated_media(speech: Dictionary) -> void:
	var key := "%s--%d" % [speech.get("identifier", ""), int(speech.get("translation_index", 0)) + 1]
	for command in language_commands.get(key, []):
		match command.op:
			"scene", "show", "hide":
				var op := StageCalls.operation("stage.show", [command.image], {}, speech.id)
				op.op = command.op
				op.file = speech.file
				op.line = speech.line
				if op.op == "scene" and variables._window_auto: auto_window("scene")
				update_stage(op)
			"play", "queue":
				var loop: bool = audio_channel_loops.get(command.channel, command.channel == "music")
				command_audio(command.op, command.channel, command.asset, {"loop": loop}, speech)
			"stop":
				if audio.has(command.channel): command_audio("stop", command.channel, null, {}, speech)
		if not error.is_empty(): return

func advance_translation() -> void:
	if in_fixed_rollback(): rollforward(); return
	var next := waiting.duplicate(true)
	next["translation_index"] = int(waiting.get("translation_index", 0)) + 1
	next.erase("substitutions")
	if not language_commands.is_empty():
		translated_media(next)
		if not error.is_empty(): return
	if not source_voice_enabled: automatic_voice(next)
	capture_dialogue(next)
	future.clear()
	interact(next, true)

func active_menu() -> Dictionary:
	return waiting if waiting.get("op") == "menu" else waiting.get("choice_overlay", {})

func menu_choice_location() -> String:
	var id: String = active_menu().get("id", "")
	var source := source_instruction(id)
	return source.get("choice_location", "instruction/" + id)

func menu_choice_chosen(index: int) -> bool:
	var menu := active_menu()
	if index < 0 or index >= menu.get("choices", []).size(): return false
	var choice: Dictionary = menu.choices[index]
	if menu.has("menu_request") and not choice.get("selectable", true): return false
	return preload("res://addons/rendot/runtime/menu_request.gd").chosen(persistent, menu_choice_location(), choice.text)

func in_fixed_rollback() -> bool:
	return not future.is_empty() and not checkpoints.is_empty() and checkpoints.back().get("fixed_rollback", false) == true

func choice_enabled(index: int) -> bool:
	var menu := active_menu()
	if index < 0 or index >= menu.get("choices", []).size() or not menu.choices[index].get("selectable", true): return false
	return not in_fixed_rollback() or checkpoints.back().get("chosen_index", index) == index

func choose(index: int) -> bool:
	if not running or not choice_enabled(index): return false
	if in_fixed_rollback(): return rollforward()
	var history_error: String = preload("res://addons/rendot/runtime/menu_request.gd").history_error(persistent)
	if not history_error.is_empty(): abort_at(source_instruction(waiting.id), history_error); return false
	if waiting.has("choice_overlay"):
		var item: Dictionary = waiting.choice_overlay.choices[index]
		preload("res://addons/rendot/runtime/menu_request.gd").mark_chosen(persistent, menu_choice_location(), item.text)
		if not checkpoints.is_empty(): checkpoints.back()["chosen_index"] = index
		if waiting.op == "pause" and waiting.get("native_call", false): submit(true)
		elif waiting.op in ["say", "pause"]: advance()
		else: submit(item.value.duplicate(true) if item.value is Array or item.value is Dictionary else item.value)
		return error.is_empty()
	if waiting.has("menu_set"):
		var collection: Dictionary = preload("res://addons/rendot/runtime/menu_request.gd").set_collection(waiting.menu_set.path, variables)
		if collection.has("error"): abort_at(source_instruction(waiting.id), collection.error); return false
		if collection.value.size() >= preload("res://addons/rendot/runtime/menu_request.gd").LIMIT: abort_at(source_instruction(waiting.id), "Menu set exceeds the native size limit."); return false
		collection.value.append(waiting.choices[index].text)
	preload("res://addons/rendot/runtime/menu_request.gd").mark_chosen(persistent, menu_choice_location(), waiting.choices[index].text)
	if not checkpoints.is_empty(): checkpoints.back()["chosen_index"] = index
	if not waiting.has("menu_request"): return super.choose(index)
	var selected = waiting.choices[index].value
	submit(selected.duplicate(true) if selected is Array or selected is Dictionary else selected)
	return error.is_empty()

func advance() -> void:
	if waiting.get("op") == "transition" and waiting.get("with_result", false):
		if running: submit(false)
		return
	if waiting.get("op") == "pause" and waiting.get("native_call", false):
		if running and not waiting.hard: submit(true)
		return
	if waiting.get("op") in ["screen", "input", "video", "interaction", "ui_interaction", "cg_gallery"]: return
	if waiting.get("op") != "menu" and in_fixed_rollback(): rollforward(); return
	super.advance()

func rollback() -> bool:
	return rollback_steps(1) > 0

func rollback_allowed() -> bool:
	return contexts.is_empty() and variables.get("config", {}).get("rollback_enabled", true) and expressions.truth(variables.get("_rollback", true))

func intermediate_nvl_line(state: Dictionary) -> bool:
	if state.waiting.get("op") != "say" or not state.variables.get("config", {}).get("nvl_paged_rollback", false): return false
	return program.characters.get(state.waiting.who, {}).get("nvl", false) and not nvl_page_end(state.waiting, state.ip)

func rollback_stop(state: Dictionary, force := false) -> bool:
	if intermediate_nvl_line(state): return false
	if not force and (state.get("rollback_suspended", false) or not expressions.truth(state.variables.get("_rollback", true))): return false
	return state.waiting.get("op") != "transition" and (state.waiting.get("op") != "checkpoint" or state.waiting.get("hard", true))

func identifier_checkpoints(identifier):
	if not identifier is int or not rollback_allowed(): return null
	var steps := 0
	for index in range(RollbackRequest.first_index(self, not is_same(current_statement, waiting)), -1, -1):
		var state: Dictionary = checkpoints[index]
		if not rollback_stop(state): continue
		steps += 1
		if state.waiting.get("rollback_identifier") == identifier: return steps
	return null

func can_rollback() -> bool:
	if not rollback_allowed(): return false
	for index in range(RollbackRequest.first_index(self, not is_same(current_statement, waiting)), -1, -1):
		if rollback_stop(checkpoints[index]): return true
	return false

func request_rollback(request: Dictionary, from_script := false) -> bool:
	if not contexts.is_empty():
		if request.defer: contexts[0].request["deferred_rollback"] = request
		return false
	var target := RollbackRequest.destination(self, request, from_script)
	if target < 0: return false
	if request.label != null and label_address(request.label) < 0:
		abort("Unknown rollback label: " + request.label)
		return true
	while checkpoints.size() > target + 1: future.append(checkpoints.pop_back())
	restore(checkpoints.back())
	transitions = []
	if (request.checkpoints == 0 or not request.greedy or request.label != null) and not in_fixed_rollback():
		return restart_interaction_statement(request)
	presented.emit(waiting)
	return true

func restart_interaction_statement(request: Dictionary) -> bool:
	# Re-enter only the interactive instruction. Earlier assignments stay committed.
	var op := source_instruction(waiting.get("id", ""))
	if op.is_empty() or waiting.get("op") in ["checkpoint", "transition", "save_point"]:
		presented.emit(waiting)
		return true
	var address := str(op.id).rsplit(":", true, 1)[-1].to_int()
	checkpoints.pop_back()
	var repeating := waiting
	if waiting.has("restart_random"): story_random.restore(waiting.restart_random)
	if waiting.has("choice_overlay"): pending_menu = waiting.choice_overlay
	if waiting.op == "screen": screens.erase(waiting.screen)
	if waiting.op == "say":
		finish_dialogue({})
		# Voice commands can separate the dialogue lines in one interaction.
		var offsets: Array = op.get("multiple_offsets", []) + [0]
		offsets.reverse()
		for offset in offsets:
			var line := StoryProgram.instruction(program, address + offset)
			if not history.is_empty() and history.back().id == line.id: pop_history()
			# An extend instruction already replaces the final NVL entry itself.
			if line.get("who") != "extend" and not nvl.is_empty() and nvl.back().id == line.id: nvl.pop_back()
		address += offsets.back()
		if op.who == "extend":
			var parts: Array = waiting.get("extend_from", []).duplicate(true)
			var last: Dictionary = parts.pop_back() if not parts.is_empty() else {}
			caption = last.merged({"text": waiting.get("extend_prefix", ""), "who": waiting.who}, true)
			if not parts.is_empty():
				caption["extend_from"] = parts
				caption["extend_prefix"] = str(caption.text).trim_suffix(last.get("text", ""))
		else: caption = {}
	waiting = {}
	interaction_state = {}
	reading_state = {}
	ip = address
	if request.label != null:
		stack.append(continuation(address))
		dynamic_scopes.append({})
		ip = label_address(request.label)
		_label_entry_abnormal = request.abnormal
	suppress_rollback_effects = request.abnormal
	run_until_interaction(repeating)
	suppress_rollback_effects = false
	return true

func rollback_to_checkpoint(index: int) -> bool:
	return rollback_allowed() and index >= 0 and index < checkpoints.size() and rollback_stop(checkpoints[index]) and super.rollback_to_checkpoint(index)

func rollback_steps(steps: int, stop_at := Callable()) -> int:
	if steps <= 0 or not contexts.is_empty(): return 0
	# Presentation boundaries resume automatically; stopping on one would replay
	# the following interaction instead of moving back through the story.
	var target := -1
	var moved := 0
	for index in range(checkpoints.size() - 2, -1, -1):
		var state: Dictionary = checkpoints[index]
		if not rollback_stop(state): continue
		target = index
		moved += 1
		if moved == steps or stop_at.is_valid() and stop_at.call(state): break
	return moved if rollback_to_checkpoint(target) else 0

func rollforward() -> bool:
	if not contexts.is_empty(): return false
	while future.size() > 1 and not rollback_stop(future.back()):
		checkpoints.append(future.pop_back())
	return super.rollforward()

func snapshot(share_history := false) -> Dictionary:
	var result := super.snapshot(share_history)
	if not audio_queue_methods.is_empty(): result["audio_queue_methods"] = audio_queue_methods.duplicate()
	if not audio_levels.is_empty(): result["audio_levels"] = audio_levels.duplicate(true)
	if not audio_filters.is_empty(): result["audio_filters"] = audio_filters.duplicate(true)
	if game_runtime > 0.0: result["game_runtime"] = game_runtime
	if rollback_suspended: result["rollback_suspended"] = true
	if not voice_locale.is_empty(): result["language"] = voice_locale
	if not pending_menu.is_empty(): result["pending_menu"] = pending_menu.duplicate(true)
	result["voice_state"] = {"info": voice_info.duplicate(true), "last": last_voice.duplicate(true), "sustain": voice_sustain_requested}
	result["ui_adjustments"] = ui_adjustments.state.duplicate(true)
	result["random_state"] = story_random.state()
	result["dynamic_scopes"] = dynamic_scopes.duplicate(true)
	result["character_attributes"] = character_attributes.duplicate(true)
	result["temporary_attributes_restore"] = temporary_attributes_restore.duplicate(true)
	result["interaction_state"] = interaction_state.duplicate(true)
	result["window_state"] = window_state.duplicate(true)
	if window_state.has("auto"):
		result.window_state.visible = variables._window
		result.window_state.auto = variables._window_auto
	result.merge({"reading_state": reading_state.duplicate(true), "screens": screens.duplicate(true), "nvl": nvl.duplicate(true), "caption": caption.duplicate(true), "window_mode": window_mode})
	var detached := [["variables"]]
	if not player_preferences.is_empty(): detached.append(["variables", "preferences"])
	var references := save_references.capture({"variables": rollback_variables(), "dynamic_scopes": dynamic_scopes, "screens": screens}, detached)
	if not references.is_empty(): result["collection_references"] = references
	return result

func snapshot_variables(previous: Variant = null) -> Dictionary:
	var values := rollback_variables()
	if previous == null: return values.duplicate(true)
	for key in values:
		var value = values[key]
		if value is Dictionary:
			values[key] = value.duplicate(true)
		elif value is Array:
			var prior = previous.get(key)
			if value.size() >= SHARED_CHECKPOINT_LIST_SIZE and prior is Array and prior.is_read_only() \
					and value.is_same_typed(prior) and value == prior:
				values[key] = prior
			else:
				var copy: Array = value.duplicate(true)
				# shortcut: share large flat lists of exact scalar values; nested and float values keep independent copies.
				if copy.size() >= SHARED_CHECKPOINT_LIST_SIZE and copy.all(func(item): return item == null or item is int or item is bool or item is String):
					copy.make_read_only()
				values[key] = copy
	return values

func rollback_variables() -> Dictionary:
	var values := variables.duplicate()
	values.erase("persistent")
	if not player_preferences.is_empty() and values.get("preferences") is Dictionary:
		values.preferences = values.preferences.duplicate()
		for key in player_preferences: values.preferences.erase(key)
	return values

var published_variables := {}

func field_type_error(path: String, value: Variant) -> String:
	var contract: Dictionary = program.get("state_schema", {}).get(path, {})
	return "Invalid value type for story state field: " + path if not contract.is_empty() and not StateField.accepts(contract, value) else ""

func assignment_error(owner: Variant, key: Variant, value: Variant) -> String:
	if (value is Dictionary or value is Array) and not ui_adjustments.references_valid(value, {"models": {}}) \
			and not NativeAPI.state_value_valid(persistent, 0, owner):
		return "Persistent variables cannot contain story adjustment handles."
	if not (key is String or key is StringName): return ""
	if not initializing and owner is Dictionary and not is_same(owner, variables) and variables.get("config") is Dictionary:
		var config: Dictionary = variables.config
		if is_same(owner, config) and (StageState.TAG_DEFAULTS.has(key) or key == "layers"):
			return stage_settings_error(config.merged({key:value}, true))
		for field in ["tag_layer", "tag_zorder", "tag_transform"]:
			if is_same(owner, config.get(field)): return stage_settings_error(config.merged({field:owner.merged({key:value}, true)}, true))
	if is_same(owner, variables.get("config")) and key == "keymap": return ScreenKey.map_error(value)
	if is_same(owner, variables.get("config", {}).get("keymap")): return ScreenKey.map_error({key:value})
	if is_same(owner, variables.get("config")) and key == "quit_action": return ExitActions.setting_error("config.quit_action", value)
	if is_same(owner, variables) and key in ["_confirm_quit", "_quit_slot"]: return ExitActions.setting_error(key, value)
	if is_same(owner, variables.get("config")) and ReadingSettings.CONFIG.has(key): return ReadingSettings.error("config." + str(key), value)
	if is_same(owner, variables) and key in ReadingSettings.STORY_FLAGS: return ReadingSettings.error(key, value)
	if is_same(owner, persistent): return field_type_error("persistent." + str(key), value)
	if is_same(owner, variables):
		if key == "persistent": return NativeAPI.PERSISTENT_ROOT_ERROR
		return field_type_error(str(key), value)
	return ""

func field_values_error(story_values: Dictionary, profile_values: Dictionary) -> String:
	for path: String in program.get("state_schema", {}):
		var is_profile := path.begins_with("persistent.")
		var values := profile_values if is_profile else story_values
		var key := path.trim_prefix("persistent.") if is_profile else path
		if not values.has(key): continue
		var problem := field_type_error(path, values[key])
		if not problem.is_empty(): return problem
	return ""

func publish_state_changes(detached_variables = null) -> void:
	var current: Dictionary = snapshot_variables() if detached_variables == null else detached_variables.duplicate()
	current["persistent"] = persistent.duplicate(true)
	var roots := []
	for key in current:
		if not published_variables.has(key) or typeof(current[key]) != typeof(published_variables[key]) or current[key] != published_variables[key]:
			roots.append(key)
	for key in published_variables:
		if not current.has(key): roots.append(key)
	var previous := published_variables
	published_variables = current
	if not roots.is_empty(): state_changed.emit(roots)
	for path: String in program.get("state_schema", {}):
		var is_profile := path.begins_with("persistent.")
		if ("persistent" if is_profile else path) not in roots: continue
		var key := path.trim_prefix("persistent.") if is_profile else path
		var before: Dictionary = previous.get("persistent", {}) if is_profile else previous
		var after: Dictionary = current.persistent if is_profile else current
		if before.has(key) != after.has(key) or typeof(before.get(key)) != typeof(after.get(key)) or before.get(key) != after.get(key):
			state_field_changed.emit(path, StoryMethod.detach(after.get(key)))

func restore(state: Dictionary) -> void:
	if context_depth() == 0: game_runtime = float(state.get("game_runtime", 0.0))
	restore_story_state(state, {})
	session_read = waiting.has("id") and session_seen.has(seen_key(waiting))

func restore_story_state(state: Dictionary, retained: Dictionary) -> void:
	queued_transitions = {}
	super.restore(state)
	# Earlier saves used a fixed key for the backdrop, even when its stage tag differed.
	var actors: Dictionary = stage.get("native_actors", {})
	var backdrop: String = stage.get("background_tag", "")
	if actors.has("background") and not actors.has(backdrop) and not stage.sprites.has("background"):
		actors[backdrop] = actors.background
		actors.erase("background")
	audio_queue_methods = state.get("audio_queue_methods", {}).duplicate()
	audio_levels = state.get("audio_levels", {}).duplicate(true)
	audio_filters = state.get("audio_filters", {}).duplicate(true)
	current_statement = waiting
	rollback_suspended = state.get("rollback_suspended", false)
	pending_menu = state.get("pending_menu", {}).duplicate(true)
	if retained.is_empty():
		dynamic_scopes = state.get("dynamic_scopes", []).duplicate(true)
		screens = state.screens.duplicate(true)
		SaveReferences.restore({"variables": variables, "dynamic_scopes": dynamic_scopes, "screens": screens}, state.get("collection_references", {}))
	else:
		variables = retained.variables
		dynamic_scopes = retained.scopes
		screens = retained.screens
	wait_restored = true
	var voice: Dictionary = state.get("voice_state", {})
	voice_info = voice.get("info", Voice.info()).duplicate(true); last_voice = voice.get("last", {}).duplicate(true); voice_sustain_requested = voice.get("sustain", false)
	var saved_voice: Dictionary = audio.get(dialogue_voice_channel, {})
	var same_locale: bool = saved_voice.get("locale", "") == voice_locale
	if not same_locale or (not source_voice_enabled and waiting.get("op") == "say" and not voice_info.sustain):
		clear_dialogue_voice()
		if waiting.get("op") == "say": automatic_voice(waiting)
		var resolved: Dictionary = audio.get(dialogue_voice_channel, {})
		if same_locale and not resolved.is_empty() and resolved.get("asset") == saved_voice.get("asset"):
			resolved.position = saved_voice.position
			if saved_voice.get("completed", false): resolved["completed"] = true
	ui_adjustments.state = state.get("ui_adjustments", {"next_id": 1, "models": {}}).duplicate(true)
	if state.has("random_state"): story_random.restore(state.random_state)
	if dynamic_scopes.is_empty():
		for frame in stack.size() + 1: dynamic_scopes.append({})
	label_call_values = {}
	_label_entry_abnormal = false
	character_attributes = state.get("character_attributes", {}).duplicate(true)
	temporary_attributes_restore = state.get("temporary_attributes_restore", {}).duplicate(true)
	variables["persistent"] = persistent
	variables.get_or_add("preferences", {}).merge(player_preferences, true)
	if retained.is_empty() and state.get("language", "") != voice_locale and not language_assignments.is_empty():
		refresh_language_gui()
	if variables.get("gui") is Dictionary: apply_language_gui_values(variables.gui)
	if not variables.has("config"): variables.config = program.defaults.config.duplicate(true)
	for key in StageState.TAG_DEFAULTS.keys() + ["layers"]:
		if not variables.config.has(key):
			var fallback = program.defaults.config[key]
			variables.config[key] = fallback.duplicate(true) if fallback is Array or fallback is Dictionary else fallback
	for key in ReadingSettings.CONFIG:
		if not variables.config.has(key): variables.config[key] = program.defaults.config.get(key, ReadingSettings.CONFIG[key])
	variables.get_or_add("_skipping", true)
	variables.get_or_add("_confirm_quit", program.defaults.get("_confirm_quit", true))
	variables.get_or_add("_quit_slot", program.defaults.get("_quit_slot"))
	if not variables.config.has("quit_action"):
		variables.config.quit_action = program.defaults.config.get("quit_action", ExitActions.DEFAULT_QUIT)
	variables.get_or_add("_scene_show_hide_transition", null)
	restore_revision += 1
	if waiting.get("op") == "interaction":
		interaction_generation += 1
		waiting.token = str(interaction_generation) + ":" + str(waiting.id)
	interaction_state = state.get("interaction_state", {}).duplicate(true)
	reading_state = state.get("reading_state", {}).duplicate(true)
	nvl = state.nvl.duplicate(true)
	caption = state.caption.duplicate(true)
	if waiting.get("op") == "say":
		var substitutions: Dictionary = waiting.get_or_add("substitutions", {})
		caption["substitutions"] = substitutions
		if program.characters.get(waiting.get("who", ""), {}).get("nvl", false) and not nvl.is_empty():
			nvl.back()["substitutions"] = substitutions
		if not history.is_empty() and history.back().get("id") == waiting.id and history.back().get("who") == waiting.who and history.back().get("text") == waiting.text:
			history.back()["substitutions"] = substitutions
			if not state.waiting.has("substitutions"): history.back().erase("display")
	window_mode = state.window_mode
	window_state = state.get("window_state", {"mode": "nvl" if program.characters.get(caption.get("who", ""), {}).get("nvl", false) else "adv", "display": "none", "visible": window_mode != "hide", "auto": window_mode == "auto", "last_mode": ""}).duplicate(true)
	variables.get_or_add("_dismiss_pause", true)
	variables.get_or_add("_window", window_state.get("visible", false))
	variables.get_or_add("_window_auto", window_state.get("auto", variables.config.get("window") == "auto"))
	if retained.is_empty(): publish_state_changes(state.variables)

func capture_save(detach_checkpoints := true) -> Dictionary:
	if not contexts.is_empty() or not replay_stack.is_empty(): return {}
	var result := super.capture_save(detach_checkpoints)
	if in_fixed_rollback():
		result.state["fixed_rollback"] = true
		if checkpoints.back().has("chosen_index"): result.state["chosen_index"] = checkpoints.back().chosen_index
	if not script_save_point.is_empty():
		result.state.waiting = script_save_point.duplicate(true)
		result.state.interaction_state = {}
		result.state.reading_state = {}
		# The restore path replaces the final checkpoint with the live state.
		# Reserve that entry without dropping the preceding real interaction.
		result.checkpoints.append(result.state.duplicate(true))
		if result.checkpoints.size() > rollback_limit: result.checkpoints.pop_front()
	result.schema = 3
	Continuations.capture(result, program.get("continuations", {}), entry_label)
	return result

func export_save() -> Dictionary:
	var result := capture_save(false)
	if result.is_empty(): return result
	var paths := []
	var history_packer := preload("res://addons/rendot/runtime/save_history.gd").new()
	result.state = history_packer.pack(result.state, ["state"], paths)
	for key in ["checkpoints", "future"]:
		for index in result[key].size():
			result[key][index] = history_packer.pack(result[key][index], [key, index], paths).duplicate(true)
	history_packer.finish(result, paths)
	result.history_table = result.history_table.duplicate(true)
	return result

func save_validator() -> RefCounted:
	var validator = super.save_validator()
	validator.available_assets = available_assets.duplicate()
	validator.image_catalog = image_catalog.duplicate()
	validator.images_by_tag = images_by_tag.duplicate()
	validator.character_stage_tags = character_stage_tags.duplicate()
	validator.dialogue_voice_channel = dialogue_voice_channel
	validator.source_voice_enabled = source_voice_enabled
	validator.stage_layers = stage_layers.duplicate()
	validator.world_views = world_views.duplicate()
	validator.world_layouts = world_layouts.duplicate()
	validator.environment_names = environment_names.duplicate()
	validator.interaction_definitions = interaction_definitions.duplicate()
	validator.label_overrides = label_overrides.duplicate()
	validator.menu_screen_route = menu_screen_route
	validator.nvl_menu_screen_route = nvl_menu_screen_route
	return validator

func decode_save(data: Dictionary) -> String:
	if not replay_stack.is_empty(): return "End the replay before loading."
	if not contexts.is_empty(): return "Close the current story context before loading."
	return inspect_save(data)

# Slot metadata describes the file, even when the current interaction forbids loading.
func inspect_save(data: Dictionary) -> String:
	var schema = data.get("schema")
	if schema != 3 and schema != 4:
		if (schema is int or schema is float) and schema > 0 and floor(schema) == schema:
			return Continuations.INCOMPATIBLE + "Unsupported program save version."
		return "Invalid program save version."
	var problem := timeline_error(data)
	if not problem.is_empty(): return problem
	if not preload("res://addons/rendot/runtime/json_numbers.gd").restore(data, data.get("integer_paths")):
		return "Invalid numeric type information in the save."
	var stamp = data.get("saved_at", 0)
	if not (stamp is int or stamp is float) or not is_finite(stamp) or not data.get("save_name", "") is String:
		return "Invalid save timestamp or title."
	if data.has("extra_json") and (not data.extra_json is Dictionary or not NativeAPI.state_value_valid(data.extra_json)):
		return "Invalid save metadata."
	if schema == 4 and not SaveHistory.restore_variables(data): return "Invalid shared variables in the save."
	if not SaveHistory.unpack(data):
		return "Invalid dialogue history in the save."
	for state: Dictionary in [data.state] + data.checkpoints + data.future:
		if not SaveReferences.restore({
			"variables": state.get("variables"), "dynamic_scopes": state.get("dynamic_scopes"), "screens": state.get("screens"),
		}, state.get("collection_references", {})):
			return "Invalid collection references in the save."
	var resume = data.get("resume")
	var index: Dictionary = program.get("continuations", {})
	if resume is Dictionary and resume.has("contract_version"):
		if not resume.get("contract") is String or not resume.get("binding_hash") is String: return "Invalid save continuation metadata."
		if resume.contract_version != Continuations.CONTRACT_VERSION: return Continuations.INCOMPATIBLE + "Unsupported save continuation version."
		if resume.get("contract") != index.get("contract") and resume.get("contract") not in index.get("legacy_contracts", []):
			return Continuations.INCOMPATIBLE + "The game or saved state contract changed."
	var revision_changed: bool = data.get("program_hash") != program.hash
	if resume is Dictionary and resume.has("binding_hash") and resume.binding_hash != index.get("binding_hash"):
		revision_changed = true
	if revision_changed and not data.has("resume"): return Continuations.INCOMPATIBLE + "No relocation data for this revision."
	if revision_changed and not Continuations.rebase(data, program, label_overrides, valid_state, available_assets, save_rebase_index, refresh_saved_presentation):
		return Continuations.INCOMPATIBLE + "Cannot restore this save in the current story revision."
	data.schema = 1
	return super.decode_save(data)

func request_load(apply: Callable) -> String:
	if label_address("before_load") < 0: return super.request_load(apply)
	var problem := open_context("before_load", [], {}, {"before_load":true})
	if not problem.is_empty(): return problem
	# Keep the validated slot outside both the story store and context signals.
	contexts.back()["apply_load"] = apply
	pump()
	return error

func apply_save(data: Dictionary) -> void:
	for checkpoint in [data.state] + data.checkpoints + data.future:
		rollback_sequence = maxi(rollback_sequence, checkpoint.waiting.get("rollback_identifier", 0))
	var resume = data.get("resume")
	entry_label = str(resume.get("entry_label", "start")) if resume is Dictionary else "start"
	super.apply_save(data)

func consume_save_point() -> bool:
	if waiting.get("op") != "save_point": return false
	if not checkpoints.is_empty(): checkpoints.pop_back()
	waiting = {}
	return true

func present_loaded() -> void:
	if label_address("after_load") < 0:
		if consume_save_point(): resume_context_pump.call_deferred(restore_revision)
		else: super.present_loaded()
		return
	# Keep the restored instruction and its interaction intact while the
	# hook runs. Rollback and save inspection never enter this path.
	var problem := open_context("after_load", [], {"_clear_layers": false}, {"after_load": true})
	if not problem.is_empty():
		abort(problem)
		return
	pump()

# Only detached snapshots reach this function, including on the slot worker.
# No story expressions, callbacks or previously executed commands run here.
func refresh_saved_presentation(state: Dictionary, op: Dictionary) -> bool:
	if not validate_snapshot(state, true): return false
	var wait: Dictionary = state.waiting
	refresh_saved_audio(state)
	if wait.get("op") != "say": return true
	if op.op != "say" or not op.interact or (op.who == "extend") != wait.has("extend_prefix"): return false
	if not wait.get("who") is String or not wait.get("text") is String or not wait.get("extend_prefix", "") is String: return false
	if not wait.get("substitutions", {}) is Dictionary: return false
	if wait.has("prior_appearance") and not valid_prior_appearance(wait.prior_appearance): return false
	if wait.get("multiple") != op.get("multiple"): return false
	if op.has("multiple") and not refresh_saved_group(state, op): return false
	var who: String = wait.who if op.who == "extend" else op.who
	if who.is_empty() and program.characters.has("narrator"): who = "narrator"
	var text: String = str(wait.get("extend_prefix", "")) + op.text
	var changed: bool = wait.text != text or wait.who != who or wait.get("story_id") != op.get("story_id") or wait.get("identifier") != op.identifier
	var appearance_changed: bool = wait.who != who or wait.get("attributes", []) != op.get("attributes", []) or wait.get("temporary_attributes", []) != op.get("temporary_attributes", [])
	var new_voice: bool = wait.get("voice_asset") != op.get("voice_asset")
	var refresh_voice: bool = (new_voice or changed) and not wait.has("source_voice") and state.has("voice_state")
	if not changed and not appearance_changed and not new_voice:
		if state.caption.get("id") == wait.id:
			for field in ["file", "line", "next"]: state.caption[field] = op[field]
		return true
	var speaker: Dictionary = program.characters.get(who, {})
	var nvl_line: bool = not state.nvl.is_empty() and state.nvl.back().get("id") == wait.id
	if changed:
		# Captures are keyed by expression and occurrence. Reusing them keeps
		# existing random draws stable while new expressions get their own keys.
		if wait.who != who and wait.has("substitutions"):
			wait.substitutions = wait.substitutions.duplicate()
			wait.substitutions.erase("dynamic_name")
		wait["seen_before"] = false
		wait.erase("translation_seen_before")
		wait.erase("translation_index")
		state["reading_state"] = {}
		state.variables["_last_say_who"] = who
		wait.erase("bubble")
		if speaker.get("properties", {}).get("kind") == "bubble":
			if not state.variables.get("bubble") is Dictionary or not program.screens.has("bubble"): return false
			if not preload("res://addons/rendot/runtime/speech_bubble.gd").prepare(wait, speaker, state.variables.bubble.duplicate(true)).is_empty(): return false
	wait.who = who
	wait.text = text
	for field in ["attributes", "temporary_attributes", "identifier", "story_id", "voice_asset", "transition", "save_anchor"]:
		wait.erase(field)
		if op.has(field): wait[field] = op[field]
	if appearance_changed or refresh_voice:
		# Share read-only catalogs rather than copying the complete asset index
		# for each rollback point. The temporary runner has no live observers.
		var probe = get_script().new()
		probe.program = program
		probe.available_assets = available_assets
		probe.images_by_tag = images_by_tag
		probe.character_stage_tags = character_stage_tags
		probe.stage_layers = stage_layers
		probe.dialogue_voice_channel = dialogue_voice_channel
		probe.source_voice_enabled = source_voice_enabled
		probe.variables = state.variables.duplicate()
		probe.variables.config = StageState.TAG_DEFAULTS.merged(state.variables.get("config", {}), true)
		probe.variables.get_or_add("preferences", {})
		probe.stage = state.stage
		probe.character_attributes = state.get("character_attributes", {})
		if appearance_changed:
			probe.waiting = wait
			probe.temporary_attributes_restore = state.get("temporary_attributes_restore", {})
			probe.finish_dialogue({})
			if wait.has("prior_appearance"):
				var prior = wait.prior_appearance
				probe.temporary_attributes_restore = prior
				probe.finish_dialogue({})
			wait.erase("prior_appearance")
			wait.erase("speaking_attribute")
			probe.apply_say_attributes(wait)
			if not probe.error.is_empty(): return false
			state["temporary_attributes_restore"] = probe.temporary_attributes_restore
			state["character_attributes"] = probe.character_attributes
		if refresh_voice:
			probe.audio = state.audio
			probe.audio_revision = int(state.get("audio_revision", 0))
			probe.clear_dialogue_voice()
			probe.automatic_voice(wait)
			if not probe.error.is_empty(): return false
			state.audio_revision = probe.audio_revision
			state.voice_state = {"info": probe.voice_info, "last": probe.last_voice, "sustain": false}
			state.get("reading_state", {}).erase("voice_wait_remaining")
	if state.caption.get("id") == wait.id:
		for field in ["file", "line", "next", "who", "text", "identifier", "story_id", "voice_asset", "source_voice", "attributes", "temporary_attributes", "prior_appearance", "speaking_attribute", "bubble", "substitutions", "translation_index", "transition", "save_anchor"]:
			state.caption.erase(field)
			if wait.has(field): state.caption[field] = wait[field]
	if nvl_line: state.nvl.pop_back()
	if speaker.get("nvl", false):
		state.nvl.append(dialogue_record(wait))
		var limit = state.variables.get("config", {}).get("nvl_list_length")
		if limit is int and limit > 0 and state.nvl.size() > limit: state.nvl.pop_front()
	if state.has("window_state") and changed:
		state.window_state.mode = "nvl" if speaker.get("nvl", false) else "adv"
		if state.window_state.display != "none": state.window_state.display = state.window_state.mode
	return true

func refresh_saved_group(state: Dictionary, op: Dictionary) -> bool:
	var wait: Dictionary = state.waiting
	var lines = wait.get("multiple_lines")
	if not lines is Array or lines.size() != op.multiple - 1 or op.multiple_index != op.multiple: return false
	var address := Continuations.instruction_index(op.id)
	for index in lines.size():
		var line = lines[index]
		if not line is Dictionary or not line.get("substitutions") is Dictionary or line.get("multiple") != op.multiple: return false
		var source := StoryProgram.instruction(program, address + op.multiple_offsets[index])
		if source.get("op") != "say" or source.get("multiple_index") != index + 1: return false
		var who = "narrator" if source.who.is_empty() and program.characters.has("narrator") else source.who
		if line.get("identifier") == source.identifier and line.get("story_id") == source.get("story_id") and line.get("text") == source.text and line.get("who") == who: continue
		var replacement := dialogue_record(source)
		replacement.erase("id")
		replacement.who = who
		replacement["substitutions"] = line.substitutions.duplicate()
		if line.get("who") != who: replacement.substitutions.erase("dynamic_name")
		lines[index] = replacement
		var slot: int = state.nvl.size() - op.multiple + index
		if slot >= 0 and state.nvl[slot].get("identifier") == line.get("identifier"):
			state.nvl[slot] = replacement.merged({"id": source.id})
	wait.multiple_offsets = op.multiple_offsets
	return true

func valid_prior_appearance(record) -> bool:
	if not record is Dictionary or record.size() != 3 or not record.get("key") is String or not record.get("image") is String: return false
	if not record.has("attributes") or record.attributes != null and not record.attributes is String: return false
	var layer: String = record.key.get_slice("::", 0) if record.key.contains("::") else "master"
	var tag: String = record.key.get_slice("::", 1) if record.key.contains("::") else record.key
	return layer in image_layers and tag.is_valid_identifier() and StageState.key(tag, layer) == record.key

func refresh_saved_audio(state: Dictionary) -> void:
	for channel in state.audio.keys():
		var spec: Dictionary = state.audio[channel]
		if spec.get("stopped", false) or spec.get("completed", false): continue
		var asset: String = spec.asset
		if spec.has("source_id"):
			var source := source_instruction(spec.source_id)
			var expression: Dictionary = source.get("audio", {}).get("file", {})
			var target = dialogue_voice_channel if source.get("data", {}).get("dialogue_voice", false) else source.get("audio", {}).get("channel", {}).get("value")
			if target == channel and expression.get("type") == "Constant" and expression.get("value") is String:
				asset = expression.value
		var clip := AudioClip.parse(asset)
		var missing: bool = clip.has("file") and not clip.has("silence") and not available_assets.is_empty() \
			and not program.get("bound_audio", {}).has(clip.file) and not program.get("localized_audio_paths", {}).has(clip.file) \
			and AssetCatalog.resolve_audio(available_assets, clip.file).is_empty()
		if not missing and asset == spec.asset: continue
		# Do not replay a replaced one-shot effect. A looping track or explicit
		# voice can resume at its captured clock with its new literal binding.
		if not missing and (spec.loop or channel == dialogue_voice_channel) and not spec.has("playlist"):
			spec.asset = asset
			if channel == dialogue_voice_channel and state.has("voice_state"):
				state.voice_state.last = spec.duplicate(true)
				state.voice_state.info.filename = asset
				state.waiting["source_voice"] = asset
			continue
		state.audio.erase(channel)
		if channel == dialogue_voice_channel:
			state["voice_state"] = {"info": Voice.info(), "last": {}, "sustain": false}
			state.get("reading_state", {}).erase("voice_wait_remaining")
			state.waiting.erase("source_voice")

func valid_state(state) -> bool:
	return validate_snapshot(state, false)

func validate_snapshot(state, refreshing: bool) -> bool:
	if not state is Dictionary: return false
	if not state.get("variables") is Dictionary: return false
	var predictions = state.variables.get("_predict_screen", {})
	if not predictions is Dictionary or predictions.values().any(func(inputs): return not inputs is Dictionary): return false
	var requests = state.variables.get("_predict_set", [])
	if not requests is Array or requests.any(func(item): return not StageCalls.visual_error(item).is_empty()): return false
	var seconds = state.get("game_runtime", 0.0)
	if not (seconds is int or seconds is float) or not is_finite(float(seconds)) or seconds < 0: return false
	if not state.get("rollback_suspended", false) is bool or not state.get("language", "") is String: return false
	if not state.get("fixed_rollback", false) is bool: return false
	if state.has("chosen_index"):
		var choices = state.waiting.get("choices") if state.get("waiting") is Dictionary else null
		if state.get("waiting") is Dictionary and state.waiting.get("choice_overlay") is Dictionary: choices = state.waiting.choice_overlay.get("choices")
		if not state.chosen_index is int or not choices is Array or state.chosen_index < 0 or state.chosen_index >= choices.size(): return false
	for key in ["variables", "stage", "audio", "waiting", "screens", "caption"]:
		if not state.get(key) is Dictionary: return false
	if not field_values_error(state.variables, {}).is_empty(): return false
	if not state.variables.get("config", {}) is Dictionary or not stage_settings_error(state.variables.get("config", {})).is_empty(): return false
	if not state.stage.get("sticky_tags", {}) is Dictionary: return false
	if program.get("voice_state_required", false) and not state.has("voice_state"): return false
	if state.has("voice_state"):
		var voice = state.voice_state
		if not voice is Dictionary or voice.size() != 3 or not Voice.info_valid(voice.get("info")) or not voice.get("last") is Dictionary or not voice.get("sustain") is bool: return false
		if not voice.last.is_empty() and (not valid_audio(voice.last) or voice.last.get("stopped", false) or not voice.last.get("asset") is String or not voice.last.has("voice_tag")): return false
	if program.get("ui_adjustments_required", false) and not state.has("ui_adjustments"): return false
	var adjustment_state = state.get("ui_adjustments", {"next_id": 1, "models": {}})
	if not ui_adjustments.state_valid(adjustment_state) or not ui_adjustments.references_valid(state, adjustment_state): return false
	if program.get("story_random_required", false) and not state.has("random_state"): return false
	if state.has("random_state") and not story_random.state_valid(state.random_state): return false
	for key in ["character_attributes", "reading_state"]:
		if state.has(key) and not state[key] is Dictionary: return false
	for key in ["voice_wait_remaining", "auto_elapsed"]:
		var reading_state: Dictionary = state.get("reading_state", {})
		if reading_state.has(key) and not Voice.time_valid(reading_state[key]): return false
	for key in ["audio_revision"]:
		if state.has(key) and (not (state[key] is int or state[key] is float) or not is_finite(float(state[key])) or state[key] < 0 or state[key] != int(state[key])): return false
	for attributes in state.get("character_attributes", {}).values():
		if not attributes is String or not ImageAttributes.valid_appearance(image_catalog, attributes): return false
	if program.get("temporary_attributes_required", false) and not state.has("temporary_attributes_restore"): return false
	var temporary = state.get("temporary_attributes_restore", {})
	if not temporary is Dictionary: return false
	if not temporary.is_empty():
		if temporary.size() != (4 if temporary.has("flow") else 3) or not temporary.get("key") is String or not temporary.get("image") is String or not temporary.has("attributes") or not (temporary.attributes == null or temporary.attributes is String): return false
		if not ImageAttributes.valid_appearance(image_catalog, temporary.image) or temporary.attributes is String and not ImageAttributes.valid_appearance(image_catalog, temporary.attributes): return false
		var key: String = temporary.key
		var tag := key.get_slice("::", 1) if key.contains("::") else key
		var layer_name := key.get_slice("::", 0) if key.contains("::") else "master"
		if not tag.is_valid_identifier() or layer_name not in image_layers or key != StageState.key(tag, layer_name): return false
		if state.get("waiting", {}).get("op") != "say" or state.waiting.get("temporary_attributes", []).is_empty() and not state.waiting.has("speaking_attribute"): return false
		var properties: Dictionary = program.characters.get(state.waiting.get("who", ""), {}).get("properties", {})
		if not refreshing and tag != properties.get("image"): return false
		var expected_layer = properties.get("image_layer")
		if expected_layer == null: expected_layer = StageState.default_layer(state.variables.get("config", {}), state.stage.get("sticky_tags", {}), tag)
		if not refreshing and layer_name != expected_layer: return false
		if not state.get("stage") is Dictionary or not state.stage.get("sprites") is Dictionary: return false
		var shown: bool = state.stage.sprites.has(key) or key == state.stage.get("background_tag", "")
		if shown == temporary.image.is_empty(): return false
		if temporary.has("flow") and not Flow.valid_temporary(temporary, image_catalog): return false
	var interaction = state.get("interaction_state", {})
	if not interaction is Dictionary: return false
	if interaction.has("story_view"):
		var view = interaction.story_view
		if state.get("waiting", {}).get("op") not in ["say", "menu"] or not view is Dictionary or not view.get("version") is int or not view.get("data") is Dictionary or not NativeAPI.state_value_valid(view.data): return false
	if interaction.has("input_text") and not interaction.input_text is String: return false
	if interaction.has("video_position"):
		if not (interaction.video_position is float or interaction.video_position is int): return false
		if not is_finite(float(interaction.video_position)) or interaction.video_position < 0: return false
	if interaction.has("pause_remaining"):
		var wait: Dictionary = state.get("waiting", {})
		if wait.get("op") != "pause" or not Voice.time_valid(interaction.pause_remaining) or not Voice.time_valid(wait.get("seconds")) or interaction.pause_remaining > wait.seconds: return false
	var configuration = state.variables.get("config", {})
	if not configuration is Dictionary or configuration.has("afm_voice_delay") and not Voice.time_valid(configuration.afm_voice_delay): return false
	if not ReadingSettings.state_error(state.variables).is_empty() or not ExitActions.state_error(state.variables).is_empty(): return false
	if not ScreenKey.map_error(state.variables.get("config", {}).get("keymap", {})).is_empty(): return false
	if configuration.has("menu_include_disabled") and not configuration.menu_include_disabled is bool: return false
	var voice_preferences = state.variables.get("preferences", {})
	if not voice_preferences is Dictionary: return false
	for key in ["wait_voice", "voice_sustain"]:
		if voice_preferences.has(key) and not voice_preferences[key] is bool: return false
	for key in ["stack", "history", "nvl"]:
		if not state.get(key) is Array: return false
	if not state.get("window_mode") is String: return false
	if state.has("window_state"):
		var window = state.window_state
		if not window is Dictionary or window.get("mode") not in ["adv", "nvl"] or window.get("display") not in ["adv", "nvl", "none"]: return false
		if not window.get("visible") is bool or not window.get("auto") is bool or window.get("last_mode") not in ["", "adv", "nvl"]: return false
		if window.has("text") and not window.text is bool: return false
		if window.has("shown") and not window.shown is bool: return false
	if not (state.get("ip") is int or state.get("ip") is float): return false
	if state.ip != int(state.ip) or state.ip < -1 or state.ip >= StoryProgram.instruction_count(program): return false
	for frame in state.stack:
		if frame is String:
			if label_address(frame) < 0: return false
			continue
		if not (frame is int or frame is float) or frame != int(frame) or frame < -1 or frame >= StoryProgram.instruction_count(program): return false
	if (not program.get("label_parameters", {}).is_empty() or program.get("dynamic_scopes_required", false)) and not state.has("dynamic_scopes"): return false
	if state.has("dynamic_scopes"):
		var scopes = state.dynamic_scopes
		if not scopes is Array or scopes.size() != state.stack.size() + 1: return false
		for scope in scopes:
			if not Continuations.dynamic_order_valid(scope): return false
			for name in scope:
				var previous = scope[name]
				if not name is String or not dynamic_name_pattern.search(name) or not previous.get("exists") is bool: return false
				if previous.exists and (not previous.has("value") or not NativeAPI.state_value_valid(previous.value)): return false
				if not previous.exists and previous.has("value"): return false
	if not state.stage.get("background") is String or not state.stage.get("sprites") is Dictionary: return false
	if not ImageAttributes.valid_appearance(image_catalog, state.stage.background): return false
	if not StageState.valid(state.stage, image_layers): return false
	var overrides = state.stage.get("visual_overrides", {})
	if not overrides is Dictionary: return false
	for actor in overrides:
		if not actor is String or actor.is_empty() or not state.stage.sprites.has(actor) and actor != state.stage.get("background_tag"): return false
		if not NativeAPI.state_value_valid(overrides[actor]) or not StageCalls.visual_error(overrides[actor]).is_empty(): return false
	if not FilterCalls.valid(state.stage.get("visual_filters", {})): return false
	var transforms = state.stage.get("transforms", {})
	if not transforms is Dictionary or not valid_stage_exits(state.stage.get("exits", {})): return false
	var layer_transforms = state.stage.get("layer_transforms", {})
	if not layer_transforms is Dictionary: return false
	for key in layer_transforms:
		if not key is String or key.count("/") != 1 or key.get_slice("/", 0) not in ["layer", "camera"] or key.get_slice("/", 1) not in image_layers: return false
		var record = layer_transforms[key]
		if not record is Dictionary or not record.get("origin") is Dictionary or not record.get("live") is Dictionary: return false
		if not (record.get("elapsed") is float or record.get("elapsed") is int) or not is_finite(float(record.elapsed)) or record.elapsed < 0: return false
		if not record.get("id") is String: return false
		if record.id == "stage.show_layer_at":
			if record.get("atl") != null or not record.get("at") is Array or record.at.is_empty() or not StageCalls.placement_error(record.at).is_empty(): return false
			continue
		var instruction := source_instruction(record.id)
		if instruction.get("command") != ("camera" if key.begins_with("camera/") else "show layer"): return false
		if instruction.data.layer != key.get_slice("/", 1) or instruction.data.atl != record.get("atl"): return false
	for descriptor in transforms.values() + layer_transforms.values():
		if not descriptor is Dictionary or not descriptor.get("at", []) is Array: return false
		if not descriptor.get("inherited", false) is bool or not descriptor.get("replacing", false) is bool: return false
		if descriptor.has("event_source"):
			if not descriptor.event_source is String or source_instruction(descriptor.event_source).get("atl") != descriptor.get("atl") or StageState.handlers(descriptor.get("atl")).is_empty(): return false
		if descriptor.has("call_atl"):
			var named = descriptor.call_atl
			if not named is Dictionary or not program.transforms.has(named.get("transform")) or not stage_transform_error(named).is_empty(): return false
		for transform in descriptor.get("at", []):
			if not stage_transform_error(transform).is_empty(): return false
	if not Flow.valid(state.stage, image_catalog, state.get("character_attributes", {}), image_layers): return false
	if not valid_media_clocks(state.stage.get("media_clocks", {})): return false
	if state.stage.has("parallax") and not WorldState.valid_parallax(state.stage.parallax): return false
	var generation = state.stage.get("world_generation", 0)
	if not generation is int or generation < 0: return false
	if not WorldState.valid(state.stage.get("world3d", {}), world_views): return false
	if state.stage.has("world3d") and state.stage.world3d.get("generation", 0) != generation: return false
	if not state.stage.get("world_layouts",{}) is Dictionary: return false
	for world in state.stage.get("world_layouts",{}):
		if state.stage.world_layouts[world] not in world_layouts.get(world,[]): return false
	var active_world: Dictionary = state.stage.get("world3d",{})
	if active_world.get("layout","") != "" and active_world.layout not in world_layouts.get(active_world.world,[]): return false
	if not StageEnvironment.valid(state.stage.get("environment", {}), environment_names): return false
	if not valid_media_clocks(state.stage.get("environment", {}).get("media_clocks", {})): return false
	var native_actors = state.stage.get("native_actors", {})
	if not native_actors is Dictionary: return false
	for record in native_actors.values():
		if not record is Dictionary or not record.get("asset") is String: return false
		if not NativeAPI.actor_state_valid(record.get("state")): return false
		var appearance := ImageAttributes.appearance(image_catalog, record.asset)
		if not appearance.is_empty():
			if not ImageAttributes.valid_appearance(image_catalog, record.asset) or record.state.get("data") != {"attributes": appearance.attributes}: return false
	for tag in state.stage.sprites:
		if not tag is String or not state.stage.sprites[tag] is String: return false
		if not ImageAttributes.valid_appearance(image_catalog, state.stage.sprites[tag]): return false
	if state.has("audio_queue_methods"):
		if not state.audio_queue_methods is Dictionary: return false
		for channel in state.audio_queue_methods:
			if not channel is String or channel.is_empty() or not valid_queue_method(state.audio_queue_methods[channel]): return false
	if state.has("audio_levels") and not AudioClip.valid_levels(state.audio_levels): return false
	if state.has("audio_filters") and not AudioFilters.valid_defaults(state.audio_filters): return false
	for channel in state.audio:
		if not channel is String or not valid_audio(state.audio[channel]): return false
	for name in state.screens:
		if not program.screens.has(name) or not state.screens[name] is Dictionary or not state.screens[name].get("locals") is Dictionary: return false
		var scopes = state.screens[name].get("component_locals", {})
		if not scopes is Dictionary or not scopes.values().all(func(scope): return scope is Dictionary): return false
		if not valid_view_state(state.screens[name].get("view_state", {})): return false
		if not valid_drag_positions(state.screens[name].get("native_drags", {})): return false
		if not valid_media_clocks(state.screens[name].get("media_clocks", {})): return false
	for entry in state.history + state.nvl + [state.caption, state.waiting]:
		if not entry is Dictionary: continue
		if entry.has("substitutions") and (not entry.substitutions is Dictionary or not NativeAPI.state_value_valid(entry.substitutions)): return false
		if not entry.has("extend_from"): continue
		if not entry.extend_from is Array or not entry.get("extend_prefix") is String: return false
		for fragment in entry.extend_from:
			if not fragment is Dictionary or not fragment.get("text") is String: return false
			for key in ["id", "story_id"]:
				if not fragment.get(key, "") is String: return false
			var identifier = fragment.get("identifier")
			if identifier != null and not identifier is String: return false
			var segment = fragment.get("translation_index", 0)
			if not segment is int or segment < 0: return false
	for entry in state.history:
		if not entry is Dictionary or not entry.get("who") is String or not entry.get("text") is String: return false
	for entry in state.nvl:
		if not entry is Dictionary or not entry.get("who") is String or not entry.get("text") is String: return false
	for key in ["who", "text"]:
		if state.caption.has(key) and not state.caption[key] is String: return false
	if state.has("pending_menu") and not valid_menu_overlay(state.pending_menu, state.variables): return false
	if state.waiting.has("choice_overlay") and not valid_menu_overlay(state.waiting.choice_overlay, state.variables): return false
	if state.waiting.has("auto_choice"):
		var timer = state.waiting.auto_choice
		var delay = configuration.get("auto_choice_delay")
		if not timer is Dictionary or not timer.get("index") is int or not Voice.time_valid(timer.get("remaining")): return false
		if delay == null or delay <= 0 or timer.remaining > delay: return false
		var menu: Dictionary = state.waiting.get("choice_overlay", state.waiting)
		var choices = menu.get("choices")
		if menu.get("op") != "menu" or not choices is Array or timer.index < 0 or timer.index >= choices.size(): return false
		if not choices[timer.index] is Dictionary or choices[timer.index].get("selectable", true) != true: return false
	if state.waiting.has("restart_random") and not story_random.state_valid(state.waiting.restart_random): return false
	if state.waiting.has("rollback_identifier") and (not state.waiting.rollback_identifier is int or state.waiting.rollback_identifier <= 0 or state.waiting.rollback_identifier > 9007199254740991): return false
	var identifier = state.waiting.get("id")
	if not identifier is String: return false
	var op := source_instruction(identifier)
	return not op.is_empty() and int(state.ip) == int(op.next) and (refreshing or valid_wait(state.waiting, op, state))

func valid_stage_exits(exits) -> bool:
	if not exits is Dictionary: return false
	for key in exits:
		var record = exits[key]
		if not record is Dictionary or record.get("event") not in ["hide", "replaced"]: return false
		if not record.get("tag") is String or record.tag.is_empty() or key != record.event + "/" + record.tag: return false
		if not record.get("image") is String or record.image.is_empty() or record.get("layer") not in image_layers: return false
		if not record.get("background") is bool or not record.get("zorder") is int or not record.get("index") is int: return false
		if not (record.get("elapsed") is float or record.get("elapsed") is int) or record.elapsed < 0 or not is_finite(record.elapsed): return false
		if not record.get("origin") is Dictionary or not NativeAPI.state_value_valid(record.origin): return false
		if not preload("res://addons/rendot/presentation/stage_placement.gd").properties_error(record.origin).is_empty(): return false
		if not ImageAttributes.valid_appearance(image_catalog, record.image): return false
		if record.has("visual") and not StageCalls.visual_error(record.visual).is_empty(): return false
		var handlers = record.get("handlers")
		if not handlers is Dictionary or not handlers.get("at", []) is Array: return false
		for item in handlers.get("at", []):
			if not item is Dictionary or not program.transforms.has(item.get("transform")) or not stage_transform_error(item).is_empty(): return false
			if not StageState.handlers(program.transforms[item.transform].atl).has(record.event): return false
		if handlers.has("event_source"):
			if not handlers.event_source is String or not StageState.handlers(source_instruction(handlers.event_source).get("atl")).has(record.event): return false
		elif handlers.get("at", []).is_empty(): return false
	return true

func valid_media_clocks(clocks) -> bool:
	if not clocks is Dictionary: return false
	for key in clocks:
		var item = clocks[key]
		if not key is String or not item is Dictionary or not item.get("asset") is String: return false
		if item.has("clip") or item.has("clip_count"):
			if not item.get("clip_count") is int or item.clip_count < 2: return false
			if not item.get("clip") is int or item.clip < 0 or item.clip >= item.clip_count: return false
		if not (item.get("position") is int or item.get("position") is float) or not is_finite(float(item.position)) or item.position < 0: return false
		if not item.get("completed") is bool: return false
	return true

static func valid_drag_positions(groups) -> bool:
	if not groups is Dictionary: return false
	for path in groups:
		if not path is String or not groups[path] is Dictionary: return false
		for key in groups[path]:
			var position = groups[path][key]
			if not key is String or not position is Array or position.size() != 4: return false
			if not position.all(func(n): return n is int or n is float and is_finite(n)): return false
	return true

func valid_view_state(context) -> bool:
	if not context is Dictionary: return false
	for path in context:
		if not path is String or path.begins_with("/") or ".." in path.split("/"): return false
		var item = context[path]
		if not item is Dictionary: return false
		if item.has("text") and not item.text is String: return false
		if item.has("focus") and not item.focus is bool: return false
		if item.has("caret") and (not (item.caret is int or item.caret is float) or item.caret < 0 or item.caret != int(item.caret)): return false
		if item.has("value") and (not (item.value is int or item.value is float) or not is_finite(float(item.value))): return false
		if item.has("scroll"):
			if not item.scroll is Array or item.scroll.size() != 2: return false
			for coordinate in item.scroll:
				if not (coordinate is int or coordinate is float) or not is_finite(float(coordinate)) or coordinate < 0: return false
	return true

func valid_menu_overlay(menu, scope: Dictionary) -> bool:
	if not menu is Dictionary or not menu.get("id") is String or not menu.get("menu_request") is Dictionary: return false
	var source := source_instruction(menu.id)
	if source.get("op") != "invoke" or expressions.call_name(source.call.func) != "story.menu": return false
	return menu.get("op") == "menu" and menu.get("native_call") == true and menu.get("call") == source.call and menu.get("target") == source.target and menu.menu_request.get("interact") == false and saved_menu_matches(menu, source.call, scope)

func valid_wait(wait: Dictionary, op: Dictionary, state: Dictionary) -> bool:
	if wait.get("op") == "ui_interaction":
		return op.op == "invoke" and expressions.call_name(op.call.func) == "story.wait_ui" and wait.get("native_call") == true and wait.get("call") == op.call and wait.get("target") == op.target
	if wait.get("op") == "checkpoint":
		return op.op == "invoke" and expressions.call_name(op.call.func) == "story.checkpoint" and wait.get("native_call") == true and wait.get("call") == op.call and wait.get("target") == op.target and wait.get("hard") is bool and NativeAPI.state_value_valid(wait.get("data"))
	if wait.get("op") == "save_point":
		return op.op == "invoke" and expressions.call_name(op.call.func) in ["storage.save", "storage.force_autosave", "story.choice_checkpoint"] + NativeAPI.EXIT_COMMANDS and wait.get("native_call") == true and wait.get("target") == op.target and wait.get("call") == op.call
	match wait.get("op"):
		"cg_gallery":
			if not program.has("cg_gallery") or op.op != "invoke" or expressions.call_name(op.call.func) != CGGallery.SHOW: return false
			if not wait.get("native_call", false) or wait.get("call") != op.call or wait.get("target") != op.target or op.call.args.size() != 1: return false
			var id = wait.get("cg_id")
			var argument: Dictionary = op.call.args[0]
			return id is String and program.cg_gallery.entries.has(id) and (argument.get("type") != "Constant" or argument.get("value") == id)
		"interaction":
			if op.op != "invoke" or expressions.call_name(op.call.func) != "story.interact" or wait.get("call") != op.call or wait.get("target") != op.target: return false
			if not wait.get("native_call", false) or not wait.get("token") is String or not wait.get("payload") is Dictionary or not interaction_definitions.has(wait.get("interaction")): return false
			var definition: Dictionary = interaction_definitions[wait.interaction]
			var interaction: Dictionary = state.get("interaction_state", {})
			if not interaction.is_empty():
				if not interaction.get("version") is int or not interaction.get("data") is Dictionary: return false
				if definition.has("version") and interaction.version != definition.version: return false
			if definition.has("clip"):
				var data = interaction.get("data", {})
				if not data is Dictionary or data.get("clip", definition.clip) != definition.clip: return false
			# Dynamic arguments may depend on persistent data outside the snapshot.
			if op.call.args.size() != 2: return false
			var argument: Dictionary = op.call.args[0]
			if argument.get("type") == "Constant" and argument.value != wait.interaction: return false
			return NativeAPI.state_value_valid(wait.payload) and NativeAPI.state_value_valid(state.get("interaction_state", {}))
		"transition":
			if wait.get("automatic", false) == true:
				return op.op in ["show", "scene", "hide"] and state.variables.get("_scene_show_hide_transition") != null and not wait.has("native_call")
			if wait.get("native_call", false):
				if op.op != "invoke" or wait.get("call") != op.call or wait.get("target") != op.target: return false
				if expressions.call_name(op.call.func) == "stage.with_transition": return wait.get("with_result") == true
				if expressions.call_name(op.call.func) != "stage.transition" or wait.has("with_result"): return false
				var record = wait.get("transition")
				return record is Dictionary and record.get("target") is String and StageEnvironment.transition_error([record.get("spec")], {"target": record.target}).is_empty() and StageEnvironment.target_error(record.target, image_layers).is_empty()
			return op.op == "transition" and op.get("blocking", false) and wait.get("expression") == op.expression
		"say":
			if op.op != "say" or not wait.get("text") is String or not wait.get("who") is String: return false
			if wait.has("prior_appearance") and not valid_prior_appearance(wait.prior_appearance): return false
			if wait.has("bubble") and not preload("res://addons/rendot/runtime/speech_bubble.gd").valid_record(wait.bubble): return false
			if not multiple_wait_valid(wait, op): return false
			if wait.get("attributes", []) != op.get("attributes", []) or wait.get("temporary_attributes", []) != op.get("temporary_attributes", []): return false
			if wait.has("speaking_attribute") and (not op.interact or not wait.speaking_attribute is String or not wait.speaking_attribute.is_valid_identifier()): return false
			if (wait.has("speaking_attribute") or not op.get("temporary_attributes", []).is_empty()) and state.get("temporary_attributes_restore", {}).is_empty(): return false
			if op.who == "extend":
				var valid_speaker: bool = (wait.who.is_empty() and not program.characters.has("narrator")) or program.characters.has(wait.who)
				return valid_speaker and wait.text == str(wait.get("extend_prefix", "")) + op.text
			return wait.text == op.text and wait.who == ("narrator" if op.who == "" and program.characters.has("narrator") else op.who)
		"menu":
			if wait.has("choice_location") != op.has("choice_location"): return false
			if op.has("choice_location") and (not wait.choice_location is String or wait.choice_location != op.choice_location): return false
			if wait.has("menu_request"):
				if not wait.menu_request is Dictionary or not wait.menu_request.get("interact", true): return false
				return wait.get("native_call", false) and op.op == "invoke" and expressions.call_name(op.call.func) == "story.menu" and wait.get("call") == op.call and wait.get("target") == op.target and saved_menu_matches(wait, op.call, state.variables)
			if op.op != "menu" or not wait.get("choices") is Array: return false
			if branch_menu_has_inputs(op) or wait.has("menu_include_disabled"): return saved_branch_menu_matches(wait, op, state)
			if wait.has("menu_presentation") or wait.has("menu_set") or wait.choices.is_empty(): return false
			var last := -1
			for choice in wait.choices:
				if not choice is Dictionary: return false
				var found := -1
				for i in range(last + 1, op.choices.size()):
					if choice == op.choices[i]:
						found = i
						break
				if found < 0: return false
				last = found
				if not saved_choice_condition_valid(choice, state.variables): return false
			return true
		"screen":
			if op.op != "statement" or op.command != "call screen": return false
			if op.data.has("expression"):
				# The live screen may have changed the variable used to choose it.
				return wait.get("screen") is String and state.screens.has(wait.screen) and wait.get("data") == op.data
			return wait.get("screen") == op.data.name
		"pause":
			if wait.get("native_call", false):
				return (op.op == "invoke" and expressions.call_name(op.call.func) == "story.pause"
					and wait.get("call") == op.call and wait.get("target") == op.target
					and wait.get("predict") is bool and wait.get("hard") is bool and wait.get("modal") is bool
					and wait.get("timed") is bool and Voice.time_valid(wait.get("seconds")) and (wait.timed or wait.seconds == 0))
			if op.op != "statement" or op.command != "pause" or not Voice.time_valid(wait.get("seconds")): return false
			if not op.data.has("duration"): return wait.get("data") == op.data and wait.seconds == str(op.data.get("delay", "0")).to_float()
			# Never replay calls (including random draws) when restoring a timed wait.
			return wait.get("data") == op.data
		"input", "video":
			if not wait.get("native_call", false) or op.op != "invoke" or wait.get("call") != op.call or wait.get("target") != op.target: return false
			var evaluator := Expressions.new()
			var name := evaluator.call_name(op.call.func)
			if name != ("story.input" if wait.op == "input" else "media.cutscene"): return false
			if wait.op == "input": return saved_input_request_matches(wait, op.call, state.variables)
			if op.call.args.size() != 1: return false
			var argument: Dictionary = op.call.args[0]
			return wait.get("asset") is String and (argument.get("type") != "Constant" or argument.value == wait.asset)
	return false

func multiple_wait_valid(wait: Dictionary, op: Dictionary) -> bool:
	if not op.has("multiple"): return not wait.has("multiple") and not wait.has("multiple_lines")
	var count: int = op.multiple
	var lines = wait.get("multiple_lines")
	if wait.get("multiple") != count or wait.get("multiple_index") != count or op.get("multiple_index") != count or not lines is Array or lines.size() != count - 1: return false
	if wait.get("multiple_offsets") != op.multiple_offsets: return false
	var address := str(op.id).get_slice(":", str(op.id).get_slice_count(":") - 1).to_int()
	for index in lines.size():
		var line = lines[index]
		var source := StoryProgram.instruction(program, address + op.multiple_offsets[index])
		if not line is Dictionary or source.get("op") != "say" or source.get("multiple_index") != index + 1: return false
		if not line.keys().all(func(key): return key in ["who", "text", "identifier", "translation_index", "story_id", "multiple", "substitutions"]): return false
		var who = "narrator" if source.who.is_empty() and program.characters.has("narrator") else source.who
		if line.get("multiple") != count or line.get("who") != who or line.get("text") != source.text or line.get("identifier") != source.identifier: return false
		if line.get("translation_index") != 0 or line.get("story_id", "") != source.get("story_id", "") or not line.get("substitutions") is Dictionary or not NativeAPI.state_value_valid(line.substitutions): return false
	return true

func valid_audio(spec, depth := 0) -> bool:
	if depth > 20 or not spec is Dictionary: return false
	if spec.has("filter_chain") and not AudioFilters.valid_chain(spec.filter_chain): return false
	if spec.has("filter_duration") and (not AudioFilters.number(spec.filter_duration) or spec.filter_duration < 0): return false
	if not (spec.get("serial") is int or spec.get("serial") is float) or not is_finite(float(spec.serial)) or spec.serial < 0 or spec.serial != int(spec.serial): return false
	if spec.has("voice_tag") and not Voice.tag_valid(spec.voice_tag): return false
	if spec.has("music_room") and (not spec.music_room is String or not spec.get("music_screen") is String or not spec.get("music_track") is String): return false
	for flag in ["stopped", "completed", "pending_dialogue", "automatic", "paused", "started"]:
		if spec.has(flag) and not spec[flag] is bool: return false
	if spec.has("identifier") and not spec.identifier is String: return false
	if spec.has("locale") and not spec.locale is String: return false
	if spec.has("original_asset") and not spec.original_asset is String: return false
	if spec.has("source_id") and not spec.source_id is String: return false
	if not audio_options_error(spec).is_empty(): return false
	if spec.get("stopped", false): return true
	if not spec.get("asset") is String or not spec.get("loop") is bool or not spec.get("queue") is Array: return false
	if spec.has("playlist") or spec.has("track"):
		if not spec.get("playlist") is Array or not spec.get("track") is int or spec.track < 0 or spec.track >= spec.playlist.size(): return false
		if spec.playlist[spec.track] != spec.asset or not spec.playlist.all(func(item): return item is String and not AudioClip.parse(item).has("error")): return false
	elif AudioClip.parse(spec.asset).has("error"): return false
	if not (spec.get("position") is int or spec.get("position") is float) or not is_finite(float(spec.position)) or spec.position < 0: return false
	for item in spec.queue:
		if not valid_audio(item, depth + 1): return false
	return true

func abort_at(op: Dictionary, message: String) -> void:
	abort("%s:%d: %s" % [op.file, op.line, message])
