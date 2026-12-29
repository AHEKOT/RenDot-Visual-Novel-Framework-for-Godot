@tool
extends RefCounted
## Decode audio filename clauses without loading a stream or modifying its resource.
static func literal_tracks(expression: Dictionary) -> Array:
	var result := []
	for item in expression.get("elts", []) if expression.get("type") in ["List", "Tuple"] else [expression]:
		if item.get("type") == "Constant" and item.get("value") is String:
			result.append(parse(item.value))
	return result

static func parse(source: String) -> Dictionary:
	if not source.begins_with("<"): return {"file": source}
	var close := source.find(">")
	if close < 0: return {"error": "Missing > in audio specifier."}
	var result := {"file": source.substr(close + 1)}
	var clauses := source.substr(1, close - 1).replace("\t", " ").split(" ", false)
	if clauses.size() % 2 != 0: return {"error": "Audio clauses require a value."}
	for index in range(0, clauses.size(), 2):
		var key := clauses[index]
		var argument := clauses[index + 1]
		if key == "sync":
			result.sync = argument
			continue
		if key not in ["from", "to", "loop", "silence", "volume"] or not argument.is_valid_float():
			return {"error": "Invalid audio clause: " + key + " " + argument}
		var number := argument.to_float()
		if not is_finite(number) or number < 0: return {"error": "Audio clause requires a finite nonnegative value: " + key}
		if key == "silence":
			result["silence"] = true
			result["to"] = number
		else: result[key] = number
	if not result.has("silence") and result.file.is_empty(): return {"error": "Missing filename after audio specifier."}
	if result.has("to") and (result.to < result.get("from", 0.0) or result.to < result.get("loop", 0.0)):
		return {"error": "Audio end precedes its start or loop point."}
	return result

const LEVEL_CALLS := ["music.set_volume", "sound.set_volume", "music.set_pan", "sound.set_pan"]
const CHANNEL_CALLS := LEVEL_CALLS + ["music.get_state", "music.pump", "music.set_queue_empty_callback", "music.set_mixer", "music.get_playing", "sound.get_playing", "music.is_playing", "sound.is_playing", "music.get_pos", "music.get_duration", "music.get_loop", "music.get_pause", "music.set_pause", "music.seek"]
const PLAY_ARGUMENTS := {
	"music.queue": ["filenames", "channel", "loop", "clear_queue", "fadein", "tight", "relative_volume"],
	"sound.queue": ["filename", "channel", "clear_queue", "fadein", "tight", "loop", "relative_volume"],
	"music.play": ["filenames", "channel", "loop", "fadeout", "synchro_start", "fadein", "tight", "if_changed", "relative_volume"],
	"sound.play": ["filename", "channel", "fadeout", "fadein", "tight", "loop", "relative_volume", "synchro_start"]
}

static func shape_error(name: String, count: int, keys: Array) -> String:
	var parameters := ["channel"]
	if name == "music.pump": parameters = []
	if name == "music.set_mixer": parameters = ["channel", "mixer", "default"]
	if name == "music.set_queue_empty_callback": parameters = ["callback", "channel"]
	if name in PLAY_ARGUMENTS: parameters = PLAY_ARGUMENTS[name]
	if name in LEVEL_CALLS: parameters = [name.get_slice(".", 1).trim_prefix("set_"), "delay", "channel"]
	if name == "music.seek": parameters.push_front("position")
	if name == "music.set_pause": parameters.push_front("value")
	if count > parameters.size(): return "Too many positional arguments for " + name
	var supplied := parameters.slice(0, count)
	for key in keys:
		if key not in parameters or key in supplied: return "Unknown or duplicate argument for " + name + ": " + str(key)
		supplied.append(key)
	if name == "music.set_mixer" and "mixer" not in supplied: return "Missing mixer for " + name
	if name.ends_with(".set_pan") and "delay" not in supplied: return "Missing delay for " + name
	if parameters.size() > 1 and parameters[0] not in supplied: return "Missing " + parameters[0] + " for " + name
	return ""

static func channel_index(name: String) -> int:
	if name in LEVEL_CALLS: return 2
	return 1 if name in ["music.seek", "music.set_pause", "music.set_queue_empty_callback"] or name in PLAY_ARGUMENTS else 0

static func value_error(name: String, args: Array, kwargs: Dictionary) -> String:
	var error := shape_error(name, args.size(), kwargs.keys())
	if not error.is_empty(): return error
	var index := channel_index(name)
	var channel = args[index] if args.size() > index else kwargs.get("channel", name.get_slice(".", 0))
	if not channel is String or channel.is_empty(): return "Audio channel requires a name."
	if name == "music.set_mixer":
		var mixer = args[1] if args.size() > 1 else kwargs.mixer
		if not mixer is String or mixer.is_empty(): return "Audio mixer requires a name."
		if not (args[2] if args.size() > 2 else kwargs.get("default", false)) is bool: return "Mixer default requires a Boolean."
	if name == "music.set_queue_empty_callback":
		var callback = args[0] if not args.is_empty() else kwargs.callback
		if callback != null and (not callback is String or callback.is_empty()): return "Use a registered Story Method name or None."
	if name in LEVEL_CALLS:
		var key := name.get_slice(".", 1).trim_prefix("set_")
		var value = args[0] if not args.is_empty() else kwargs[key]
		var delay = args[1] if args.size() > 1 else kwargs.get("delay", 0.0)
		if not valid_level(key, value): return "Invalid channel " + key
		if not valid_delay(delay): return "Invalid audio transition duration."
	if name in PLAY_ARGUMENTS:
		var tight: int = PLAY_ARGUMENTS[name].find("tight")
		if (args[tight] if args.size() > tight else kwargs.get("tight")) not in [null, false]: return "Tight audio queueing requires native adaptation."
	if name == "music.seek":
		var position = args[0] if not args.is_empty() else kwargs.position
		if not (position is int or position is float) or not is_finite(float(position)): return "Seek requires a finite position."
	if name == "music.set_pause" and not (args[0] if not args.is_empty() else kwargs.value) is bool: return "Audio pause requires a Boolean."
	return ""

static func valid_level(key: String, value) -> bool:
	return (value is float or value is int) and is_finite(value) and value <= 1 and value >= (-1 if key == "pan" else 0)

static func valid_delay(value) -> bool:
	return (value is float or value is int) and is_finite(value) and value >= 0

static func valid_levels(channels) -> bool:
	if not channels is Dictionary: return false
	for channel in channels:
		if not channel is String or channel.is_empty() or not channels[channel] is Dictionary: return false
		for key in channels[channel]:
			var level = channels[channel][key]
			if key not in ["volume", "pan"] or not level is Dictionary: return false
			if not valid_level(key, level.get("value")) or not valid_level(key, level.get("target")) or not valid_delay(level.get("remaining")): return false
	return true
