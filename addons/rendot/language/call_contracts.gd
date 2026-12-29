@tool
extends RefCounted
## Shared structural checks for the public native source profile.
const Flow = preload("res://addons/rendot/extensions/vnccs_flow/state.gd")
const SharedAPI = preload("res://addons/rendot/language/native_api.gd")
const Mixers = preload("res://addons/rendot/runtime/mixer_actions.gd")
const State = preload("res://addons/rendot/runtime/state_actions.gd")
const ScrollValues = preload("res://addons/rendot/runtime/scroll_values.gd")
const TextTags = preload("res://addons/rendot/language/text_tags.gd")
const ReplayScope = preload("res://addons/rendot/runtime/replay_scope.gd")
const AudioFilters = preload("res://addons/rendot/runtime/audio_filters.gd")
const AudioClip = preload("res://addons/rendot/runtime/audio_clip.gd")
const Compound = preload("res://addons/rendot/language/compound_transition.gd")
const Geometry = preload("res://addons/rendot/runtime/transition_geometry.gd")
const Swing = preload("res://addons/rendot/runtime/swing_transition.gd")
const UNSUPPORTED := ["Crop", "Tile", "Animation", "Window", "At", "Move"]
const COMPOSITIONS := {
	"AlphaMask": ["child", "mask", "invert", "place_child"],
	"AlphaBlend": ["control", "old", "new", "alpha"],
	"Flatten": ["child"]
}
const INPUTS := {"AlphaMask": 2, "AlphaBlend": 3, "Flatten": 1}

static func composition_descriptor(name: String, args: Array, kwargs: Dictionary) -> Dictionary:
	var values := args.duplicate()
	for index in range(args.size(), COMPOSITIONS[name].size()):
		values.append(kwargs.get(COMPOSITIONS[name][index], false))
	# AlphaBlend's alpha controls output compositing, not the node's opacity.
	return {"constructor": name, "args": values, "kwargs": {}}

const StoryInput = preload("res://addons/rendot/presentation/native_ui/story_input.gd")
const RollbackRequest = preload("res://addons/rendot/runtime/rollback_request.gd")
const FOCUS_NAMES := ["GetFocusRect", "CaptureFocus", "ToggleFocus", "ClearFocus", "ui.capture_focus", "ui.clear_capture_focus"]
const TRANSLATION_CALLS := ["story.seen_translation", "story.mark_translation_seen", "story.mark_translation_unseen"]
const ARITY := {
	"story.identifier_checkpoints": [1, 1], "story.rollback_identifier": [0, 0], "RollbackToIdentifier": [1, 1],
	"story.fix_rollback": [0, 0], "story.in_fixed_rollback": [0, 0],
	"ui.get_screen": [1, 3], "ui.has_screen": [1, 1], "ui.is_sensitive": [1, 1], "ui.is_selected": [1, 1],
	"ui.get_screen_variable": [1, 3], "ui.set_screen_variable": [2, 4],
	"ShowTransient": [1, 10001], "ToggleScreen": [1, 10001], "RollForward": [0, 0], "Confirm": [2, 5], "Continue": [0, 2],
	"FileLoadable": [1, 3], "FileJson": [1, 6], "FileNewest": [1, 3], "FileUsedSlots": [0, 2],
	"FileCurrentPage": [0, 0], "FilePageName": [0, 2], "FileSlotName": [2, 5],
	"storage.can_load": [1, 2], "storage.slot_mtime": [1, 1], "storage.slot_json": [1, 1],
	"storage.list_saved_games": [0, 2], "storage.get_save_data": [1, 1],
	"storage.list_slots": [0, 1], "storage.newest_slot": [0, 1], "media.loadable": [1, 3], "media.list_files": [0, 1],
	"QuickSave": [0, 2], "QuickLoad": [0, 1], "Language": [1, 1], "InvertSelected": [1, 1],
	"platform.user_age": [0, 0], "platform.is_target": [1, 1], "OS.has_environment": [1, 1],
	"story.dynamic": [0, 10001], "story.call_stack_depth": [0, 0], "story.labels": [0, 0],
	"story.return_stack": [0, 0], "story.set_return_stack": [1, 1],
	"story.has_label": [1, 1], "story.seen_label": [1, 1], "story.mark_label_seen": [1, 1], "story.mark_label_unseen": [1, 1],
	"ui.capture_style": [2, 3],
	"ui.capture_style_block": [3, 3],
	"story.input": [0, 11], "media.cutscene": [1, 1], "platform.variant": [1, 1], "stage.showing_prefix": [1, 1], "ui.dispatch": [1, 1], "GamepadExists": [0, 0],
	"Character": [0, 1], "Pause": [0, 1], "Dissolve": [1, 1], "Fade": [3, 3],
	"ImageDissolve": [2, 3], "AlphaDissolve": [1, 2], "Position": [0, 0], "Transform": [0, 1],
	"Solid": [1, 1], "Image": [1, 1], "Text": [1, 1], "Movie": [0, 0], "Null": [0, 2],
	"Frame": [1, 5], "Borders": [0, 8], "Composite": [3, 10001], "LiveComposite": [3, 10001],
	"StaticValue": [0, 2], "AnimatedValue": [0, 4], "VariableValue": [1, 2], "ScreenVariableValue": [1, 2], "LocalVariableValue": [1, 2], "DictValue": [2, 3], "FieldValue": [2, 3],
	"VariableInputValue": [1, 3], "ScreenVariableInputValue": [1, 3], "LocalVariableInputValue": [1, 3], "DictInputValue": [2, 4], "FieldInputValue": [2, 4],
	"SelectedIf": [1, 1], "SensitiveIf": [1, 1], "If": [2, 3], "Notify": [1, 1], "CopyToClipboard": [1, 1], "OpenURL": [1, 1],
	"Jump": [1, 1], "Call": [1, 10001], "Return": [0, 1], "Start": [0, 1],
	"CallInNewContext": [1, 10001], "story.call_in_new_context": [1, 10001], "story.jump_out_of_context": [1, 1],
	"story.context_dynamic": [0, 10001], "story.context_nesting_level": [0, 0],
	"Play": [2, 2], "Queue": [2, 2], "Stop": [1, 1], "NullAction": [0, 0], "Gallery": [0, 0]
}
static func count_error(name: String, count: int, keywords: Array = []) -> String:
	if name in SharedAPI.SHARED: return SharedAPI.shared_shape(name, count, keywords)
	if name == "storage.flush" and (count != 0 or not keywords.is_empty()): return "Use storage.flush() without arguments."
	if name == "Swing": return Swing.shape_error(count, keywords)
	if name in ScrollValues.NAMES: return ScrollValues.shape_error(name, count, keywords)
	if name in StoryInput.SERVICES: return StoryInput.shape_error(name, count, keywords)
	if name in RollbackRequest.CALLS: return RollbackRequest.shape_error(name, count, keywords)
	if name == "ShowingSwitch" and (count == 0 or count % 2): return "ShowingSwitch requires image name/displayable pairs."
	if name in Mixers.FIELDS: return Mixers.shape_error(name, count, keywords)
	if name == "DisableAllInputValues" and (count > 0 or not keywords.is_empty()): return "DisableAllInputValues takes no arguments."
	if name in State.KINDS: return State.shape_error(name, count, keywords)
	if name in AudioFilters.PARAMETERS: return AudioFilters.shape_error(name, count, keywords)
	if name in AudioClip.CHANNEL_CALLS or name in ["music.queue", "sound.queue"]: return AudioClip.shape_error(name, count, keywords)
	var supplied := {}
	for key in keywords:
		if supplied.has(key): return "Call argument was supplied more than once: " + str(key)
		supplied[key] = true
	if name == "media.image_size":
		return "" if count == 1 and keywords.is_empty() or count == 0 and keywords == ["im"] else "Use media.image_size(im)."
	if name == "text.variable_font_info":
		return "" if count == 1 and keywords.is_empty() or count == 0 and keywords == ["font"] else "Use text.variable_font_info(font)."
	if name == "ui.start_predict_screen":
		return "" if (count > 0) != ("_screen_name" in keywords) else "Supply the screen name once."
	if name == "ui.stop_predict_screen":
		return "" if count == 1 and keywords.is_empty() or count == 0 and keywords == ["name"] else "Use ui.stop_predict_screen(name)."
	if name in ["stage.start_predict", "stage.stop_predict"]:
		return "" if keywords.is_empty() else name + " takes positional displayables."
	if name == "stage.flush_cache_file":
		return "" if count == 1 and keywords.is_empty() or count == 0 and keywords == ["fn"] else "Use stage.flush_cache_file(fn)."
	if name == "stage.with_transition":
		if count > 2 or count == 0 and "trans" not in keywords or keywords.any(func(key): return ["trans", "always"].find(key) < count):
			return "Use stage.with_transition(trans, always=False)."
		return ""
	if name in ["story.show_window", "story.hide_window"]:
		if count > 2 or keywords.any(func(key): return ["trans", "auto"].find(key) < count): return "Use " + name + "(trans=False, auto=False)."
		return ""
	if name == "story.pause":
		if count > 1 or count == 1 and "delay" in keywords or keywords.any(func(key): return key not in ["delay", "predict", "hard", "modal"]):
			return "Use story.pause(delay=None, predict=False, hard=False, modal=True)."
		return ""
	if name == "story.quit":
		return "Use story.quit(relaunch=False, status=0, save=False)." if count > 3 or keywords.any(func(key): return ["relaunch", "status", "save"].find(key) < count) else ""
	if name == "story.full_restart":
		return "Use story.full_restart(transition=False, save=False)." if count > 1 or keywords.any(func(key): return ["transition", "save"].find(key) < count) else ""
	if name == "Quit":
		return "" if count <= 1 and keywords.is_empty() or count == 0 and keywords == ["confirm"] else "Use Quit(confirm=None)."
	if name == "MainMenu":
		return "Use MainMenu(confirm=True, save=True)." if count > 2 or keywords.any(func(key): return ["confirm", "save"].find(key) < count) else ""
	if name == "Skip":
		if count > 2 or keywords.any(func(key): return ["fast", "confirm"].find(key) < count): return "Use Skip(fast=False, confirm=False)."
		return ""
	if name in ["platform.user_age", "story.shown_window", "story.reset_all_contexts", "story.get_game_runtime", "story.clear_game_runtime", "story.get_skipping", "story.is_skipping", "story.stop_skipping",
		"story.is_init_phase", "story.get_statement_name", "story.get_statement_info", "story.get_say_attributes", "story.get_menu_args", "story.get_translation_identifier",
		"story.count_dialogue_blocks", "story.count_seen_dialogue_blocks", "story.count_newly_seen_dialogue_blocks"]:
		return "" if count == 0 and keywords.is_empty() else name + " takes no arguments."
	if name == "audio.play_effect":
		if count > 2 or keywords.any(func(key): return ["filename", "channel"].find(key) < count) or count == 0 and "filename" not in keywords:
			return "Use audio.play_effect(filename, channel=None)."
		return ""
	if name == "story.dialogue_map":
		return "" if count == 1 and keywords.is_empty() or count == 0 and keywords == ["language"] else "Use story.dialogue_map(language)."
	if name == "story.get_translation_info":
		if count > 2 or keywords.any(func(key): return ["identifier", "language"].find(key) < count):
			return "Use story.get_translation_info(identifier=None, language=None)."
		return ""
	if name == "story.is_seen":
		return "" if count == 0 and keywords in [[], ["ever"]] or count == 1 and keywords.is_empty() else "Use story.is_seen(ever=True)."
	if name in TRANSLATION_CALLS:
		return "" if count == 0 and keywords == ["tlid"] or count == 1 and keywords.is_empty() else name + " requires a translation ID."
	if name in TextTags.PARAMETERS: return TextTags.shape_error(name, count, keywords)
	if name in ReplayScope.PARAMETERS: return ReplayScope.shape_error(name, count, keywords)
	if COMPOSITIONS.has(name):
		var fields: Array = COMPOSITIONS[name]
		if count > fields.size(): return name + " has too many arguments."
		for key in keywords:
			if fields.find(key) < count: return name + " has an unknown or repeated argument " + str(key) + "."
		for index in INPUTS[name]:
			if index >= count and not supplied.has(fields[index]): return name + " requires " + fields[index] + "."
		return ""
	var voice_name := name
	if name in preload("res://addons/rendot/language/native_api.gd").FILTER_COMMANDS:
		return preload("res://addons/rendot/runtime/visual_filter_calls.gd").shape_error(name, count, keywords)
	if voice_name in preload("res://addons/rendot/runtime/stage_calls.gd").PARAMETERS: return preload("res://addons/rendot/runtime/stage_calls.gd").shape_error(voice_name, count, keywords)
	if voice_name == "collections.unique": return preload("res://addons/rendot/language/value_operations.gd").unique_shape(count, keywords)
	if voice_name == "story.menu": return preload("res://addons/rendot/language/menu_contract.gd").shape_error(count, keywords)
	if voice_name == "story.choice": return "story.choice requires a positional return value." if count < 1 or count > 10000 else ""
	if voice_name in preload("res://addons/rendot/runtime/dialogue_voice.gd").SERVICES or name in preload("res://addons/rendot/runtime/dialogue_voice.gd").ACTIONS: return preload("res://addons/rendot/runtime/dialogue_voice.gd").shape_error(voice_name, count, keywords)
	if name in Compound.PARAMETERS: return Compound.shape_error(name, count, keywords)
	if name in Geometry.FIELDS: return Geometry.shape_error(name, count, keywords)
	if name == "MoveTransition":
		if count > 1 or count == 0 and not supplied.has("delay") or keywords.any(func(key): return key not in ["delay", "old", "layers", "enter", "leave", "time_warp", "enter_time_warp", "leave_time_warp"] or key == "delay" and count > 0):
			return "Use MoveTransition(delay, enter=None, leave=None, old=False, layers=['master'])."
	if name == "Pixellate":
		if count > 2 or count + keywords.size() != 2 or keywords.any(func(key): return ["time", "steps"].find(key) < count):
			return "Use Pixellate(time, steps)."
	if name == "ImageDissolve" and count == 3 and "ramplen" in keywords: return "ImageDissolve ramp length was supplied more than once."
	if name == "AlphaDissolve" and count == 2 and "delay" in keywords: return "AlphaDissolve delay was supplied more than once."
	if name == "Dissolve" and keywords.any(func(key): return key not in ["mipmap", "time_warp", "alpha"]): return "Unsupported Dissolve property."
	if name in Flow.NAMES: return Flow.shape_error(name, count, keywords)
	if name == "world3d.layout":
		return "Use world3d.layout(name, scope='scene')." if count != 1 or keywords.any(func(k): return k != "scope") else ""
	if name == "world3d.play":
		return "Use world3d.play(clip, player='AnimationPlayer', speed=1.0)." if count != 1 or keywords.any(func(k): return k not in ["player", "speed"]) else ""
	if name == "world3d.parallax":
		return "Use world3d.parallax(yaw, pitch, edge=0.2, speed=45)." if count != 2 or keywords.any(func(k): return k not in ["edge", "speed"]) else ""
	if name in ["stage.environment", "stage.transition"]:
		var allowed := "interactive" if name == "stage.environment" else "target"
		return name + " requires one positional argument and optional " + allowed + "." if count != 1 or keywords.any(func(key): return key != allowed) else ""
	if name in ["storage.take_screenshot", "FileTakeScreenshot"]:
		return "" if count == 0 and keywords.is_empty() else name + " takes no arguments."
	if name == "storage.force_autosave":
		return "" if count <= 2 and not keywords.any(func(key): return ["take_screenshot", "block"].find(key) < count) else "Use storage.force_autosave(take_screenshot=False, block=False)."
	if name == "storage.slot_screenshot":
		return "" if count == 1 and keywords.is_empty() or count == 0 and keywords == ["slotname"] else "Use storage.slot_screenshot(slotname)."
	if name == "FileCurrentScreenshot":
		return "" if count <= 1 and not keywords.any(func(key): return key != "empty" or count > 0) else "Use FileCurrentScreenshot(empty=None)."
	if name in ["storage.copy_save", "storage.rename_save", "storage.cycle_saves"]:
		var required := ["name", "count"] if name == "storage.cycle_saves" else ["old", "new"]
		if count > 2 or count + keywords.size() != 2 or keywords.any(func(key): return required.find(key) < count):
			return "%s requires %s and %s." % [name, required[0], required[1]]
	if name in ["storage.save", "storage.load", "storage.unlink_save"]:
		var parameters := ["filename", "extra_info", "extra_json"] if name == "storage.save" else ["filename"]
		if count > (2 if name == "storage.save" else 1): return "Too many positional arguments for " + name
		for key in keywords:
			if parameters.find(key) < count: return "Unknown or duplicate argument for %s: %s" % [name, key]
		if count == 0 and "filename" not in supplied: return name + " requires a slot name."
	if name == "storage.has_persistent" and not (count == 1 and keywords.is_empty() or count == 0 and keywords == ["field_name"]):
		return "Use storage.has_persistent(field_name)."
	if name == "storage.clear_persistent" and not (count <= 1 and keywords.is_empty() or count == 0 and keywords == ["progress"]):
		return "Use storage.clear_persistent(progress=False)."
	if name == "story.checkpoint":
		if count > 1 or keywords.any(func(key): return key not in ["data", "hard"] or key == "data" and count > 0):
			return "Use story.checkpoint(data, hard=True)."
	if name == "story.suspend_rollback" and not (count == 1 and keywords.is_empty() or count == 0 and keywords == ["flag"]): return "Use story.suspend_rollback(flag)."
	if name in ["story.wait_ui", "story.last_say", "ui.known_languages", "story.roll_forward_info", "story.can_rollback", "story.in_rollback"] and (count != 0 or not keywords.is_empty()): return name + " takes no arguments."
	if name == "ui.focus_coordinates" and (count != 0 or not keywords.is_empty()): return name + " takes no arguments."
	if name == "GetTooltip" and (count > 2 or keywords.any(func(key): return ["screen", "last"].find(key) < count)):
		return "Use GetTooltip(screen=None, last=False)."
	if name in FOCUS_NAMES and not (count <= 1 and keywords.is_empty() or count == 0 and keywords == ["name"]):
		return name + " accepts one optional name."
	if name == "MusicRoom": return preload("res://addons/rendot/runtime/music_room.gd").shape_error(name, count, keywords)
	if name in ["audio.seen", "audio.mark_seen", "audio.mark_unseen"] and not (count == 1 and keywords.is_empty() or count == 0 and keywords == ["filename"]):
		return name + " requires a filename."
	if name == "ChangeResourcePathTranslation":
		var fields := ["path", "translation"]
		if count > 2 or count + keywords.size() != 2 or keywords.any(func(key): return fields.find(key) < count):
			return "ChangeResourcePathTranslation requires a path and a translation prefix or None."
	if name == "ui.change_language":
		var fields := ["language", "force", "rebuild"]
		if count > 3 or count == 0 and not supplied.has("language") or keywords.any(func(key): return fields.find(key) < count):
			return "Use ui.change_language(language, force=False, rebuild=False)."
	if name == "text.substitute":
		if count > 3 or count == 0 and "s" not in keywords or keywords.any(func(key): return ["s", "scope", "translate"].find(key) < count):
			return "Use text.substitute(s, scope=None, translate=True)."
		return ""
	if name == "text.translate" and not (count == 1 and (keywords.is_empty() or keywords == ["language"]) or count == 2 and keywords.is_empty()): return "text.translate requires a string and an optional language."
	if name == "story.exit": return "story.exit accepts at most one positional value and no keywords." if count > 1 or not keywords.is_empty() else ""
	if name in ["story.context_dynamic", "story.context_nesting_level", "story.jump_out_of_context"] and not keywords.is_empty(): return name + " accepts no keyword arguments."
	if name == "ui.adjustment": return preload("res://addons/rendot/runtime/ui_adjustments.gd").shape_error(count, keywords)
	if name in ["ui.adjustment_get", "ui.adjustment_set", "ui.adjustment_change"]:
		return "Invalid native adjustment service arguments." if not keywords.is_empty() or count != (3 if name == "ui.adjustment_set" else 2) else ""
	var native_name := name
	if native_name in preload("res://addons/rendot/language/native_api.gd").names() and native_name.begins_with("random."): return preload("res://addons/rendot/runtime/story_random.gd").shape_error(native_name.get_slice(".", 1), count, keywords)
	if name == "renpy.get_return_stack" and not keywords.is_empty(): return "return_stack takes no keywords."
	if name == "renpy.set_return_stack":
		if keywords.any(func(key): return key != "stack"): return "set_return_stack accepts only the stack argument."
		if not keywords.is_empty() and count > 0: return "Return stack was supplied more than once."
		count += keywords.size()
	if name in ["FileJson", "FileNewest", "FileLoadable"] and "name" in keywords:
		if count > 0: return "The file slot name was supplied more than once."
		count += 1
	if name == "Pause":
		if keywords.any(func(key): return key != "delay"): return "Pause accepts only a delay."
		if count > 0 and "delay" in keywords: return "Pause delay was supplied more than once."
	if ARITY.has(name) and (count < ARITY[name][0] or count > ARITY[name][1]): return "%s expects %d–%d positional arguments in the native profile; received %d." % [name, ARITY[name][0], ARITY[name][1], count]
	if name in ["Composite", "LiveComposite"] and count % 2 != 1: return name + " requires a size followed by position/displayable pairs."
	if name == "Frame" and count == 4: return "Frame requires an image, optional Borders, two margins or four margins."
	return ""

static func value_error(name: String, args: Array, kwargs: Dictionary = {}) -> String:
	if name in SharedAPI.SHARED: return SharedAPI.shared_error(name, args, kwargs)
	if name == "Swing": return Swing.value_error(args, kwargs)
	if name in ScrollValues.NAMES: return ScrollValues.value_error(name, args, kwargs)
	if name == "stage.flush_cache_file":
		var issue := count_error(name, args.size(), kwargs.keys())
		if not issue.is_empty(): return issue
		var file = args[0] if not args.is_empty() else kwargs.fn
		return "" if file is String and not file.is_empty() else "Expected a nonempty image filename."
	if name in StoryInput.SERVICES: return StoryInput.value_error(name, args, kwargs)
	if name in RollbackRequest.CALLS: return RollbackRequest.options(name, args, kwargs).get("error", "")
	if name == "media.image_size":
		var image = args[0] if not args.is_empty() else kwargs.get("im")
		if image is Dictionary and image.get("constructor") == "Image" and image.get("args") is Array and image.args.size() == 1: image = image.args[0]
		return "" if image is String and not image.is_empty() else "media.image_size requires an image filename or Image."
	if name == "text.variable_font_info":
		var font = args[0] if not args.is_empty() else kwargs.get("font")
		return "" if font is String and not font.is_empty() else "Specify a font filename or catalog name."
	if name in ["story.quit", "story.full_restart"]:
		var issue := count_error(name, args.size(), kwargs.keys())
		if not issue.is_empty(): return issue
		if name == "story.quit":
			if not (args[0] if args.size() > 0 else kwargs.get("relaunch", false)) is bool: return "Relaunch requires a Boolean."
			if not (args[1] if args.size() > 1 else kwargs.get("status", 0)) is int: return "Exit status requires an integer."
		else:
			var transition = args[0] if args.size() > 0 else kwargs.get("transition", false)
			if transition != null and not (transition is bool and not transition):
				var kind = transition.get("constructor", "") if transition is Dictionary else ""
				if kind == "BuiltinTransition" and not transition.get("args", []).is_empty(): kind = transition.args[0]
				if kind not in ["Dissolve", "dissolve", "Fade", "fade"] and kind not in Geometry.FIELDS and kind not in Geometry.PUSH and kind not in Geometry.CROP:
					return "A full restart requires a supported menu transition, False or None."
		if not (args[2] if args.size() > 2 else kwargs.get("save", false)) is bool: return "Save on exit requires a Boolean."
		return ""
	if name in ["Quit", "MainMenu"]:
		var issue := count_error(name, args.size(), kwargs.keys())
		if not issue.is_empty(): return issue
		for value in args + kwargs.values():
			if name == "Quit" and value == null: continue
			if not value is bool: return name + " options must be Boolean."
		return ""
	if name == "Skip":
		var issue := count_error(name, args.size(), kwargs.keys())
		if not issue.is_empty(): return issue
		if (args + kwargs.values()).any(func(value): return not value is bool): return "Skip options must be Boolean."
		return ""
	if name in ["storage.take_screenshot", "storage.force_autosave", "storage.slot_screenshot", "FileTakeScreenshot", "FileCurrentScreenshot"]:
		var issue := count_error(name, args.size(), kwargs.keys())
		if not issue.is_empty(): return issue
		if name == "storage.force_autosave" and (args + kwargs.values()).any(func(value): return not value is bool): return "Autosave options require Boolean values."
		if name == "storage.slot_screenshot" and not (args[0] if not args.is_empty() else kwargs.slotname) is String: return "Slot name must be a string."
		return ""
	if name == "ShowingSwitch":
		var issue := count_error(name, args.size(), kwargs.keys())
		if not issue.is_empty(): return issue
		if kwargs.get("predict_all") != null and not kwargs.predict_all is bool: return "ShowingSwitch.predict_all requires a Boolean or None."
		if not kwargs.get("layer", "master") is String or kwargs.get("layer", "master").is_empty(): return "ShowingSwitch requires a layer name."
		for i in range(0, args.size(), 2):
			if args[i] != null and not preload("res://addons/rendot/runtime/stage_calls.gd").name_valid(args[i]): return "ShowingSwitch requires image names or None."
		return ""
	if name in Mixers.FIELDS: return Mixers.options(name, args, kwargs).get("error", "")
	if name in State.KINDS: return State.options(name, args, kwargs).get("error", "")
	if name in AudioClip.CHANNEL_CALLS or name in ["music.queue", "sound.queue"]: return AudioClip.value_error(name, args, kwargs)
	if COMPOSITIONS.has(name):
		var problem := count_error(name, args.size(), kwargs.keys())
		if not problem.is_empty(): return problem
		var values: Array = composition_descriptor(name, args, kwargs).args
		for index in values.size():
			if index >= INPUTS[name]:
				if not values[index] is bool: return name + " requires a Boolean for " + COMPOSITIONS[name][index] + "."
			elif not (values[index] is String or values[index] is Array or values[index] is Dictionary and values[index].get("constructor") is String):
				return name + " requires a displayable for " + COMPOSITIONS[name][index] + "."
		return ""
	var voice_name := name
	if voice_name in preload("res://addons/rendot/runtime/stage_calls.gd").PARAMETERS: return preload("res://addons/rendot/runtime/stage_calls.gd").value_error(voice_name, args, kwargs)
	if voice_name == "collections.unique": return preload("res://addons/rendot/language/value_operations.gd").unique_error(args, kwargs)
	if voice_name == "story.menu": return preload("res://addons/rendot/language/menu_contract.gd").parse(args, kwargs).get("error", "")
	if voice_name == "story.choice": return preload("res://addons/rendot/language/menu_contract.gd").choice_error(args, kwargs)
	if voice_name in preload("res://addons/rendot/runtime/dialogue_voice.gd").SERVICES or name in preload("res://addons/rendot/runtime/dialogue_voice.gd").ACTIONS: return preload("res://addons/rendot/runtime/dialogue_voice.gd").value_error(voice_name, args, kwargs)
	if name == "Character" and kwargs.has("voice_tag") and not preload("res://addons/rendot/runtime/dialogue_voice.gd").tag_valid(kwargs.voice_tag): return "Character voice_tag requires a string or None."
	if name == "ImageDissolve": return preload("res://addons/rendot/runtime/stage_environment.gd").image_dissolve_error(args, kwargs)
	if name in Flow.NAMES: return Flow.value_error(name, args, kwargs)
	if name == "world3d.layout":
		var issue := count_error(name, args.size(), kwargs.keys())
		if not issue.is_empty(): return issue
		if not args[0] is String or (args[0] != "" and not args[0].is_valid_ascii_identifier()): return "Use a layout identifier or an empty string to reset."
		return "" if kwargs.get("scope","scene") in ["scene","story"] else "Use scene or story scope."
	if name in ["world3d.play", "world3d.parallax"]:
		var issue := count_error(name, args.size(), kwargs.keys())
		if not issue.is_empty(): return issue
		var speed = kwargs.get("speed", 1.0)
		if not (speed is float or speed is int) or not is_finite(float(speed)) or speed == 0:
			return "Stage speed must be finite and nonzero."
		if name == "world3d.play":
			for text in [args[0], kwargs.get("player", "AnimationPlayer")]:
				if not text is String or text.is_empty() or text.begins_with("/") or ".." in text.split("/") or ":" in text:
					return "Stage animation needs a clip and a relative player path."
		else:
			var edge = kwargs.get("edge", 0.2)
			for x in [args[0], args[1], edge]:
				if not (x is float or x is int) or not is_finite(float(x)): return "Parallax requires finite numbers."
			if args[0] < 0 or args[0] > 360 or args[1] < 0 or args[1] > 180 or edge <= 0 or edge > 1 or speed < 0:
				return "Parallax requires yaw 0–360, pitch 0–180, edge (0, 1] and positive speed."
		return ""
	if name == "stage.environment": return preload("res://addons/rendot/runtime/stage_environment.gd").call_error(args, kwargs)
	if name == "stage.transition": return preload("res://addons/rendot/runtime/stage_environment.gd").transition_error(args, kwargs)
	if name == "ui.adjustment": return preload("res://addons/rendot/runtime/ui_adjustments.gd").value_error(args, kwargs)
	var native_name := name
	if native_name in preload("res://addons/rendot/language/native_api.gd").names() and native_name.begins_with("random."): return preload("res://addons/rendot/runtime/story_random.gd").value_error(native_name.get_slice(".", 1), args, kwargs)
	var count := count_error(name, args.size(), kwargs.keys())
	if not count.is_empty(): return count
	if name == "audio.play_effect":
		var filename = args[0] if not args.is_empty() else kwargs.filename
		var channel = args[1] if args.size() > 1 else kwargs.get("channel")
		if channel != null and (not channel is String or channel.is_empty()): return "An effect channel must be a nonempty name or None."
		if filename == null: return ""
		if not filename is String or filename.is_empty(): return "A sound effect requires a filename or None."
		return AudioClip.parse(filename).get("error", "")
	if name in TextTags.PARAMETERS: return TextTags.value_error(name, args, kwargs)
	if name == "story.dialogue_map":
		var language = args[0] if not args.is_empty() else kwargs.language
		if language != null and not language is String: return "Expected a language name or None."
	if name == "story.get_translation_info":
		for value in args + kwargs.values():
			if value != null and not value is String: return "Translation identifier and language must be strings or None."
	if name == "story.is_seen" and not (args[0] if not args.is_empty() else kwargs.get("ever", true)) is bool:
		return "story.is_seen requires a Boolean ever argument."
	if name in TRANSLATION_CALLS:
		var tlid = args[0] if not args.is_empty() else kwargs.tlid
		if not tlid is String or tlid.is_empty(): return name + " requires a non-empty string ID."
	if name in ReplayScope.PARAMETERS: return ReplayScope.arguments(name, args, kwargs).get("error", "")
	if name == "storage.has_persistent" and not (args[0] if not args.is_empty() else kwargs.field_name) is String:
		return "Persistent field names must be strings."
	if name == "storage.clear_persistent" and not (args[0] if not args.is_empty() else kwargs.get("progress", false)) is bool:
		return "Clearing persistent progress requires a Boolean."
	if name == "GetTooltip":
		var screen = args[0] if not args.is_empty() else kwargs.get("screen")
		if screen != null and not screen is String: return "GetTooltip requires a screen name or None."
		if not (args[1] if args.size() > 1 else kwargs.get("last", false)) is bool: return "GetTooltip last requires a Boolean."
	if name in FOCUS_NAMES:
		var key = args[0] if not args.is_empty() else kwargs.get("name", "default")
		if key == null and name in ["ClearFocus", "ui.clear_capture_focus"]: return ""
		if not key is String: return name + " requires a string name."
	if name == "ChangeResourcePathTranslation":
		var source = args[0] if not args.is_empty() else kwargs.get("path")
		var destination = args[1] if args.size() > 1 else kwargs.get("translation")
		if not source is String or destination != null and not destination is String: return "Resource prefixes must be strings. Use None to remove a translation."
	if name == "text.substitute":
		var scope = args[1] if args.size() > 1 else kwargs.get("scope")
		var translate = args[2] if args.size() > 2 else kwargs.get("translate", true)
		if scope != null and not scope is Dictionary: return "Substitution scope requires a dictionary or None."
		if not translate is bool: return "Substitution translate requires a Boolean."
	if name in ["ui.change_language", "text.translate"]:
		if name == "ui.change_language":
			var force = args[1] if args.size() > 1 else kwargs.get("force", false)
			var rebuild = args[2] if args.size() > 2 else kwargs.get("rebuild", false)
			if not force is bool or not rebuild is bool: return "Language force and rebuild options require Booleans."
		if name == "text.translate" and not args[0] is String: return "text.translate requires a string."
		var position := 1 if name == "text.translate" else 0
		var language = args[position] if args.size() > position else kwargs.get("language")
		if language != null and not language is String: return "Language requires a catalog name or None."
	if name in ["ui.adjustment_get", "ui.adjustment_set", "ui.adjustment_change"]:
		if not preload("res://addons/rendot/runtime/ui_adjustments.gd").handle(args[0]): return "Adjustment services require a native adjustment handle."
		if name != "ui.adjustment_change" and not args[1] is String: return "Adjustment field requires a string name."
	if name == "renpy.set_return_stack" and not (args[0] if not args.is_empty() else kwargs.get("stack")) is Array: return "Return stack requires a list."
	if name == "OS.has_environment" and (not args[0] is String or args[0].is_empty() or "=" in args[0]): return "OS.has_environment requires a variable name."
	if name == "platform.is_target" and (not args[0] is String or args[0] not in ["windows", "macos", "linux", "android", "ios", "mobile", "web"]): return "Unknown platform target; use windows, macos, linux, android, ios, mobile or web."
	if name == "story.has_label" and not (args[0] is String or args[0] is Dictionary): return name + " requires a label name or native return reference."
	if name in ["story.seen_label", "story.mark_label_seen", "story.mark_label_unseen"] and not args[0] is String: return name + " requires a label name."
	if name in ["Jump", "Call", "CallInNewContext", "story.call_in_new_context", "story.jump_out_of_context", "OpenURL", "renpy.showing", "renpy.filter_text_tags"] and not args[0] is String: return name + " requires a string identifier or path."
	if name == "renpy.variant" and not (args[0] is String or args[0] is Array and args[0].all(func(value): return value is String)): return "Variant selection requires a name or a list of names."
	if name in Compound.PARAMETERS: return Compound.error({"constructor": name, "args": args, "kwargs": kwargs})
	if name in Geometry.FIELDS: return Geometry.value_error(name, args, kwargs)
	if name in ["MoveTransition", "Pixellate"]:
		var duration = args[0] if not args.is_empty() else kwargs.get("delay" if name == "MoveTransition" else "time")
		if not (duration is int or duration is float) or not is_finite(duration) or duration < 0: return name + " requires a finite nonnegative duration."
		if name == "Pixellate":
			var steps = args[1] if args.size() > 1 else kwargs.steps
			if not steps is int or steps < 1: return "Pixellate requires a positive integer step count."
		else:
			var layers = kwargs.get("layers", ["master"])
			if not layers is Array or not layers.all(func(layer): return layer is String and not layer.is_empty()): return "MoveTransition requires a list of layer names."
			var problem := transition_options_error(kwargs)
			if not problem.is_empty(): return problem
			if not kwargs.get("old", false) is bool: return "MoveTransition old requires a Boolean."
			for key in ["enter", "leave"]:
				var item = kwargs.get(key)
				if item == null: continue
				if not item is Dictionary or not (item.get("transform") is String or item.get("constructor") in ["Position", "Transform"] and item.get("args", []) == []):
					return "MoveTransition " + key + " requires a placement transform."
	if name in ["Dissolve", "Fade", "Pause"]:
		var durations := [kwargs.delay] if name == "Pause" and kwargs.has("delay") else args
		for item in durations:
			if not (item is int or item is float) or not is_finite(float(item)) or item < 0: return name + " requires finite non-negative durations."
	if name == "AlphaDissolve":
		var delay = args[1] if args.size() > 1 else kwargs.get("delay", 1.0)
		if not (delay is float or delay is int) or not is_finite(delay) or delay < 0: return "AlphaDissolve requires a finite non-negative delay."
		if not kwargs.get("reverse", false) is bool: return "AlphaDissolve reverse must be Boolean."
	if name in ["Dissolve", "AlphaDissolve"]: return transition_options_error(kwargs)
	if name in ["Composite", "LiveComposite"]:
		for index in range(0, args.size(), 2):
			var point = args[0] if index == 0 else args[index - 1]
			if not point is Array or point.size() != 2 or not point.all(func(item): return (item is int or item is float) and is_finite(float(item))): return name + " requires numeric coordinate pairs."
	return ""

static func transition_options_error(options: Dictionary) -> String:
	if not options.get("alpha", false) is bool: return "Dissolve alpha must be Boolean."
	if options.get("mipmap") != null and not (options.mipmap is bool and not options.mipmap):
		return "Dissolve mipmap requires native adaptation."
	for key in ["time_warp", "enter_time_warp", "leave_time_warp"]:
		var curve = options.get(key)
		if curve != null and curve not in preload("res://addons/rendot/presentation/atl.gd").CURVES:
			return key + " requires a supported ATL curve name or None."
	return ""
