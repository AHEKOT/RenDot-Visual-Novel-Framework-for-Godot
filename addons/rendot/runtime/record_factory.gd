@tool
extends "res://addons/rendot/runtime/native_extension.gd"
## Factories return ordinary story dictionaries. Arguments are already evaluated and
## can refer to the same saved collections as the caller.
const API = preload("res://addons/rendot/language/native_api.gd")

func schemas() -> Dictionary:
	return {}

static func argument_error(name: String, schema: Dictionary, count: int, keywords: Array) -> String:
	var parameters: Array = schema.parameters
	if count > parameters.size(): return "Too many arguments for %s." % name
	var supplied := parameters.slice(0, count)
	for key in keywords:
		if key not in parameters: return "Unknown argument '%s' for %s." % [key, name]
		if key in supplied: return "Duplicate argument '%s' for %s." % [key, name]
		supplied.append(key)
	for key in parameters:
		if key not in supplied and not schema.defaults.has(key): return "Missing argument '%s' for %s." % [key, name]
	return ""

func invoke(name: String, args: Array, kwargs: Dictionary, runner) -> Dictionary:
	var schema: Dictionary = schemas().get(name, {})
	if schema.is_empty(): return {"handled": false}
	var result := {"handled": true, "value": null}
	var problem := argument_error(name, schema, args.size(), kwargs.keys())
	if not problem.is_empty():
		runner.expressions.fail(problem)
		return result
	var local: Dictionary = schema.defaults.duplicate()
	for index in args.size(): local[schema.parameters[index]] = args[index]
	local.merge(kwargs, true)
	var record := {}
	local["self"] = record
	for field in schema.fields:
		var value = runner.expressions.eval_node(field.value, local)
		if not runner.expressions.error.is_empty(): return result
		runner.expressions.assign_member(record, field.name, value)
		if not runner.expressions.error.is_empty(): return result
	if not schema.registry.is_empty():
		var registry = runner.variables.get(schema.registry)
		if not registry is Array:
			runner.expressions.fail("Expected an array at %s for %s." % [schema.registry, name])
			return result
		problem = API.assignment_problem(registry, null, record, runner.expressions.assignment_guard)
		if not problem.is_empty():
			runner.expressions.fail(problem)
			return result
		registry.append(record)
	result.value = record
	return result
