@tool
extends RefCounted
## Callers own locking, revision checks and backup policy.
static func write(path: String, bytes: PackedByteArray) -> Error:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null: return FileAccess.get_open_error()
	var stored := file.store_buffer(bytes)
	file.flush()
	var status := file.get_error() if stored else ERR_FILE_CANT_WRITE
	file.close()
	return status

static func publish(path: String, bytes: PackedByteArray) -> Error:
	var temp := "%s.%d-%d.tmp" % [path, OS.get_process_id(), Time.get_ticks_usec()]
	var status := write(temp, bytes)
	if status == OK: status = DirAccess.rename_absolute(temp, path)
	if status != OK and FileAccess.file_exists(temp): DirAccess.remove_absolute(temp)
	return status
