@tool
extends "res://addons/rendot/runtime/native_extension.gd"

signal unlocking(ids: PackedStringArray, runner)

# Keep the existing compiled query and unlock names for story save compatibility.
const QUERY := "is_ending_unlocked"
const UNLOCK := "unlock_ending"
const LOCK := "rendot.endings.lock"
const CALLS := [QUERY, UNLOCK, LOCK]
const ALL := "all"
const ACTIONS := {"lock": LOCK, "unlock": UNLOCK}
static var identifier := RegEx.create_from_string("^[A-Za-z_][A-Za-z_0-9]*$")

var ids: PackedStringArray

func _init(ending_ids := PackedStringArray()) -> void:
	ids = ending_ids.duplicate()

static func catalog_error(ending_ids: PackedStringArray) -> String:
	var seen := {}
	for id in ending_ids:
		if id == ALL or identifier.search(id) == null:
			return "Ending IDs must be RenDot identifiers other than 'all': " + id
		if seen.has(id): return "Duplicate ending ID: " + id
		seen[id] = true
	return ""

func call_names() -> PackedStringArray:
	return PackedStringArray(CALLS)

func invoke(name: String, args: Array, kwargs: Dictionary, runner) -> Dictionary:
	if name not in CALLS: return {"handled": false}
	var result := {"handled": true, "value": null}
	if args.size() != 1 or not args[0] is String or not kwargs.is_empty():
		runner.expressions.fail("An ending operation requires one ending ID.")
		return result
	var id: String = args[0]
	var flags = runner.persistent.get("endings", {})
	if not flags is Dictionary:
		runner.expressions.fail("Expected a dictionary at persistent.endings.")
		return result
	if name == QUERY:
		result.value = id in ids and flags.get(id, false) == true
		return result
	if runner.initializing or (id != ALL and id not in ids):
		runner.expressions.fail("Ending progress can only be changed for catalog IDs during the story: " + id)
		return result
	var targets := ids.duplicate() if id == ALL else PackedStringArray([id])
	if name == UNLOCK:
		unlocking.emit(targets, runner)
		if not runner.expressions.error.is_empty(): return result
	for target in targets: flags[target] = name == UNLOCK
	runner.persistent["endings"] = flags
	runner.call_adapter("storage.flush", [], {})
	return result
