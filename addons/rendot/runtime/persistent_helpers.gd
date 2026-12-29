@tool
extends "res://addons/rendot/runtime/native_extension.gd"
## Native operations shared by authored and imported persistent flag helpers.
const Values = preload("res://addons/rendot/language/value_operations.gd")

func rules() -> Dictionary:
	return {}

func call_names() -> PackedStringArray:
	return PackedStringArray(rules().keys())

func invoke(name: String, args: Array, kwargs: Dictionary, runner) -> Dictionary:
	var rule: Dictionary = rules().get(name, {})
	if rule.is_empty(): return {"handled": false}
	var result := {"handled": true, "value": null}
	var parameter: String = rule.get("parameter", "")
	var key = null
	if not parameter.is_empty() and args.size() == 1 and kwargs.is_empty():
		key = args[0]
	elif not parameter.is_empty() and args.is_empty() and kwargs.size() == 1 and kwargs.has(parameter):
		key = kwargs[parameter]
	elif not parameter.is_empty() or not args.is_empty() or not kwargs.is_empty():
		runner.expressions.fail("Invalid arguments for " + name + ".")
		return result
	var table_names: Array = rule.get("writes", []).map(func(write): return write.table)
	if rule.has("table") and rule.op != "size": table_names.append(rule.table)
	for table_name in table_names:
		if not runner.persistent.get(table_name) is Dictionary:
			runner.expressions.fail("Expected a dictionary at persistent." + table_name + " for " + name + ".")
			return result
	match rule.op:
		"get":
			result.value = runner.persistent[rule.table].get(key, rule.fallback)
		"write":
			for write in rule.writes:
				var table: Dictionary = runner.persistent[write.table]
				if table.has(key):
					table[key] = write.value
					if write.flush: runner.call_adapter("storage.flush", [], {})
		"size":
			var collection = rule.keys if rule.has("keys") else runner.persistent.get(rule.table)
			if collection is String: result.value = collection.length()
			elif collection is Array or collection is Dictionary: result.value = collection.size()
			else: runner.expressions.fail("len requires a string or collection for " + name + ".")
		"count":
			var table: Dictionary = runner.persistent[rule.table]
			var values: Array = rule.keys.map(func(item): return table.get(item, rule.fallback)) if rule.has("keys") else table.values()
			result.value = values.filter(Values.truth).size()
	return result
