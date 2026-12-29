@tool
extends RefCounted
## Data contract shared by compilation, menu invocation and save recovery.
const LIMIT := 10000
const KEYS := ["items", "screen", "type", "interact", "_layer", "args", "kwargs", "_args", "_kwargs"]

static func shape_error(count: int, keys: Array) -> String:
	if count > 1: return "story.menu accepts one item list and keyword-only options."
	if count == 0 and "items" not in keys: return "story.menu requires items."
	if count == 1 and "items" in keys: return "Menu items were supplied more than once."
	for key in keys:
		if key not in KEYS: return "Unsupported menu argument: " + str(key)
		if keys.count(key) > 1: return "Menu argument was supplied more than once: " + str(key)
	if "args" in keys and "_args" in keys or "kwargs" in keys and "_kwargs" in keys: return "Menu screen arguments were supplied more than once."
	return ""

static func choice(args: Array, kwargs: Dictionary) -> Dictionary:
	return {"native_choice": {"value": args[0], "args": args.slice(1).duplicate(true), "kwargs": kwargs.duplicate(true)}}

static func choice_error(args: Array, kwargs: Dictionary) -> String:
	if args.is_empty() or args.size() > LIMIT or kwargs.size() > LIMIT: return "story.choice requires a positional value and bounded presentation arguments."
	if not preload("res://addons/rendot/language/native_api.gd").state_value_valid([args, kwargs]): return "Choice values and arguments require finite serializable data."
	return ""

static func evaluate(call: Dictionary, evaluator, scope: Dictionary) -> Dictionary:
	var issue := shape_error(call.args.size(), call.keywords.map(func(keyword): return keyword.arg))
	if not issue.is_empty(): return {"error": issue}
	var args := []
	var kwargs := {}
	for argument in call.args: args.append(evaluator.eval_node(argument, scope))
	for keyword in call.keywords: kwargs[keyword.arg] = evaluator.eval_node(keyword.value, scope)
	return {"error": evaluator.error} if not evaluator.error.is_empty() else parse(args, kwargs)

static func parse(args: Array, kwargs: Dictionary) -> Dictionary:
	var issue := shape_error(args.size(), kwargs.keys())
	if not issue.is_empty(): return {"error": issue}
	if not kwargs.get("interact", true) is bool: return {"error": "Menu interact requires a Boolean."}
	if kwargs.get("_layer") != null and kwargs._layer != "screens": return {"error": "Custom menu layers require a native screen placement."}
	var request := {"items": args[0] if not args.is_empty() else kwargs.items, "screen": kwargs.get("screen", "choice"), "type": kwargs.get("type", "menu"), "args": kwargs.get("args", kwargs.get("_args", [])), "kwargs": kwargs.get("kwargs", kwargs.get("_kwargs", {}))}
	if not kwargs.get("interact", true): request["interact"] = false
	if request.args == null: request.args = []
	if request.kwargs == null: request.kwargs = {}
	if not request.screen is String or request.screen.is_empty(): return {"error": "Menu screen requires a nonempty name."}
	if request.type not in ["menu", "nvl"]: return {"error": "Menu type must be menu or nvl."}
	if not request.args is Array or request.args.size() > LIMIT or not request.kwargs is Dictionary or request.kwargs.size() > LIMIT: return {"error": "Menu screen arguments require a bounded list and dictionary."}
	if request.kwargs.has("items"): return {"error": "Menu screen arguments cannot replace items."}
	if not preload("res://addons/rendot/language/native_api.gd").state_value_valid(request): return {"error": "Menu data must be finite serializable values."}
	var normalized := rows(request.items, request.get("interact", true))
	if normalized.has("error"): return normalized
	return {"value": request.duplicate(true), "choices": normalized.value}

static func rows(items, interactive := true) -> Dictionary:
	if not items is Array or items.size() > LIMIT: return {"error": "Menu items require a list of at most 10000 caption/value pairs."}
	var result := []
	var selectable := false
	for item in items:
		if not item is Array or item.size() != 2 or not item[0] is String: return {"error": "Each menu item requires a string caption and a return value."}
		var wrapped: bool = item[1] is Dictionary and item[1].has("native_choice")
		var data: Dictionary = item[1].native_choice if wrapped and item[1].native_choice is Dictionary else {}
		if wrapped and (item[1].size() != 1 or data.size() != 3 or not data.has("value") or not data.get("args") is Array or not data.get("kwargs") is Dictionary or not choice_error([data.get("value")] + data.get("args", []), data.get("kwargs", {})).is_empty()): return {"error": "Invalid native choice descriptor."}
		var value = data.value if wrapped else item[1]
		var enabled: bool = not item[0].is_empty() and (wrapped or value != null)
		selectable = selectable or enabled
		result.append({"text": item[0], "value": value, "selectable": enabled, "args": data.get("args", []).duplicate(true), "kwargs": data.get("kwargs", {}).duplicate(true)})
	if interactive and not selectable: return {"error": "An interacting menu requires at least one selectable item."}
	return {"value": result}

static func page_menu(request: Dictionary) -> bool:
	return request.get("interact", true) and request.get("type") == "nvl" and request.screen == "nvl"

static func page_route(nvl_route: String, screens: Dictionary) -> String:
	if screens.has("nvl_choice"): return "nvl_choice"
	return nvl_route if not nvl_route.is_empty() else "nvl"

static func screen_route(request: Dictionary, route: String, nvl_route := "", screens := {}) -> String:
	if page_menu(request): return page_route(nvl_route, screens)
	return route if request.screen == "choice" and not route.is_empty() else request.screen

static func wait_fields(parsed: Dictionary, screen_name: String, arguments: Dictionary) -> Dictionary:
	var fields := {"menu_request": parsed.value, "menu_screen": screen_name, "menu_arguments": arguments,
		"choices": parsed.choices, "text": "", "nvl": parsed.value.type == "nvl"}
	if page_menu(parsed.value): fields["menu_role"] = "nvl"
	return fields
