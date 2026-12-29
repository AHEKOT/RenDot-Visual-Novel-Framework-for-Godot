@tool
extends RefCounted
## Serializable input-call contract shared by import, execution and save validation.
const PARAMETERS := ["prompt", "default", "allow", "exclude", "length", "with_none", "pixel_width", "screen", "mask", "copypaste", "multiline"]

static func shape_error(call: Dictionary) -> String:
	if call.args.size() > PARAMETERS.size(): return "Input received too many positional arguments."
	var supplied := PARAMETERS.slice(0, call.args.size())
	for keyword in call.keywords:
		var key: String = keyword.arg
		if key not in PARAMETERS and (not key.begins_with("show_") or key.length() == 5): return "Unknown input argument: " + key
		if key in supplied: return "Input argument was supplied more than once: " + key
		supplied.append(key)
	if "prompt" not in supplied: return "Input requires a prompt."
	return ""

static func evaluate(call: Dictionary, evaluator, scope: Dictionary) -> Dictionary:
	var invalid := shape_error(call)
	if not invalid.is_empty(): return {"error": invalid}
	var args := []
	var kwargs := {}
	for argument in call.args: args.append(evaluator.eval_node(argument, scope))
	for keyword in call.keywords: kwargs[keyword.arg] = evaluator.eval_node(keyword.value, scope)
	if not evaluator.error.is_empty(): return {"error": evaluator.error}
	return parse(args, kwargs)

static func parse(args: Array, kwargs: Dictionary) -> Dictionary:
	if args.size() > PARAMETERS.size(): return {"error": "Input received too many positional arguments."}
	var result := {"default": "", "allow": null, "exclude": "{}", "length": null, "with_none": null, "pixel_width": null, "screen": "input", "mask": null, "copypaste": true, "multiline": false, "screen_arguments": {}}
	for index in args.size(): result[PARAMETERS[index]] = args[index]
	for key in kwargs:
		if key in PARAMETERS:
			if PARAMETERS.find(key) < args.size(): return {"error": "Input argument was supplied more than once: " + key}
			result[key] = kwargs[key]
		elif key is String and key.begins_with("show_") and key.length() > 5:
			var argument: String = key.trim_prefix("show_")
			if argument == "prompt": return {"error": "Input screen arguments cannot replace prompt."}
			result.screen_arguments[argument] = kwargs[key]
		else: return {"error": "Unknown input argument: " + str(key)}
	if not result.get("prompt") is String or not result.default is String: return {"error": "Input prompt and default must be strings."}
	for key in ["allow", "exclude"]:
		if result[key] != null and not result[key] is String: return {"error": "Input " + key + " must be a string or None."}
	if result.length != null and (not result.length is int or result.length < 0): return {"error": "Input length must be a non-negative integer or None."}
	if result.pixel_width != null and (not (result.pixel_width is int or result.pixel_width is float) or not is_finite(float(result.pixel_width)) or result.pixel_width < 0): return {"error": "Input pixel_width must be a finite non-negative width or None."}
	if not result.screen is String or result.screen.is_empty(): return {"error": "Input screen must be a nonempty name."}
	if result.mask != null and (not result.mask is String or result.mask.length() != 1): return {"error": "Input mask must contain exactly one character or be None."}
	if not result.copypaste is bool or not result.multiline is bool: return {"error": "Input copypaste and multiline must be booleans."}
	if result.multiline and (result.mask != null or result.screen != "input" or not result.screen_arguments.is_empty()):
		return {"error": "Multiline input uses the built-in unmasked text editor without custom screen arguments."}
	if result.with_none != null and not result.with_none is bool: return {"error": "Input with_none must be a boolean or None."}
	if result.with_none == true: return {"error": "Input with_none=True requires native transition checkpoint adaptation."}
	if not preload("res://addons/rendot/language/native_api.gd").state_value_valid(result): return {"error": "Input arguments must be serializable state values."}
	return {"value": result}

static func has_external_value(node) -> bool:
	if node is Array: return node.any(has_external_value)
	if not node is Dictionary: return false
	if node.get("type") == "Name" and node.get("id") == "persistent": return true
	if node.get("type") == "Call":
		var name: String = preload("res://addons/rendot/language/expressions.gd").new().call_name(node.func)
		var pure := ["_", "__", "_p", "str", "int", "float", "bool", "len", "max", "min", "abs", "range", "enumerate", "hasattr", "sum", "any", "all", "list", "dict", "tuple", "sorted"]
		if name not in pure and not (node.func.get("type") == "Attribute" and node.func.get("attr") in preload("res://addons/rendot/language/value_operations.gd").VALUE_METHODS): return true
	return node.values().any(has_external_value)

static func saved_value(request: Dictionary, key: String):
	if key.begins_with("show_"): return request.get("screen_arguments", {}).get(key.trim_prefix("show_"))
	return request.get(key)

static func matches_saved(request, call: Dictionary, scope: Dictionary) -> bool:
	if not request is Dictionary or not request.get("screen_arguments") is Dictionary or not shape_error(call).is_empty(): return false
	var supplied := {}
	for index in call.args.size(): supplied[PARAMETERS[index]] = call.args[index]
	for keyword in call.keywords: supplied[keyword.arg] = keyword.value
	var expected := {}
	for key in supplied:
		if has_external_value(supplied[key]):
			# Persistent state and native service results are outside a story
			# snapshot. Retain their captured value; never rerun an extension
			# or substitute today's persistent value while validating a save.
			expected[key] = saved_value(request, key)
		else:
			var evaluator := preload("res://addons/rendot/language/expressions.gd").new()
			expected[key] = evaluator.eval_node(supplied[key], scope)
			if not evaluator.error.is_empty(): return false
	var parsed := parse([], expected)
	return parsed.has("value") and parsed.value == request

static func matches_wait(wait: Dictionary, invocation: Dictionary, scope: Dictionary) -> bool:
	# Earlier saves contain only the original one-argument input contract.
	if not wait.has("input_request"):
		var parsed := evaluate(invocation, preload("res://addons/rendot/language/expressions.gd").new(), scope)
		return invocation.args.size() == 1 and invocation.keywords.is_empty() and parsed.has("value") and wait.get("text") == parsed.value.prompt
	return wait.input_request is Dictionary and wait.get("text") == wait.input_request.get("prompt") and matches_saved(wait.input_request, invocation, scope)
