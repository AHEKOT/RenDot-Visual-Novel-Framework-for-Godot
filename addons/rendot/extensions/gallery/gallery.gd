@tool
extends "res://addons/rendot/runtime/native_extension.gd"

const MENU := "cg_gallery"
const PROFILE := "_rendot_cg_gallery"
const QUERY := "gallery.is_unlocked"
const OPEN := "gallery.open"
const UNLOCK := "gallery.unlock"
const SHOW := "gallery.show"
const COMMANDS := [OPEN, UNLOCK, SHOW]

static func names() -> PackedStringArray:
	return PackedStringArray(COMMANDS + [QUERY])

func call_names() -> PackedStringArray:
	return names()

func invoke(name: String, args: Array, kwargs: Dictionary, runner) -> Dictionary:
	var result := {"handled": true, "value": null}
	if args.size() != (0 if name == OPEN else 1) or not kwargs.is_empty():
		runner.expressions.fail("Invalid arguments for " + name + ".")
	elif name != QUERY and runner.initializing:
		runner.expressions.fail(name + " requires a live scenario invoke statement.")
	elif name in [SHOW, UNLOCK]:
		runner.expressions.fail("Use invoke " + name + "(id) as a scenario statement.")
	elif name == OPEN:
		runner.call_adapter("ui.dispatch", [{"constructor": "ShowMenu", "args": [MENU], "kwargs": {}}], {})
	else:
		var problem := entry_error(args[0], runner)
		if not problem.is_empty(): runner.expressions.fail(problem)
		else: result.value = is_unlocked(runner.persistent, args[0])
	return result

static func entry_error(id, runner) -> String:
	if not id is String or not runner.program.cg_gallery.entries.has(id): return "Unknown CG ID: " + str(id)
	if not runner.persistent.get(PROFILE, {}) is Dictionary: return "CG gallery progress requires a dictionary."
	return ""

static func is_unlocked(profile: Dictionary, id: String) -> bool:
	var unlocked = profile.get(PROFILE, {})
	return unlocked is Dictionary and unlocked.get(id, false) == true

static func unlock(runner, id: String) -> void:
	if is_unlocked(runner.persistent, id): return
	var had_profile: bool = runner.persistent.has(PROFILE)
	var unlocked: Dictionary = runner.persistent.get_or_add(PROFILE, {})
	var had_entry := unlocked.has(id)
	var previous = unlocked.get(id)
	unlocked[id] = true
	runner.call_adapter("storage.flush", [], {})
	if runner.expressions.error.is_empty(): return
	if not had_profile: runner.persistent.erase(PROFILE)
	elif had_entry: unlocked[id] = previous
	else: unlocked.erase(id)

static func slides(catalog: Dictionary, id: String) -> Array:
	return catalog.entries[id].map(func(image): return [image])
