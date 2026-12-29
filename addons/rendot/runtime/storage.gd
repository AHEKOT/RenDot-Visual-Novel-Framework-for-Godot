@tool
extends RefCounted
## Game saves use JSON; player settings use Godot ConfigFile in the same user directory.
const WriterLock = preload("res://addons/rendot/runtime/writer_lock.gd")
const SaveHistory = preload("res://addons/rendot/runtime/save_history.gd")
const INCOMPATIBLE = preload("res://addons/rendot/runtime/save_continuations.gd").INCOMPATIBLE
const MAX_FILE_BYTES := 64 * 1024 * 1024
const PREFERENCE_DEFAULTS := {
	"voicing_mode": "", "voicing_speed": 1.0, "voicing_voice": "",
	"text_speed": 0.0, "auto_time": 15.0, "afm_enable": false, "afm_after_click": true, "wait_voice": true, "voice_sustain": false,
	"main_volume": 1.0, "music_volume": 1.0, "sound_volume": 1.0, "voice_volume": 1.0, "mute": false,
	"music_mute": false, "sound_mute": false, "voice_mute": false,
	"skip_unseen": false, "skip_after_choices": false, "transitions": true, "language": "", "resource_path_translations": {},
}
var directory := "user://rendot"
var last_error := ""
var save_warning := ""
var recovered_backup := false
var incompatible := false
var notices: Array[String] = []
var before_access: Callable
var occupancy := {}
var writer := WriterLock.new()

func _init(game_folder := "", debug_profile := false, shared := false) -> void:
	var override := OS.get_environment("RENDOT_USER_DIR")
	if not override.is_empty(): directory = override
	elif shared and OS.has_feature("pc"):
		directory = OS.get_data_dir().path_join("RenDot")
	if shared: directory = directory.path_join("shared")
	if not game_folder.is_empty(): directory = directory.path_join(game_folder.validate_filename())
	if debug_profile: directory = directory.path_join("debug")
	DirAccess.make_dir_recursive_absolute(directory)

func lock_profile() -> String:
	var error := writer.acquire(directory.path_join(".writer"))
	if error == ERR_BUSY: return "This save profile is already open in another game session."
	return "" if error == OK else "Cannot lock the save profile."

func unlock_profile() -> void:
	writer.release()

func path(name: String) -> String:
	return directory.path_join(name.validate_filename() + ".json")

func thumbnail(name: String, data: Dictionary) -> Image:
	if data.is_empty(): return null
	var target := directory.path_join(name + ".png")
	if not FileAccess.file_exists(target): return null
	if data.has("thumbnail_sha256"):
		var expected = data.thumbnail_sha256
		if not expected is String or expected.is_empty() or FileAccess.get_sha256(target) != expected: return null
	return Image.load_from_file(target)

func report(message: String) -> void:
	last_error = message
	if message not in notices: notices.append(message)

func decode_file(target: String, validate := Callable()) -> Dictionary:
	var file := FileAccess.open(target, FileAccess.READ)
	if file == null: return {"ok": false, "error": "Cannot read the file."}
	if file.get_length() > MAX_FILE_BYTES: return {"ok": false, "error": "The file exceeds the 64 MiB storage limit."}
	return decode_text(file.get_as_text(), validate)

func decode_text(text: String, validate: Callable) -> Dictionary:
	var json := JSON.new()
	if json.parse(text) != OK or not json.data is Dictionary:
		return {"ok": false, "error": "The file is not a valid JSON object."}
	if validate.is_valid():
		var validation = validate.call(json.data)
		if validation is String:
			if not validation.is_empty(): return {"ok": false, "error": validation, "incompatible": validation.begins_with(INCOMPATIBLE)}
		elif validation != true:
			return {"ok": false, "error": "The stored values or their numeric metadata are invalid."}
	return {"ok": true, "data": json.data}

func write(name: String, data: Dictionary, validate := Callable()) -> Error:
	if before_access.is_valid(): before_access.call(name)
	occupancy.erase(name)
	last_error = ""
	var target := path(name)
	var result := encode_temp(target, data, validate)
	if result != OK: return result
	return publish_json(target, validate)

static func rejected_suffix(result: Dictionary) -> String:
	return (".incompatible-" if result.get("incompatible", false) else ".damaged-") + str(Time.get_ticks_usec())

func publish_json(target: String, validate: Callable) -> Error:
	var previous := decode_file(target, validate) if FileAccess.file_exists(target) else {"ok": true}
	return publish_temp(target, previous.ok, previous)

func publish_temp(target: String, primary_valid: bool, previous := {}) -> Error:
	var result := OK
	if FileAccess.file_exists(target):
		var backup := target + ".bak" if primary_valid else target + rejected_suffix(previous)
		result = DirAccess.copy_absolute(target, backup + ".tmp")
		if result == OK: result = DirAccess.rename_absolute(backup + ".tmp", backup)
	if result == OK: result = DirAccess.rename_absolute(target + ".tmp", target)
	if result != OK:
		report("Cannot save " + target.get_file() + ": " + error_string(result))
		DirAccess.remove_absolute(target + ".tmp")
	return result

func read_preferences() -> ConfigFile:
	var target := directory.path_join("preferences.cfg")
	var primary := load_preferences_file(target)
	var invalid := invalid_preferences(primary) if primary != null else PackedStringArray()
	if primary != null and invalid.is_empty(): return primary
	if FileAccess.file_exists(target): report("Cannot read all settings in " + target.get_file() + ".")
	var backup_path := target + ".bak"
	var backup := load_preferences_file(backup_path)
	if backup == null and FileAccess.file_exists(backup_path): report("Cannot read " + backup_path.get_file() + ".")
	if primary == null:
		if backup != null:
			for key in invalid_preferences(backup): backup.set_value("preferences", key, null)
			report("Recovered preferences from backup.")
		return backup
	var recovered := false
	for key in invalid:
		var value = backup.get_value("preferences", key) if backup != null and backup.has_section_key("preferences", key) else null
		var valid := preference_type_valid(value, PREFERENCE_DEFAULTS[key])
		primary.set_value("preferences", key, value if valid else null)
		recovered = recovered or valid
	if recovered: report("Recovered preferences from backup.")
	return primary

func load_preferences_file(path: String) -> ConfigFile:
	if not FileAccess.file_exists(path): return null
	var config := ConfigFile.new()
	if FileAccess.get_size(path) > MAX_FILE_BYTES or config.load(path) != OK or not config.has_section("preferences"):
		return null
	return config

static func preference_type_valid(value: Variant, fallback: Variant) -> bool:
	if fallback is Dictionary: return value is Dictionary and value.keys().all(func(key): return key is String and value[key] is String)
	if fallback is float: return (value is int or value is float) and is_finite(value)
	return typeof(value) == typeof(fallback)

static func invalid_preferences(config: ConfigFile) -> PackedStringArray:
	var invalid := PackedStringArray()
	for key in config.get_section_keys("preferences"):
		if PREFERENCE_DEFAULTS.has(key) and not preference_type_valid(config.get_value("preferences", key), PREFERENCE_DEFAULTS[key]):
			invalid.append(key)
	return invalid

func write_preferences(values: Dictionary) -> Error:
	var config := ConfigFile.new()
	for key in values: config.set_value("preferences", key, values[key])
	if values.is_empty(): config.set_value("preferences", "_rendot_empty", true)
	var target := directory.path_join("preferences.cfg")
	var result := config.save(target + ".tmp")
	if result != OK:
		report("Cannot save preferences: " + error_string(result))
		return result
	var primary := load_preferences_file(target)
	return publish_temp(target, primary != null and invalid_preferences(primary).is_empty())

func encode_temp(target: String, data: Dictionary, validate := Callable()) -> Error:
	save_warning = ""
	var name := target.get_file()
	if not json_value(data):
		report("Cannot write " + name + ": storage accepts finite JSON values with string dictionary keys, up to 128 nested levels.")
		return ERR_INVALID_DATA
	var packed_story: bool = name.begins_with("slot-") and (data.get("schema") == 3 or data.get("schema") == 4) \
		and data.get("state") is Dictionary and data.get("history_table") is Array \
		and data.get("checkpoints") is Array and data.get("future") is Array
	var encoded := SaveHistory.encode_bounded(data, MAX_FILE_BYTES) if packed_story else JSON.stringify(data, "", false, true).to_utf8_buffer()
	if packed_story and encoded.is_empty():
		encoded = SaveHistory.new().fit(data, MAX_FILE_BYTES)
		if not encoded.is_empty(): save_warning = "Saved with reduced rollback history because of the save size limit."
	if encoded.is_empty() or encoded.size() > MAX_FILE_BYTES:
		report("Cannot write " + name + ": the data exceeds the 64 MiB storage limit.")
		return ERR_OUT_OF_MEMORY
	# Validate the actual bounded payload. The decoder mutates its input.
	if name.begins_with("slot-") and validate.is_valid():
		var check := decode_text(encoded.get_string_from_utf8(), validate)
		if not check.ok:
			report("Cannot write " + name + ": " + check.error)
			return ERR_INVALID_DATA
	var file := FileAccess.open(target + ".tmp", FileAccess.WRITE)
	if file == null:
		report("Cannot write " + name + ": " + error_string(FileAccess.get_open_error()))
		return FileAccess.get_open_error()
	var stored := file.store_buffer(encoded)
	file.flush()
	var result := file.get_error() if stored else ERR_FILE_CANT_WRITE
	file.close()
	if result != OK:
		report("Cannot write " + name + ": " + error_string(result))
		DirAccess.remove_absolute(target + ".tmp")
	return result

func json_value(value, depth := 0) -> bool:
	if depth > 128: return false
	if value == null or value is bool or value is int or value is String or value is StringName: return true
	if value is float: return is_finite(value)
	if value is Array:
		for item in value:
			if not json_value(item, depth + 1): return false
		return true
	if value is Dictionary:
		for key in value:
			if not (key is String or key is StringName) or not json_value(value[key], depth + 1): return false
		return true
	return false

func read(name: String, validate := Callable()) -> Dictionary:
	if before_access.is_valid(): before_access.call(name)
	last_error = ""
	recovered_backup = false
	incompatible = false
	var target := path(name)
	if not FileAccess.file_exists(target) and not FileAccess.file_exists(target + ".bak"): return {}
	var decoded := decode_file(target, validate) if FileAccess.file_exists(target) else {"ok": false, "error": "The primary file is missing."}
	if decoded.ok: return decoded.data
	# A valid slot from another revision must not silently load older progress.
	if decoded.get("incompatible", false):
		incompatible = true
		report("Cannot load " + name + ": " + decoded.error)
		return {}
	var backup := decode_file(target + ".bak", validate) if FileAccess.file_exists(target + ".bak") else {"ok": false}
	if backup.ok:
		recovered_backup = true
		report("Recovered " + name + " from backup.")
		return backup.data
	report("Cannot load " + name + ": " + str(decoded.error) + " No readable backup is available.")
	return {}

func delete(name: String) -> Error:
	occupancy.erase(name)
	if before_access.is_valid(): before_access.call(name)
	var result := OK
	if name.begins_with("slot-"):
		result = preload("res://addons/rendot/runtime/slot_rotation.gd").new(self, "cycle").delete_slot(name.validate_filename())
	else:
		var target := path(name)
		for suffix in ["", ".bak", ".tmp"]:
			if FileAccess.file_exists(target + suffix):
				var status := DirAccess.remove_absolute(target + suffix)
				if status != OK: result = status
	if result != OK: report("Cannot delete " + name + ": " + error_string(result))
	return result

func occupied(name: String) -> bool:
	return not slot_info(name).is_empty()

static func valid_slot(key) -> bool:
	return key is String and not key.is_empty() and key == key.validate_filename() and key not in [".", ".."]

func transfer_slot(old: String, new: String, move: bool, validate: Callable) -> Error:
	if not valid_slot(old) or not valid_slot(new): return ERR_INVALID_PARAMETER
	if old == new: return OK
	if old.nocasecmp_to(new) == 0: return ERR_INVALID_PARAMETER
	var source := "slot-" + old
	var destination := "slot-" + new
	if not slot_exists(source): return OK
	if before_access.is_valid(): before_access.call(destination)
	var snapshot := read(source, validate)
	if snapshot.is_empty(): return ERR_UNAVAILABLE if incompatible else ERR_FILE_CORRUPT
	var original := path(source) + (".bak" if recovered_backup else "")
	var shot := path(source).get_basename() + ".png"
	if not FileAccess.file_exists(shot) or snapshot.has("thumbnail_sha256") and snapshot.thumbnail_sha256 != FileAccess.get_sha256(shot):
		shot = ""
	var rotation := preload("res://addons/rendot/runtime/slot_rotation.gd").new(self, "cycle", validate)
	return rotation.transfer(source, destination, original, shot, move)

func cycle_slots(prefix: String, count: int, validate: Callable) -> Error:
	if not valid_slot(prefix) or count < 1: return ERR_INVALID_PARAMETER
	return preload("res://addons/rendot/runtime/slot_rotation.gd").new(self, "cycle", validate).cycle(prefix, count)

func slot_names() -> Array[String]:
	var names := {}
	for filename in DirAccess.get_files_at(directory):
		if not filename.begins_with("slot-"): continue
		var primary := filename.trim_suffix(".bak")
		if primary.ends_with(".json"): names[primary.trim_prefix("slot-").trim_suffix(".json")] = true
	var result: Array[String] = []
	result.assign(names.keys())
	result.sort()
	return result

func slot_exists(name: String) -> bool:
	if before_access.is_valid(): before_access.call(name)
	var target := path(name)
	return FileAccess.file_exists(target) or FileAccess.file_exists(target + ".bak")

func slot_stamp(name: String, check_digest := false) -> Dictionary:
	var stamp := []
	var recent := false
	var now := int(Time.get_unix_time_from_system())
	for target in [path(name), path(name) + ".bak"]:
		if FileAccess.file_exists(target):
			var modified := FileAccess.get_modified_time(target)
			recent = recent or modified >= now
			stamp.append([modified, FileAccess.get_size(target)])
		else: stamp.append(null)
	# Godot exposes file times in whole seconds. Hash only while edits can share that stamp.
	var digest := PackedStringArray()
	if recent or check_digest:
		for target in [path(name), path(name) + ".bak"]:
			digest.append(FileAccess.get_sha256(target) if FileAccess.file_exists(target) else "")
	return {"stamp": stamp, "recent": recent, "digest": digest}

func slot_info(name: String, validate := Callable(), revision := [], enqueue := Callable(), allow_preview := false) -> Dictionary:
	if not enqueue.is_valid() and before_access.is_valid(): before_access.call(name)
	var previous: Dictionary = occupancy.get(name, {})
	var entry := slot_stamp(name, previous.get("recent", false))
	if previous.get("stamp") == entry.stamp and previous.get("validator") == validate and previous.get("revision") == revision \
			and (entry.digest.is_empty() or previous.get("digest") == entry.digest):
		previous.recent = entry.recent
		return previous.info
	entry["validator"] = validate
	entry["revision"] = revision
	if enqueue.is_valid() and entry.stamp != [null, null]:
		enqueue.call(name, entry)
		# A preview can paint a slot, but only validation may populate occupancy.
		if allow_preview:
			var target := path(name) if entry.stamp[0] != null else path(name) + ".bak"
			var file := FileAccess.open(target, FileAccess.READ)
			if file != null and file.get_length() <= MAX_FILE_BYTES:
				var preview := SaveHistory.read_preview(file)
				if entry.stamp[0] == null and not preview.is_empty(): preview.get_or_add("thumbnail_sha256", "")
				return preview
		return {}
	entry["info"] = read_slot_info(name, validate)
	entry["incompatible"] = incompatible
	occupancy[name] = entry
	return entry.info

func read_slot_info(name: String, validate: Callable) -> Dictionary:
	var data := read(name, validate)
	var info := {}
	if not data.is_empty():
		info["saved_at"] = data.get("saved_at", 0)
		for field in ["save_name", "game_version", "saved_at_offset", "thumbnail_sha256", "extra_json"]:
			if data.has(field): info[field] = data[field]
		if recovered_backup and not info.has("thumbnail_sha256"): info["thumbnail_sha256"] = ""
	return info

func read_slots(names: Array, validator: RefCounted) -> Dictionary:
	var results := {}
	for name: String in names:
		notices.clear()
		results[name] = {"info": read_slot_info(name, validator.decode_save), "notice": last_error, "incompatible": incompatible}
	return results

func recover_rotations() -> void:
	for kind in ["auto", "quick", "cycle"]:
		var rotation := preload("res://addons/rendot/runtime/slot_rotation.gd").new(self, kind)
		var result := rotation.recover()
		if result != OK and result != ERR_BUSY: report("Cannot recover " + kind + " saves: " + error_string(result))
