@tool
extends RefCounted
## Read-only service facade. It has no runner, storage, audio or extension registry.
var variables: Dictionary = {}
var stage_images: Dictionary = {}
var expressions := preload("res://addons/rendot/language/expressions.gd").new()
var ui_adjustments := preload("res://addons/rendot/runtime/ui_adjustments.gd").new()
var error := ""
var variants: Array = ["pc", "large"]
var service_values: Dictionary = {}
var service_results: Dictionary = {}
var diagnostics: PackedStringArray = []

func abort(message: String) -> void:
	if error.is_empty(): error = message
	if message not in diagnostics: diagnostics.append(message)

func active_variants() -> Array: return variants
func stage_image(key: String) -> String: return stage_images.get(key, "")

func call_adapter(name: String, args: Array, kwargs: Dictionary) -> Dictionary:
	var api = preload("res://addons/rendot/language/native_api.gd")
	name = api.canonical_name(name)
	if name in api.names():
		var problem := preload("res://addons/rendot/language/call_contracts.gd").value_error(name, args, kwargs)
		if not problem.is_empty(): abort(problem); return {"handled": true, "value": null}
	if service_values.has(name): return {"handled": true, "value": service_values[name]}
	var samples = service_results.get(name)
	if samples is Dictionary and args.size() == 1 and samples.has(args[0]):
		return {"handled": true, "value": samples[args[0]]}
	if name == "story.choice": return {"handled": true, "value": preload("res://addons/rendot/runtime/menu_request.gd").choice(args, kwargs)}
	if name in ["ui.adjustment", "ui.adjustment_get"]:
		var result: Dictionary = ui_adjustments.create(args, kwargs) if name == "ui.adjustment" else ui_adjustments.get_member(args[0], str(args[1]))
		if result.has("error"): abort(result.error)
		return {"handled": true, "value": result.get("value")}
	if name in ["ui.text_properties", "ui.button_text_properties", "ui.button_properties"]:
		var helper = preload("res://addons/rendot/runtime/gui_properties.gd")
		var button := name == "ui.button_properties"
		var problem: String = helper.arguments_error(button, args, kwargs)
		if not problem.is_empty(): abort(problem); return {"handled": true, "value": {}}
		var kind = args[0] if not args.is_empty() else kwargs.get("kind")
		var accent = args[1] if args.size() > 1 else kwargs.get("accent", false)
		return {"handled": true, "value": helper.button_properties(variables.get("gui", {}), kind, "small" in variants) if button else helper.text_properties(variables.get("gui", {}), kind, accent, variables.get("config", {}).get("gui_text_position_properties", true))}
	var first_slot := args.is_empty() or str(args[0]) == "1"
	match name:
		"collections.unique":
			var unique: Dictionary = preload("res://addons/rendot/language/value_operations.gd").unique(args, kwargs)
			if unique.has("error"): abort(unique.error); return {"handled": true, "value": null}
			return {"handled": true, "value": unique.value}
		"platform.variant": return {"handled": true, "value": args[0] in variants}
		"OS.has_environment": return {"handled": true, "value": OS.has_environment(args[0])}
		"platform.is_target": return {"handled": true, "value": preload("res://addons/rendot/language/native_api.gd").platform_matches(str(args[0]))}
		"ui.focus_coordinates": return {"handled": true, "value": [null, null, null, null]}
		"ui.queue_event", "ui.refresh_bindings", "GetFocusRect", "ui.capture_focus", "ui.clear_capture_focus": return {"handled": true, "value": null}
		"ui.tooltip", "GetTooltip": return {"handled": true, "value": "Tooltip"}
		"SideImage", "stage.side_image": return {"handled": true, "value": null}
		"stage.has_side_image", "HasSideImage": return {"handled": true, "value": false}
		"text.transform", "text.check_tags", "text.filter_tags":
			return {"handled": true, "value": preload("res://addons/rendot/language/text_tags.gd").apply(name, args, kwargs)}
		"text.substitute":
			var scanner := preload("res://addons/rendot/language/text_substitution.gd").new()
			var rendered := scanner.substitute(args, kwargs, variables, expressions, {})
			if not scanner.error.is_empty(): abort(scanner.error)
			return {"handled": true, "value": rendered}
		"story.get_menu_args": return {"handled": true, "value": [[], {}]}
		"story.get_game_runtime": return {"handled": true, "value": 0.0}
		"story.count_dialogue_blocks", "story.count_seen_dialogue_blocks", "story.count_newly_seen_dialogue_blocks": return {"handled": true, "value": 0}
		"story.is_skipping", "story.is_seen", "story.seen_translation", "story.is_init_phase": return {"handled": true, "value": false}
		"story.get_skipping", "story.get_statement_name", "story.get_statement_info", "story.get_translation_identifier", "story.get_translation_info", "story.get_say_attributes": return {"handled": true, "value": null}
		"story.is_seen_allowed": return {"handled": true, "value": true}
		"audio.voice_can_replay": return {"handled": true, "value": false}
		"audio.voice_info": return {"handled": true, "value": preload("res://addons/rendot/runtime/dialogue_voice.gd").info()}
		"music.channel_defined", "music.get_all_mixers":
			return {"handled": true, "value": preload("res://addons/rendot/runtime/mixer_actions.gd").catalog(name, args, kwargs)}
		"audio.mixer":
			var mixers = preload("res://addons/rendot/runtime/mixer_actions.gd")
			var options := mixers.options(name, args, kwargs)
			if options.has("error"): abort(options.error); return {"handled": true, "value": null}
			return {"handled": true, "value": mixers.read(variables.get("preferences", {}), variables.get("config", {}), options)}
		"audio.character_volume":
			var voice = preload("res://addons/rendot/runtime/dialogue_voice.gd"); var sample = variables.get("persistent", {})
			if not sample is Dictionary or not voice.preferences_valid(sample): abort("Invalid character voice preference sample."); return {"handled": true, "value": null}
			return {"handled": true, "value": voice.volume(sample, voice.argument(args, kwargs, 0, "voice_tag"))}
		"FileSlotName": return {"handled": true, "value": str(args[0]) if not args.is_empty() else "1"}
		"FileTime": return {"handled": true, "value": "Oct 1, 2026, 12:00" if first_slot else kwargs.get("empty", "")}
		"FileSaveName": return {"handled": true, "value": "Sample save" if first_slot else kwargs.get("empty", "")}
		"FileCurrentScreenshot": return {"handled": true, "value": args[0] if not args.is_empty() else kwargs.get("empty")}
		"storage.slot_screenshot": return {"handled": true, "value": null}
		"FileScreenshot": return {"handled": true, "value": {"constructor": "Solid", "args": ["#394454"], "kwargs": {}} if first_slot else kwargs.get("empty")}
		"FileLoadable": return {"handled": true, "value": first_slot}
		"FileJson": return {"handled": true, "value": kwargs.get("empty", "")}
		"FileUsedSlots": return {"handled": true, "value": [1]}
		"FileCurrentPage", "FileNewest", "GamepadExists": return {"handled": true, "value": false}
		"FilePageName": return {"handled": true, "value": "1"}
		"FilePageNameInputValue": return {"handled": true, "value": {"constructor": name, "args": args, "kwargs": kwargs}}
	if name in ["FileTakeScreenshot", "Continue", "FileAction", "FileSave", "FileLoad", "FileDelete", "FilePage", "FilePageNext", "FilePagePrevious", "Help"]:
		return {"handled": true, "value": {"constructor": name, "args": args, "kwargs": {}}}
	abort("Preview needs a sample service value: " + name)
	return {"handled": true, "value": null}
