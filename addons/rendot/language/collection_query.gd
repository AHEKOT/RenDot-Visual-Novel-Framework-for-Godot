@tool
extends RefCounted
## Short-lived iteration state shared by the story evaluator and native screen bindings.
const Operations = preload("res://addons/rendot/language/value_operations.gd")
var mode: String
var steps: Array
var project: Callable
var failed: Callable
var result: Variant
var found := false
var problem := ""
var budget: Dictionary

static func evaluate(scope: Dictionary, kind: String, clauses: Array, element: Callable, option: Callable, has_error: Callable, limits: Dictionary) -> Dictionary:
	var root := limits.is_empty()
	if root: limits.left = Operations.MAX_ITEMS
	var output := new().run(scope, kind, clauses, element, option, has_error, limits)
	if root: limits.clear()
	return output

func run(scope: Dictionary, kind: String, clauses: Array, element: Callable, option: Callable, has_error: Callable, limits: Dictionary) -> Dictionary:
	mode = kind
	steps = clauses
	project = element
	failed = has_error
	budget = limits
	if clauses.is_empty() or clauses.size() > 16: return {"error": "Invalid number of comprehension clauses."}
	# The outer iterable and any explicit start/default are evaluated once in caller scope.
	var source = steps[0].source.call(scope)
	if failed.call(): return {}
	var initial = option.call(scope) if option.is_valid() else null
	if failed.call(): return {}
	match mode:
		"list", "set": result = []
		"dict": result = {}
		"any", "all": result = mode == "all"
		"sum":
			result = initial if option.is_valid() else 0
			if not Operations.numeric(result) and not result is bool: return {"error": "sum requires a numeric start."}
		"min", "max": result = initial
		_: return {"error": "Unsupported collection expression."}
	iterate(0, scope, source)
	if failed.call(): return {}
	if not problem.is_empty(): return {"error": problem}
	if mode in ["min", "max"] and not found and not option.is_valid(): return {"error": mode + " requires a nonempty collection or a default."}
	return {"value": result}

func bind_target(target, item, local: Dictionary) -> bool:
	if target is String:
		local[target] = item
		return true
	if not target is Array or not item is Array or item.size() != target.size():
		problem = "Unpacking requires matching item counts in a comprehension."
		return false
	for index in target.size():
		if not bind_target(target[index], item[index], local): return false
	return true

# False propagates either an error or a decisive any/all result through all enclosing loops.
func iterate(depth: int, outer: Dictionary, source) -> bool:
	if not (source is Array or source is Dictionary or source is String):
		problem = "A comprehension requires a collection or string."
		return false
	var local := outer.duplicate()
	var step: Dictionary = steps[depth]
	for item in source:
		budget.left -= 1
		if budget.left < 0:
			problem = "Comprehension exceeds the native iteration limit."
			return false
		if not bind_target(step.target, item, local): return false
		var include := true
		for predicate in step.filters:
			include = Operations.truth(predicate.call(local))
			if failed.call(): return false
			if not include: break
		if not include: continue
		if depth + 1 < steps.size():
			var nested = steps[depth + 1].source.call(local)
			if failed.call() or not iterate(depth + 1, local, nested): return false
		else:
			var value = project.call(local)
			if failed.call() or not consume(value): return false
	return true

func consume(value) -> bool:
	match mode:
		"list": result.append(value)
		"dict":
			if not value is Array or value.size() != 2 or not value[0] is String:
				problem = "A dictionary comprehension requires string keys."
				return false
			result[value[0]] = value[1]
		"set":
			if Operations.contains(result, value): return true
			if result.size() >= 10000:
				problem = "Set comprehension exceeds the native size limit."
				return false
			result.append(value)
		"any", "all":
			result = Operations.truth(value)
			return result != (mode == "any")
		"sum":
			var added := Operations.add_total(result, value)
			if added.has("error"):
				problem = added.error
				return false
			result = added.value
		"min", "max":
			if not (Operations.numeric(value) or value is String):
				problem = mode + " requires finite numbers or strings."
				return false
			if not found: result = value
			else:
				var better := Operations.comparison("Lt" if mode == "min" else "Gt", value, result)
				if better.has("error"):
					problem = better.error
					return false
				if better.value: result = value
			found = true
	return true
