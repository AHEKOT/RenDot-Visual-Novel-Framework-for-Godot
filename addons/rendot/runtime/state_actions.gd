@tool
extends RefCounted
## Shared native state access for button actions and their selected state.
const Operations = preload("res://addons/rendot/language/value_operations.gd")
const NativeAPI = preload("res://addons/rendot/language/native_api.gd")
const MEMBERSHIP := ["AddToSet", "RemoveFromSet", "ToggleSetMembership"]
const KINDS := MEMBERSHIP + [
	"SetVariable", "SetScreenVariable", "SetLocalVariable", "SetField", "SetDict",
	"ToggleVariable", "ToggleScreenVariable", "ToggleLocalVariable", "ToggleField", "ToggleDict",
	"IncrementVariable", "IncrementScreenVariable", "IncrementLocalVariable", "IncrementField", "IncrementDict",
	"CycleVariable", "CycleScreenVariable", "CycleLocalVariable", "CycleField", "CycleDict",
]

static func parameters(kind: String) -> Array:
	if kind in MEMBERSHIP: return ["set", "value"]
	var fields := ["name"]
	if kind.ends_with("Dict"): fields = ["dict", "key"]
	elif kind.ends_with("Field"): fields = ["object", "field"]
	if kind.begins_with("Set"): fields.append("value")
	elif kind.begins_with("Toggle"): fields.append_array(["true_value", "false_value"])
	elif kind.begins_with("Increment"): fields.append("amount")
	else: fields.append("values")
	return fields

static func shape_error(kind: String, count: int, keywords: Array) -> String:
	var fields := parameters(kind)
	if count > fields.size(): return "Too many positional arguments for " + kind
	var supplied := fields.slice(0, count)
	if kind.begins_with("Cycle"): fields.append_array(["reverse", "loop"])
	for key in keywords:
		if key not in fields or key in supplied: return "Unknown or duplicate argument for %s: %s" % [kind, key]
		supplied.append(key)
	for field in fields:
		if field not in supplied and field not in ["amount", "true_value", "false_value", "reverse", "loop"]:
			return "Missing %s for %s." % [field, kind]
	return ""

static func options(kind: String, args: Array, kwargs: Dictionary) -> Dictionary:
	var problem := shape_error(kind, args.size(), kwargs.keys())
	if not problem.is_empty(): return {"error": problem}
	var fields := parameters(kind)
	var result := kwargs.duplicate()
	for index in args.size(): result[fields[index]] = args[index]
	if kind in MEMBERSHIP:
		if not result.set is Array: return {"error": kind + " requires a native list or set."}
	elif kind.ends_with("Dict"):
		if not (result.dict is Dictionary or result.dict is Array): return {"error": kind + " requires a dictionary or list."}
	elif kind.ends_with("Field"):
		if not result.object is Dictionary or not result.field is String or result.field.is_empty():
			return {"error": kind + " requires a native dictionary and field name."}
	elif not result.name is String or result.name.is_empty():
		return {"error": kind + " requires a nonempty name."}
	if kind.begins_with("Cycle"):
		if not result.get("reverse", false) is bool or not result.get("loop", true) is bool:
			return {"error": "Cycle options reverse and loop require Booleans."}
		if result.values is Dictionary: result.values = result.values.keys()
		elif not result.values is Array: result.values = [result.values]
	return result

static func view_locals(action: Dictionary, state: Dictionary) -> Dictionary:
	if action.has("local_scope"): return state.get("component_locals", {}).get(action.local_scope, {})
	return state.get("locals", {})

static func location(action: Dictionary, variables: Dictionary, locals: Dictionary) -> Dictionary:
	var kind: String = action.get("constructor", "")
	var values := options(kind, action.get("args", []), action.get("kwargs", {}))
	if values.has("error"): return values
	if kind in MEMBERSHIP: return {"owner": values.set, "options": values}
	var owner = variables
	var key = values.get("name")
	if kind.ends_with("Dict"):
		owner = values.dict
		key = values.key
	elif kind.ends_with("Field"):
		owner = values.object
		key = values.field
	elif kind.ends_with("ScreenVariable") or kind.ends_with("LocalVariable"):
		owner = locals
	if not kind.ends_with("Dict") and not kind.ends_with("LocalVariable"):
		if owner is Dictionary and owner.get("native_store_reference") == "store": owner = variables
		var parts: PackedStringArray = key.trim_prefix("store.").split(".")
		for index in parts.size() - 1:
			if not owner is Dictionary or not owner.has(parts[index]): return {"error": "Missing state path: " + key}
			owner = owner[parts[index]]
		key = parts[-1]
	if owner is Dictionary: return {"owner": owner, "key": key, "exists": owner.has(key), "options": values}
	if owner is Array and key is int and key >= -owner.size() and key < owner.size():
		return {"owner": owner, "key": key, "exists": true, "options": values}
	return {"error": kind + " requires an existing state dictionary or list element."}

static func selected(action: Dictionary, variables: Dictionary, locals: Dictionary) -> bool:
	var kind: String = action.constructor
	if kind.begins_with("Cycle") or kind.begins_with("Increment"): return false
	var target := location(action, variables, locals)
	if target.has("error"): return false
	if kind in MEMBERSHIP: return kind == "ToggleSetMembership" and Operations.contains(target.owner, target.options.value)
	if not target.exists: return false
	var value = target.owner[target.key]
	if kind.begins_with("Set"): return Operations.equal(value, target.options.value)
	var true_value = target.options.get("true_value")
	return Operations.equal(value, true_value) if true_value != null else Operations.truth(value)

static func index_of(items: Array, value, reverse := false) -> int:
	for index in items.size():
		var offset := items.size() - 1 - index if reverse else index
		if Operations.equal(items[offset], value): return offset
	return -1

static func change(kind: String, target: Dictionary) -> Dictionary:
	var fields: Dictionary = target.options
	if kind.begins_with("Set"): return {"value": fields.value}
	if not target.exists: return {"error": "Missing state value for " + kind}
	var current = target.owner[target.key]
	if kind.begins_with("Increment"):
		var amount = fields.get("amount", 1)
		return Operations.binary("Add", int(current) if current is bool else current, int(amount) if amount is bool else amount)
	if kind.begins_with("Cycle"):
		var items: Array = fields.values
		if items.is_empty(): return {"error": "Cannot cycle through empty values."}
		var reverse: bool = fields.get("reverse", false)
		var position := index_of(items, current, reverse)
		var first := items.size() - 1 if reverse else 0
		var next := first if position < 0 else position + (-1 if reverse else 1)
		if next < 0 or next >= items.size():
			if not fields.get("loop", true): return {"error": "Cycle has reached its last value."}
			next = first
		return {"value": items[next]}
	var on = fields.get("true_value")
	if on == null: return {"value": not Operations.truth(current)}
	return {"value": fields.get("false_value") if Operations.equal(current, on) else on}

static func sensitive(action: Dictionary, variables: Dictionary, locals: Dictionary) -> bool:
	var kind: String = action.constructor
	if kind.begins_with("Set") or kind.begins_with("Toggle"): return true
	var target := location(action, variables, locals)
	if target.has("error"): return false
	if kind in MEMBERSHIP: return Operations.contains(target.owner, target.options.value) == (kind == "RemoveFromSet")
	return not change(kind, target).has("error")

static func perform(action: Dictionary, variables: Dictionary, locals: Dictionary, guard := Callable()) -> String:
	var target := location(action, variables, locals)
	if target.has("error"): return target.error
	var kind: String = action.constructor
	if kind in MEMBERSHIP:
		var items: Array = target.owner
		var value = target.options.value
		var index := index_of(items, value)
		if items.is_read_only(): return "Cannot change a read-only collection."
		if index >= 0:
			if kind != "AddToSet": items.remove_at(index)
		elif kind != "RemoveFromSet":
			if items.size() >= Operations.MAX_ITEMS: return "Collection exceeds the native size limit."
			var problem := NativeAPI.assignment_problem(items, items.size(), value, guard)
			if not problem.is_empty(): return problem
			items.append(value)
		return ""
	var result := change(kind, target)
	if result.has("error"): return result.error
	return write(target, result.value, guard)

static func write(target: Dictionary, value, guard: Callable) -> String:
	var problem := NativeAPI.assignment_problem(target.owner, target.key, value, guard)
	if not problem.is_empty(): return problem
	target.owner[target.key] = value
	return ""

static func binding_locals(kind: String, descriptor: Dictionary, host) -> Dictionary:
	if not (kind.begins_with("LocalVariable") or kind.begins_with("ScreenVariable")): return {}
	if descriptor.has("local_scope"): return view_locals(descriptor, host.state)
	if kind.begins_with("LocalVariable"): return host.local_state
	return host.state.get("locals", host.local_state)

static func binding_location(kind: String, args: Array, player, locals: Dictionary) -> Dictionary:
	var setter := "Set" + kind.trim_suffix("Value").trim_suffix("Input")
	var count := 2 if setter in ["SetField", "SetDict"] else 1
	var target := location({"constructor": setter, "args": args.slice(0, count) + [null]}, player.vm.variables, locals)
	if target.has("error"): return target
	if not target.exists: return {"error": "Missing bound value: " + str(target.key)}
	return target

static func update_binding(kind: String, args: Array, player, locals: Dictionary, value) -> String:
	if kind.begins_with("Variable") or kind.begins_with("ScreenVariable"):
		return write_binding(player, args[0], value, locals if kind.begins_with("Screen") else null)
	var target := binding_location(kind, args, player, locals)
	if target.has("error"): return target.error
	return write(target, value, player.vm.assignment_error)

static func write_binding(player, path: String, value, locals = null) -> String:
	var target := location({"constructor": "SetVariable" if locals == null else "SetScreenVariable", "args": [path, value]}, player.vm.variables, {} if locals == null else locals)
	if target.has("error"): return target.error
	if not target.exists: return "Missing input variable: " + path
	var field := path.trim_prefix("store.")
	var contract: Dictionary = player.vm.program.get("state_schema", {}).get(field, {}) if locals == null else {}
	if value is float and contract.get("type") == TYPE_INT and is_finite(value) and value >= float(Operations.MINIMUM) and value < float(Operations.MAXIMUM) and value == floor(value):
		value = int(value)
	if value is String:
		if contract.get("type") == TYPE_INT and preload("res://addons/rendot/runtime/json_numbers.gd").integer_text_valid(value):
			value = value.to_int()
		elif contract.get("type") == TYPE_FLOAT and value.is_valid_float() and is_finite(value.to_float()):
			value = value.to_float()
	var problem := write(target, value, player.vm.assignment_error)
	if problem.is_empty() and locals == null and player.main_menu:
		var root := field.get_slice(".", 0)
		if root != "persistent": player.vm.start_variables[root] = player.vm.variables[root]
	return problem
