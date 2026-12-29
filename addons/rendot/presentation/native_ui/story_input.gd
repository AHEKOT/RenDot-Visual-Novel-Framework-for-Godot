@tool
extends RefCounted
## Named actions stay local to the player, including when several stories share a Viewport.
const ScreenKey = preload("res://addons/rendot/presentation/native_ui/screen_key.gd")
const SERVICES := ["QueueEvent", "ui.queue_event", "ui.refresh_bindings"]
var queue: Array[InputEventAction] = []
var generation := 0
var queued_skip := false
var held_keys := {}

static func shape_error(kind: String, count: int, keywords: Array) -> String:
	if kind == "ui.refresh_bindings":
		return "" if count == 0 and keywords.is_empty() else "Refreshing key bindings takes no arguments."
	var first := "event" if kind == "QueueEvent" else "name"
	if count > 2 or (count > 0) == (first in keywords) or count == 2 and "up" in keywords:
		return "Supply an event name and an optional release flag."
	var seen := {}
	for key in keywords:
		if seen.has(key): return "Duplicate event option: " + str(key)
		seen[key] = true
		if key != first and key != "up" and (kind == "QueueEvent" or key in ["eventnames", "name"]):
			return "Unsupported event option: " + str(key)
	return ""

static func value_error(kind: String, args: Array, kwargs: Dictionary) -> String:
	var issue := shape_error(kind, args.size(), kwargs.keys())
	if not issue.is_empty() or kind == "ui.refresh_bindings": return issue
	var names = args[0] if not args.is_empty() else kwargs.get("event" if kind == "QueueEvent" else "name")
	if names == null or not ScreenKey.valid(names) or names is Array and names.is_empty():
		return "Queue a nonempty event name or list of event names."
	if not (args[1] if args.size() == 2 else kwargs.get("up", false)) is bool: return "The release flag must be a Boolean."
	return ""

func enqueue(kind: String, args: Array, kwargs: Dictionary) -> void:
	var first := "event" if kind == "QueueEvent" else "name"
	var names = args[0] if not args.is_empty() else kwargs[first]
	var event := InputEventAction.new()
	event.pressed = not (args[1] if args.size() == 2 else kwargs.get("up", false))
	event.set_meta("rendot_event_names", names.duplicate() if names is Array else [names])
	var data := kwargs.duplicate(true)
	data.erase(first)
	data.erase("up")
	if not data.is_empty(): event.set_meta("rendot_event_data", data)
	for name in event.get_meta("rendot_event_names"):
		if ScreenKey.ACTIONS.has(name):
			event.action = ScreenKey.ACTIONS[name]
			break
	queue.append(event)

func release_keys() -> void:
	held_keys.clear()

func reset() -> void:
	generation += 1
	queue.clear()
	queued_skip = false
	held_keys.clear()

func deliver(player) -> void:
	# Handlers can post another event or start a new game. Respect both boundaries.
	var serial := generation
	var batch := queue
	queue = []
	for event in batch:
		if serial != generation or not player.is_inside_tree() or player.is_queued_for_deletion() or not player.is_visible_in_tree(): break
		var names: Array = event.get_meta("rendot_event_names")
		if "skip" in names: queued_skip = event.pressed
		if not event.pressed: continue
		if player.route_screen_key(event, event): continue
		if player.modal.visible or player.confirmation.active() or is_instance_valid(player.input_panel) and player.input_panel.visible: continue
		if not event.action.is_empty():
			if event.action != "vn_hold_skip": player._unhandled_input(event)
		else: handle_command(player, names)

static func handle_command(player, names: Array) -> bool:
	for name in names:
		match name:
			"toggle_afm": player.dispatch("Auto")
			"stop_skipping": player.presentation_call("story.stop_skipping", [], {})
			"quit": player.request_quit()
			"help": player.dispatch("Help")
			_: continue
		return true
	return false

static func matches_default(name: String, keys) -> bool:
	if name == "dismiss": return keys is Array and keys == ["vn_advance", "vn_advance_text"]
	return keys is Array and keys == [ScreenKey.ACTIONS[name]]

static func map_action(event: InputEvent, bindings: Dictionary) -> InputEvent:
	if bindings.is_empty() or not (event is InputEventKey or event is InputEventMouseButton): return event
	var replaced := false
	for name in ScreenKey.ACTIONS:
		if not bindings.has(name) or matches_default(name, bindings[name]): continue
		var action: String = ScreenKey.ACTIONS[name]
		if ScreenKey.matches(event, name, bindings):
			var mapped := InputEventAction.new()
			mapped.action = action
			mapped.pressed = true
			return mapped
		if event.is_action(action) or name == "dismiss" and event.is_action("vn_advance_text"): replaced = true
	return null if replaced else event

static func command(player, event: InputEvent, bindings: Dictionary) -> bool:
	if bindings.is_empty() or not (event is InputEventKey or event is InputEventMouseButton): return false
	for name in ["toggle_afm", "stop_skipping", "quit", "help"]:
		if bindings.has(name) and ScreenKey.matches(event, name, bindings):
			return handle_command(player, [name])
	return false

func track_skip(event: InputEvent, bindings: Dictionary) -> void:
	if not (event is InputEventKey or event is InputEventMouseButton): return
	if held_keys.is_empty() and (not bindings.has("skip") or matches_default("skip", bindings.skip)): return
	var id := "k:" + str(event.keycode) if event is InputEventKey else "m:" + str(event.button_index)
	if not event.pressed: held_keys.erase(id)
	elif bindings.has("skip") and not matches_default("skip", bindings.skip) and ScreenKey.matches(event, "skip", bindings):
		held_keys[id] = true

func skip_down(bindings: Dictionary) -> bool:
	if queued_skip: return true
	if bindings.has("skip") and not matches_default("skip", bindings.skip): return not held_keys.is_empty()
	return Input.is_action_pressed("vn_hold_skip")
