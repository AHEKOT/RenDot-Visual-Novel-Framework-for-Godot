@tool
extends RefCounted
## An atomic directory claim with a process marker for recovery after a crash.
static var local_writers := {}
static var local_mutex := Mutex.new()
var directory := ""
var marker := ""

func acquire(path: String) -> Error:
	if not directory.is_empty(): return ERR_BUSY
	var lock := ProjectSettings.globalize_path(path).simplify_path()
	if not OS.has_feature("pc"):
		local_mutex.lock()
		var busy := local_writers.has(lock)
		if not busy:
			local_writers[lock] = true
			directory = lock
		local_mutex.unlock()
		return ERR_BUSY if busy else OK
	return acquire_directory(lock, str(OS.get_process_id()), owner_exited)

func acquire_directory(path: String, owner_name: String, expired: Callable) -> Error:
	if not directory.is_empty(): return ERR_BUSY
	var lock := ProjectSettings.globalize_path(path).simplify_path()
	var pending := "%s-%s-%d" % [lock, owner_name, get_instance_id()]
	var error := DirAccess.make_dir_absolute(pending)
	if error != OK: return error
	var owner := FileAccess.open(pending.path_join(owner_name), FileAccess.WRITE)
	if owner == null:
		error = FileAccess.get_open_error()
		DirAccess.remove_absolute(pending)
		return error
	owner.close()
	# Publish the owner and directory together so another writer cannot replace it.
	error = DirAccess.rename_absolute(pending, lock)
	if error != OK:
		for previous in DirAccess.get_files_at(lock):
			if expired.call(previous): DirAccess.remove_absolute(lock.path_join(previous))
		DirAccess.remove_absolute(lock)
		error = DirAccess.rename_absolute(pending, lock)
	if error != OK:
		DirAccess.remove_absolute(pending.path_join(owner_name))
		DirAccess.remove_absolute(pending)
		return ERR_BUSY if DirAccess.dir_exists_absolute(lock) else error
	marker = lock.path_join(owner_name)
	directory = lock
	return OK

static func owner_exited(pid: String) -> bool:
	if not pid.is_valid_int() or pid.to_int() <= 0 or pid.to_int() == OS.get_process_id(): return false
	# Godot's process tracking only covers child processes.
	var output := []
	if OS.get_name() == "Windows":
		var executable := OS.get_environment("SystemRoot").path_join("System32/tasklist.exe")
		if not executable.is_absolute_path(): return false
		var result := OS.execute(executable, ["/FI", "PID eq " + pid, "/FO", "CSV", "/NH"], output, true)
		var listing := "".join(output).strip_edges()
		return result == 0 and not listing.is_empty() and not listing.begins_with('"')
	var result := OS.execute("/usr/bin/env", ["LC_ALL=C", "/bin/kill", "-0", pid], output, true)
	return result == 1 and not output.is_empty() and "No such process" in str(output[0])

func release() -> void:
	if directory.is_empty(): return
	if marker.is_empty():
		local_mutex.lock()
		local_writers.erase(directory)
		local_mutex.unlock()
	elif DirAccess.remove_absolute(marker) == OK:
		DirAccess.remove_absolute(directory)
	directory = ""
	marker = ""
