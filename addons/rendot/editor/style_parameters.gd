@tool
extends RefCounted
## Resolve a screen's finite style arguments once, before the ordinary Theme
## conversion. No call sites or source style tree are needed at runtime.
const Parser = preload("res://addons/rendot/language/expression_parser.gd")
var targets := {}

func prepare(screens: Dictionary, program: Dictionary) -> void:
	for screen in screens:
		for definition in screens[screen]:
			var selectors := {}
			find_selectors(definition.children, selectors)
			var parameters: Array = definition.get("parameters", [])
			for index in parameters.size():
				var parameter: Dictionary = parameters[index]
				if not selectors.has(parameter.name): continue
				var target := {"name": parameter.name, "position": index, "values": [], "valid": true, "definition": definition, "selectors": selectors[parameter.name]}
				targets.get_or_add(screen, []).append(target)
				if not parameter.required: collect_names(target, parameter.default)
	if targets.is_empty(): return
	collect_calls(program.get("instructions", []))
	collect_calls(screens)
	for record in program.get("native_initialization", []):
		if record.get("kind") != "screen": collect_calls(record)
	for group in targets.values():
		for target in group:
			if not target.valid or target.values.is_empty(): continue
			target.definition.get_or_add("style_choices", {})[target.name] = target.values
			var selector := choice(target.name, target.values)
			for entry in target.selectors: entry[0][entry[1]] = selector

static func find_selectors(node, selectors: Dictionary) -> void:
	if node is Array:
		for child in node: find_selectors(child, selectors)
	elif node is Dictionary:
		if node.get("type") == "SLDisplayable":
			for key in ["style", "text_style"]:
				var selector: Dictionary = node.properties.get(key, {})
				if selector.get("type") == "Name":
					selectors.get_or_add(selector.id, []).append([node.properties, key])
		for key in ["children", "entries", "block"]:
			if node.has(key): find_selectors(node[key], selectors)

func collect_calls(node) -> void:
	if node is Array:
		for item in node: collect_calls(item)
	elif node is Dictionary:
		if node.get("op") is String and node.op == "statement" and node.get("command") in ["show screen", "call screen"]:
			collect_arguments(node.data.name, node.arguments)
		elif node.get("type") is String and node.type == "SLUse":
			collect_arguments(node.target, node.arguments)
		elif node.get("type") is String and node.type == "Call" and node.get("func") is Dictionary and node.func.get("id") in ["Show", "ShowTransient", "ToggleScreen", "ShowMenu"] and not node.args.is_empty():
			var screen = node.args[0].get("value")
			if targets.has(screen):
				var first := 1 if node.func.id in ["Show", "ShowMenu"] else 2
				var args := []
				for arg in node.args.slice(first): args.append([null, arg])
				for kw in node.keywords: args.append([kw.arg, kw.value])
				collect_arguments(screen, args)
		for item in node.values(): collect_calls(item)

func collect_arguments(screen: String, arguments: Array) -> void:
	for target in targets.get(screen, []):
		var position := 0
		for argument in arguments:
			if argument[0] == target.name or argument[0] == null and position == target.position:
				collect_names(target, argument[1])
			if argument[0] == null: position += 1

static func collect_names(target: Dictionary, expression: Dictionary) -> void:
	if not target.valid: return
	if expression.get("type") == "IfExp":
		collect_names(target, expression.body)
		collect_names(target, expression.orelse)
	elif expression.get("type") == "Constant" and (expression.value == null or expression.value is String):
		if expression.value not in target.values: target.values.append(expression.value)
	else: target.valid = false

static func choice(name: String, values: Array) -> Dictionary:
	if values.size() == 1: return Parser.constant(values[0])
	# Keep expression depth logarithmic even for a large style catalogue.
	var middle := values.size() >> 1
	var left := values.slice(0, middle)
	var condition := {"type": "Compare", "left": {"type": "Name", "id": name}, "ops": [{"type": "In"}], "comparators": [{"type": "List", "elts": left.map(Parser.constant)}]}
	return {"type": "IfExp", "test": condition, "body": choice(name, left), "orelse": choice(name, values.slice(middle))}
