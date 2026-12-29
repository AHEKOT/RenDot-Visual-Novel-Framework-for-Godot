@tool
extends Resource
## Compiled story data and its instruction ranges. Each session owns its metadata.
const StoryModule = preload("res://addons/rendot/runtime/story_module.gd")
const StoryInstruction = preload("res://addons/rendot/runtime/story_instruction.gd")
const MAX_CACHED_MODULES := 8

@export_storage var version: int
@export_storage var program_hash: String
# Flat instructions are retained for reading compiled stories published before modules.
@export_storage var instructions: Array[Dictionary] = []
@export_storage var modules: Array[StoryModule] = []
@export_storage var module_paths := PackedStringArray()
@export_storage var module_ends := PackedInt32Array()
@export_storage var module_media: Array[Dictionary] = []
@export_storage var modules_by_source: Dictionary[String, int] = {}
@export_storage var labels: Dictionary[String, int] = {}
@export_storage var metadata: Dictionary = {}

var loaded_modules: Dictionary[String, StoryModule] = {}
var latest_module := ""
var module_lock := Mutex.new()

static func fingerprint(compiled: Dictionary) -> String:
	var content := compiled.duplicate(true)
	for field in ["hash", "dialogue_ids", "source_hashes", "label_lines", "errors", "stage_call_layers", "stage_call_images", "continuations", "media_by_source", "screen_prediction", "world_shots", "localized_media", "localized_only_audio", "localized_audio_paths"]: content.erase(field)
	for group in ["instructions", "native_initialization", "native_defaults"]:
		for record in content.get(group, []):
			for field in ["line", "origin", "story_id", "voice_asset", "choice_story_ids"]: record.erase(field)
	for group in ["images", "transforms"]:
		for record in content.get(group, {}).values():
			for field in ["line", "source_origin"]: record.erase(field)
	return JSON.stringify(content, "", true, true).sha256_text()

func set_program(program: Dictionary) -> void:
	version = program.version
	program_hash = program.hash
	instructions.clear()
	modules.clear()
	module_paths.clear()
	module_ends.clear()
	module_media.clear()
	modules_by_source.clear()
	loaded_modules.clear()
	latest_module = ""
	var module: StoryModule
	for op: Dictionary in program.instructions:
		if module == null or module.source_file != op.file:
			module = StoryModule.new()
			module.source_file = op.file
			module.resource_name = op.file
			modules.append(module)
		module.instructions.append(op)
	labels.assign(program.labels)
	metadata = program.duplicate()
	for key in ["version", "hash", "instructions", "labels"]: metadata.erase(key)

func get_program(segmented := false) -> Dictionary:
	var program := metadata.duplicate(true)
	program["version"] = version
	program["hash"] = program_hash
	program["labels"] = labels.duplicate()
	if module_paths.is_empty():
		var previous: Array[Dictionary] = []
		for module in modules:
			for index in module.instruction_count(): previous.append(module.instruction(index))
		program["instructions"] = (instructions if modules.is_empty() else previous).duplicate(true)
	else:
		if not ranges_valid(): return {}
		program["instruction_source"] = self
		program["instructions"] = [] if segmented else materialize(program)
		if not segmented:
			program.erase("instruction_source")
			if program.instructions.size() != module_ends[-1]: return {}
	return program

func ranges_valid() -> bool:
	if module_paths.size() != module_ends.size(): return false
	if not module_media.is_empty() and module_media.size() != module_paths.size(): return false
	var previous := 0
	for end in module_ends:
		if end <= previous: return false
		previous = end
	return true

func module_start(index: int) -> int:
	return module_ends[index - 1] if index > 0 else 0

func read_module(index: int, cached_only := false) -> StoryModule:
	if index < 0 or index >= module_paths.size(): return null
	var path := module_paths[index]
	module_lock.lock()
	var module: StoryModule = loaded_modules.get(path)
	if module == null and not cached_only:
		module = ResourceLoader.load(path, "Resource") as StoryModule
		if module != null and module.instruction_count() != module_ends[index] - module_start(index): module = null
	if not cached_only and module != null and path != latest_module:
		# Keep the least recently used module first in insertion order.
		loaded_modules.erase(path)
		loaded_modules[path] = module
		latest_module = path
		if loaded_modules.size() > MAX_CACHED_MODULES: loaded_modules.erase(loaded_modules.keys()[0])
	module_lock.unlock()
	return module

static func instruction_count(program: Dictionary) -> int:
	var source: Resource = program.get("instruction_source")
	return source.module_ends[-1] if source != null else program.get("instructions", []).size()

static func instruction(program: Dictionary, index: int, prediction := false) -> Dictionary:
	if index < 0 or index >= instruction_count(program): return {}
	return instruction_at(program, local_address(program, index), prediction)

static func local_address(program: Dictionary, index: int, current := Vector2i.ZERO) -> Vector2i:
	var source: Resource = program.get("instruction_source")
	if source == null or index < 0: return Vector2i(0, index)
	var slot := current.x
	if slot >= 0 and slot < source.module_ends.size() and index < source.module_ends[slot]:
		var start: int = source.module_start(slot)
		if index >= start: return Vector2i(slot, index - start)
	slot = source.module_ends.bsearch(index + 1)
	return Vector2i(slot, index - source.module_start(slot))

static func global_address(program: Dictionary, address: Vector2i) -> int:
	var source: Resource = program.get("instruction_source")
	return address.y if source == null or address.y < 0 else int(source.module_start(address.x)) + address.y

static func instruction_at(program: Dictionary, address: Vector2i, prediction := false) -> Dictionary:
	if address.y < 0: return {}
	var source: Resource = program.get("instruction_source")
	if source == null: return program.instructions[address.y] if address.y < program.instructions.size() else {}
	var module: StoryModule = source.read_module(address.x, prediction and not source.module_media.is_empty())
	if module == null or address.y >= module.instruction_count(): return {}
	return module.instruction(address.y, source.module_start(address.x))

static func entry_at(program: Dictionary, address: Vector2i, module: StoryModule) -> StoryInstruction:
	if module != null: return module.entry(address.y)
	if program.has("instruction_source"): return null
	var values := instruction_at(program, address)
	if values.is_empty(): return null
	var entry := StoryInstruction.new()
	entry.read_record(values)
	return entry

static func materialize(program: Dictionary) -> Array:
	var source: Resource = program.get("instruction_source")
	if source == null: return program.get("instructions", []).duplicate(true)
	var result: Array[Dictionary] = []
	for index in source.module_paths.size():
		var module: StoryModule = source.read_module(index)
		if module == null: return []
		for offset in module.instruction_count():
			var record := module.instruction(offset, source.module_start(index))
			if record.is_empty(): return []
			result.append(record)
	return result.duplicate(true)

static func media_for_file(program: Dictionary, file: String) -> PackedStringArray:
	var source: Resource = program.get("instruction_source")
	if source != null and source.modules_by_source.has(file):
		var slot: int = source.modules_by_source[file]
		if not source.module_media.is_empty(): return StoryModule.resolve_media(source.module_media[slot])
		var module: StoryModule = source.read_module(slot)
		if module != null: return module.media_paths()
	return PackedStringArray(program.get("media_by_source", {}).get(file, []))

static func media_for_address(program: Dictionary, index: int) -> PackedStringArray:
	var source: Resource = program.get("instruction_source")
	if source == null or source.module_media.is_empty(): return []
	return StoryModule.resolve_media(source.module_media[local_address(program, index).x])

static func load_resource(path: String) -> Resource:
	if path.is_empty() or not FileAccess.file_exists(path): return null
	var resource := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as Resource
	return resource if resource != null and resource.get_script() == load("res://addons/rendot/runtime/story_program.gd") else null

static func read(path: String, segmented := false) -> Dictionary:
	if path.is_empty() or not FileAccess.file_exists(path): return {}
	if path.get_extension() == "res":
		var resource := load_resource(path)
		return resource.get_program(segmented) if resource != null else {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}
