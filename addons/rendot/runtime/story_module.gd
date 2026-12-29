@tool
extends Resource
## Executable instructions contributed by one source file, in program order.

const Instruction = preload("res://addons/rendot/runtime/story_instruction.gd")
const FORMAT_VERSION := 6

@export_storage var source_file: String
@export_storage var local_addresses := false
@export_storage var instructions: Array[Dictionary] = []
@export_storage var records: Array[Instruction] = []
@export_storage var media: Dictionary[String, String] = {}

func localize(first_index: int) -> void:
	for index in instructions.size():
		var record := relocate(instructions[index], -first_index)
		record.id = "%s:%d" % [source_file, index]
		instructions[index] = record
	local_addresses = true

func encode() -> void:
	for values in instructions:
		var record := Instruction.new()
		record.read_record(values)
		records.append(record)
	instructions.clear()

func instruction_count() -> int:
	return instructions.size() if records.is_empty() else records.size()

func matches_instructions(expected: Array[Dictionary]) -> bool:
	if records.size() != expected.size(): return false
	for index in expected.size():
		if records[index] == null or records[index].to_record() != expected[index]: return false
	return true

func entry(index: int) -> Instruction:
	if index < 0 or index >= instruction_count(): return null
	if not records.is_empty(): return records[index]
	var result := Instruction.new()
	result.read_record(instructions[index])
	return result

func instruction(index: int, first_index := 0) -> Dictionary:
	var values: Dictionary
	if records.is_empty(): values = instructions[index]
	elif records[index] != null: values = records[index].to_record()
	return global_record(values, first_index, index)

func global_record(values: Dictionary, first_index: int, index: int) -> Dictionary:
	if values.is_empty() or not local_addresses or first_index == 0: return values
	var result := relocate(values, first_index)
	result.id = "%s:%d" % [source_file, first_index + index]
	return result

static func relocate(record: Dictionary, offset: int) -> Dictionary:
	var result := record.duplicate()
	if result.next >= 0: result.next += offset
	if result.has("branches"):
		var branches: Array = result.branches.duplicate(true)
		for branch in branches:
			if branch[1] >= 0: branch[1] += offset
		result.branches = branches
	if result.has("choices"):
		var choices: Array = result.choices.duplicate(true)
		for choice in choices:
			if choice.target >= 0: choice.target += offset
		result.choices = choices
	return result

func media_paths() -> PackedStringArray:
	return resolve_media(media)

static func resolve_media(dependencies: Dictionary) -> PackedStringArray:
	var result := PackedStringArray()
	for fallback: String in dependencies:
		var uid := ResourceUID.text_to_id(dependencies[fallback])
		var path := ResourceUID.get_id_path(uid) if ResourceUID.has_id(uid) else fallback
		result.append(path if ResourceLoader.exists(path) else fallback)
	return result
