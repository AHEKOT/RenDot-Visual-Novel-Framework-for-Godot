extends RefCounted
## Record each rename before moving a file so an interrupted rotation can be undone.
const WriterLock = preload("res://addons/rendot/runtime/writer_lock.gd")
static var process_token := Crypto.new().generate_random_bytes(8).hex_encode()
var store
var prefix: String
var transaction: String
var lock_path: String
var owner: String
var writer := WriterLock.new()
var remaining: int
var head_slot: int
var move_count := 0
var finished := false
var error := OK
var validate: Callable
var thumbnail_error := OK

func _init(storage, kind: String, validator := Callable()) -> void:
	store = storage
	validate = validator
	prefix = "slot-" + kind + "-"
	transaction = store.directory.path_join("." + prefix + "rotation")
	if kind == "cycle": prefix = "slot-"
	lock_path = transaction + ".lock"
	owner = "%d-%s" % [OS.get_process_id(), process_token]

func owner_exited(entry: String) -> bool:
	var pid_text := entry.get_slice("-", 0)
	if not pid_text.is_valid_int() or int(pid_text) < 0: return false
	if int(pid_text) == OS.get_process_id(): return entry != owner
	# Outside desktop platforms the app's storage is local to its sandbox.
	return not OS.has_feature("pc") or WriterLock.owner_exited(pid_text)

func open_transaction() -> bool:
	error = writer.acquire_directory(lock_path, owner, owner_exited)
	if error != OK: return false
	error = recover_transaction()
	if error == OK: error = DirAccess.make_dir_absolute(transaction)
	if error != OK: writer.release()
	return error == OK

func cycle(family: String, count: int) -> Error:
	if not open_transaction(): return error
	var indices := []
	for key in store.slot_names():
		if not key.begins_with(family): continue
		var number: String = key.trim_prefix(family)
		if not number.is_valid_int(): continue
		var index := number.to_int()
		if index <= 0 or index >= count or str(index) != number: continue
		if store.read(prefix + key, validate).is_empty():
			error = ERR_UNAVAILABLE if store.incompatible else ERR_FILE_CORRUPT
			break
		indices.append(index)
	indices.sort()
	indices.reverse()
	for index in indices:
		if error != OK: break
		var source := prefix + family + str(index)
		var target := prefix + family + str(index + 1)
		store.occupancy.erase(source)
		store.occupancy.erase(target)
		for suffix in [".json.bak", ".json", ".png"]:
			replace_file(target + suffix, store.directory.path_join(source + suffix))
	finish(error == OK)
	return error

func transfer(source: String, destination: String, original: String, shot: String, move: bool) -> Error:
	if not open_transaction(): return error
	# Keep the exact numeric metadata and commit both slots and their previews together.
	var staged := transaction.path_join("new.json")
	error = DirAccess.copy_absolute(original, staged)
	if error == OK and not store.decode_file(staged, validate).ok: error = ERR_FILE_CORRUPT
	if error == OK and not shot.is_empty(): error = DirAccess.copy_absolute(shot, transaction.path_join("new.png"))
	var target: String = store.path(destination)
	if error == OK and FileAccess.file_exists(target):
		var previous: Dictionary = store.decode_file(target, validate)
		replace_file(destination + ".json" + (".bak" if previous.ok else store.rejected_suffix(previous)), target)
	replace_file(destination + ".json", staged)
	replace_file(destination + ".png", transaction.path_join("new.png"))
	if move:
		if original == store.path(source) + ".bak" and FileAccess.file_exists(store.path(source)):
			replace_file(source + ".json" + store.rejected_suffix({}), store.path(source))
		stage_removal(source)
	finish(error == OK)
	store.occupancy.erase(destination)
	if move: store.occupancy.erase(source)
	return error

func stage_removal(name: String) -> void:
	for suffix in [".json", ".json.bak", ".json.tmp", ".png"]:
		replace_file(name + suffix, "")

func delete_slot(name: String) -> Error:
	if not open_transaction(): return error
	stage_removal(name)
	finish(error == OK)
	return error

func begin(count: int, data: Dictionary, thumbnail: Image) -> void:
	if not open_transaction():
		finished = true
		return
	remaining = count
	head_slot = 2 if count > 1 else 1
	move_count = 0
	var head: String = store.path(prefix + "1")
	var payload := data.duplicate()
	payload["thumbnail_sha256"] = ""
	if thumbnail != null and not thumbnail.is_empty():
		var shot := transaction.path_join("new.png")
		thumbnail_error = thumbnail.save_png(shot)
		if thumbnail_error == OK:
			payload.thumbnail_sha256 = FileAccess.get_sha256(shot)
			if payload.thumbnail_sha256.is_empty(): thumbnail_error = ERR_FILE_CANT_READ
		if thumbnail_error != OK and FileAccess.file_exists(shot): DirAccess.remove_absolute(shot)
	error = store.encode_temp(head, payload, validate)
	if error == OK: error = DirAccess.rename_absolute(head + ".tmp", transaction.path_join("new.json"))
	if error != OK: finish(false)

func step() -> void:
	if finished: return
	var name := prefix + str(remaining)
	if remaining > 1:
		var source := prefix + str(remaining - 1)
		var has_save := FileAccess.file_exists(store.path(source)) or FileAccess.file_exists(store.path(source) + ".bak")
		for suffix in [".json.bak", ".json", ".png"]:
			replace_file(name + suffix, store.directory.path_join(source + suffix) if has_save else "")
	else:
		var head: String = store.path(prefix + str(head_slot))
		var backup := name + ".json.bak"
		if FileAccess.file_exists(head):
			var decoded: Dictionary = store.decode_file(head, validate)
			var valid: bool = decoded.ok
			var previous: String = backup if valid else name + ".json" + store.rejected_suffix(decoded)
			if head_slot == 1: replace_file(previous, head)
			else: copy_head(previous, head)
			if not valid and head_slot == 2: copy_head(backup, head + ".bak")
		elif head_slot == 2:
			copy_head(backup, head + ".bak")
		replace_file(name + ".json", transaction.path_join("new.json"))
		replace_file(name + ".png", transaction.path_join("new.png"))
	remaining -= 1
	if error != OK or remaining == 0: finish(error == OK)

func replace_file(filename: String, source: String) -> void:
	if error != OK: return
	var target: String = store.directory.path_join(filename)
	if DirAccess.dir_exists_absolute(target):
		error = ERR_ALREADY_EXISTS
		return
	if FileAccess.file_exists(target):
		error = move_file(target, transaction.path_join(filename))
	if error == OK and FileAccess.file_exists(source):
		error = move_file(source, target)

func copy_head(filename: String, source: String) -> void:
	if error != OK or not FileAccess.file_exists(source): return
	# The old head is already in slot two. It also supplies the new head's backup.
	var staged := transaction.path_join("copy-" + filename)
	error = DirAccess.copy_absolute(source, staged)
	if error == OK: replace_file(filename, staged)

func move_file(source: String, target: String) -> Error:
	var root: String = store.directory.trim_suffix("/") + "/"
	var temporary := transaction.path_join("move.tmp")
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null: return FileAccess.get_open_error()
	var stored := file.store_var([source.trim_prefix(root), target.trim_prefix(root)])
	file.flush()
	var status := file.get_error() if stored else ERR_FILE_CANT_WRITE
	file.close()
	if status != OK: return status
	var record := transaction.path_join("move-%06d" % move_count)
	status = DirAccess.rename_absolute(temporary, record)
	if status != OK: return status
	move_count += 1
	return DirAccess.rename_absolute(source, target)

func finish(commit: bool) -> void:
	if commit:
		var marker := FileAccess.open(transaction.path_join("committed"), FileAccess.WRITE)
		if marker == null: error = FileAccess.get_open_error()
		else: marker.close()
	var cleanup := recover_transaction()
	writer.release()
	if cleanup != OK: store.report("Save rotation needs recovery in " + transaction + ": " + error_string(cleanup))
	if error == OK and not commit: error = FAILED
	finished = true

func recover() -> Error:
	if not DirAccess.dir_exists_absolute(transaction): return OK
	var result := writer.acquire_directory(lock_path, owner, owner_exited)
	if result != OK: return result
	result = recover_transaction()
	writer.release()
	return result

func recover_transaction() -> Error:
	if not DirAccess.dir_exists_absolute(transaction): return OK
	var committed := FileAccess.file_exists(transaction.path_join("committed"))
	if not committed:
		var records := DirAccess.get_files_at(transaction)
		records.sort()
		for index in range(records.size() - 1, -1, -1):
			if not records[index].begins_with("move-"): continue
			var status := undo_move(transaction.path_join(records[index]))
			if status != OK: return status
	for entry in DirAccess.get_files_at(transaction):
		if entry == "committed": continue
		var original := transaction.path_join(entry)
		var result := OK
		if committed or entry in ["new.json", "new.png", "move.tmp"] or entry.begins_with("copy-" + prefix):
			result = DirAccess.remove_absolute(original)
		else:
			# Recover a rotation interrupted before the move journal was introduced.
			if not entry.begins_with(prefix): return ERR_FILE_CORRUPT
			var target: String = store.directory.path_join(entry.trim_suffix(".absent"))
			if entry.ends_with(".absent"):
				if FileAccess.file_exists(target): result = DirAccess.remove_absolute(target)
				if result == OK: result = DirAccess.remove_absolute(original)
			else: result = DirAccess.rename_absolute(original, target)
		if result != OK: return result
	if committed:
		var result := DirAccess.remove_absolute(transaction.path_join("committed"))
		if result != OK: return result
	return DirAccess.remove_absolute(transaction)

func undo_move(record: String) -> Error:
	var file := FileAccess.open(record, FileAccess.READ)
	if file == null: return FileAccess.get_open_error()
	var move = file.get_var(false)
	file.close()
	if not move is Array or move.size() != 2: return ERR_FILE_CORRUPT
	var paths := PackedStringArray()
	for path in move:
		if not path is String or "\\" in path or ":" in path: return ERR_FILE_CORRUPT
		var name: String = path.get_file()
		if path == name:
			if not name.begins_with(prefix): return ERR_FILE_CORRUPT
		elif path != transaction.get_file().path_join(name) \
				or not (name.begins_with(prefix) or name.begins_with("copy-" + prefix) or name in ["new.json", "new.png"]):
			return ERR_FILE_CORRUPT
		paths.append(store.directory.path_join(path))
	var has_source := FileAccess.file_exists(paths[0])
	var has_target := FileAccess.file_exists(paths[1])
	if has_source == has_target: return ERR_FILE_CORRUPT
	var status := OK if has_source else DirAccess.rename_absolute(paths[1], paths[0])
	return DirAccess.remove_absolute(record) if status == OK else status
