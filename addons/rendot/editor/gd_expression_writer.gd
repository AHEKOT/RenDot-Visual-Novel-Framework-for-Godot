@tool
extends RefCounted
## Import-time code generation. Generated controllers contain GDScript expressions.
const API = preload("res://addons/rendot/language/native_api.gd")
const Names = preload("res://addons/rendot/language/expressions.gd")
const OPERATORS = preload("res://addons/rendot/language/native_writer.gd").OPERATORS
var errors: Array[String] = []
var expression_serial := 0
var effect_namespace := ""
var call_aliases := {}
var inputs := []
var local_names := {}
var scope_name := "context"

func iteration_names(target) -> void:
	if target is String: local_names[target] = true
	else:
		for part in target: iteration_names(part)

func collection_expression(node: Dictionary) -> String:
	var previous := scope_name
	var before := local_names
	local_names = before.duplicate()
	expression_serial += 1
	scope_name = "_iteration_" + str(expression_serial)
	var callback := "func(" + scope_name + "): return "
	var option := callback + expression(node.option) if node.has("option") else "Callable()"
	var clauses := PackedStringArray()
	for step in node.clauses:
		var source := callback + expression(step.source)
		iteration_names(step.target)
		var filters := PackedStringArray()
		for predicate in step.filters: filters.append(callback + expression(predicate))
		clauses.append('{"target": ' + JSON.stringify(step.target) + ', "source": ' + source + ', "filters": [' + ", ".join(filters) + "]}")
	var project := callback + expression(node.element)
	local_names = before
	scope_name = previous
	return "collection_value(" + previous + ", " + JSON.stringify(node.kind) + ", [" + ", ".join(clauses) + "], " + project + ", " + option + ")"

func read_path(path: Array) -> void:
	if not local_names.has(path[0]) and path not in inputs: inputs.append(path)


func assignment_checks(target: Dictionary, value: String) -> Array[String]:
	var checks: Array[String] = []
	if target.get("type") in ["Tuple", "List"]:
		checks.append("(" + value + " is Array and " + value + ".size() == " + str(target.elts.size()) + ")")
		for index in target.elts.size(): checks.append_array(assignment_checks(target.elts[index], value + "[" + str(index) + "]"))
	return checks

func checked_assignments(targets: Array, value: String, indent: String = "\t", failure_return := "") -> Array[String]:
	var checks: Array[String] = []
	for target in targets: checks.append_array(assignment_checks(target, value))
	var lines: Array[String] = []
	if not checks.is_empty():
		lines.append(indent + "if not (" + " and ".join(checks) + "):")
		lines.append(indent + "\tbinding_failure(\"Item or local assignment does not match its unpacking pattern.\")")
		lines.append(indent + "\treturn" + (" " + failure_return if not failure_return.is_empty() else ""))
	for target in targets: lines.append_array(assignment(target, value, indent))
	return lines

func assignment(target: Dictionary, value: String, indent: String = "\t") -> Array[String]:
	if target.get("type") == "Name":
		local_names[target.id] = true
		return [indent + "context[" + JSON.stringify(target.id) + "] = " + value]
	if target.get("type") in ["Tuple", "List"]:
		var lines: Array[String] = []
		for index in target.elts.size(): lines.append_array(assignment(target.elts[index], value + "[" + str(index) + "]", indent))
		return lines
	errors.append("UI assignment requires a local name or tuple of local names.")
	return []

# A name defined in only one branch may still need a value from the caller.
static func common_locals(branches: Array) -> Dictionary:
	var shared: Dictionary = branches[0].duplicate()
	for branch: Dictionary in branches:
		for key in shared.keys():
			if not branch.has(key): shared.erase(key)
	return shared

func statements(body: Array, indent: String = "\t") -> Array[String]:
	var lines: Array[String] = []
	for statement in body:
		match statement.get("type"):
			"Expr":
				var call: Dictionary = statement.get("value", {})
				var name := Names.new().call_name(call.get("func", {}))
				name = API.SOURCE_NAMES.get(name, name)
				if call.get("type") != "Call" or name not in ["audio.play_effect", "sound.play", "sound.stop", "music.play", "music.stop"]:
					errors.append("UI expression statement requires an explicit native controller: " + name)
					continue
				expression_serial += 1
				var arguments: Array[String] = []
				var keywords: Array[String] = []
				for argument in call.args: arguments.append(expression(argument))
				for keyword in call.keywords: keywords.append(JSON.stringify(keyword.arg) + ": " + expression(keyword.value))
				lines.append(indent + "screen_audio_effect(" + JSON.stringify(effect_namespace + ":" + str(expression_serial)) + ", " + JSON.stringify(name) + ", [" + ", ".join(arguments) + "], {" + ", ".join(keywords) + "})")
			"Assign":
				# Evaluate once before assigning all targets, even when a target
				# occurs in the value expression or a service returns the value.
				if statement.targets.size() == 1 and statement.targets[0].get("type") == "Name":
					lines.append_array(assignment(statement.targets[0], expression(statement.value), indent))
				else:
					lines.append(indent + "binding_value = " + expression(statement.value))
					lines.append_array(checked_assignments(statement.targets, "binding_value", indent))
			"If":
				lines.append(indent + "if " + condition(statement.test) + ":")
				var before := local_names.duplicate()
				var nested := statements(statement.body, indent + "\t")
				lines.append_array(nested if not nested.is_empty() else [indent + "\tpass"])
				var positive := local_names
				local_names = before
				if not statement.orelse.is_empty():
					lines.append(indent + "else:")
					lines.append_array(statements(statement.orelse, indent + "\t"))
					local_names = common_locals([positive, local_names])
			_: errors.append("UI statement requires an explicit native controller: " + str(statement.get("type")))
	return lines

func condition(node: Dictionary) -> String:
	if node.get("type") == "BoolOp":
		var separator := " and " if node.op.type == "And" else " or "
		return "(" + separator.join(node.values.map(condition)) + ")"
	if node.get("type") == "UnaryOp" and node.op.type == "Not": return "(not " + condition(node.operand) + ")"
	return expression(node)

# Returning the selected operand requires a single evaluation of each left side.
func lazy_operands(node: Dictionary, test_function := "") -> String:
	var result := expression(node.values[-1])
	for index in range(node.values.size() - 2, -1, -1):
		expression_serial += 1
		var temporary := "boolean_operand_" + str(expression_serial)
		var test := temporary if test_function.is_empty() else test_function + "(" + temporary + ")"
		var selected := result + " if " + test + " else " + temporary if node.op.type == "And" else temporary + " if " + test + " else " + result
		result = "(func(" + temporary + "): return " + selected + ").call(" + expression(node.values[index]) + ")"
	return result

func expression(node: Dictionary) -> String:
	match node.get("type"):
		"LocalizedStyle": return "localized_style(" + JSON.stringify(node.style) + ", " + JSON.stringify(node.property) + ", func(): return " + expression(node.fallback) + ")"
		"NativeStyleBlock": return "style_block(" + JSON.stringify(node.style) + ", " + JSON.stringify(node.property) + ")"
		"NativeStyleMember":
			return "style_bag_member(" + expression(node.value) + ", " + var_to_str(node.keys) + ", func(): return " + expression(node.fallback) + ")"
		"NativeStyleValue":
			var capture = preload("res://addons/rendot/editor/style_capture.gd")
			var stored := "style_value(" + JSON.stringify(node.style) + ", " + JSON.stringify(node.property) + ", func(): return " + expression(capture.snapshot(node.expression)) + ")"
			if not capture.has_switch(node.expression): return stored
			return "(func(captured_style): return " + selected_style_value(node.expression, "captured_style") + ").call(" + stored + ")"
		"Constant":
			if node.get("number_type") == "int": return node.integer_text if node.has("integer_text") else str(int(node.value))
			return var_to_str(node.value)
		"Name":
			if not local_names.has(node.id) and API.SOURCE_NAMES.has(node.id): return "{\"native_function\": " + JSON.stringify(API.canonical_name(node.id)) + "}"
			read_path([node.id])
			return "read_context(" + scope_name + ", " + JSON.stringify(node.id) + ")"
		"Attribute":
			var name := Names.new().call_name(node)
			if API.SOURCE_PLATFORMS.has(name): return "service(\"platform.is_target\", [" + JSON.stringify(API.SOURCE_PLATFORMS[name]) + "], {})"
			if API.SOURCE_NAMES.has(name) or name in API.names(): return "{\"native_function\": " + JSON.stringify(API.canonical_name(name)) + "}"
			if name.begins_with("renpy."): errors.append("Unmapped source UI function reference: " + name)
			var path := name.split(".")
			if not name.begins_with("<dynamic>") and not API.SOURCE_NAMES.has(path[0]):
				read_path(Array(path))
				var member := "read_context(" + scope_name + ", " + JSON.stringify(path[0]) + ")"
				for field in path.slice(1): member = "member_value(" + member + ", " + JSON.stringify(field) + ")"
				return member
			return "member_value(" + expression(node.value) + ", " + JSON.stringify(node.attr) + ")"
		"Subscript": return "item_value(" + expression(node.value) + ", " + expression(node.slice) + ")"
		"Comprehension": return collection_expression(node)
		"List", "Tuple":
			var parts: Array[String] = []
			for item in node.elts: parts.append(expression(item))
			return "[" + ", ".join(parts) + "]"
		"Dict":
			var parts: Array[String] = []
			for index in node.keys.size(): parts.append(expression(node.keys[index]) + ": " + expression(node.values[index]))
			return "{" + ", ".join(parts) + "}"
		"Call":
			if node.func.get("id") == "ConditionSwitch": return switch_expression(node)
			var service_name := Names.new().call_name(node.func)
			if not call_aliases.has(service_name) and node.func.get("type") == "Attribute" and (node.func.attr in Names.Operations.VALUE_METHODS or node.func.attr in ["Toggle", "Enable", "Disable", "change"] or node.func.attr in preload("res://addons/rendot/runtime/gallery.gd").QUERIES):
				node = preload("res://addons/rendot/language/native_writer.gd").gallery_button_call(node)
				var method_args: Array[String] = []
				for argument in node.args: method_args.append(expression(argument))
				var method_kwargs: Array[String] = []
				for kw in node.keywords: method_kwargs.append(JSON.stringify(kw.arg) + ": " + expression(kw.value))
				return "value_method(" + expression(node.func.value) + ", " + JSON.stringify(node.func.attr) + ", [" + ", ".join(method_args) + "], {" + ", ".join(method_kwargs) + "})"
			if service_name.is_empty(): errors.append("Indirect UI calls require an explicit native controller."); return "null"
			service_name = call_aliases.get(service_name, API.SOURCE_NAMES.get(service_name, service_name))
			if service_name.begins_with("renpy."): errors.append("Unmapped source UI service: " + service_name)
			var args: Array[String] = []
			var kwargs: Array[String] = []
			var writer = preload("res://addons/rendot/language/native_writer.gd")
			for arg in node.args:
				if service_name == "stage.ordered_attributes" and args.size() == 2: arg = writer.attribute_key(arg, call_aliases)
				args.append(expression(arg))
			for kw in node.keywords:
				var value: Dictionary = kw.value
				if service_name == "stage.ordered_attributes" and kw.arg == "sort": value = writer.attribute_key(value, call_aliases)
				kwargs.append(JSON.stringify(kw.arg) + ": " + expression(value))
			return "service(" + JSON.stringify(service_name) + ", [" + ", ".join(args) + "], {" + ", ".join(kwargs) + "})"
		"UnaryOp": return "unary_value(" + JSON.stringify(node.op.type) + ", " + expression(node.operand) + ")"
		"BinOp":
			return "binary_value(" + JSON.stringify(node.op.type) + ", " + expression(node.left) + ", " + expression(node.right) + ")"
		"BoolOp": return lazy_operands(node)
		"Compare":
			if node.ops.size() != 1: errors.append("Chained comparisons need an explicit native binding."); return "false"
			var kind: String = node.ops[0].type
			var operator: String = OPERATORS[kind]
			if operator in ["is", "is not"]:
				var identity := "is_same(" + expression(node.left) + ", " + expression(node.comparators[0]) + ")"
				return "(not " + identity + ")" if operator == "is not" else identity
			return "compare_value(" + JSON.stringify(kind) + ", " + expression(node.left) + ", " + expression(node.comparators[0]) + ")"
		"IfExp":
			var selected := expression(node.body)
			var test := condition(node.test)
			var fallback := expression(node.orelse)
			# An absent property and its value share a Variant result.
			if fallback == "null": fallback = "(null as Variant)"
			elif selected == "null": selected = "(null as Variant)"
			return "(" + selected + " if " + test + " else " + fallback + ")"
	errors.append("UI expression requires a native binding: " + str(node.get("type")))
	return "null"

func selected_style_value(node: Dictionary, stored: String) -> String:
	if not preload("res://addons/rendot/editor/style_capture.gd").has_switch(node): return stored
	if node.get("type") == "Call":
		if node.func.get("id") in ["ConditionSwitch", "ShowingSwitch"]: return switch_expression(node, stored)
		var args: Array[String] = []
		var kwargs: Array[String] = []
		for index in node.args.size(): args.append(selected_style_value(node.args[index], stored + '["args"][%d]' % index))
		for kw in node.keywords: kwargs.append(JSON.stringify(kw.arg) + ": " + selected_style_value(kw.value, stored + '["kwargs"][' + JSON.stringify(kw.arg) + ']'))
		return 'service(' + JSON.stringify(Names.new().call_name(node.func)) + ', [' + ", ".join(args) + '], {' + ", ".join(kwargs) + '})'
	errors.append("Nested conditional style collection requires native adaptation.")
	return "null"

func switch_expression(node: Dictionary, stored := "") -> String:
	var showing: bool = node.func.id == "ShowingSwitch"
	var layer := '"master"'
	for kw in node.keywords:
		if showing and kw.arg == "layer": layer = expression(kw.value)
		elif kw.arg != "predict_all": errors.append("Unsupported conditional artwork property: " + kw.arg); return "null"
	if node.args.is_empty() or node.args.size() % 2:
		errors.append(node.func.id + " requires condition/displayable pairs.")
		return "null"
	var selected := "null"
	for index in range(node.args.size() - 2, -1, -2):
		var test: Dictionary = node.args[index]
		var predicate := "true"
		if test.get("type") == "Constant" and test.get("value") == null: pass
		elif showing:
			predicate = 'service("stage.showing_prefix", [' + expression(test) + '], {"layer": ' + layer + '})'
		elif test.get("type") == "Constant" and test.value is bool:
			predicate = expression(test)
		elif test.get("type") == "Constant" and test.value is String:
			var parser := preload("res://addons/rendot/language/expression_parser.gd").new()
			var parsed := parser.parse(test.value)
			if not parser.error.is_empty(): errors.append("Invalid image condition: " + parser.error); return "null"
			predicate = condition(parsed)
		else:
			errors.append("Computed condition strings require a native conditional binding.")
			return "null"
		var branch: Dictionary = node.args[index + 1]
		var visual := expression(branch) if stored.is_empty() else selected_style_value(branch, "style_branch(" + stored + ", " + str(index / 2) + ")")
		selected = "(" + visual + " if " + predicate + " else " + selected + ")"
	return selected
