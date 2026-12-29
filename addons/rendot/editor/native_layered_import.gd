@tool
extends "res://addons/rendot/language/native_writer.gd"
## Lower literal constructor trees into editable layeredimage clauses.
const Parser = preload("res://addons/rendot/language/expression_parser.gd")
const Geometry = preload("res://addons/rendot/editor/native_proxy_import.gd")
const Part = preload("res://addons/rendot/presentation/appearance_part.gd")
const FILTERS := ["when", "if_all", "if_any", "if_not"]
var lines: Array[String] = []
var format_name := ""
var image_format := ""

func options(call: Dictionary, positional: Array, extra: Array = []) -> Dictionary:
	var result := {}
	if call.args.size() > positional.size(): errors.append("Too many arguments for " + call.func.id + ".")
	for i in mini(call.args.size(), positional.size()): result[positional[i]] = call.args[i]
	for keyword in call.keywords:
		if result.has(keyword.arg) or keyword.arg not in positional + extra:
			errors.append("Unsupported or duplicate " + call.func.id + " argument: " + str(keyword.arg))
		else: result[keyword.arg] = keyword.value
	return result

func literal(node: Dictionary, field: String):
	if node.get("type") == "Constant": return node.value
	errors.append("LayeredImage requires a literal " + field + ".")
	return null

func string_value(fields: Dictionary, field: String, identifier := false) -> String:
	if not fields.has(field): return ""
	var value = literal(fields[field], field)
	if value == null: return ""
	if value is String and (not identifier or value.is_valid_identifier()): return value
	errors.append("Invalid LayeredImage " + field + ".")
	return ""

func elements(node: Dictionary, field: String) -> Array:
	if node.get("type") in ["List", "Tuple"]: return node.elts
	errors.append("LayeredImage requires a literal list or tuple for " + field + ".")
	return []

func emit(depth: int, text: String) -> void:
	lines.append("    ".repeat(depth) + text)

func read(name: String, call: Dictionary) -> void:
	var root := options(call, ["attributes", "at", "name", "image_format", "format_function", "attribute_function", "offer_screen"], Geometry.PROPERTIES)
	format_name = string_value(root, "name")
	image_format = string_value(root, "image_format")
	for key in ["format_function", "attribute_function", "offer_screen"]:
		if root.has(key) and literal(root[key], key) != null: errors.append("Custom " + key + " requires a native actor.")
	var remaining := image_format.replace("{image}", "").replace("{name}", "")
	if remaining.contains("{") or remaining.contains("}"):
		errors.append("LayeredImage image_format supports {name} and {image}.")
	emit(0, "layeredimage " + name + ":")
	properties(root, 1)
	for item in elements(root.get("attributes", {}), "attributes"):
		if not errors.is_empty(): return
		var kind: String = item.get("func", {}).get("id", "")
		match kind:
			"Attribute": attribute(item)
			"Condition": condition(item, 1, true)
			"ConditionGroup": condition_group(item, 1)
			_:
				var data := options(item, ["image"], FILTERS + ["at"] + Geometry.PROPERTIES) if kind == "Always" else {"image": item}
				emit(1, "always:")
				properties(data, 2)
				visual(data.get("image", {}), 2)
	if lines.size() == 1: emit(1, "pass")

func attribute(call: Dictionary) -> void:
	var data := options(call, ["group", "attribute", "image", "default"], ["prefix", "variant", "at"] + FILTERS + Geometry.PROPERTIES)
	var group := string_value(data, "group", true)
	var raw := string_value(data, "attribute", true)
	var prefix := string_value(data, "prefix", true)
	var variant := string_value(data, "variant", true)
	if not data.has("group") or raw.is_empty() or group == "multiple":
		errors.append("Attribute needs an explicit group name or None and a literal attribute identifier.")
		return
	var selected = literal(data.default, "default") if data.has("default") else false
	if not selected is bool: errors.append("Attribute default must be Boolean."); return
	var depth := 1
	if not group.is_empty():
		emit(depth, "group " + group + ":")
		depth += 1
	var key := raw if prefix.is_empty() else prefix + "_" + raw
	emit(depth, "attribute " + key + (" default:" if selected else ":"))
	properties(data, depth + 1)
	var image: Dictionary = data.get("image", Parser.constant(null))
	if image.type == "Constant" and image.value == null:
		if format_name.is_empty(): errors.append("An omitted Attribute image needs a LayeredImage name."); return
		var components := [format_name, group, variant, raw].filter(func(part): return not part.is_empty())
		image = Parser.constant("_".join(components))
	visual(image, depth + 1)

func visual(node: Dictionary, depth: int) -> void:
	var kind: String = node.get("func", {}).get("id", "")
	if kind == "Null" and node.args.is_empty() and node.keywords.is_empty():
		emit(depth, "null")
		return
	var image = literal(node.args[0], "image filename") if kind == "Image" and node.args.size() == 1 and node.keywords.is_empty() else literal(node, "image or texture name")
	if not image is String or image.is_empty():
		errors.append("Use a named image, a texture filename, Image(filename) or Null() in a layered actor.")
		return
	if kind != "Image" and not image_format.is_empty():
		image = image_format.replace("{name}", format_name if not format_name.is_empty() else "None").replace("{image}", image)
	emit(depth, JSON.stringify(image))

func properties(data: Dictionary, depth: int) -> void:
	var predicates: Array[String] = []
	var when := string_value(data, "when")
	if not when.is_empty():
		var problem := Part.condition_error(when)
		if not problem.is_empty(): errors.append(problem); return
		predicates.append("(" + expression(Parser.new().parse(when)) + ")")
	for key in ["if_all", "if_any", "if_not"]:
		if not data.has(key): continue
		var node: Dictionary = data[key]
		var fields := [node] if node.type == "Constant" else elements(node, key)
		var names: Array[String] = []
		for field in fields:
			var value = literal(field, key)
			if not value is String or not value.is_valid_identifier(): errors.append("Expected attribute names in " + key + "."); return
			names.append(value)
		if not names.is_empty():
			predicates.append(("not " if key == "if_not" else "") + "(" + (" and " if key == "if_all" else " or ").join(names) + ")")
	if not predicates.is_empty(): emit(depth, "when " + " and ".join(predicates))
	for key in ["at"] + Geometry.PROPERTIES:
		if data.has(key): emit(depth, key + " " + expression(data[key]))

func condition_group(call: Dictionary, depth: int) -> void:
	var data := options(call, ["conditions"])
	var branches := elements(data.get("conditions", {}), "conditions")
	if branches.is_empty(): errors.append("ConditionGroup requires at least one Condition.")
	for i in branches.size():
		if branches[i].get("func", {}).get("id") != "Condition":
			errors.append("ConditionGroup accepts only Condition branches.")
			return
		condition(branches[i], depth, i == 0)

func condition(call: Dictionary, depth: int, first: bool) -> void:
	var data := options(call, ["condition", "image"], ["nested", "at"] + FILTERS + Geometry.PROPERTIES)
	var source := string_value(data, "condition")
	if source.is_empty(): errors.append("Condition requires a literal story expression."); return
	var parser := Parser.new()
	var test := parser.parse(source)
	if not parser.error.is_empty(): errors.append(parser.error); return
	emit(depth, ("if " if first else "elif ") + expression(test) + ":")
	properties(data, depth + 1)
	if data.has("nested"):
		if data.nested.get("func", {}).get("id") != "ConditionGroup":
			errors.append("Condition nested requires a ConditionGroup.")
			return
		condition_group(data.nested, depth + 1)
	else: visual(data.get("image", {}), depth + 1)
