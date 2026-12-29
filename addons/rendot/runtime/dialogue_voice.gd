@tool
extends RefCounted
## Pure voice metadata, preference and argument rules; playback stays in the mixer.
const ACTIONS := ["VoiceReplay", "SetVoiceMute", "ToggleVoiceMute", "SetCharacterVolume", "PlayCharacterVoice"]
const SERVICES := ["audio.voice", "audio.voice_sustain", "audio.voice_replay", "audio.voice_can_replay", "audio.voice_info", "audio.character_volume"]
const SOURCE_FUNCTIONS := ["voice", "voice_sustain", "voice_replay", "voice_can_replay", "get_voice_info", "_get_voice_info", "GetCharacterVolume"]
static func info() -> Dictionary:
	return {"filename": null, "auto_filename": null, "tag": null, "sustain": false}
static func tag_valid(value) -> bool: return value == null or value is String
static func time_valid(value) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and value >= 0
static func volume_valid(value) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and value >= 0 and value <= 1
static func info_valid(value) -> bool:
	return value is Dictionary and value.size() == 4 and value.has("filename") and value.has("auto_filename") and value.has("tag") and tag_valid(value.filename) and tag_valid(value.auto_filename) and tag_valid(value.tag) and value.get("sustain") is bool
static func preferences_valid(persistent: Dictionary) -> bool:
	var muted = persistent.get("_voice_mute", []); var volumes = persistent.get("_character_volume", {})
	if not muted is Array or muted.size() > 10000 or not muted.all(func(tag): return tag is String) or not volumes is Dictionary or volumes.size() > 10000: return false
	for tag in volumes:
		if not (tag is String or tag is StringName) or not volume_valid(volumes[tag]): return false
	return true
static func muted(persistent: Dictionary, tag) -> bool:
	var tags = persistent.get("_voice_mute", [])
	return tag != null and tags is Array and tag in tags
static func volume(persistent: Dictionary, tag) -> float:
	var values = persistent.get("_character_volume", {})
	if not values is Dictionary: return 0.0
	var amount = values.get(tag, 1.0) if tag != null else 1.0
	return float(amount) if volume_valid(amount) else 0.0
static func gain(persistent: Dictionary, tag) -> float:
	if not persistent.get("_voice_mute", []) is Array: return 0.0
	return 0.0 if muted(persistent, tag) else volume(persistent, tag)
static func shape_error(name: String, count: int, keys: Array) -> String:
	if name in ["audio.voice_sustain", "audio.voice_replay", "audio.voice_can_replay", "audio.voice_info", "VoiceReplay"]:
		return name + " takes no arguments." if count != 0 or not keys.is_empty() else ""
	var fields: Array = {"audio.voice": ["filename", "tag"], "audio.character_volume": ["voice_tag"], "SetVoiceMute": ["voice_tag", "mute"], "ToggleVoiceMute": ["voice_tag", "invert"], "SetCharacterVolume": ["voice_tag", "volume"], "PlayCharacterVoice": ["voice_tag", "sample", "selected"]}.get(name, [])
	var required := 2 if name in ["SetVoiceMute", "PlayCharacterVoice"] else 1
	if fields.is_empty(): return ""
	if count > fields.size() or keys.any(func(key): return key not in fields): return "Invalid arguments for " + name + "."
	for key in keys:
		if fields.find(key) < count: return name + " argument was supplied twice: " + key
	for index in required:
		if index >= count and fields[index] not in keys: return name + " requires " + fields[index] + "."
	return ""
static func argument(args: Array, kwargs: Dictionary, index: int, field: String, fallback = null):
	return args[index] if args.size() > index else kwargs.get(field, fallback)
static func value_error(name: String, args: Array, kwargs: Dictionary) -> String:
	var issue := shape_error(name, args.size(), kwargs.keys())
	if not issue.is_empty(): return issue
	if name == "audio.voice":
		if not argument(args, kwargs, 0, "filename") is String or not tag_valid(argument(args, kwargs, 1, "tag")): return "Voice requires a filename string and optional string tag."
	elif name == "audio.character_volume":
		if not argument(args, kwargs, 0, "voice_tag") is String: return "Character volume requires a string voice tag."
	elif name in ACTIONS and name != "VoiceReplay":
		if not argument(args, kwargs, 0, "voice_tag") is String: return name + " requires a string voice tag."
		match name:
			"SetVoiceMute", "ToggleVoiceMute":
				if not argument(args, kwargs, 1, "mute" if name == "SetVoiceMute" else "invert", false) is bool: return name + " requires a boolean."
			"SetCharacterVolume":
				var amount = argument(args, kwargs, 1, "volume")
				if amount != null and not volume_valid(amount): return "Character volume requires a finite number from 0 to 1."
			"PlayCharacterVoice":
				if not argument(args, kwargs, 1, "sample") is String or not argument(args, kwargs, 2, "selected", false) is bool: return "Character voice sample requires a filename and optional boolean selected flag."
	return ""
static func selected(action: Dictionary, persistent: Dictionary) -> bool:
	var args: Array = action.get("args", []); var kwargs: Dictionary = action.get("kwargs", {}); var tag = argument(args, kwargs, 0, "voice_tag")
	match action.constructor:
		"SetVoiceMute": return muted(persistent, tag) == argument(args, kwargs, 1, "mute")
		"ToggleVoiceMute": return muted(persistent, tag) != argument(args, kwargs, 1, "invert", false)
		"SetCharacterVolume": return volume(persistent, tag) == argument(args, kwargs, 1, "volume")
	return false
static func set_preference(persistent: Dictionary, tag: String, value, mute := false) -> String:
	if not preferences_valid(persistent): return "Invalid character voice preference data."
	if mute:
		if not value is bool: return "Voice mute requires a boolean."
		var tags: Array = persistent.get("_voice_mute", []).duplicate()
		if value and tag not in tags:
			if tags.size() >= 10000: return "Character voice preference limit exceeded."
			tags.append(tag)
		elif not value: tags.erase(tag)
		persistent["_voice_mute"] = tags
	else:
		if not volume_valid(value): return "Character volume requires a finite number from 0 to 1."
		var volumes: Dictionary = persistent.get("_character_volume", {}).duplicate()
		if not volumes.has(tag) and volumes.size() >= 10000: return "Character voice preference limit exceeded."
		volumes[tag] = value; persistent["_character_volume"] = volumes
	return ""
