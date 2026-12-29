@tool
extends "res://addons/rendot/language/menu_contract.gd"
## Captured, serializable choices shared by import, execution and restoration.
const HISTORY := "_rendot_chosen_choices"

static func history_error(persistent: Dictionary) -> String:
	var history = persistent.get(HISTORY, {})
	if not history is Dictionary: return "Choice history requires a dictionary of menu locations."
	for location in history:
		if not location is String or location.is_empty() or not history[location] is Dictionary: return "Choice history requires named menu locations and caption dictionaries."
		for caption in history[location]:
			if not caption is String or not history[location][caption] is bool or not history[location][caption]: return "Choice history requires string captions with True markers."
	return ""

static func chosen(persistent: Dictionary, location: String, caption: String) -> bool:
	var history = persistent.get(HISTORY, {})
	return history is Dictionary and history.get(location) is Dictionary and history[location].get(caption) is bool and history[location][caption]

static func mark_chosen(persistent: Dictionary, location: String, caption: String) -> void:
	persistent.get_or_add(HISTORY, {}).get_or_add(location, {})[caption] = true

static func set_target_valid(target: Dictionary) -> bool:
	match target.get("type"):
		"Name": return preload("res://addons/rendot/language/native_api.gd").target_valid(target)
		"Attribute": return set_target_valid(target.value)
		"Subscript": return set_target_valid(target.value) and target.slice.get("type") != "Slice"
	return false

static func set_path(target: Dictionary, evaluator, scope: Dictionary) -> Array:
	if target.type == "Name": return [target.id]
	var path := set_path(target.value, evaluator, scope)
	path.append(target.attr if target.type == "Attribute" else evaluator.eval_node(target.slice, scope))
	return path

static func set_path_matches(target: Dictionary, path, scope: Dictionary) -> bool:
	if not path is Array or path.is_empty() or path.size() > 64 or not path.all(func(key): return key is String or key is int): return false
	if target.type == "Name": return path == [target.id]
	if path.size() < 2 or not set_path_matches(target.value, path.slice(0, -1), scope): return false
	if target.type == "Attribute": return path[-1] is String and path[-1] == target.attr
	if not literal(target.slice): return true
	var evaluator := preload("res://addons/rendot/language/expressions.gd").new()
	return path[-1] == evaluator.eval_node(target.slice, scope) and evaluator.error.is_empty()

static func set_collection(path: Array, scope: Dictionary) -> Dictionary:
	var collection = scope
	for key in path:
		if collection is Dictionary and key is String and collection.has(key): collection = collection[key]
		elif collection is Array and key is int and key >= -collection.size() and key < collection.size(): collection = collection[key]
		else: return {"error": "Menu set requires an existing saved state path."}
	if not collection is Array or collection.size() > LIMIT or not preload("res://addons/rendot/language/native_api.gd").state_value_valid(collection): return {"error": "Menu set requires a finite saved list of at most 10000 entries."}
	return {"value": collection}

static func literal(node) -> bool:
	if node is Array: return node.all(literal)
	if not node is Dictionary: return true
	if node.get("type") == "Name" or node.get("type") == "Attribute": return false
	if node.get("type") == "Call":
		var name: String = preload("res://addons/rendot/language/expressions.gd").new().call_name(node.func)
		return name in ["story.choice", "renpy.Choice", "set", "collections.unique"] and literal(node.args) and node.keywords.all(func(keyword): return literal(keyword.value))
	return node.values().all(literal)

static func screen_arguments(request: Dictionary, parameters: Array, extra_names := []) -> Dictionary:
	var arguments := []
	for argument in request.args: arguments.append([null, argument])
	for key in request.kwargs: arguments.append([key, request.kwargs[key]])
	arguments.append(["items", []])
	if page_menu(request): arguments.append(["dialogue", []])
	for key in extra_names: arguments.append([key, []])
	var issue := preload("res://addons/rendot/runtime/screen_inputs.gd").error(parameters, arguments)
	if not issue.is_empty(): return {"error": issue}
	var locals: Dictionary = request.kwargs.duplicate(true)
	for index in request.args.size(): locals[parameters[index].name] = request.args[index]
	return {"value": locals}

static func resolve_arguments(arguments: Array, values) -> Dictionary:
	if not values is Array or values.size() != arguments.size() or values.size() > LIMIT or not preload("res://addons/rendot/language/native_api.gd").state_value_valid(values): return {"error": "Menu arguments require finite serializable data."}
	var args := []
	var kwargs := {}
	for index in arguments.size():
		var key = arguments[index][0]
		var value = values[index]
		if key == null: args.append(value)
		elif key == "*":
			if not value is Array: return {"error": "Menu * arguments require a list or tuple."}
			args.append_array(value)
		else:
			var mapping := {}
			if key == "**":
				if not value is Dictionary or not value.keys().all(func(name): return name is String): return {"error": "Menu ** arguments require a dictionary with string keys."}
				mapping = value
			else: mapping[key] = value
			for name in mapping:
				if kwargs.has(name): return {"error": "Duplicate menu keyword: " + str(name)}
				kwargs[name] = mapping[name]
		if args.size() > LIMIT or kwargs.size() > LIMIT: return {"error": "Menu presentation arguments exceed 10000 values."}
	return {"args": args.duplicate(true), "kwargs": kwargs.duplicate(true)}

static func branch_options(args: Array, kwargs: Dictionary, default_nvl := false) -> Dictionary:
	var nvl = kwargs.get("nvl", default_nvl)
	if not nvl is bool: return {"error": "Menu nvl requires a boolean."}
	var screen = kwargs.get("screen", "nvl" if nvl else "choice")
	if not screen is String or screen.is_empty(): return {"error": "Menu screen requires a nonempty name."}
	var named := kwargs.duplicate(true)
	named.erase("screen"); named.erase("nvl")
	if named.has("items"): return {"error": "Menu arguments cannot replace items."}
	var request := {"screen": screen, "nvl": nvl, "args": args.duplicate(true), "kwargs": named}
	if args.size() > LIMIT or named.size() > LIMIT or not preload("res://addons/rendot/language/native_api.gd").state_value_valid(request): return {"error": "Menu arguments require bounded finite serializable data."}
	return {"value": request}

static func branch_route(request: Dictionary, choice_route: String, nvl_route: String, screens := {}) -> Dictionary:
	var role: String = "nvl" if request.nvl and request.screen in ["nvl", nvl_route] else "choice"
	var name: String = request.screen
	if name == "nvl" and role == "nvl": name = page_route(nvl_route, screens)
	elif name == "choice" and not choice_route.is_empty(): name = choice_route
	return {"name": name, "role": role}

static func fallback_parameters(role: String) -> Array:
	var parameters := [{"name": "items", "required": true}]
	if role == "nvl": parameters.append({"name": "dialogue", "required": true})
	return parameters

static func arguments_match(arguments: Array, values, scope: Dictionary) -> bool:
	if resolve_arguments(arguments, values).has("error"): return false
	for index in arguments.size():
		var node = arguments[index][1]
		if not literal(node): continue
		var evaluator := preload("res://addons/rendot/language/expressions.gd").new()
		var expected = evaluator.eval_node(node, scope)
		var captured = values[index]
		if typeof(expected) != typeof(captured):
			if not ((expected is int or expected is float) and (captured is int or captured is float)): return false
		if expected != captured or not evaluator.error.is_empty(): return false
	return true

static func matches_saved(request, call: Dictionary, scope: Dictionary) -> bool:
	if not request is Dictionary or not shape_error(call.args.size(), call.keywords.map(func(keyword): return keyword.arg)).is_empty(): return false
	var canonical := parse([], request)
	if not canonical.has("value") or canonical.value != request: return false
	var captured := {}
	var supplied := {"items": call.args[0]} if not call.args.is_empty() else {}
	for keyword in call.keywords: supplied[keyword.arg] = keyword.value
	for key in supplied:
		if literal(supplied[key]):
			var evaluator := preload("res://addons/rendot/language/expressions.gd").new()
			captured[key] = evaluator.eval_node(supplied[key], scope)
			if not evaluator.error.is_empty(): return false
		else:
			var field: String = str(key).trim_prefix("_")
			captured[key] = request.get(field, true if key == "interact" else null)
	var parsed := parse([], captured)
	return parsed.has("value") and parsed.value == request
