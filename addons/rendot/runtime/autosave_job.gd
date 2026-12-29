extends RefCounted
## Serial save work owns a detached capture; it never accesses the VM or scene tree.
const Storage = preload("res://addons/rendot/runtime/storage.gd")
const SaveHistory = preload("res://addons/rendot/runtime/save_history.gd")
var thread: Thread
var store
var data: Dictionary
var thumbnail: Image
var thumbnail_size: Vector2i
var slot := "auto-1"
var slot_count := 0
var rotation: RefCounted
var phase := 0
var checkpoint := 0
var future := 0
var paths := []
var history_packer: SaveHistory
var validator: RefCounted
var finished := false
var error := ""
var warning := ""
var elapsed_ms := 0.0
var started := 0

func start(directory: String, capture: Dictionary, count: int, image: Image, dimensions: Vector2i, threaded := true, save_validator: RefCounted = null, target := "auto-1") -> void:
	store = Storage.new()
	store.directory = directory
	data = capture
	history_packer = SaveHistory.new() if data.get("schema") == 3 else null
	validator = save_validator
	var save_name = capture.get("state", {}).get("variables", {}).get("save_name", "")
	data.get_or_add("save_name", save_name if save_name is String else "")
	thumbnail = image
	thumbnail_size = dimensions
	slot = target
	slot_count = count
	started = Time.get_ticks_usec()
	if threaded and (not OS.has_feature("web") or OS.has_feature("threads")):
		thread = Thread.new()
		if thread.start(run, Thread.PRIORITY_LOW) != OK: thread = null

func run() -> void:
	while not finished: step()

func poll() -> bool:
	if thread != null:
		if thread.is_alive(): return false
		thread.wait_to_finish()
		thread = null
	else:
		var deadline := Time.get_ticks_usec() + 4000
		while not finished and Time.get_ticks_usec() < deadline: step()
	return finished

func finish() -> void:
	if thread != null:
		thread.wait_to_finish()
		thread = null
	else: run()

func affects_slot(name: String) -> bool:
	return name == slot or slot_count > 0 and name.begins_with(slot.trim_suffix("-1") + "-")

func step() -> void:
	match phase:
		0:
			if history_packer != null:
				data.state = history_packer.pack(data.state, ["state"], paths)
				if not data.checkpoints.is_empty() or not data.future.is_empty():
					history_packer.index_variables(data.state.variables)
			phase = 1
		1:
			if history_packer != null and checkpoint < data.checkpoints.size():
				data.checkpoints[checkpoint] = history_packer.pack(data.checkpoints[checkpoint], ["checkpoints", checkpoint], paths)
				checkpoint += 1
			else: phase = 2
		2:
			if history_packer != null and future < data.future.size():
				data.future[future] = history_packer.pack(data.future[future], ["future", future], paths)
				future += 1
			else:
				if history_packer != null: history_packer.finish(data, paths)
				phase = 3
		3:
			if thumbnail != null and not thumbnail.is_empty():
				thumbnail.resize(thumbnail_size.x, thumbnail_size.y, Image.INTERPOLATE_LANCZOS)
			var validate := Callable(validator, "decode_save") if validator != null else Callable()
			if slot_count <= 0:
				write_slot(validate)
				return
			rotation = preload("res://addons/rendot/runtime/slot_rotation.gd").new(store, slot.trim_suffix("-1"), validate)
			rotation.begin(slot_count, data, thumbnail)
			phase = 4
		4:
			rotation.step()
			if rotation.finished:
				complete(rotation.error, rotation.thumbnail_error)

func write_slot(validate: Callable) -> void:
	var name := "slot-" + slot
	var shot: String = store.directory.path_join(name + ".png")
	var pending := shot + ".tmp"
	var thumbnail_error := OK
	data["thumbnail_sha256"] = ""
	if thumbnail != null and not thumbnail.is_empty():
		thumbnail_error = thumbnail.save_png(pending)
		if thumbnail_error == OK:
			data.thumbnail_sha256 = FileAccess.get_sha256(pending)
			if data.thumbnail_sha256.is_empty(): thumbnail_error = ERR_FILE_CANT_READ
	var result: Error = store.write(name, data, validate)
	if result == OK and not data.thumbnail_sha256.is_empty():
		thumbnail_error = DirAccess.rename_absolute(pending, shot)
	if FileAccess.file_exists(pending): DirAccess.remove_absolute(pending)
	complete(result, thumbnail_error)

func complete(result: Error, thumbnail_error := OK) -> void:
	if result != OK: error = "Could not write save: " + error_string(result)
	if not store.last_error.is_empty(): error = store.last_error
	warning = store.save_warning
	if result == OK and thumbnail_error != OK:
		if not warning.is_empty(): warning += ". "
		warning += "Saved without a thumbnail: " + error_string(thumbnail_error)
	finished = true
	elapsed_ms = (Time.get_ticks_usec() - started) / 1000.0
