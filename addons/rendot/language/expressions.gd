@tool
extends RefCounted
const NativeAPI = preload("res://addons/rendot/language/native_api.gd")
const AudioFilters = preload("res://addons/rendot/runtime/audio_filters.gd")
## Python expression AST evaluation without executing Python or GDScript source.
## Calls are limited to pure functions, data constructors, or an explicit adapter.
const Gallery = preload("res://addons/rendot/runtime/gallery.gd")
const MusicRoom = preload("res://addons/rendot/runtime/music_room.gd")
var error := ""
var adapter: Callable
var story_method_adapter: Callable
var registered_method: Callable
var assignment_guard: Callable
var adjustment_model: Callable
var read_history: Callable
const Operations = preload("res://addons/rendot/language/value_operations.gd")
const BUILTIN_ARITIES := Operations.BUILTIN_ARITIES
var evaluation_depth := 0
var collection_limits := {}

func collection_part(local: Dictionary, node: Dictionary):
	return eval_node(node, local)

func collection_value(node: Dictionary, scope: Dictionary):
	var clauses := []
	for step in node.clauses:
		var filters := []
		for predicate in step.filters: filters.append(collection_part.bind(predicate))
		clauses.append({"target": step.target, "source": collection_part.bind(step.source), "filters": filters})
	var option := collection_part.bind(node.option) if node.has("option") else Callable()
	var failed := func(): return not error.is_empty()
	var result := preload("res://addons/rendot/language/collection_query.gd").evaluate(scope, node.kind, clauses, collection_part.bind(node.element), option, failed, collection_limits)
	return fail(result.error) if result.has("error") else result.get("value")

const InputValues = preload("res://addons/rendot/presentation/input_values.gd")
const CONSTRUCTORS = preload("res://addons/rendot/runtime/scroll_values.gd").NAMES + preload("res://addons/rendot/runtime/mixer_actions.gd").KINDS + preload("res://addons/rendot/runtime/state_actions.gd").KINDS + InputValues.KINDS + preload("res://addons/rendot/runtime/dialogue_voice.gd").ACTIONS + ["DisableAllInputValues", "QuickSave", "QuickLoad", "Confirm", "RollForward", "Language", "ChangeResourcePathTranslation", "CaptureFocus", "ToggleFocus", "ClearFocus", "InvertSelected", "RoundRect", "Character", "Gallery", "MusicRoom", "Pause", "Dissolve", "Swing", "Fade", "ImageDissolve", "AlphaDissolve", "Pixellate", "MoveTransition", "CropMove", "PushMove", "MultipleTransition", "ComposeTransition", "Move", "Position", "Transform", "Solid", "Frame", "Image", "Text", "Movie", "Null", "Composite", "LiveComposite", "Crop", "Tile", "Flatten", "AlphaMask", "AlphaBlend", "ConditionSwitch", "ShowingSwitch", "Animation", "At", "Fixed", "HBox", "VBox", "Window", "Borders", "StaticValue", "AnimatedValue", "VariableValue", "ScreenVariableValue", "LocalVariableValue", "FieldValue", "DictValue", "Preference", "UploadSync", "DownloadSync", "GamepadCalibrate", "Replay", "EndReplay", "Return", "Show", "ShowTransient", "ToggleScreen", "Hide", "Notify", "CopyToClipboard", "NullAction", "Jump", "Call", "CallInNewContext", "Function", "RollbackToIdentifier", "Play", "Stop", "Queue", "OpenURL", "SelectedIf", "SensitiveIf", "Start", "ShowMenu", "MainMenu", "If", "Rollback", "RestartStatement", "QueueEvent", "Skip", "Quit", "ui.adjustment"]

func fail(message: String):
	if error.is_empty(): error = message
	return null

func truth(value) -> bool:
	return Operations.truth(value)

func eval_node(node, scope: Dictionary, direct_invoke := false):
	evaluation_depth += 1
	if evaluation_depth > 128:
		evaluation_depth -= 1
		return fail("Expression nesting exceeds the native limit of 128.")
	var result = evaluate(node, scope, direct_invoke)
	evaluation_depth -= 1
	return result

func numeric(value) -> bool:
	return (value is int or value is float) and is_finite(float(value))

func evaluate(node, scope: Dictionary, direct_invoke := false):
	if not error.is_empty(): return null
	if node == null: return null
	if not node is Dictionary: return fail("Invalid expression AST.")
	match node.get("type", ""):
		"Constant":
			if node.has("integer_text"):
				if node.get("number_type") != "int" or not preload("res://addons/rendot/runtime/json_numbers.gd").integer_text_valid(node.integer_text) or not numeric(node.get("value")) or float(node.value) != float(node.integer_text.to_int()): return fail("Invalid exact integer literal.")
				return node.integer_text.to_int()
			if node.get("number_type") == "int":
				if not numeric(node.get("value")) or node.value is float and (absf(node.value) > preload("res://addons/rendot/runtime/json_numbers.gd").MAX_EXACT_FLOAT_INTEGER or node.value != int(node.value)): return fail("Invalid integer literal or missing exact integer metadata; rebuild the program.")
				return int(node.value)
			return node.get("value")
		"Name":
			if scope.has(node.id): return scope[node.id]
			if node.id == "_history_list" and read_history.is_valid(): return read_history.call()
			if node.id in ["_history", "_rollback", "_autosave"] and read_history.is_valid(): return true
			if NativeAPI.SOURCE_NAMES.has(node.id): return {"native_function": NativeAPI.canonical_name(node.id)}
			return fail("Undefined variable: " + node.id)
		"Comprehension": return collection_value(node, scope)
		"List", "Tuple", "Set":
			var result := []
			for item in node.elts:
				var value = eval_node(item, scope)
				if node.type != "Set" or not Operations.contains(result, value): result.append(value)
			return result
		"Dict":
			var result := {}
			for i in node.keys.size():
				var key = eval_node(node.keys[i], scope)
				if not error.is_empty(): return null
				var item = eval_node(node.values[i], scope)
				if not error.is_empty(): return null
				result[key] = item
			return result
		"Attribute":
			var platform_name := call_name(node)
			if NativeAPI.SOURCE_PLATFORMS.has(platform_name): return NativeAPI.platform_matches(NativeAPI.SOURCE_PLATFORMS[platform_name])
			if platform_name in NativeAPI.FILTER_COMMANDS: return fail("Use " + platform_name + " in a direct scenario invoke.")
			if platform_name in NativeAPI.names(): return {"native_function": platform_name}
			var value = eval_node(node.value, scope)
			if preload("res://addons/rendot/runtime/ui_adjustments.gd").handle(value) and adapter.is_valid(): return adapter.call("ui.adjustment_get", [value, node.attr], {}).get("value")
			if value is Dictionary and value.has(node.attr): return value[node.attr]
			if value is Dictionary and platform_name in ["config.keymap", "config.default_keymap"]:
				return value.get_or_add(node.attr, preload("res://addons/rendot/presentation/native_ui/screen_key.gd").defaults())
			if value is Dictionary and node.value.get("id") == "persistent": return null
			return fail("Missing attribute: " + node.attr)
		"Subscript":
			var value = eval_node(node.value, scope)
			if node.slice.get("type") == "Slice" and (value is Array or value is String):
				var count: int = value.length() if value is String else value.size()
				var lower = eval_node(node.slice.lower, scope)
				var upper = eval_node(node.slice.upper, scope)
				var step_value = eval_node(node.slice.step, scope)
				if not error.is_empty(): return null
				if step_value != null and not step_value is int: return fail("Slice step must be an integer.")
				var step: int = 1 if step_value == null else int(step_value)
				if step == 0: return fail("Slice step cannot be zero.")
				if lower != null and not lower is int or upper != null and not upper is int: return fail("Slice bounds must be integers.")
				var first: int = (0 if step > 0 else count - 1) if lower == null else int(lower)
				var end: int = (count if step > 0 else -1) if upper == null else int(upper)
				if first < 0: first += count
				if end < 0 and upper != null: end += count
				first = clampi(first, 0 if step > 0 else -1, count if step > 0 else count - 1)
				end = clampi(end, 0 if step > 0 else -1, count if step > 0 else count - 1)
				var sliced = "" if value is String else []
				# A stride longer than the collection can only select the first item.
				for index in range(first, end, clampi(step, -count - 1, count + 1)):
					if value is String: sliced += value[index]
					else: sliced.append(value[index])
				return sliced
			var index = eval_node(node.slice, scope)
			var result := Operations.subscript(value, index)
			return fail(result.error) if result.has("error") else result.value
		"UnaryOp":
			var result := Operations.unary(node.op.type, eval_node(node.operand, scope))
			return fail(result.error) if result.has("error") else result.value
		"BoolOp":
			var value
			for item in node.values:
				value = eval_node(item, scope)
				if node.op.type == "And" and not truth(value): return value
				if node.op.type == "Or" and truth(value): return value
			return value
		"BinOp":
			var left = eval_node(node.left, scope)
			var right = eval_node(node.right, scope)
			if not error.is_empty(): return null
			var result := Operations.binary(node.op.type, left, right)
			return fail(result.error) if result.has("error") else result.value
		"Compare":
			var left = eval_node(node.left, scope)
			for i in node.ops.size():
				var right = eval_node(node.comparators[i], scope)
				if not error.is_empty(): return null
				var compared := Operations.comparison(node.ops[i].type, left, right)
				if compared.has("error"): return fail(compared.error)
				if not compared.value: return false
				left = right
			return true
		"IfExp": return eval_node(node.body if truth(eval_node(node.test, scope)) else node.orelse, scope)
		"Call":
			var name := call_name(node.func)
			var receiver
			var gallery_method: bool = node.func.type == "Attribute" and node.func.attr in Gallery.METHODS
			if name == "text.transform":
				# The native text service shares its method name with Gallery.transform.
				gallery_method = scope.get("text") is Dictionary and scope.text.get("constructor") == "Gallery"
			if node.func.type == "Attribute" and not (registered_method.is_valid() and registered_method.call(name)) and (node.func.attr == "change" or node.func.attr in Operations.VALUE_METHODS or node.func.attr in ["Toggle", "Enable", "Disable"] or gallery_method):
				receiver = eval_node(node.func.value, scope)
				if not error.is_empty(): return null
			var args := []
			var kwargs := {}
			for arg in node.args: args.append(eval_node(arg, scope))
			for kw in node.keywords: kwargs[kw.arg] = eval_node(kw.value, scope)
			if not error.is_empty(): return null
			var filter_name := NativeAPI.canonical_name(name)
			if filter_name in AudioFilters.PARAMETERS and filter_name != AudioFilters.SET:
				var spec := AudioFilters.options(filter_name, args, kwargs)
				return fail(spec.error) if spec.has("error") else spec.value
			if name in NativeAPI.FILTER_COMMANDS and not direct_invoke:
				return fail("Use " + name + " in a direct scenario invoke.")
			if story_method_adapter.is_valid():
				var bound: Dictionary = story_method_adapter.call(name, args, kwargs, direct_invoke)
				if bound.get("handled", false): return bound.get("value")
			if node.func.type == "Name" and scope.get(name) is Dictionary and scope[name].get("native_function") is String:
				name = scope[name].native_function
				if name in NativeAPI.SUSPENDING: return fail("Suspending services require a direct scenario invocation: " + name)
			var arguments_error := preload("res://addons/rendot/language/call_contracts.gd").value_error(preload("res://addons/rendot/language/native_api.gd").canonical_name(name), args, kwargs)
			if not arguments_error.is_empty(): return fail(arguments_error)
			if NativeAPI.canonical_name(name) == "collections.unique":
				return Operations.unique(args, kwargs).value
			if NativeAPI.canonical_name(name) == "story.choice": return preload("res://addons/rendot/language/menu_contract.gd").choice(args, kwargs)
			if name in ["_", "__", "_p"]: return args[0] if args.size() == 1 and kwargs.is_empty() else fail("Translation requires one argument.")
			if name == "Gallery": return Gallery.create()
			if name == "MusicRoom": return MusicRoom.create(args, kwargs, self)
			if name == "Character" and kwargs.get("kind") is Dictionary and is_same(kwargs.kind, scope.get("bubble")):
				kwargs.kind = "bubble"
			if name in InputValues.KINDS:
				var binding := InputValues.from_call(name, args, kwargs)
				return fail(binding.error) if binding.has("error") else binding
			if name in CONSTRUCTORS and name != "ui.adjustment":
				var contracts = preload("res://addons/rendot/language/call_contracts.gd")
				if contracts.COMPOSITIONS.has(name): return contracts.composition_descriptor(name, args, kwargs)
				if name == "Borders":
					var borders := preload("res://addons/rendot/language/borders.gd").create(args, kwargs)
					return fail(borders.error) if borders.has("error") else borders.value
				var descriptor := {"constructor": name, "args": args, "kwargs": kwargs}
				return descriptor
			if BUILTIN_ARITIES.has(name):
				var result := Operations.builtin(name, args, kwargs)
				return fail(result.error) if result.has("error") else result.value
			if node.func.type == "Attribute" and node.func.attr == "change":
				if not preload("res://addons/rendot/runtime/ui_adjustments.gd").handle(receiver) or not adapter.is_valid(): return fail("change requires a native adjustment.")
				return adapter.call("ui.adjustment_change", [receiver] + args, kwargs).get("value")
			if node.func.type == "Attribute" and node.func.attr in Operations.VALUE_METHODS:
				if not error.is_empty(): return null
				var result := Operations.value_method(receiver, node.func.attr, args, kwargs)
				return fail(result.error) if result.has("error") else result.value
			if node.func.type == "Attribute" and node.func.attr in ["Toggle", "Enable", "Disable"]:
				if not error.is_empty(): return null
				if args.is_empty() and kwargs.is_empty() and receiver is Dictionary and receiver.get("constructor") in ["FilePageNameInputValue", "StateInputValue"]:
					return {"constructor": "InputValueEnabled", "args": [receiver, null if node.func.attr == "Toggle" else node.func.attr == "Enable"], "kwargs": {}}
				return fail("Toggle requires a supported native input-value descriptor.")
			if gallery_method:
				if receiver is Dictionary and receiver.get("constructor") == "Gallery" and adapter.is_valid():
					var result: Dictionary = adapter.call("rendot.gallery." + node.func.attr, [receiver] + args, kwargs)
					if result.get("handled", false): return result.get("value")
				return fail("Gallery method requires a native gallery instance.")
			if adapter.is_valid():
				var result: Dictionary = adapter.call(name, args, kwargs)
				if result.get("handled", false): return result.get("value")
			return fail("No adapter for function: " + name)
	return fail("Unsupported expression node: " + str(node.get("type")))

func call_name(node: Dictionary) -> String:
	if node.type == "Name": return node.id
	if node.type == "Attribute": return call_name(node.value) + "." + node.attr
	return "<dynamic>"

func unpacking_matches(target: Dictionary, value) -> bool:
	if target.type not in ["Tuple", "List"]: return true
	if not value is Array or value.size() != target.elts.size(): return false
	for index in target.elts.size():
		if not unpacking_matches(target.elts[index], value[index]): return false
	return true

func assign(target: Dictionary, value, scope: Dictionary) -> void:
	if not error.is_empty(): return
	if target.type not in ["Tuple", "List"]:
		assign_target(target, value, scope, null)
		return
	if not unpacking_matches(target, value): fail("Unpacking requires matching item counts."); return
	# Resolve dependent destinations in order. Undo only writes made by this assignment.
	var undo := []
	assign_target(target, value, scope, undo)
	if not error.is_empty():
		undo.reverse()
		for change in undo:
			if change.has("model"): change.model.merge(change.previous, true)
			elif change.existed: change.owner[change.key] = change.previous
			else: change.owner.erase(change.key)

func assign_target(target: Dictionary, value, scope: Dictionary, undo) -> void:
	if not error.is_empty(): return
	match target.type:
		"Tuple", "List":
			if not value is Array or value.size() != target.elts.size():
				fail("Unpacking requires matching item counts.")
				return
			var items: Array = value.duplicate()
			for i in target.elts.size():
				assign_target(target.elts[i], items[i], scope, undo)
				if not error.is_empty(): return
		"Name": assign_member(scope, target.id, value, undo)
		"Attribute":
			var owner = eval_node(target.value, scope)
			if preload("res://addons/rendot/runtime/ui_adjustments.gd").handle(owner):
				if undo != null and adjustment_model.is_valid():
					# Changing the range may also clamp the current value.
					var model: Dictionary = adjustment_model.call(owner)
					undo.append({"model": model, "previous": model.duplicate()})
				if adapter.is_valid(): adapter.call("ui.adjustment_set", [owner, target.attr, value], {})
				else: fail("Adjustment assignment requires a native runtime.")
				return
			if owner is Dictionary: assign_member(owner, target.attr, value, undo)
			else: fail("Attribute assignment needs a state object.")
		"Subscript":
			var owner = eval_node(target.value, scope)
			var index = eval_node(target.slice, scope)
			if owner is Dictionary or owner is Array and index is int and index >= -owner.size() and index < owner.size():
				assign_member(owner, index, value, undo)
			else: fail("Invalid assignment subscript.")
		_: fail("Unsupported assignment target: " + target.type)

func assign_member(owner: Variant, key: Variant, value: Variant, undo = null) -> void:
	if not error.is_empty(): return
	var problem := NativeAPI.assignment_problem(owner, key, value, assignment_guard)
	if not problem.is_empty(): fail(problem); return
	if undo != null:
		var existed: bool = owner is Array or owner.has(key)
		undo.append({"owner": owner, "key": key, "existed": existed, "previous": owner[key] if existed else null})
	owner[key] = value

func augment(target: Dictionary, operator: String, expression: Dictionary, scope: Dictionary, rebind := false) -> void:
	# Definitions evaluate their RHS first and replace the value. Ordinary
	# compound assignments resolve the target first and preserve list aliases.
	var right = eval_node(expression, scope) if rebind else null
	var resolved := target.duplicate(true)
	if target.type in ["Attribute", "Subscript"]:
		resolved.value = {"type": "Constant", "value": eval_node(target.value, scope)}
		if target.type == "Subscript": resolved.slice = {"type": "Constant", "value": eval_node(target.slice, scope)}
	elif target.type != "Name": fail("Compound assignment requires one state location."); return
	var previous = eval_node(resolved, scope)
	if not rebind: right = eval_node(expression, scope)
	if not error.is_empty(): return
	var result = eval_node({"type": "BinOp", "left": {"type": "Constant", "value": previous}, "right": {"type": "Constant", "value": right}, "op": {"type": operator}}, scope)
	if not error.is_empty(): return
	if not rebind and previous is Array and operator in ["Add", "Mult"]:
		if not NativeAPI.state_value_valid(result, 0, previous): fail("Compound assignment requires serializable values without cycles."); return
		if assignment_guard.is_valid():
			var problem: String = assignment_guard.call(previous, null, result)
			if not problem.is_empty(): fail(problem); return
		assign(resolved, previous, scope)
		if error.is_empty(): previous.assign(result)
	else:
		assign(resolved, result, scope)
