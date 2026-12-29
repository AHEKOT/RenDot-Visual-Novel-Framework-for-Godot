@tool
extends RefCounted
## Music-room definitions live in ordinary story state. Actions resolve the
## current instance by name, including after loading or rolling back.
const Clip = preload("res://addons/rendot/runtime/audio_clip.gd")
const SEEN := "_rendot_seen_audio"
const ACTION := "NativeMusicRoom"
const OPTIONS := ["channel", "fadeout", "fadein", "loop", "single_track", "shuffle", "stop_action"]
const METHODS := ["add", "is_unlocked", "Play", "Stop", "TogglePlay", "TogglePause", "Next", "Previous", "RandomPlay",
	"SetLoop", "ToggleLoop", "SetSingleTrack", "ToggleSingleTrack", "SetShuffle", "ToggleShuffle"]
const FLAGS := {"Loop": "loop", "SingleTrack": "single_track", "Shuffle": "shuffle"}

static func shape_error(method: String, count: int, keys: Array) -> String:
	var fields := []
	var required := 0
	match method:
		"MusicRoom": fields = OPTIONS
		"add":
			fields = ["filename", "always_unlocked", "action"]
			required = 1
		"Play", "is_unlocked":
			fields = ["filename"]
			required = 1 if method == "is_unlocked" else 0
		"SetLoop", "SetSingleTrack", "SetShuffle":
			fields = ["value"]
			required = 1
	var supplied := fields.slice(0, count)
	for key in keys:
		if key not in fields or key in supplied: return "Unexpected or duplicate music room argument: " + str(key)
		supplied.append(key)
	if count > fields.size() or required > 0 and not supplied.has(fields[0]): return "Invalid arguments for music room " + method + "."
	return ""

static func create(args: Array, kwargs: Dictionary, evaluator) -> Variant:
	var room := {"constructor": "MusicRoom", "channel": "music", "fadeout": 0.0, "fadein": 0.0, "loop": true,
		"single_track": false, "shuffle": false, "stop_action": null, "playlist": [], "always_unlocked": {},
		"actions": {}, "shuffled": []}
	for index in args.size(): room[OPTIONS[index]] = args[index]
	room.merge(kwargs, true)
	if not room.channel is String or room.channel.is_empty(): return evaluator.fail("A music room needs a channel name.")
	for key in ["fadein", "fadeout"]:
		if not evaluator.numeric(room[key]) or room[key] < 0: return evaluator.fail("A music room fade needs a nonnegative duration.")
	for key in FLAGS.values():
		if not room[key] is bool: return evaluator.fail("Music room " + key + " must be a Boolean.")
	if not preload("res://addons/rendot/language/native_api.gd").state_value_valid(room.stop_action, 0, room):
		return evaluator.fail("A music room stop action must be serializable.")
	if room.single_track: room.shuffle = false
	return room

static func unlocked(room: Dictionary, filename: String, vm) -> bool:
	return room.always_unlocked.has(filename) or vm.persistent.get(SEEN, {}).has(filename)

static func invoke(name: String, method: String, args: Array, kwargs: Dictionary, vm) -> Variant:
	var problem := shape_error(method, args.size(), kwargs.keys())
	if not problem.is_empty(): return vm.expressions.fail(problem)
	var room: Dictionary = vm.variables[name]
	var value = args[0] if not args.is_empty() else kwargs.get("value" if method.begins_with("Set") else "filename")
	if method in ["add", "is_unlocked", "Play"] and not (method == "Play" and value == null):
		if not value is String or value.is_empty(): return vm.expressions.fail("A music room track requires a filename.")
		if method == "is_unlocked": return unlocked(room, value, vm)
		if method == "add":
			var always = args[1] if args.size() > 1 else kwargs.get("always_unlocked", false)
			var action = args[2] if args.size() > 2 else kwargs.get("action")
			if not always is bool or Clip.parse(value).has("error"): return vm.expressions.fail("Invalid music room track.")
			if action != null and not preload("res://addons/rendot/language/native_api.gd").state_value_valid(action, 0, room):
				return vm.expressions.fail("A music room action must be serializable.")
			room.playlist.append(value)
			if always: room.always_unlocked[value] = true
			if action != null: room.actions[value] = action
			room.shuffled.clear()
			return null
		if value not in room.playlist: return vm.expressions.fail("Unregistered music room track: " + value)
	if method.begins_with("Set") and not value is bool: return vm.expressions.fail("Music room settings require a Boolean.")
	return {"constructor": ACTION, "args": [name, method, value], "kwargs": {}}

static func active(spec: Dictionary) -> String:
	return "" if spec.get("stopped", false) or spec.get("completed", false) else spec.get("asset", "")

static func flag(method: String) -> String:
	return FLAGS.get(method.trim_prefix("Set").trim_prefix("Toggle"), "")

static func sensitive(vm, args: Array) -> bool:
	if args.size() != 3: return false
	var room = vm.variables.get(args[0])
	if not room is Dictionary or room.get("constructor") != "MusicRoom": return false
	if args[1] == "Play" and args[2] != null: return unlocked(room, args[2], vm)
	if args[1] == "TogglePause": return not active(vm.audio.get(room.channel, {})).is_empty()
	return true

static func selected(vm, args: Array) -> bool:
	if args.size() != 3: return false
	var room = vm.variables.get(args[0])
	if not room is Dictionary or room.get("constructor") != "MusicRoom": return false
	var spec: Dictionary = vm.audio.get(room.channel, {})
	var current := active(spec)
	match args[1]:
		"Play": return current == args[2]
		"Stop": return current.is_empty()
		"TogglePlay": return not current.is_empty()
		"TogglePause": return spec.get("paused", false)
	var field := flag(args[1])
	return not field.is_empty() and room[field] == (true if args[2] == null else args[2])

static func playlist(room: Dictionary, vm, first = null) -> Array:
	var tracks: Array = room.playlist
	if room.shuffle:
		if room.shuffled.is_empty() or first != null and room.shuffled.front() != first:
			room.shuffled = tracks.duplicate()
			vm.story_random.invoke("shuffle", [room.shuffled], {})
			if first in room.shuffled:
				room.shuffled.erase(first)
				room.shuffled.push_front(first)
		tracks = room.shuffled
	return tracks.filter(func(filename): return unlocked(room, filename, vm))

static func perform(player, args: Array, screen: String) -> bool:
	var vm = player.vm
	if not sensitive(vm, args): return false
	var room: Dictionary = vm.variables[args[0]]
	var method: String = args[1]
	var spec: Dictionary = vm.audio.get(room.channel, {})
	var current := active(spec)
	var field := flag(method)
	var first = args[2] if method == "Play" else null
	if method == "TogglePause" or first == current and spec.get("paused", false):
		spec.paused = not spec.get("paused", false)
		player.sync_audio()
		return true
	if method == "Stop" or method == "TogglePlay" and not current.is_empty():
		vm.command_audio("stop", room.channel, null, {"fadeout": room.fadeout})
	else:
		if not field.is_empty():
			room[field] = not room[field] if method.begins_with("Toggle") else args[2]
			if field != "loop" and (room[field] or method.begins_with("Toggle")):
				room["shuffle" if field == "single_track" else "single_track"] = false
			if not room.shuffle: room.shuffled.clear()
			if current.is_empty(): return true
		if method in ["TogglePlay", "RandomPlay"]: room.shuffled.clear()
		var tracks := playlist(room, vm, first)
		if tracks.is_empty(): return true
		if method == "RandomPlay":
			first = vm.story_random.invoke("choice", [tracks], {})
			tracks = playlist(room, vm, first)
		var index := maxi(0, tracks.find(first if first != null else current))
		if method == "Next" and not current.is_empty(): index = (index + 1) % tracks.size()
		elif method == "Previous": index = posmod(index - 1, tracks.size())
		if room.single_track: tracks = [tracks[index]]
		elif room.loop: tracks = tracks.slice(index) + tracks.slice(0, index)
		else: tracks = tracks.slice(index)
		var options := {"loop": room.loop, "fadein": room.fadein, "fadeout": room.fadeout, "if_changed": not field.is_empty()}
		if not vm.command_audio("play", room.channel, tracks, options): return false
	var next: Dictionary = vm.audio[room.channel]
	next["music_room"] = args[0]
	next["music_screen"] = screen
	next["music_track"] = current
	player.sync_audio()
	playback_changed(player, room.channel)
	return true

static func playback_changed(player, channel: String) -> void:
	var spec: Dictionary = player.vm.audio.get(channel, {})
	if not spec.has("music_room"): return
	var room = player.vm.variables.get(spec.music_room)
	if not room is Dictionary or room.get("constructor") != "MusicRoom": return
	var filename := active(spec)
	if filename == spec.music_track: return
	spec.music_track = filename
	var action = room.stop_action if filename.is_empty() else room.actions.get(filename)
	if action != null: player.screen_action(action, spec.music_screen)
