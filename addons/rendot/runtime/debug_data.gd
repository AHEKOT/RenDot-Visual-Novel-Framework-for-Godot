extends RefCounted
## Shared profile operations for the debugger and the editor between runs.
const Profile = preload("res://addons/rendot/runtime/persistent_profile.gd")
const Runner = Profile.Runner
const Parser = preload("res://addons/rendot/language/expression_parser.gd")
const PROGRESS := {"Read dialogue": "", "Visited labels": "_rendot_seen_labels", "Seen images": "_rendot_seen_images", "Chosen options": "_rendot_chosen_choices"}
const PREFERENCE_RANGES := {"music_volume": 1.0, "sound_volume": 1.0, "voice_volume": 1.0, "text_speed": 200.0, "auto_time": 30.0}
const RESERVED := ["persistent", "store", "config", "gui", "renpy", "preferences", "main_menu", "build", "audio", "bubble", "nvl", "nvl_menu", "nvl_narrator", "adv", "name_only", "_return", "_last_say_who", "_in_replay", "director", "director_readonly"]

static func parse_value(source: String) -> Dictionary:
	if source.strip_edges().is_empty() or source.length() > 65536: return {"error": "Enter a value up to 65,536 characters."}
	var parser := Parser.new()
	var node := parser.parse(source)
	if not parser.error.is_empty(): return {"error": parser.error}
	var evaluator := Runner.Expressions.new()
	var value = evaluator.eval_node(node, {"true": true, "false": false, "null": null})
	if not evaluator.error.is_empty(): return {"error": evaluator.error}
	if not Runner.NativeAPI.state_value_valid(value): return {"error": "Enter finite data with string dictionary keys."}
	return {"value": value}

static func story_key(key: String, program: Dictionary) -> bool:
	return key.is_valid_identifier() and key not in RESERVED and key not in Runner.BUILTIN_TRANSITIONS and key not in Runner.BUILTIN_POSITIONS and not program.get("transforms", {}).has(key) and not program.get("definitions", {}).has(key)

static func persistent_values(values: Dictionary) -> Dictionary:
	var result := values.duplicate()
	for key in PROGRESS.values(): result.erase(key)
	return result

static func profile_keys(values: Dictionary, key: String) -> Array:
	return persistent_values(values).keys() if key.is_empty() else [key]

static func replace_member(value, path: Array, replacement, depth := 0) -> Dictionary:
	if depth == path.size(): return {"value": replacement}
	if depth >= 64: return {"error": "The value is nested too deeply."}
	var key = path[depth]
	if not (value is Dictionary and (key is String or key is StringName) and value.has(key) or value is Array and key is int and key >= 0 and key < value.size()):
		return {"error": "This member no longer exists. Check the current value and try again."}
	var result := replace_member(value[key], path, replacement, depth + 1)
	if result.has("error"): return result
	var updated = value.duplicate()
	updated[key] = result.value
	return {"value": updated}

static func defaults(program: Dictionary, scope: Dictionary, guards: Dictionary, keys: Array, preview := false) -> Dictionary:
	var evaluator := Runner.Expressions.new()
	var unavailable := {}
	for record in program.get("native_defaults", []):
		var name: String = record.name
		var persistent := name.begins_with("persistent.")
		var key := name.trim_prefix("persistent.")
		if persistent and (key not in keys or scope.persistent.has(key)): continue
		if preview and unavailable.has(key): continue
		if not persistent and (not preview or name.contains(".") or scope.has(name)): continue
		var conditions: Array = record.get("guards", [])
		if not preview and conditions.any(func(id): return not guards.get(id, false)): continue
		evaluator.error = ""
		var value = evaluator.eval_node(record.value, scope) if conditions.is_empty() or not preview else null
		if not evaluator.error.is_empty() or not Runner.NativeAPI.state_value_valid(value) or preview and not conditions.is_empty():
			if persistent: unavailable[key] = "Resolved at startup" if preview else "Cannot evaluate the default for %s here. Reset it after stopping the game." % key
			continue
		if persistent: scope.persistent[key] = Runner.StoryMethod.detach(value)
		else: scope[name] = value
	return unavailable

static func progress(persistent: Dictionary, seen: Dictionary) -> Dictionary:
	var result := {"Read dialogue": seen.size()}
	for name in PROGRESS:
		if name == "Read dialogue": continue
		var entries: Dictionary = persistent.get(PROGRESS[name], {})
		result[name] = entries.size()
		if name == "Chosen options":
			result[name] = 0
			for location in entries.values(): result[name] += location.size()
	return result
