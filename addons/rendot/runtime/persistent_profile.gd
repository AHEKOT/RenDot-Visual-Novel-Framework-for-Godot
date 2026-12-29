extends RefCounted

const Runner = preload("res://addons/rendot/runtime/program_runner.gd")
const Numbers = preload("res://addons/rendot/runtime/json_numbers.gd")

static func decode(data: Dictionary) -> bool:
	if not data.get("values") is Dictionary: return false
	if not Numbers.restore(data, data.get("integer_paths", [])): return false
	var changed = data.get("changed", {})
	if not changed is Dictionary: return false
	for stamp in changed.values():
		if not stamp is int or stamp < 0: return false
	return values_error(data.values).is_empty()

static func values_error(values: Dictionary) -> String:
	if not Runner.NativeAPI.state_value_valid(values): return "Persistent variables require finite serializable data."
	return Runner.persistent_error(values)

static func encode(values: Dictionary, changed := {}) -> Dictionary:
	var data := {"values": values}
	if not changed.is_empty(): data["changed"] = changed
	var paths := []
	Numbers.collect(data, [], paths)
	data["integer_paths"] = paths
	return data
