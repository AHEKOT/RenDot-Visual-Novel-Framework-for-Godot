@tool
extends RefCounted

const Flow = preload("res://addons/rendot/extensions/vnccs_flow/state.gd")
const PERSISTENT_ROOT_ERROR := "Assign to a persistent field, such as persistent.done."
const FILTER_COMMANDS = preload("res://addons/rendot/runtime/visual_filter_calls.gd").PARAMETERS
const SHARED := {
	"storage.shared": ["name", "save_on_quit"],
	"storage.shared_get": ["name", "field", "fallback"],
	"storage.shared_set": ["name", "field", "value"],
	"storage.shared_save": ["name"],
}
## Stable native service names. Source aliases belong to the import boundary.
const SOURCE_NAMES := {
	"set": "collections.unique",
	"renpy.seen_audio": "audio.seen", "renpy.mark_audio_seen": "audio.mark_seen", "renpy.mark_audio_unseen": "audio.mark_unseen",
	"renpy.get_screen": "ui.get_screen", "renpy.has_screen": "ui.has_screen",
	"renpy.get_screen_variable": "ui.get_screen_variable", "renpy.set_screen_variable": "ui.set_screen_variable",
	"renpy.is_sensitive": "ui.is_sensitive", "renpy.is_selected": "ui.is_selected",
	"renpy.copy_save": "storage.copy_save", "renpy.rename_save": "storage.rename_save", "renpy.cycle_saves": "storage.cycle_saves",
	"renpy.list_saved_games": "storage.list_saved_games", "renpy.get_save_data": "storage.get_save_data",
	"renpy.force_autosave": "storage.force_autosave", "renpy.take_screenshot": "storage.take_screenshot", "renpy.slot_screenshot": "storage.slot_screenshot",
	"renpy.save": "storage.save", "renpy.load": "storage.load", "renpy.unlink_save": "storage.unlink_save",
	"renpy.can_load": "storage.can_load", "renpy.slot_mtime": "storage.slot_mtime", "renpy.slot_json": "storage.slot_json",
	"renpy.list_slots": "storage.list_slots", "renpy.newest_slot": "storage.newest_slot", "renpy.loadable": "media.loadable", "renpy.image_size": "media.image_size", "renpy.list_files": "media.list_files",
	"voice": "audio.voice", "voice_sustain": "audio.voice_sustain", "voice_replay": "audio.voice_replay",
	"voice_can_replay": "audio.voice_can_replay", "get_voice_info": "audio.voice_info", "_get_voice_info": "audio.voice_info",
	"GetCharacterVolume": "audio.character_volume", "GetMixer": "audio.mixer",
	"ui.adjustment": "ui.adjustment",
	"renpy.random.random": "random.float", "renpy.random.randint": "random.integer",
	"renpy.random.sample": "random.sample", "renpy.random.uniform": "random.uniform", "renpy.random.randrange": "random.randrange",
	"renpy.random.choice": "random.choice", "renpy.random.shuffle": "random.shuffle",
	"renpy.random.seed": "random.seed", "renpy.random.getstate": "random.state", "renpy.random.setstate": "random.restore",
	"renpy.get_game_runtime": "story.get_game_runtime", "renpy.clear_game_runtime": "story.clear_game_runtime",
	"renpy.get_skipping": "story.get_skipping", "renpy.is_skipping": "story.is_skipping",
	"_window_show": "story.show_window", "_window_hide": "story.hide_window", "renpy.shown_window": "story.shown_window",
	"renpy.stop_skipping": "story.stop_skipping", "renpy.is_init_phase": "story.is_init_phase",
	"renpy.get_statement_name": "story.get_statement_name", "renpy.get_statement_info": "story.get_statement_info",
	"renpy.get_translation_identifier": "story.get_translation_identifier", "renpy.get_translation_info": "story.get_translation_info",
	"renpy.get_say_attributes": "story.get_say_attributes", "renpy.get_menu_args": "story.get_menu_args",
	"renpy.count_dialogue_blocks": "story.count_dialogue_blocks", "renpy.count_seen_dialogue_blocks": "story.count_seen_dialogue_blocks",
	"renpy.count_newly_seen_dialogue_blocks": "story.count_newly_seen_dialogue_blocks", "renpy.is_seen": "story.is_seen",
	"renpy.seen_translation": "story.seen_translation", "renpy.mark_translation_seen": "story.mark_translation_seen",
	"renpy.mark_translation_unseen": "story.mark_translation_unseen",
	"renpy.last_say": "story.last_say", "renpy.input": "story.input", "renpy.movie_cutscene": "media.cutscene",
	"ui.interact": "story.wait_ui", "renpy.display_menu": "story.menu", "renpy.Choice": "story.choice",
	"renpy.call_in_new_context": "story.call_in_new_context",
	"renpy.quit": "story.quit", "renpy.full_restart": "story.full_restart",
	"renpy.call_replay": "story.call_replay", "renpy.end_replay": "story.end_replay", "renpy.is_seen_allowed": "story.is_seen_allowed",
	"renpy.context_dynamic": "story.context_dynamic", "renpy.context_nesting_level": "story.context_nesting_level",
	"renpy.jump_out_of_context": "story.jump_out_of_context", "renpy.reset_all_contexts": "story.reset_all_contexts",
	"renpy.get_rollback_identifier": "story.rollback_identifier", "renpy.get_identifier_checkpoints": "story.identifier_checkpoints",
	"renpy.rollback": "story.rollback", "renpy.checkpoint": "story.checkpoint", "renpy.roll_forward_info": "story.roll_forward_info",
	"renpy.can_rollback": "story.can_rollback", "renpy.in_rollback": "story.in_rollback", "renpy.suspend_rollback": "story.suspend_rollback",
	"renpy.fix_rollback": "story.fix_rollback", "renpy.in_fixed_rollback": "story.in_fixed_rollback",
	"renpy.block_rollback": "story.block_rollback", "renpy.pop_call": "story.pop_call",
	"renpy.dynamic": "story.dynamic", "renpy.call_stack_depth": "story.call_stack_depth",
	"renpy.get_return_stack": "story.return_stack", "renpy.set_return_stack": "story.set_return_stack",
	"renpy.get_all_labels": "story.labels", "renpy.has_label": "story.has_label",
	"renpy.seen_label": "story.seen_label", "renpy.mark_label_seen": "story.mark_label_seen",
	"renpy.mark_label_unseen": "story.mark_label_unseen",
	"persistent._hasattr": "storage.has_persistent", "persistent._clear": "storage.clear_persistent",
	"renpy.save_persistent": "storage.flush", "renpy.restart_interaction": "ui.refresh",
	"renpy.change_language": "ui.change_language", "renpy.known_languages": "ui.known_languages", "renpy.translate_string": "text.translate",
	"renpy.variable_font_info": "text.variable_font_info",
	"renpy.translation.dialogue.create_dialogue_map": "story.dialogue_map",
	"renpy.notify": "ui.notify", "renpy.run": "ui.dispatch",
	"renpy.queue_event": "ui.queue_event", "renpy.clear_keymap_cache": "ui.refresh_bindings",
	"renpy.get_mouse_pos": "ui.pointer_position", "renpy.focus_coordinates": "ui.focus_coordinates",
	"renpy.capture_focus": "ui.capture_focus", "renpy.clear_capture_focus": "ui.clear_capture_focus",
	"renpy.get_focus_rect": "GetFocusRect",
	"renpy.get_user_age": "platform.user_age", "renpy.variant": "platform.variant", "renpy.showing": "stage.showing_prefix",
	"renpy.show": "stage.show", "renpy.hide": "stage.hide", "renpy.scene": "stage.clear",
	"renpy.get_side_image": "stage.side_image", "renpy.set_tag_attributes": "stage.set_tag_attributes", "HasSideImage": "stage.has_side_image",
	"renpy.show_layer_at": "stage.show_layer_at", "renpy.layer_at_list": "stage.show_layer_at",
	"renpy.check_image_attributes": "stage.check_attributes", "renpy.get_ordered_image_attributes": "stage.ordered_attributes",
	"renpy.clear_attributes": "stage.clear_attributes", "renpy.get_at_list": "stage.at_list", "renpy.get_attributes": "stage.attributes", "renpy.get_showing_tags": "stage.showing_tags",
	"renpy.with_statement": "stage.with_transition", "renpy.transition": "stage.queue_transition", "renpy.get_transition": "stage.queued_transition",
	"renpy.get_ongoing_transition": "stage.ongoing_transition",
	"renpy.get_image_bounds": "stage.image_bounds", "renpy.get_placement": "stage.placement",
	"renpy.get_hidden_tags": "stage.hidden_tags", "renpy.get_zorder_list": "stage.zorders",
	"renpy.change_zorder": "stage.set_zorder",
	"renpy.can_show": "stage.can_show", "renpy.has_image": "stage.has_image", "renpy.get_registered_image": "stage.registered_image",
	"renpy.pause": "story.pause", "renpy.start_predict": "stage.start_predict", "renpy.stop_predict": "stage.stop_predict",
	"renpy.flush_cache_file": "stage.flush_cache_file",
	"renpy.start_predict_screen": "ui.start_predict_screen", "renpy.stop_predict_screen": "ui.stop_predict_screen",
	"renpy.list_images": "stage.images", "renpy.get_available_image_tags": "stage.image_tags",
	"renpy.get_say_image_tag": "stage.speaking_tag", "renpy.seen_image": "stage.seen_image",
	"renpy.mark_image_seen": "stage.mark_image_seen", "renpy.mark_image_unseen": "stage.mark_image_unseen",
	"renpy.substitute": "text.substitute",
	"renpy.transform_text": "text.transform", "renpy.check_text_tags": "text.check_tags",
	"renpy.filter_text_tags": "text.filter_tags", "renpy.choice_for_skipping": "story.choice_checkpoint",
	"renpy.audio.filter.Lowpass": "audio_filter.lowpass",
	"renpy.audio.filter.Highpass": "audio_filter.highpass",
	"renpy.audio.filter.Bandpass": "audio_filter.bandpass",
	"renpy.audio.filter.Notch": "audio_filter.notch",
	"renpy.audio.filter.Allpass": "audio_filter.allpass",
	"renpy.audio.filter.Peaking": "audio_filter.peaking",
	"renpy.audio.filter.Comb": "audio_filter.comb",
	"renpy.audio.filter.Lowshelf": "audio_filter.lowshelf",
	"renpy.audio.filter.Highshelf": "audio_filter.highshelf",
	"renpy.audio.filter.Gain": "audio_filter.gain",
	"renpy.audio.filter.Multiply": "audio_filter.multiply",
	"renpy.audio.filter.Mix": "audio_filter.mix", "renpy.audio.filter.WetDry": "audio_filter.wet_dry",
	"renpy.audio.filter.Delay": "audio_filter.delay",
	"renpy.audio.filter.Reverb": "audio_filter.reverb",
	"renpy.audio.filter.Sequence": "audio_filter.sequence",
	"renpy.audio.filter.Null": "audio_filter.null_filter",
	"renpy.music.set_volume": "music.set_volume", "renpy.sound.set_volume": "sound.set_volume",
	"renpy.music.set_pan": "music.set_pan", "renpy.sound.set_pan": "sound.set_pan",
	"renpy.music.get_state": "music.get_state", "renpy.music.set_mixer": "music.set_mixer",
	"renpy.music.pump": "music.pump", "renpy.music.set_queue_empty_callback": "music.set_queue_empty_callback",
	"renpy.music.set_audio_filter": "music.set_audio_filter",
	"renpy.music.channel_defined": "music.channel_defined", "renpy.music.get_all_mixers": "music.get_all_mixers",
	"renpy.music.queue": "music.queue", "renpy.sound.queue": "sound.queue",
	"renpy.music.get_playing": "music.get_playing", "renpy.sound.get_playing": "sound.get_playing",
	"renpy.music.is_playing": "music.is_playing", "renpy.sound.is_playing": "sound.is_playing",
	"renpy.music.get_pos": "music.get_pos", "renpy.music.get_duration": "music.get_duration",
	"renpy.music.seek": "music.seek", "renpy.music.get_pause": "music.get_pause",
	"renpy.music.set_pause": "music.set_pause", "renpy.music.get_loop": "music.get_loop",
	"renpy.play": "audio.play_effect", "renpy.sound.play": "sound.play", "renpy.sound.stop": "sound.stop",
	"renpy.music.play": "music.play", "renpy.music.stop": "music.stop",
	"config.overlay_screens.append": "ui.register_overlay",
	"config.character_id_prefixes.append": "dialogue.register_id_prefix",
	"gui.text_properties": "ui.text_properties",
	"gui.button_text_properties": "ui.button_text_properties",
	"gui.button_properties": "ui.button_properties",
	"gui.preference": "ui.preference",
}
const SLOT_COMMANDS := ["storage.force_autosave", "storage.take_screenshot", "storage.save", "storage.load", "storage.unlink_save", "storage.copy_save", "storage.rename_save", "storage.cycle_saves"]
const EXIT_COMMANDS := ["story.quit", "story.full_restart"]
const SUSPENDING := SLOT_COMMANDS + EXIT_COMMANDS + ["story.rollback", "story.pause", "story.wait_ui", "story.checkpoint", "story.input", "story.menu", "media.cutscene", "story.interact", "stage.transition", "stage.with_transition", "story.call_in_new_context", "story.jump_out_of_context", "story.reset_all_contexts", "story.call_replay", "story.end_replay"]
const SOURCE_PLATFORMS := {"renpy.windows": "windows", "renpy.macintosh": "macos", "renpy.linux": "linux", "renpy.android": "android", "renpy.ios": "ios", "renpy.mobile": "mobile", "renpy.emscripten": "web"}

static func platform_matches(target: String, system := OS.get_name()) -> bool:
	match target:
		"windows": return system == "Windows"
		"macos": return system == "macOS"
		"linux": return system in ["Linux", "FreeBSD", "NetBSD", "OpenBSD", "BSD"]
		"android": return system == "Android"
		"ios": return system == "iOS"
		"web": return system == "Web"
		"mobile": return system in ["Android", "iOS", "Web"]
	return false

static func names() -> PackedStringArray:
	return PackedStringArray(SOURCE_NAMES.values() + SHARED.keys() + FILTER_COMMANDS.keys() + Flow.NAMES + ["stage.showing", "world3d.play", "world3d.parallax", "world3d.layout", "stage.environment", "stage.transition", "story.interact", "story.exit", "ui.capture_style", "ui.capture_style_block", "platform.is_target", "OS.has_environment", "ui.adjustment_get", "ui.adjustment_set", "ui.adjustment_change"])

static func shared_shape(method: String, count: int, keywords: Array) -> String:
	var keys: Array = SHARED[method]
	if count > keys.size(): return "Too many arguments for " + method + "."
	var supplied := keys.slice(0, count)
	for key in keywords:
		if key not in keys or key in supplied: return "Unknown or repeated " + method + " argument: " + str(key)
		supplied.append(key)
	for key in keys:
		if key not in supplied and key not in ["save_on_quit", "fallback"]: return method + " requires " + key + "."
	return ""

static func shared_options(method: String, args: Array, kwargs: Dictionary) -> Dictionary:
	var options := kwargs.duplicate()
	for i in args.size(): options[SHARED[method][i]] = args[i]
	return options

static func shared_error(method: String, args: Array, kwargs: Dictionary) -> String:
	var problem := shared_shape(method, args.size(), kwargs.keys())
	if not problem.is_empty(): return problem
	var options := shared_options(method, args, kwargs)
	if not options.name is String or options.name.strip_edges().is_empty():
		return "Use a non-empty shared store name."
	if not options.get("save_on_quit", false) is bool: return "save_on_quit must be a Boolean."
	if options.has("field") and (not options.field is String or not options.field.is_valid_identifier() or options.field.begins_with("_")):
		return "Shared fields must be public identifiers."
	if not state_value_valid(options.get("value")) or not state_value_valid(options.get("fallback")):
		return "Shared fields require finite serializable values."
	return ""

static func canonical_name(name: String) -> String:
	return SOURCE_NAMES.get(name, name)

static func target_valid(node: Dictionary) -> bool:
	match node.get("type"):
		"Name": return node.id in ["_history", "_rollback", "_skipping", "_dismiss_pause", "_confirm_quit", "_quit_slot", "_window", "_window_auto", "_autosave", "_director_enable", "_scene_show_hide_transition", "_last_say_who", "_side_image_tag", "_side_image_prefix_tag"] or not str(node.id).begins_with("_")
		"Attribute": return target_valid(node.value)
		"Subscript": return target_valid(node.value) and node.slice.get("type") != "Slice"
		"Tuple", "List": return node.elts.all(func(item): return target_valid(item))
	return false

static func assignment_problem(owner, key, value, guard: Callable) -> String:
	if owner is Dictionary and not (key is String or key is StringName):
		return "Story dictionaries require string keys."
	if not state_value_valid(value, 0, owner):
		return "Story state requires serializable values without cycles."
	if owner.is_read_only(): return "Cannot assign to a read-only collection."
	return guard.call(owner, key, value) if guard.is_valid() else ""

static func state_value_valid(value, depth := 0, forbidden: Variant = null) -> bool:
	if depth > 64: return false
	if forbidden != null and is_same(value, forbidden): return false
	if value == null or value is String or value is bool or value is int: return true
	if value is float: return is_finite(value)
	if value is Array:
		for item in value:
			if not state_value_valid(item, depth + 1, forbidden): return false
		return true
	if value is Dictionary:
		for key in value:
			if not (key is String or key is StringName) or not state_value_valid(value[key], depth + 1, forbidden): return false
		return true
	return false

static func actor_state_valid(state) -> bool:
	if not state is Dictionary or state.get("version") != 1 or not state_value_valid(state): return false
	if not state.get("animations") is Dictionary: return false
	for record in state.animations.values():
		if not record is Dictionary or not record.get("clip") is String or not record.get("playing") is bool: return false
		for key in ["position", "speed"]:
			if not (record.get(key) is float or record.get(key) is int) or not is_finite(float(record[key])): return false
		if record.position < 0: return false
	return true
