@tool
extends "res://addons/rendot/runtime/native_extension.gd"

signal unlocked(id: String)
signal changed

const Catalog = preload("res://addons/rendot/extensions/achievements/catalog.gd")
const Entry = Catalog.Entry
const SteamSync = preload("res://addons/rendot/extensions/achievements/steam_sync.gd")
const PROFILE := "_rendot_achievements"
const MENU := "achievements"
const QUERIES := {"achievement.is_unlocked": [1, 1], "achievement.progress": [1, 1]}
const COMMANDS := {
	"achievement.grant": [1, 1],
	"achievement.set_progress": [2, 2],
	"achievement.add_progress": [1, 2],
	"achievement.record": [2, 2],
	"achievement.clear": [1, 1],
	"achievement.show": [0, 0],
	"achievement.sync": [0, 0],
}

var settings: Catalog
var registered: Dictionary
var steam: SteamSync
var translate: Callable

func _init(configuration: Catalog = null, allow_steam := false) -> void:
	settings = configuration
	registered = settings.catalog() if settings != null else {"error": "No achievement catalog is assigned."}
	if allow_steam and settings != null and settings.steam_sync and Engine.has_singleton("Steam"):
		steam = SteamSync.new(Engine.get_singleton("Steam"))

func call_names() -> PackedStringArray:
	return names()

static func names() -> PackedStringArray:
	return PackedStringArray(QUERIES.keys() + COMMANDS.keys())

func initialize(runner) -> void:
	if registered.has("error") or not profile_error(runner.persistent).is_empty(): return
	var records: Dictionary = runner.persistent.get(PROFILE, {}).duplicate()
	var awarded := PackedStringArray()
	award_dependencies(records, awarded)
	if not awarded.is_empty() and not publish(runner, records, awarded): return
	if settings.steam_sync: sync(runner)

static func profile_error(profile: Dictionary) -> String:
	var records = profile.get(PROFILE, {})
	if not records is Dictionary: return "Achievement progress requires a dictionary."
	for id in records:
		var state = records[id]
		if not id is String or not state is Dictionary: return "Invalid achievement progress entry."
		var progress = state.get("progress")
		var timestamp = state.get("unlocked_at", 0)
		if not progress is int or progress < 0 or progress > Catalog.MAX_PROGRESS or not state.get("unlocked") is bool or not timestamp is int or timestamp < 0 or not state.get("steam_reset", false) is bool:
			return "Invalid achievement progress: " + id
		var events = state.get("events", {})
		if not events is Dictionary: return "Invalid achievement event set: " + id
		for event in events:
			if not event is String or event.is_empty() or events[event] != true: return "Invalid achievement event: " + id
	return ""

func state_for(records: Dictionary, entry: Entry) -> Dictionary:
	var state: Dictionary = records.get(entry.id, {}).duplicate()
	state["unlocked"] = state.get("unlocked", false)
	state["progress"] = entry.target if state.unlocked else mini(state.get("progress", 0), entry.target)
	return state

func invoke(name: String, args: Array, kwargs: Dictionary, runner) -> Dictionary:
	if name not in QUERIES and name not in COMMANDS: return {"handled": false}
	var result := {"handled": true, "value": null}
	var arity: Array = QUERIES[name] if name in QUERIES else COMMANDS[name]
	if args.size() < arity[0] or args.size() > arity[1] or not kwargs.is_empty():
		runner.expressions.fail("Invalid arguments for " + name + ".")
		return result
	var problem := registered.get("error", "") as String
	if problem.is_empty(): problem = profile_error(runner.persistent)
	if not problem.is_empty():
		runner.expressions.fail(problem)
		return result
	if name in COMMANDS and runner.initializing:
		runner.expressions.fail(name + " requires a live scenario invoke statement.")
		return result
	if name == "achievement.show":
		runner.call_adapter("ui.dispatch", [{"constructor": "ShowMenu", "args": [MENU], "kwargs": {}}], {})
		return result
	if name == "achievement.sync":
		result.value = sync(runner)
		return result
	if not args[0] is String or not registered.entries.has(args[0]):
		runner.expressions.fail("Unknown achievement ID: " + str(args[0]))
		return result
	var entry: Entry = registered.entries[args[0]]
	var records: Dictionary = runner.persistent.get(PROFILE, {})
	var state := state_for(records, entry)
	match name:
		"achievement.is_unlocked": result.value = state.unlocked
		"achievement.progress": result.value = state.progress
		"achievement.clear":
			var updated := records.duplicate()
			updated.erase(entry.id)
			if settings.steam_sync and (not entry.steam_achievement.is_empty() or not entry.steam_stat.is_empty()):
				updated[entry.id] = {"progress": 0, "unlocked": false, "steam_reset": true}
			result.value = publish(runner, updated, [])
			if result.value: sync(runner)
		_:
			result.value = advance(entry, state, records, name, args, runner)
	return result

func advance(entry: Entry, state: Dictionary, records: Dictionary, name: String, args: Array, runner):
	var value = args[1] if args.size() > 1 else 1
	if name == "achievement.record":
		if not value is String or value.is_empty():
			return runner.expressions.fail(name + " requires a nonempty event ID.")
	elif not value is int or value < 0:
		return runner.expressions.fail(name + " requires a nonnegative integer.")
	if state.unlocked: return state.progress
	match name:
		"achievement.grant": state.progress = entry.target
		"achievement.set_progress": state.progress = maxi(state.progress, mini(value, entry.target))
		"achievement.add_progress": state.progress += mini(value, entry.target - int(state.progress))
		"achievement.record":
			var events: Dictionary = state.get("events", {}).duplicate()
			events[value] = true
			state.events = events
			state.progress = maxi(state.progress, mini(events.size(), entry.target))
	if state_for(records, entry) == state and state.progress < entry.target: return state.progress
	var updated := records.duplicate()
	var awarded := PackedStringArray()
	if state.progress >= entry.target: award(state, entry, awarded)
	updated[entry.id] = state
	if not awarded.is_empty(): award_dependencies(updated, awarded)
	if not publish(runner, updated, awarded): return null
	sync(runner)
	return state.progress

func award(state: Dictionary, entry: Entry, awarded: PackedStringArray) -> void:
	state["unlocked"] = true
	state["progress"] = entry.target
	state["unlocked_at"] = int(Time.get_unix_time_from_system())
	awarded.append(entry.id)

func award_dependencies(records: Dictionary, awarded: PackedStringArray) -> void:
	for entry: Entry in registered.ordered:
		if entry.requires.is_empty() or records.get(entry.id, {}).get("unlocked", false): continue
		if not Array(entry.requires).all(func(id): return records.get(id, {}).get("unlocked", false)): continue
		var state := state_for(records, entry)
		award(state, entry, awarded)
		records[entry.id] = state

func publish(runner, records: Dictionary, awarded: PackedStringArray) -> bool:
	var previous = runner.persistent.get(PROFILE)
	if records == previous or (previous == null and records.is_empty()): return true
	runner.persistent[PROFILE] = records
	runner.call_adapter("storage.flush", [], {})
	if not runner.expressions.error.is_empty():
		if previous == null: runner.persistent.erase(PROFILE)
		else: runner.persistent[PROFILE] = previous
		return false
	if settings.notifications and not awarded.is_empty():
		var titles := PackedStringArray()
		for id in awarded: titles.append(localized(registered.entries[id].title))
		runner.call_adapter("ui.notify", [localized("Achievement unlocked: %s") % ", ".join(titles)], {})
	changed.emit()
	for id in awarded: unlocked.emit(id)
	return true

func localized(text: String) -> String:
	return translate.call(text) if translate.is_valid() else text

func sync(runner) -> bool:
	if steam == null or not steam.available(): return false
	var current: Dictionary = runner.persistent.get(PROFILE, {})
	var updated := current.duplicate()
	var remote := {}
	var imported_unlock := false
	for entry: Entry in settings.entries:
		if entry.steam_achievement.is_empty() and entry.steam_stat.is_empty(): continue
		var state := state_for(updated, entry)
		remote[entry.id] = steam.read(entry)
		if not state.get("steam_reset", false):
			var status: Dictionary = remote[entry.id]
			state.progress = maxi(state.progress, mini(status.get("progress", 0), entry.target))
			var was_unlocked: bool = state.unlocked
			state.unlocked = state.unlocked or status.get("unlocked", false) or state.progress == entry.target
			imported_unlock = imported_unlock or (state.unlocked and not was_unlocked)
			if state.unlocked: state.progress = entry.target
			if state != state_for(updated, entry): updated[entry.id] = state
	if imported_unlock: award_dependencies(updated, [])
	var success := true
	var accepted_resets := PackedStringArray()
	for id in remote:
		var entry: Entry = registered.entries[id]
		var state := state_for(updated, entry)
		var accepted := steam.write(entry, state, remote[id])
		if accepted and state.get("steam_reset", false): accepted_resets.append(id)
		success = accepted and success
	if not remote.is_empty():
		var stored := steam.store()
		if stored:
			for id in accepted_resets:
				var state: Dictionary = updated[id].duplicate()
				state.erase("steam_reset")
				updated[id] = state
		success = stored and success
	return publish(runner, updated, []) and success
