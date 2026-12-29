@tool
extends RefCounted
## Source mixer controls share the native player's linear gains.
const KINDS := ["SetMixer", "SetMute", "ToggleMute", "PauseAudio", "MixerValue", "AudioPositionValue"]
const DEFAULT_CHANNELS := {"music":"music", "sound":"sound", "voice":"voice", "movie":"music", "audio":"sound"}
const FIELDS := {
	"music.channel_defined": ["channel"], "music.get_all_mixers": [],
	"audio.mixer": ["mixer", "db"], "SetMixer": ["mixer", "volume"],
	"SetMute": ["mixer", "mute"], "ToggleMute": ["mixer"],
	"PauseAudio": ["channel", "value"], "MixerValue": ["mixer", "step", "force_step"],
	"AudioPositionValue": ["channel", "update_interval", "adjustable"],
}

static func shape_error(kind: String, count: int, keys: Array) -> String:
	var fields: Array = FIELDS[kind]
	var required := 2 if kind in ["SetMixer", "SetMute"] else 0 if kind in ["AudioPositionValue", "music.get_all_mixers"] else 1
	var seen := {}
	if count > fields.size(): return kind + " has too many arguments."
	for key in keys:
		if seen.has(key) or fields.find(key) < count: return kind + " has an unknown or repeated argument " + str(key) + "."
		seen[key] = true
	for i in required:
		if count <= i and not seen.has(fields[i]): return kind + " requires " + fields[i] + "."
	return ""

static func positive(value) -> bool:
	return (value is int or value is float) and is_finite(value) and value > 0

static func options(kind: String, args: Array, kwargs: Dictionary) -> Dictionary:
	var issue := shape_error(kind, args.size(), kwargs.keys())
	if not issue.is_empty(): return {"error": issue}
	var values := kwargs.duplicate()
	for i in args.size(): values[FIELDS[kind][i]] = args[i]
	if values.has("mixer"):
		var names = values.mixer if kind in ["SetMute", "ToggleMute"] and values.mixer is Array else [values.mixer]
		for id in names:
			if not id is String or id.is_empty(): return {"error": kind + " requires a mixer name."}
	if values.has("channel") and (not values.channel is String or values.channel.is_empty()): return {"error": kind + " requires a channel name."}
	for field in ["mute", "force_step", "adjustable", "db"]:
		if values.has(field) and not values[field] is bool: return {"error": kind + " requires a Boolean " + field + "."}
	if kind == "SetMixer" and (not (values.volume is float or values.volume is int) or not is_finite(values.volume) or values.volume < 0 or values.volume > 1):
		return {"error": "SetMixer volume must be between 0 and 1."}
	if kind == "PauseAudio" and not values.get("value", true) is bool and values.value != "toggle":
		return {"error": "PauseAudio requires a Boolean or toggle."}
	if values.get("step") != null and not positive(values.step): return {"error": "MixerValue requires a positive step."}
	if not positive(values.get("update_interval", 0.1)): return {"error": "AudioPositionValue requires a positive update interval."}
	return values

static func catalog(kind: String, args: Array, kwargs: Dictionary, channels: Dictionary = DEFAULT_CHANNELS):
	if kind == "music.channel_defined":
		var channel: String = args[0] if not args.is_empty() else kwargs.channel
		return channel == "audio" or channels.has(channel)
	var ids := {}
	for id in channels.values():
		ids["sfx" if id == "sound" else id] = true
	ids.get_or_add("sfx", true)
	return ids.keys()

static func category(id: String) -> String:
	return "sound" if id == "sfx" else id

static func mute_key(id: String) -> String:
	return "mute" if id == "main" else category(id) + "_mute"

static func gain(prefs: Dictionary, config: Dictionary, id: String) -> float:
	if not config.get("preserve_volume_when_muted", true) and prefs.get(mute_key(id), false): return 0.0
	return prefs.get(category(id) + "_volume", 1.0 if id in ["main", "music", "sound", "sfx", "voice"] else 0.0)

static func read(prefs: Dictionary, config: Dictionary, options: Dictionary) -> float:
	var volume := gain(prefs, config, options.mixer)
	var span := float(config.get("volume_db_range", 40.0))
	var db := linear_to_db(volume) if volume > 0 else -span
	return db if options.get("db", false) else 1.0 + db / span

static func set_gain(prefs: Dictionary, config: Dictionary, id: String, volume: float) -> void:
	prefs[category(id) + "_volume"] = volume
	if volume > 0 and not config.get("preserve_volume_when_muted", true): prefs[mute_key(id)] = false

static func muted(prefs: Dictionary, ids, expected := true) -> bool:
	for id in (ids if ids is Array else [ids]):
		if prefs.get(mute_key(id), false) != expected: return false
	return true

static func set_mute(prefs: Dictionary, config: Dictionary, ids, enabled: bool) -> void:
	for id in (ids if ids is Array else [ids]):
		prefs[mute_key(id)] = enabled
		if not enabled and not config.get("preserve_volume_when_muted", true) and gain(prefs, config, id) == 0:
			set_gain(prefs, config, id, 1.0)
