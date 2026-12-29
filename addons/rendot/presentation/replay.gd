extends RefCounted
## Screen actions and script calls share the same runner-owned replay stack.
const Scope = preload("res://addons/rendot/runtime/replay_scope.gd")
var player

func active() -> bool:
	return player != null and player.vm != null and not player.vm.replay_stack.is_empty()

func sensitive(action: Dictionary) -> bool:
	if action.constructor == "EndReplay": return active()
	var options := Scope.arguments("Replay", action.args, action.kwargs)
	if options.has("error") or player.vm.label_address(options.label) < 0: return false
	if options.get("locked") != null: return not options.locked
	var destination: String = player.vm.label_overrides.get(options.label, options.label)
	return player.vm.persistent.get("_rendot_seen_labels", {}).has(destination)

func begin(action: Dictionary) -> void:
	var options := Scope.arguments(action.constructor, action.args, action.kwargs)
	if options.has("error"): player.vm.abort(options.error); return
	var from_button: bool = action.constructor == "Replay"
	if from_button and not sensitive(action): return
	var problem: String = player.vm.open_replay(options.label, options.get("scope", {}), {"replay": true, "transition": from_button})
	if not problem.is_empty():
		player.notice(problem)
		return
	if from_button: player.begin_menu_transition("enter_replay_transition")
	player.vm.pump()

func finish(confirm := true) -> void:
	if not active(): return
	if confirm:
		player.confirm("End the replay?", func(): finish(false))
		return
	player.vm.close_replay()
