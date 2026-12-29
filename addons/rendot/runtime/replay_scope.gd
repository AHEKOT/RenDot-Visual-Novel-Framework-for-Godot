@tool
extends RefCounted
## Replay initializes an independent story store. Only the profile and preferences are shared.
const API = preload("res://addons/rendot/language/native_api.gd")
const PARAMETERS := {
	"Replay": ["label", "scope", "locked"], "EndReplay": ["confirm"],
	"story.call_replay": ["label", "scope"], "story.end_replay": [], "story.is_seen_allowed": []
}

static func shape_error(name: String, count: int, keys: Array) -> String:
	var fields: Array = PARAMETERS[name]
	if count > fields.size() or keys.any(func(key): return fields.find(key) < count) or "label" in fields and count == 0 and "label" not in keys:
		return "Use " + name + "(" + ", ".join(fields) + ")."
	return ""

static func arguments(name: String, args: Array, kwargs: Dictionary) -> Dictionary:
	var problem := shape_error(name, args.size(), kwargs.keys())
	if not problem.is_empty(): return {"error": problem}
	var result := kwargs.duplicate()
	for index in args.size(): result[PARAMETERS[name][index]] = args[index]
	if result.has("label") and (not result.label is String or result.label.is_empty()): return {"error": "Replay requires a non-empty label name."}
	if result.get("locked") != null and not result.locked is bool: return {"error": "Replay locked must be Boolean or None."}
	if not result.get("confirm", true) is bool: return {"error": "EndReplay confirm must be Boolean."}
	if result.has("scope"):
		problem = scope_error(result.scope)
		if not problem.is_empty(): return {"error": problem}
	return result

static func scope_error(scope) -> String:
	if not scope is Dictionary or not API.state_value_valid(scope): return "Replay scope requires a dictionary of serializable values."
	for path in scope:
		if not path is String: return "Replay variable names must be strings."
		var name: String = path.trim_prefix("store.")
		for part in name.split("."):
			if not part.is_valid_identifier(): return "Invalid replay variable: " + path
		if name.get_slice(".", 0) in ["persistent", "store", "_in_replay", "main_menu"] or name in ["config", "gui", "preferences"]:
			return "Replay cannot replace " + path + "."
		if name == "config.no_replay_seen" and not scope[path] is bool:
			return "config.no_replay_seen requires a Boolean."
		if name == "_game_menu_screen" and scope[path] != null and not scope[path] is String:
			return "Replay menu requires a screen name or None."
	return ""

static func apply(store: Dictionary, scope: Dictionary) -> String:
	var detached := scope.duplicate(true)
	for path in detached:
		var parts := str(path).trim_prefix("store.").split(".")
		var owner := store
		for index in parts.size() - 1:
			if not owner.get(parts[index]) is Dictionary: return "Missing replay namespace for " + path + "."
			owner = owner[parts[index]]
		owner[parts[-1]] = detached[path]
	return ""
