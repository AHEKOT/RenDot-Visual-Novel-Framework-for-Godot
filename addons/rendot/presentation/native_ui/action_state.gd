extends RefCounted
## Native action availability and selection, shared by generated controls.
const State = preload("res://addons/rendot/runtime/state_actions.gd")
static func selected(action, player, state: Dictionary = {}) -> bool:
	if action is Array:
		for item in action:
			if item is Dictionary and item.get("constructor") == "SelectedIf": return selected(item, player, state)
		return action.any(func(item): return selected(item, player, state))
	if not action is Dictionary: return false
	var args: Array = action.get("args", [])
	if action.get("constructor") == "Skip":
		var fast = action.get("kwargs", {}).get("fast", args[0] if not args.is_empty() else false)
		return player != null and player.skipping and (player.skip_mode == "fast") == fast
	if action.get("constructor") == "Confirm": return args.size() >= 2 and selected(args[1], player, state)
	if action.get("constructor") == "InvertSelected": return not selected(args[0], player, state)
	if action.get("constructor") in ["ShowTransient", "ToggleScreen"]: return player != null and not args.is_empty() and player.vm.screens.has(str(args[0]))
	if action.get("constructor") == "NativeGalleryNavigation":
		return player != null and is_instance_valid(player.gallery_overlay) and args[0] == "ToggleSlideshow" and player.gallery_overlay.slideshow
	if action.get("constructor") == "NativeMusicRoom": return player != null and preload("res://addons/rendot/runtime/music_room.gd").selected(player.vm, args)
	if action.get("constructor") == "ChangeResourcePathTranslation":
		var kwargs: Dictionary = action.get("kwargs", {})
		var path = args[0] if not args.is_empty() else kwargs.get("path")
		var destination = args[1] if args.size() > 1 else kwargs.get("translation")
		return player != null and player.prefs.get("resource_path_translations", {}).get(path) == destination
	if action.get("constructor") == "Language": return player != null and player.prefs.language == ("" if args[0] == null else str(args[0]))
	if action.get("constructor") == "SelectedIf": return not args.is_empty() and bool(args[0])
	if action.get("constructor") == "If": return selected(args[1] if bool(args[0]) else args[2] if args.size() > 2 else null, player, state) if args.size() >= 2 else false
	if player != null and action.get("constructor") in preload("res://addons/rendot/runtime/dialogue_voice.gd").ACTIONS:
		var voice = preload("res://addons/rendot/runtime/dialogue_voice.gd")
		if action.constructor == "PlayCharacterVoice":
			var spec: Dictionary = player.vm.audio.get(player.vm.dialogue_voice_channel, {})
			return voice.argument(args, action.get("kwargs", {}), 2, "selected", false) and not spec.get("stopped", false) and not spec.get("completed", false) and spec.get("asset") == voice.argument(args, action.get("kwargs", {}), 1, "sample")
		return voice.selected(action, player.vm.persistent)
	if player != null and action.get("constructor") in State.KINDS: return State.selected(action, player.vm.variables, State.view_locals(action, state))
	return player.source_preferences.selected(action) if player != null else false

static func sensitive(action, player, state: Dictionary = {}, host = null) -> bool:
	if action is Array:
		for item in action:
			if item is Dictionary and item.get("constructor") == "SensitiveIf": return sensitive(item, player, state, host)
		return action.all(func(item): return sensitive(item, player, state, host))
	if not action is Dictionary: return true
	var kind: String = action.get("constructor", "")
	var args: Array = action.get("args", [])
	if kind == "Confirm": return args.size() >= 2 and args[1] != null and sensitive(args[1], player, state, host)
	if kind == "InvertSelected": return sensitive(args[0], player, state, host)
	if kind == "SensitiveIf": return not args.is_empty() and bool(args[0])
	if kind == "If": return sensitive(args[1] if bool(args[0]) else args[2] if args.size() > 2 else null, player, state, host) if args.size() >= 2 else false
	if player == null: return true
	if kind == "Scroll": return preload("res://addons/rendot/presentation/native_ui/scroll.gd").sensitive(action, host)
	if kind == "MainMenu": return not player.main_menu
	if kind == "Skip": return player.skip_sensitive()
	if kind in State.KINDS: return State.sensitive(action, player.vm.variables, State.view_locals(action, state))
	if kind == "RenDotChoose":
		if player.vm.has_method("choice_enabled"): return args.size() == 1 and args[0] is int and player.vm.choice_enabled(args[0])
		var wait: Dictionary = player.vm.waiting
		return wait.get("op") == "menu" and args.size() == 1 and args[0] is int and args[0] >= 0 and args[0] < wait.get("choices", []).size() and wait.choices[args[0]].get("selectable", true)
	if kind == "NativeGalleryNavigation": return player != null and is_instance_valid(player.gallery_overlay)
	if kind == "NativeGalleryAction": return action.get("available", false)
	if kind == "NativeMusicRoom": return preload("res://addons/rendot/runtime/music_room.gd").sensitive(player.vm, args)
	if kind == "RollForward": return player.vm.contexts.is_empty() and not player.vm.future.is_empty()
	if kind == "RollbackToIdentifier": return args.size() == 1 and player.vm.identifier_checkpoints(args[0]) != null
	if kind == "RestartStatement": return not player.main_menu
	if kind == "Rollback" and player.vm.has_method("request_rollback"):
		var requests = preload("res://addons/rendot/runtime/rollback_request.gd")
		var request: Dictionary = requests.options(kind, args, action.get("kwargs", {}))
		return not request.has("error") and not player.main_menu and (requests.destination(player.vm, request, false) >= 0 or request.defer and not player.vm.contexts.is_empty())
	if kind == "Rollback": return player.vm.can_rollback() if player.vm.has_method("can_rollback") else player.vm.variables.get("config", {}).get("rollback_enabled", true)
	if kind == "VoiceReplay": return not player.vm.last_voice.is_empty()
	if kind == "Language": return player.language_available("" if args[0] == null else str(args[0]))
	if kind == "QuickSave": return player.automatic_slot_count("quick") > 0 and player.can_save_story()
	if kind == "QuickLoad": return player.automatic_slot_count("quick") > 0 and not player.replay.active() and not player.request_slot_info("quick-1").is_empty()
	if kind in player.optional_services.CALLS: return player.optional_services.available(kind, player.vm.extensions)
	if kind in ["Replay", "EndReplay"]: return player.replay.sensitive(action)
	if kind in player.file_actions.CALLS: return player.file_actions.sensitive(action)
	return true
