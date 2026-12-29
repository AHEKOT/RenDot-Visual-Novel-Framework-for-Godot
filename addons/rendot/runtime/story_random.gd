@tool
extends RefCounted
## Godot instance randomness with JSON-exact state and shared call validation.
const PARAMETERS := {"float": [], "sample": ["population", "k"], "uniform": ["a", "b"], "randrange": ["start", "stop", "step"], "integer": ["a", "b"], "choice": ["seq"], "shuffle": ["x"], "seed": ["a"], "state": [], "restore": ["state"]}
var generator := RandomNumberGenerator.new()

static func shape_error(method: String, count: int, keywords: Array) -> String:
	var names: Array = PARAMETERS.get(method, [])
	if not PARAMETERS.has(method) or count > names.size(): return "Unsupported random service arguments: " + method
	var supplied := names.slice(0, count)
	for key in keywords:
		if key not in names or key in supplied: return "Unknown or duplicate random argument: " + str(key)
		supplied.append(key)
	if method == "randrange":
		if "start" not in supplied or "step" in supplied and "stop" not in supplied: return "randrange requires start and an optional stop and step."
		return ""
	if method != "seed" and supplied.size() != names.size(): return "Missing random arguments: " + method
	return ""

static func arguments(method: String, args: Array, kwargs: Dictionary) -> Array:
	var values := args.duplicate()
	var names: Array = PARAMETERS[method]
	for index in range(args.size(), names.size()): values.append(kwargs.get(names[index]))
	if method == "randrange":
		if args.size() < 2 and not kwargs.has("stop"): return [0, values[0], 1]
		if args.size() < 3 and not kwargs.has("step"): values[2] = 1
	return values

static func state_valid(value) -> bool:
	if not value is Dictionary or value.size() != 3 or value.get("version") != 1: return false
	for key in ["seed", "state"]:
		var number = value.get(key)
		if not number is String or not number.is_valid_int() or str(number.to_int()) != number: return false
	return true

static func value_error(method: String, args: Array, kwargs: Dictionary) -> String:
	var problem := shape_error(method, args.size(), kwargs.keys())
	if not problem.is_empty(): return problem
	var values := arguments(method, args, kwargs)
	match method:
		"uniform":
			if not values.all(func(item): return (item is int or item is float) and is_finite(float(item))): return "Uniform bounds require finite numbers."
		"randrange":
			if not values.all(func(item): return item is int and item >= -2147483648 and item <= 2147483647): return "randrange requires signed 32-bit integers."
			if values[2] == 0 or (values[0] >= values[1] if values[2] > 0 else values[0] <= values[1]): return "randrange requires a nonempty range and a nonzero step."
		"sample":
			if not (values[0] is Array or values[0] is String) or not preload("res://addons/rendot/language/native_api.gd").state_value_valid(values[0]): return "Random sample requires a serializable list or string."
			var size: int = values[0].size() if values[0] is Array else values[0].length()
			if not values[1] is int or values[1] < 0 or values[1] > mini(size, 1000000): return "Sample size exceeds the population or native collection limit."
		"integer":
			if not values.all(func(item): return item is int and item >= -2147483648 and item <= 2147483647) or values[0] > values[1]: return "Random integer bounds require ordered signed 32-bit integers."
		"choice":
			if not (values[0] is Array or values[0] is String) or values[0].is_empty() or not preload("res://addons/rendot/language/native_api.gd").state_value_valid(values[0]): return "Random choice requires a nonempty string or serializable list."
		"shuffle":
			if not values[0] is Array or not preload("res://addons/rendot/language/native_api.gd").state_value_valid(values[0]): return "Random shuffle requires a serializable list."
		"seed":
			if values[0] != null and not values[0] is int: return "Random seeds require an integer or None. Adapt Python string, byte and floating seeds explicitly."
		"restore":
			if not state_valid(values[0]): return "Random state requires an unchanged native state record."
	return ""

func state() -> Dictionary:
	# Decimal strings preserve all 64 bits through Godot JSON's float parser.
	return {"version": 1, "seed": str(generator.seed), "state": str(generator.state)}

func restore(value: Dictionary) -> void:
	generator.seed = value.seed.to_int()
	generator.state = value.state.to_int()

func invoke(method: String, args: Array, kwargs: Dictionary):
	var values := arguments(method, args, kwargs)
	match method:
		"float":
			# Two native draws give a double-precision value strictly below one.
			return ((generator.randi() >> 5) * 67108864.0 + (generator.randi() >> 6)) / 9007199254740992.0
		"uniform":
			var fraction: float = invoke("float", [], {})
			return (1.0 - fraction) * float(values[0]) + fraction * float(values[1])
		"randrange":
			var last_index := floori(float(absi(values[1] - values[0]) - 1) / absi(values[2]))
			var index := floori(invoke("float", [], {}) * (last_index + 1))
			return values[0] + values[2] * index
		"sample":
			# Only keep swaps for selected positions. The population is never mutated.
			var remaining: int = values[0].size() if values[0] is Array else values[0].length()
			var swaps := {}
			var result := []
			for i in values[1]:
				var index := generator.randi_range(0, remaining - 1)
				result.append(values[0][swaps.get(index, index)])
				remaining -= 1
				swaps[index] = swaps.get(remaining, remaining)
			return result
		"integer": return generator.randi_range(values[0], values[1])
		"choice": return values[0][generator.randi_range(0, values[0].length() - 1 if values[0] is String else values[0].size() - 1)]
		"shuffle":
			var list: Array = values[0]
			for index in range(list.size() - 1, 0, -1):
				var other := generator.randi_range(0, index)
				var item = list[index]
				list[index] = list[other]
				list[other] = item
		"seed":
			if values[0] == null: generator.randomize()
			else: generator.seed = values[0]
		"state": return state()
		"restore": restore(values[0])
	return null
