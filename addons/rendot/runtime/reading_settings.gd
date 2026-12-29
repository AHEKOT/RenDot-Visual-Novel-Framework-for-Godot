@tool
extends RefCounted
## Story timing uses seconds for AFM and milliseconds for skip_delay.
const CONFIG := {
	"afm_characters":250, "afm_bonus":25, "allow_skipping":true, "fast_skipping":false, "skip_delay":50, "auto_choice_delay":null,
	"default_text_cps":null, "default_afm_time":null, "default_afm_enable":false, "default_wait_for_voice":null, "default_voice_sustain":null,
}
const STORY_FLAGS := ["_skipping", "_dismiss_pause", "_window", "_window_auto"]
const SWITCHES := ["skip_unseen", "skip_after_choices", "afm_enable", "afm_after_click"]

static func handles(name: String) -> bool:
	return name in STORY_FLAGS or name.begins_with("config.") and CONFIG.has(name.substr(7)) or name.begins_with("preferences.") and name.substr(12) in SWITCHES

static func error(name: String, value) -> String:
	if value == null and (name.begins_with("config.default_") or name == "config.auto_choice_delay"): return ""
	if name in ["config.afm_characters", "config.afm_bonus", "config.skip_delay", "config.auto_choice_delay", "config.default_text_cps", "config.default_afm_time"]:
		if not (value is float or value is int) or not is_finite(float(value)) or value < 0:
			return name + " requires a finite nonnegative number."
		if name == "config.afm_characters" and value == 0: return name + " must be positive."
	elif not value is bool: return name + " requires a Boolean."
	return ""

static func state_error(values: Dictionary) -> String:
	for section in ["config", "preferences"]:
		var data = values.get(section, {})
		if not data is Dictionary: return "Invalid " + section + "."
		for key in CONFIG.keys() if section == "config" else SWITCHES:
			if not data.has(key): continue
			var problem := error(section + "." + key, data[key])
			if not problem.is_empty(): return problem
	for key in STORY_FLAGS:
		if values.has(key) and not values[key] is bool: return error(key, values[key])
	return ""
