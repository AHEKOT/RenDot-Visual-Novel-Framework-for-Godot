extends RefCounted
## Sequence actions without using the redraw flag as a success indicator.
const Voice = preload("res://addons/rendot/runtime/dialogue_voice.gd")
const State = preload("res://addons/rendot/runtime/state_actions.gd")

static func dispatch(player, action, name: String) -> bool:
	if action == null: return false
	if not player.pending_context.is_empty():
		# The child shares story variables, including collection targets of later actions.
		player.pending_context.after.append(action.duplicate() if action is Dictionary or action is Array else action)
		return false
	if action is Array:
		var changed := false
		var before: int = player.vm.failure_revision
		var depth: int = player.vm.replay_stack.size()
		for index in action.size():
			changed = player.perform_screen_action(action[index], name) or changed
			if player.vm.failure_revision != before: return false
			if player.vm.replay_stack.size() < depth: return false
			if player.vm.replay_stack.size() > depth:
				# A replay suspends the caller's remaining actions, including enclosing lists.
				var request: Dictionary = player.vm.replay_stack[depth].request
				if index + 1 < action.size():
					request.merge({"screen": name, "forward": false, "after": []})
					request.after.append_array(action.slice(index + 1).duplicate(true))
				return false
		return changed
	if not action is Dictionary or not action.has("constructor"):
		player.vm.abort("Invalid screen action.")
		return false
	if action.constructor in Voice.ACTIONS: return perform_voice_action(player, action)
	if action.constructor in State.KINDS: return perform_state_action(player, action, name)
	if action.constructor in player.file_actions.CALLS and player.file_actions.perform(action): return false
	return player.perform_screen_command(action, name)

static func perform_state_action(player, action: Dictionary, name: String) -> bool:
	var vm = player.vm
	var state: Dictionary = vm.screens.get(name, player.system_screens.states.get(name, vm.interaction_state.get("overlay_screens", {}).get(name, {})))
	var locals := State.view_locals(action, state)
	var error := State.perform(action, vm.variables, locals, vm.assignment_error)
	if not error.is_empty():
		vm.abort(error)
		return false
	if player.main_menu and action.constructor in ["SetVariable", "ToggleVariable", "IncrementVariable", "CycleVariable"]:
		var root := str(action.args[0] if not action.args.is_empty() else action.kwargs.name).trim_prefix("store.").get_slice(".", 0)
		if root != "persistent": vm.start_variables[root] = vm.variables[root]
	return true

static func perform_voice_action(player, action: Dictionary) -> bool:
	var args: Array = action.args
	var vm = player.vm
	var problem: String = Voice.value_error(action.constructor, args, action.kwargs)
	if not problem.is_empty(): vm.abort(problem); return false
	var tag = Voice.argument(args, action.kwargs, 0, "voice_tag")
	match action.constructor:
		"VoiceReplay": vm.replay_voice(); player.sync_audio()
		"SetVoiceMute", "ToggleVoiceMute":
			var mute = Voice.argument(args, action.kwargs, 1, "mute") if action.constructor == "SetVoiceMute" else not Voice.muted(vm.persistent, tag)
			player.set_character_voice_preference(tag, mute, true)
		"SetCharacterVolume":
			var volume = Voice.argument(args, action.kwargs, 1, "volume")
			if volume == null: vm.abort("Character volume action requires a value; use its value binding on a native Range."); return false
			player.set_character_voice_preference(tag, volume)
		"PlayCharacterVoice":
			if not Voice.muted(vm.persistent, tag) and vm.command_audio("play", vm.dialogue_voice_channel, Voice.argument(args, action.kwargs, 1, "sample"), {"loop": false, "sample": true}):
				vm.audio[vm.dialogue_voice_channel].erase("pending_dialogue")
				vm.audio[vm.dialogue_voice_channel]["voice_tag"] = tag
				player.sync_audio()
	return true
