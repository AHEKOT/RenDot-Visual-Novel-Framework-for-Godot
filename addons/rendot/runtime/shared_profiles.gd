extends RefCounted
## Named stores belong to the running game session, never to a story snapshot.
## Callers receive plain IDs and detached values. Only a save holds a write lock.
const Fields = preload("res://addons/rendot/runtime/profile_fields.gd")
const Storage = preload("res://addons/rendot/runtime/storage.gd")
const Profile = preload("res://addons/rendot/runtime/persistent_profile.gd")
const API = preload("res://addons/rendot/language/native_api.gd")
var debug_profile := false
var stores := {}
var policies := {}
var local := Fields.new()
var writer: Callable

func register(field: String, callback: Callable, store := "") -> bool:
	if not field.is_valid_identifier() or field.begins_with("_"): return false
	if not callback.is_valid() or callback.get_argument_count() != 3: return false
	if store.is_empty(): local.policies[field] = callback
	else: policies.get_or_add(store, {})[field] = callback
	return true

func open(name: String, on_quit: bool, storage: Storage = null) -> String:
	if stores.has(name):
		if stores[name].on_quit != on_quit: return "Use one save_on_quit setting for " + name + "."
		return ""
	if storage == null: storage = Storage.new(name.sha256_text(), debug_profile, true)
	var issue := storage.lock_profile()
	if not issue.is_empty(): return issue
	var data := storage.read("persistent", Profile.decode)
	storage.unlock_profile()
	if data.is_empty() and not storage.last_error.is_empty(): return storage.last_error
	var fields := Fields.new()
	fields.load_snapshot(data)
	fields.policies = policies.get_or_add(name, {})
	stores[name] = {"storage":storage, "fields":fields, "on_quit":on_quit, "values":data.get("values", {})}
	return ""

func save(name: String) -> String:
	if not stores.has(name): return "Open the shared store before saving it."
	var record: Dictionary = stores[name]
	var storage: Storage = record.storage
	var issue := storage.lock_profile()
	if not issue.is_empty(): return issue
	issue = record.fields.commit(storage, record.values)
	storage.unlock_profile()
	return issue

func save_on_quit() -> String:
	var errors := PackedStringArray()
	for name in stores:
		if not stores[name].on_quit or stores[name].fields.pending.is_empty(): continue
		var problem := save(name)
		if not problem.is_empty(): errors.append(name + ": " + problem)
	return "\n".join(errors)

func invoke(method: String, args: Array, kwargs: Dictionary, initializing: bool) -> Dictionary:
	var problem := API.shared_error(method, args, kwargs)
	if not problem.is_empty(): return {"error":problem}
	var options := API.shared_options(method, args, kwargs)
	var name: String = options.name
	if method == "storage.shared":
		if not initializing: return {"error":"Open a shared store in a definition or initialize block."}
		problem = open(name, options.get("save_on_quit",false))
		return {"value":name} if problem.is_empty() else {"error":problem}
	if not stores.has(name): return {"error":"Declare storage.shared for " + name + " before using it."}
	var record: Dictionary = stores[name]
	if method == "storage.shared_get":
		return {"value":Fields.copy(record.values.get(options.field, options.get("fallback")))}
	if initializing: return {"error":"Change or save shared values after initialization."}
	if method == "storage.shared_set":
		if record.fields.writing: return {"error":"A merge callback cannot change the profile it is merging."}
		record.values[options.field] = Fields.copy(options.value)
		record.fields.touch(options.field)
	else:
		problem = save(name)
		if not problem.is_empty(): return {"error":problem}
	return {"value":null}

