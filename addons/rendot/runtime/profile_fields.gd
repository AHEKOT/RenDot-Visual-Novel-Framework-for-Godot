extends RefCounted
## A three-way comparison keeps a stale session from writing back fields
## it never touched. Times are local Unix microseconds, including deletions.
const Profile = preload("res://addons/rendot/runtime/persistent_profile.gd")
const API = preload("res://addons/rendot/language/native_api.gd")
const Storage = preload("res://addons/rendot/runtime/storage.gd")
var saved := {}
var updates := {}
var pending := {}
var policies := {}
var writing := false

static func copy(value):
	return value.duplicate(true) if value is Array or value is Dictionary else value

func load_snapshot(data: Dictionary) -> void:
	saved = data.get("values", {}).duplicate(true)
	updates = data.get("changed", {}).duplicate()
	pending.clear()

func touch(field: String) -> void:
	pending[field] = int(Time.get_unix_time_from_system() * 1000000.0)

static func same(field: String, a: Dictionary, b: Dictionary) -> bool:
	return a.has(field) == b.has(field) and var_to_bytes(a.get(field)) == var_to_bytes(b.get(field))

func commit(storage: Storage, values: Dictionary, validate := Callable()) -> String:
	if writing: return "A merge callback cannot save the profile it is merging."
	writing = true
	var message := reconcile(storage, values, validate)
	writing = false
	return message

func reconcile(storage: Storage, values: Dictionary, validate: Callable) -> String:
	var data := storage.read("persistent", Profile.decode)
	if data.is_empty() and not storage.last_error.is_empty(): return storage.last_error
	var disk: Dictionary = data.get("values", {})
	var changes: Dictionary = data.get("changed", {}).duplicate()
	var result := values.duplicate()
	var keys := saved.duplicate()
	keys.merge(values)
	keys.merge(disk)
	if storage.recovered_backup: keys.merge(updates)
	for field in keys:
		var local_change := pending.has(field) or not same(field, values, saved)
		# Another writer may have changed a field and then restored its old value.
		var disk_change: bool = not data.is_empty() and (not same(field, disk, saved) or changes.get(field, 0) != updates.get(field, 0))
		if local_change and not pending.has(field): touch(field)
		var local_time: int = pending.get(field, updates.get(field, 0))
		var disk_time: int = changes.get(field, 0)
		# A recovered backup can predate a confirmed edit or deletion in this session.
		if storage.recovered_backup and updates.has(field) and updates[field] >= disk_time:
			changes[field] = local_time
			continue
		if disk_change and policies.has(field) and not same(field, disk, values):
			var merge: Callable = policies[field]
			if not merge.is_valid(): return "Missing persistent merge callback for " + field + "."
			var recent := values if local_change and local_time >= disk_time else disk
			var older := disk if is_same(recent, values) else values
			var merged = merge.call(copy(older.get(field)), copy(recent.get(field)), copy(values.get(field)))
			if not API.state_value_valid(merged):
				return "Merge callback for " + field + " must return serializable data."
			result[field] = copy(merged)
			changes[field] = maxi(local_time, disk_time)
		elif disk_change and (not local_change or disk_time > local_time):
			if disk.has(field): result[field] = disk[field]
			else: result.erase(field)
		elif local_change:
			changes[field] = local_time
		elif data.is_empty() and updates.has(field):
			changes[field] = updates[field]
	var problem := Profile.values_error(result)
	if problem.is_empty() and validate.is_valid(): problem = validate.call(result)
	if not problem.is_empty(): return problem
	if data.is_empty() or var_to_bytes(result) != var_to_bytes(disk) or changes != data.get("changed", {}) or storage.recovered_backup:
		var status := storage.write("persistent", Profile.encode(result, changes), Profile.decode)
		if status != OK: return "Cannot save persistent variables: " + error_string(status)
	values.assign(result)
	load_snapshot({"values":result, "changed":changes})
	return ""

