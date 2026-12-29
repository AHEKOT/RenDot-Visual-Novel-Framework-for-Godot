@tool
extends RefCounted
## Writes validated import expressions and statements as editable RenDot source.
const API = preload("res://addons/rendot/language/native_api.gd")
const Names = preload("res://addons/rendot/language/expressions.gd")
const OPERATORS := {"Add": "+", "Sub": "-", "Mult": "*", "Div": "/", "FloorDiv": "//", "Mod": "%", "Pow": "**", "Eq": "==", "NotEq": "!=", "Lt": "<", "LtE": "<=", "Gt": ">", "GtE": ">=", "In": "in", "NotIn": "not in", "Is": "is", "IsNot": "is not"}
var errors: Array[String] = []
var call_aliases := {}
var iteration_names := {}

## Ren'Py uses positional argument three for the locked thumbnail. Native callers can still supply a hover thumbnail there.
static func gallery_button_call(node: Dictionary) -> Dictionary:
	if node.func.get("attr") != "make_button" or node.args.size() <= 2 or node.args.size() > 5: return node
	var fields := ["locked", "hover_border", "idle_border"]
	var normalized := node.duplicate()
	normalized.args = node.args.slice(0, 2)
	normalized.keywords = node.keywords.duplicate()
	for index in range(2, node.args.size()):
		normalized.keywords.append({"arg": fields[index - 2], "value": node.args[index]})
	return normalized

func pattern(target) -> String:
	if target is String:
		iteration_names[target] = true
		return target
	var parts := PackedStringArray()
	for part in target: parts.append(pattern(part))
	return "(" + ", ".join(parts) + ("," if parts.size() == 1 else "") + ")"

func collection_expression(node: Dictionary) -> String:
	var before := iteration_names
	iteration_names = before.duplicate()
	var suffix := ""
	for step in node.clauses:
		var source := expression(step.source)
		suffix += " for " + pattern(step.target) + " in " + source
		for predicate in step.filters: suffix += " if " + expression(predicate)
	var body := expression(node.element.elts[0]) + ": " + expression(node.element.elts[1]) if node.kind == "dict" else expression(node.element)
	iteration_names = before
	body += suffix
	if node.kind == "list": return "[" + body + "]"
	if node.kind in ["dict", "set"]: return "{" + body + "}"
	if node.has("option"): body = "(" + body + "), " + ("start=" if node.kind == "sum" else "default=") + expression(node.option)
	return node.kind + "(" + body + ")"

func expression(node: Dictionary) -> String:
	match node.get("type"):
		"Constant":
			if node.get("number_type") == "int": return node.integer_text if node.has("integer_text") else str(int(node.value))
			if node.value == null: return "None"
			if node.value is bool: return "True" if node.value else "False"
			return JSON.stringify(node.value, "", true, true)
		"Name": return node.id if iteration_names.has(node.id) else API.canonical_name(str(node.id))
		"Attribute":
			var name := Names.new().call_name(node)
			if name.begins_with("_warper.") and name.trim_prefix("_warper.") in preload("res://addons/rendot/presentation/atl.gd").CURVES: return JSON.stringify(name.trim_prefix("_warper."))
			if API.SOURCE_PLATFORMS.has(name): return "platform.is_target(" + JSON.stringify(API.SOURCE_PLATFORMS[name]) + ")"
			if API.SOURCE_NAMES.has(name): return API.SOURCE_NAMES[name]
			if name.begins_with("renpy."): errors.append("Unmapped source API: " + name)
			return expression(node.value) + "." + str(node.attr)
		"Subscript": return expression(node.value) + "[" + expression(node.slice) + "]"
		"Slice":
			var lower := "" if node.lower.get("type") == "Constant" and node.lower.get("value") == null else expression(node.lower)
			var upper := "" if node.upper.get("type") == "Constant" and node.upper.get("value") == null else expression(node.upper)
			var step := "" if node.step.get("type") == "Constant" and node.step.get("value") == null else ":" + expression(node.step)
			return lower + ":" + upper + step
		"Comprehension": return collection_expression(node)
		"Tuple", "List", "Set":
			var parts: Array[String] = []
			for item in node.elts: parts.append(expression(item))
			if node.type == "Set": return "collections.unique([" + ", ".join(parts) + "])"
			return "[" + ", ".join(parts) + "]" if node.type == "List" else "(" + ", ".join(parts) + ("," if parts.size() == 1 else "") + ")"
		"Dict":
			var parts: Array[String] = []
			for index in node.keys.size(): parts.append(expression(node.keys[index]) + ": " + expression(node.values[index]))
			return "{" + ", ".join(parts) + "}"
		"Call":
			node = gallery_button_call(node)
			var parts: Array[String] = []
			var name := Names.new().call_name(node.func)
			for item in node.args:
				if name == "renpy.get_ordered_image_attributes" and parts.size() == 2: item = attribute_key(item, call_aliases)
				parts.append(text_transform(item) if name == "renpy.transform_text" and parts.size() == 1 else expression(item))
			for item in node.keywords:
				var arg: Dictionary = item.value
				if name == "renpy.get_ordered_image_attributes" and item.arg == "sort": arg = attribute_key(arg, call_aliases)
				var value := text_transform(arg) if name == "renpy.transform_text" and item.arg == "function" else expression(arg)
				parts.append(str(item.arg) + "=" + value)
			var target: String = call_aliases[name] if call_aliases.has(name) else expression(node.func)
			return target + "(" + ", ".join(parts) + ")"
		"UnaryOp": return "(" + str({"Not": "not ", "USub": "-", "UAdd": "+", "Invert": "~"}[node.op.type]) + expression(node.operand) + ")"
		"BinOp": return "(" + expression(node.left) + " " + str(OPERATORS[node.op.type]) + " " + expression(node.right) + ")"
		"BoolOp":
			var parts: Array[String] = []
			for item in node.values: parts.append(expression(item))
			return "(" + (" and " if node.op.type == "And" else " or ").join(parts) + ")"
		"Compare":
			var result := expression(node.left)
			for index in node.ops.size(): result += " " + str(OPERATORS[node.ops[index].type]) + " " + expression(node.comparators[index])
			return "(" + result + ")"
		"IfExp": return "(" + expression(node.body) + " if " + expression(node.test) + " else " + expression(node.orelse) + ")"
	errors.append("Expression requires native adaptation: " + str(node.get("type")))
	return "None"

static func attribute_key(node: Dictionary, aliases: Dictionary) -> Dictionary:
	var name := Names.new().call_name(node)
	if name in ["len", "str", "str.lower", "str.upper"] or aliases.has(name):
		return {"type":"Constant", "value":aliases.get(name, name)}
	return node

func text_transform(node: Dictionary) -> String:
	var name := Names.new().call_name(node)
	if name.begins_with("str.") and name.substr(4) in preload("res://addons/rendot/language/text_tags.gd").CONVERSIONS:
		return JSON.stringify(name.substr(4))
	if call_aliases.has(name): return JSON.stringify(call_aliases[name])
	errors.append("Bind the text transform to a native Story Method query: " + name)
	return "None"

# Calls that transfer control use ordinary native instructions, including
# their existing save continuations, instead of runtime service dispatch.
const SCENARIO_COMMANDS := ["nvl_clear", "nvl_show", "nvl_hide", "nvl_menu", "renpy.retain_after_load", "renpy.jump", "renpy.call", "renpy.return_statement", "renpy.pause", "renpy.with_statement", "renpy.say", "renpy.show_screen", "renpy.call_screen", "renpy.hide_screen"]

func scenario_statement(call: Dictionary, targets: Array) -> PackedStringArray:
	var name := Names.new().call_name(call.func)
	var args: Array = call.args
	var keywords: Array = call.keywords
	var pause_call := name == "renpy.pause" and (not targets.is_empty() or keywords.any(func(option): return option.arg != "delay"))
	var with_call := name == "renpy.with_statement" and (not targets.is_empty() or args.size() > 1 or keywords.any(func(option): return option.arg != "trans"))
	if pause_call or with_call:
		if targets.size() > 1: return []
		var assignment := "" if targets.is_empty() else " -> " + expression(targets[0])
		return ["invoke " + expression(call) + assignment]
	if not targets.is_empty() and (name not in ["renpy.call_screen", "nvl_menu"] or targets.size() != 1): return []
	match name:
		"nvl_clear":
			return ["nvl clear"] if args.is_empty() and keywords.is_empty() else []
		"nvl_show", "nvl_hide", "nvl_menu":
			if name == "nvl_hide":
				if args.size() == 2 and args[1] == {"type": "Constant", "value": true}: args = args.slice(0, 1)
				elif keywords.any(func(option): return option.arg == "modes" and option.value == {"type": "Constant", "value": true}):
					keywords = keywords.filter(func(option): return option.arg != "modes")
			var parameter := "items" if name == "nvl_menu" else "with_"
			if args.size() + keywords.size() != 1 or not keywords.is_empty() and keywords[0].arg != parameter: return []
			var argument := expression(args[0] if not args.is_empty() else keywords[0].value)
			if name == "nvl_menu":
				var assignment := "" if targets.is_empty() else " -> " + expression(targets[0])
				return ['invoke story.menu(' + argument + ', screen="nvl", type="nvl")' + assignment]
			return [name.replace("_", " ") + " " + argument]
		"renpy.retain_after_load":
			# Native slots already capture live variables, including edits during a screen wait.
			return ["pass"] if args.is_empty() and keywords.is_empty() else []
		"renpy.pause", "renpy.return_statement", "renpy.with_statement":
			var operation: String = {"renpy.pause": "pause", "renpy.return_statement": "return", "renpy.with_statement": "with"}[name]
			var parameter: String = {"pause": "delay", "return": "value", "with": "trans"}[operation]
			if args.size() + keywords.size() > 1 or not keywords.is_empty() and keywords[0].arg != parameter: return []
			if args.is_empty() and keywords.is_empty(): return [] if operation == "with" else [operation]
			var argument: Dictionary = args[0] if not args.is_empty() else keywords[0].value
			if operation == "pause" and argument.type == "Constant":
				if argument.value == null: return ["pause"]
				if argument.value == 0: return ["invoke " + expression(call)]
			return [operation + " " + expression(argument)]
		"renpy.say":
			if args.size() != 2 or args[1].get("type") != "Constant" or not args[1].value is String: return []
			if keywords.size() > 1 or not keywords.is_empty() and (keywords[0].arg != "interact" or keywords[0].value.type != "Constant" or not keywords[0].value.value is bool): return []
			var speaker := ""
			if args[0].type == "Name": speaker = args[0].id + " "
			elif args[0].type != "Constant": return []
			elif args[0].value is String: speaker = expression(args[0]) + " "
			elif args[0].value != null: return []
			return [speaker + expression(args[1]) + (" nointeract" if not keywords.is_empty() and not keywords[0].value.value else "")]
	if args.is_empty(): return []
	var parameters := PackedStringArray()
	for item in args.slice(1): parameters.append(expression(item))
	for item in keywords:
		if item.arg == "from_current" and name == "renpy.call":
			if item.value.type == "Constant" and item.value.value == false: continue
			return []
		if not item.arg is String or name.ends_with("_screen") and item.arg.begins_with("_"): return []
		parameters.append(item.arg + "=" + expression(item.value))
	var arguments := "" if parameters.is_empty() else "(" + ", ".join(parameters) + ")"
	var target: Dictionary = args[0]
	var literal: bool = target.type == "Constant" and target.value is String
	if name in ["renpy.jump", "renpy.call"]:
		if name == "renpy.jump" and not arguments.is_empty(): return []
		var command := name.trim_prefix("renpy.") + " "
		if literal and RegEx.create_from_string("^[A-Za-z_][A-Za-z_0-9.]*$").search(target.value):
			return [command + target.value + arguments]
		return [command + "expression " + expression(target) + ("" if arguments.is_empty() else " pass " + arguments)]
	if name == "renpy.hide_screen" and not arguments.is_empty(): return []
	var route := ""
	if literal and target.value.is_valid_identifier(): route = target.value + arguments
	elif target.type != "Constant": route = "expression " + expression(target) + ("" if arguments.is_empty() else " pass " + arguments)
	else: return []
	var lines := PackedStringArray([name.trim_prefix("renpy.").trim_suffix("_screen") + " screen " + route])
	if not targets.is_empty(): lines.append("set " + expression(targets[0]) + " = _return")
	return lines

func statements(body: Array, indent := 0) -> String:
	var result := ""
	var prefix := " ".repeat(indent)
	for command in body:
		match command.type:
			"Scenario":
				var lines := scenario_statement(command.value, command.targets)
				if lines.is_empty(): errors.append("Unsupported arguments for " + Names.new().call_name(command.value.func) + ".")
				for line in lines: result += prefix + line + "\n"
			"AugAssign": result += prefix + "set " + expression(command.target) + " " + str(OPERATORS[command.op.type]) + "= " + expression(command.value) + "\n"
			"Assign":
				if command.targets.size() != 1:
					errors.append("Chained assignment requires an explicit temporary variable.")
					continue
				var rhs := expression(command.value)
				var lhs := expression(command.targets[0])
				result += prefix + ("invoke " + rhs + " -> " + lhs if command.value.type == "Call" else "set " + lhs + " = " + rhs) + "\n"
			"Expr":
				if command.value.type != "Call": errors.append("Expression statement has no native action."); continue
				result += prefix + "invoke " + expression(command.value) + "\n"
			"If":
				result += prefix + "if " + expression(command.test) + ":\n" + statements(command.body, indent + 4)
				if not command.orelse.is_empty(): result += prefix + "else:\n" + statements(command.orelse, indent + 4)
			_: errors.append("Statement requires native adaptation: " + str(command.type))
	return result
