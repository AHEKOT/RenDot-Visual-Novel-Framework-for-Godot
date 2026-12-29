@tool
extends RefCounted
## Serializable filter values. No AudioServer state is touched during Build or prediction.
const SET := "music.set_audio_filter"
const PARAMETERS := {
	SET: ["channel", "audio_filter", "replace", "duration"],
	"audio_filter.lowpass": ["frequency", "q"], "audio_filter.highpass": ["frequency", "q"],
	"audio_filter.bandpass": ["frequency", "q"], "audio_filter.notch": ["frequency", "q"],
	"audio_filter.allpass": ["frequency", "q"], "audio_filter.peaking": ["frequency", "q", "gain"],
	"audio_filter.comb": ["delay", "filter", "multiplier", "wet"],
	"audio_filter.lowshelf": ["frequency", "gain"], "audio_filter.highshelf": ["frequency", "gain"],
	"audio_filter.gain": ["db"], "audio_filter.multiply": ["multiplier"], "audio_filter.delay": ["delay"],
	"audio_filter.reverb": ["resonance", "dampening", "wet", "dry"], "audio_filter.null_filter": [],
	"audio_filter.sequence": [], "audio_filter.mix": ["first", "second"], "audio_filter.wet_dry": ["filter", "wet", "dry"],
}
const DEFAULTS := {"frequency": 350.0, "q": 1.0, "gain": 0.0, "resonance": 0.5, "dampening": 880.0, "wet": 1.0, "dry": 1.0, "replace": false, "duration": 0.016}
const RANGES := {"frequency": [20, 20500], "gain": [-80, 12.04], "db": [-80, 24], "multiplier": [0, 15.84],
	"delay": [0.01, 1.5], "resonance": [0, 1], "wet": [0, 1], "dry": [0, 1], "q": [0, INF], "dampening": [0, INF]}
const MAX_EFFECTS := 32
const COMB := "audio_filter.comb"
const COMB_DEFAULTS := {"filter": null, "multiplier": 1.0, "wet": true}
const FEEDBACK := ["audio_filter.lowpass", "audio_filter.highpass", "audio_filter.bandpass", "audio_filter.notch",
	"audio_filter.allpass", "audio_filter.peaking", "audio_filter.multiply", "audio_filter.gain", "audio_filter.null_filter"]

static func shape_error(name: String, count: int, keys: Array) -> String:
	if name == "audio_filter.sequence":
		return "" if keys.is_empty() else "Audio sequences take positional filters."
	var params: Array = PARAMETERS[name]
	if count > params.size(): return "Too many arguments for " + name
	var supplied := params.slice(0, count)
	for key in keys:
		if key not in params or key in supplied: return "Unknown or duplicate argument for %s: %s" % [name, key]
		supplied.append(key)
	for key in params:
		if name == COMB and key in COMB_DEFAULTS: continue
		if key not in supplied and key not in DEFAULTS: return "Missing %s for %s." % [key, name]
	return ""

static func options(name: String, args: Array, kwargs: Dictionary) -> Dictionary:
	var problem := shape_error(name, args.size(), kwargs.keys())
	if not problem.is_empty(): return {"error": problem}
	var result := {}
	if name == "audio_filter.sequence":
		var items := []
		if not append_filters(args, items): return {"error": "Invalid audio filter sequence."}
		return {"value": items}
	var params: Array = PARAMETERS[name]
	for index in params.size():
		var key: String = params[index]
		var fallback = COMB_DEFAULTS.get(key) if name == COMB else DEFAULTS.get(key)
		var value = args[index] if index < args.size() else kwargs.get(key, fallback)
		if name == COMB:
			result[key] = value
			continue
		if key in RANGES and not in_range(key, value): return {"error": "Unsupported %s for %s. Expected a finite number in the native effect range." % [key, name]}
		result[key] = value
	if name == COMB:
		var feedback := []
		if result.filter != null and not append_filters(result.filter, feedback):
			return {"error":"Invalid feedback filter for audio_filter.comb."}
		result.filter = feedback
		if not valid_comb(result):
			return {"error":"Comb needs a delay or stereo pair of 0.01–1.5 seconds, gain or biquad feedback, a multiplier from -1 to 1 and a Boolean wet flag."}
	if name in ["audio_filter.allpass", "audio_filter.peaking"] and result.q <= 0:
		return {"error":"A phase or peak filter requires a positive Q."}
	if name == "audio_filter.mix":
		for pair in [[result.first, result.second], [result.second, result.first]]:
			if valid_effect(pair[0]) and pair[0].effect == "audio_filter.null_filter" and valid_effect(pair[1]) and pair[1].effect == "audio_filter.delay":
				return options("audio_filter.wet_dry", [pair[1], 1.0, 1.0], {})
		return {"error": "Native audio_filter.mix supports a dry signal and one delay tap."}
	if name == "audio_filter.wet_dry" and not blendable(result.filter): return {"error": "Native wet/dry mixing requires a delay or a reverb with unit input gains."}
	if name == SET:
		if not result.channel is String or result.channel.is_empty(): return {"error": "Audio filters require a channel name."}
		if not result.replace is bool: return {"error": "Audio filter replace requires a Boolean."}
		if not number(result.duration) or result.duration < 0: return {"error": "Audio filter duration requires a finite non-negative value."}
		var filters := []
		if result.audio_filter != null and not append_filters(result.audio_filter, filters):
			return {"error": "Expected an audio filter, a list of up to 32 effects, or None."}
		result.audio_filter = filters
		return result
	result["effect"] = name
	return {"value": result}

static func number(value) -> bool:
	return value is int or value is float and is_finite(value)

static func in_range(key: String, value) -> bool:
	return number(value) and value >= RANGES[key][0] and value <= RANGES[key][1]

static func blendable(item) -> bool:
	return item is Dictionary and item.get("effect") in ["audio_filter.delay", "audio_filter.reverb"] and valid_effect(item) and (item.effect == "audio_filter.delay" or item.dry == 1 and item.wet == 1)

static func valid_comb(item: Dictionary) -> bool:
	var delay = item.get("delay")
	if delay is Array:
		if delay.size() != 2 or not in_range("delay", delay[0]) or not in_range("delay", delay[1]): return false
	elif not in_range("delay", delay): return false
	if not item.get("wet") is bool or not number(item.get("multiplier")) or absf(item.multiplier) > 1: return false
	if not item.get("filter") is Array or item.filter.size() > MAX_EFFECTS: return false
	for effect in item.filter:
		if not effect is Dictionary or effect.get("effect") not in FEEDBACK or not valid_effect(effect): return false
	return true

static func valid_effect(item) -> bool:
	if not item is Dictionary or not item.get("effect") is String or item.effect not in PARAMETERS or item.effect in [SET, "audio_filter.sequence", "audio_filter.mix"]: return false
	var params: Array = PARAMETERS[item.effect]
	if item.size() != params.size() + 1: return false
	if item.effect == COMB: return valid_comb(item)
	for key in params:
		if key == "filter":
			if not blendable(item.get(key)): return false
		elif not in_range(key, item.get(key)): return false
	return item.effect not in ["audio_filter.allpass", "audio_filter.peaking"] or item.q > 0

static func append_filters(value, output: Array, depth := 0) -> bool:
	if depth > 8: return false
	if value is Array:
		if value.size() > MAX_EFFECTS: return false
		for item in value:
			if not append_filters(item, output, depth + 1): return false
	elif valid_effect(value):
		if value.effect == "audio_filter.null_filter": return true
		if output.size() >= MAX_EFFECTS: return false
		output.append(value.duplicate(true))
	else: return false
	return true

static func valid_chain(chain) -> bool:
	return chain is Array and chain.size() <= MAX_EFFECTS and chain.all(func(item): return valid_effect(item) and item.effect != "audio_filter.null_filter")

static func valid_defaults(state) -> bool:
	if not state is Dictionary: return false
	for channel in state:
		if not channel is String or channel.is_empty() or not valid_chain(state[channel]): return false
	return true

static func assign(record: Dictionary, filters: Array, duration := 0.0) -> void:
	if filters.is_empty(): record.erase("filter_chain")
	else: record["filter_chain"] = filters.duplicate(true)
	if duration > 0: record["filter_duration"] = duration
	else: record.erase("filter_duration")

static func apply(defaults: Dictionary, audio: Dictionary, request: Dictionary) -> void:
	var channel: String = request.channel
	var filters: Array = request.audio_filter
	if filters.is_empty(): defaults.erase(channel)
	else: defaults[channel] = filters
	if not request.replace or not audio.has(channel): return
	var current: Dictionary = audio[channel]
	assign(current, filters, request.duration)
	for queued in current.get("queue", []): assign(queued, filters)
