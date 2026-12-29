@tool
extends RefCounted
## Split initialization-time values from native, live conditional selection.
const Catalog = preload("res://addons/rendot/runtime/asset_catalog.gd")
static func computed(node) -> bool:
	if not node is Dictionary: return false
	match node.get("type"):
		"Name", "Attribute", "Subscript": return true
		"Call":
			if node.func.get("id") in ["ConditionSwitch", "ShowingSwitch"]: return true
			if preload("res://addons/rendot/language/expressions.gd").new().call_name(node.func) in ["gui.text_properties", "gui.button_text_properties", "gui.button_properties", "gui.preference", "ui.text_properties", "ui.button_text_properties", "ui.button_properties", "ui.preference"]: return true
			return node.args.any(computed) or node.keywords.any(func(kw): return computed(kw.value))
		"List", "Tuple": return node.elts.any(computed)
		"Dict": return node.values.any(computed)
		"Constant": return false
	return true

static func snapshot(node: Dictionary) -> Dictionary:
	if node.get("type") == "Call" and node.func.get("id") in ["ConditionSwitch", "ShowingSwitch"]:
		var choices := []
		for index in range(1, node.args.size(), 2): choices.append(snapshot(node.args[index]))
		return {"type": "List", "elts": choices}
	var result := node.duplicate(true)
	for key in result:
		if result[key] is Dictionary: result[key] = snapshot(result[key])
		elif result[key] is Array:
			result[key] = result[key].map(func(value): return snapshot(value) if value is Dictionary else value)
	return result

static func has_switch(node) -> bool:
	if node is Dictionary:
		if node.get("type") == "Call" and node.func.get("id") in ["ConditionSwitch", "ShowingSwitch"]: return true
		return node.values().any(has_switch)
	return node is Array and node.any(has_switch)

# Fold only unconditional values visible when the style was declared.
static func prepare(program: Dictionary, localized: Dictionary, assets: Dictionary, translated_text := false) -> Dictionary:
	var records: Array = program.get("native_initialization", [])
	var mutable := {}
	collect_gui_writes(program.get("screens", {}), mutable)
	collect_gui_writes(program.get("instructions", []), mutable)
	var declarations := {}
	var properties := {}
	var fields := {}
	var styles := []
	var names := preload("res://addons/rendot/language/expressions.gd").new()
	var writes := {}
	var canvas := {}
	for record in records:
		if record.kind in ["set", "augment", "invoke", "call", "append"]: collect_gui_writes(record, mutable)
		var target: String = record.get("name", "")
		if record.get("target") is Dictionary and not record.target.is_empty(): target = names.call_name(record.target)
		if target.begins_with("gui.") or target in ["config.screen_width", "config.screen_height"]: writes[target] = int(writes.get(target, 0)) + 1
	for original in records:
		var record: Dictionary = original
		if record.kind == "style":
			record = original.duplicate(true)
			styles.append(record)
		if record.kind in ["define", "set", "augment", "invoke"]:
			var name: String = record.get("name", "")
			if record.get("target") is Dictionary and not record.target.is_empty(): name = names.call_name(record.target)
			if name in ["config.screen_width", "config.screen_height"] and record.kind == "define" and not record.has("guards") and writes[name] == 1 and record.value.get("type") == "Constant":
				canvas[name] = true
			if not name.begins_with("gui."): continue
			declarations.erase(name)
			if record.kind != "define" or record.has("guards") or writes.get(name) != 1 or localized.has(name.trim_prefix("gui.")) or mutable.has(name) or mutable.has("gui.*"): continue
			var value: Dictionary = record.value
			if value.get("type") == "Call" and names.call_name(value.func) in ["gui.preference", "ui.preference"] and value.args.size() == 2 and value.keywords.is_empty():
				var preference = value.args[0].get("value")
				if not preference is String or mutable.has("preference." + preference) or mutable.has("preference.*"): continue
				value = value.args[1]
			if value.get("type") == "Constant": declarations[name] = value
		if record.kind != "style" or record.value.get("variant") != null: continue
		var handled := {}
		for key in record.value.properties.keys():
			var value: Dictionary = record.value.properties[key]
			var replacement := {}
			if key == "language":
				if translated_text and value.get("type") == "Constant" and value.get("value") is String:
					handled[key] = true
					continue
				record.value.properties.erase(key)
				fields["gui.language"] = true
				handled[key] = true
				continue
			if key in ["font", "size", "text_font", "text_size"] and value.get("type") == "Attribute":
				var name: String = names.call_name(value)
				if declarations.has(name):
					replacement = declarations[name]
					if name == "gui.text_font" and key in ["font", "text_font"]: replacement = {"type": "Constant", "value": null}
					fields[name] = true
			elif value.get("type") == "UnaryOp" and value.operand.get("value") is int and value.op.get("type") == "USub":
				replacement = {"type": "Constant", "value": -value.operand.value}
			elif key in ["xsize", "ysize"] and value.get("type") == "BinOp" and value.op.get("type") == "Sub" and value.right.get("value") is int and value.right.value >= 0:
				var dimension := "config.screen_width" if key == "xsize" else "config.screen_height"
				if names.call_name(value.left) == dimension and (canvas.has(dimension) or not writes.has(dimension)): replacement = {"type": "NativeCanvasInset", "inset": value.right.value, "axis": key}
			elif key == "background" and texture_switch(value, assets, program.get("images", {})):
				replacement = value
			if replacement.is_empty(): continue
			record.value.properties[key] = replacement
			handled[key] = true
		if not handled.is_empty():
			properties.get_or_add(record.get("file", ""), {})[int(record.get("line", 0))] = handled
			record["scene_properties"] = handled
	return {"records": styles, "properties": properties, "fields": fields, "declarations": declarations}

# Inline widget properties are evaluated after initialization. Keep live or localized references intact.
static func inline_typography(value: Variant, declarations: Dictionary, handled: Dictionary) -> void:
	if value is Array:
		for entry in value: inline_typography(entry, declarations, handled)
	elif value is Dictionary:
		if value.has("widget") and value.get("properties") is Dictionary:
			for key in ["font", "size", "text_font", "text_size"]:
				var expression: Dictionary = value.properties.get(key, {})
				if expression.get("type") == "Attribute" and expression.value == {"type": "Name", "id": "gui"}:
					var name: String = "gui." + expression.attr
					if declarations.has(name):
						value.properties[key] = declarations[name]
						handled[name] = true
		for child in value.values(): inline_typography(child, declarations, handled)


static func collect_gui_writes(node: Variant, found: Dictionary) -> void:
	if node is Array:
		for entry in node: collect_gui_writes(entry, found)
	elif node is Dictionary:
		if node.get("target") is Dictionary: mark_target(node.target, found)
		for target in node.get("targets", []):
			if target is Dictionary: mark_target(target, found)
		if node.get("type") == "Call":
			var names := preload("res://addons/rendot/language/expressions.gd").new()
			var name := names.call_name(node.func)
			var args: Array = node.args
			if name == "Function" and not args.is_empty():
				name = names.call_name(args[0])
				args = args.slice(1)
			if name in ["gui.SetPreference", "gui.TogglePreference", "gui.set_preference", "gui.toggle_preference"] and not args.is_empty():
				found["preference." + str(args[0].get("value", "*"))] = true
			elif name in ["SetField", "ToggleField", "IncrementField", "CycleField", "SetDict", "ToggleDict", "IncrementDict", "CycleDict", "FieldValue", "DictValue"] and args.size() >= 2:
				mark_member(names.call_name(args[0]), str(args[1].get("value", "*")), found)
			elif name in ["SetVariable", "ToggleVariable", "IncrementVariable", "CycleVariable", "VariableValue"] and not args.is_empty():
				var field: String = str(args[0].get("value", ""))
				if field.begins_with("gui."): found[field] = true
				if field.begins_with("persistent._gui_preference"): found["preference.*"] = true
		for child in node.values(): collect_gui_writes(child, found)

static func mark_target(target: Dictionary, found: Dictionary) -> void:
	var names := preload("res://addons/rendot/language/expressions.gd").new()
	if target.get("type") == "Subscript":
		mark_member(names.call_name(target.value), str(target.slice.get("value", "*")), found)
	elif target.get("type") == "Attribute":
		mark_member(names.call_name(target.value), target.attr, found)
	elif target.get("id") == "gui": found["gui.*"] = true

static func mark_member(owner: String, member: String, found: Dictionary) -> void:
	if owner == "gui": found["gui." + member] = true
	if owner == "persistent" and member == "_gui_preference": found["preference.*"] = true
	if owner == "persistent._gui_preference": found["preference." + member] = true

static func texture_switch(value: Dictionary, assets: Dictionary, images: Dictionary) -> bool:
	if value.get("type") != "Call" or value.func.get("id") != "ConditionSwitch" or not value.keywords.is_empty() or value.args.is_empty() or value.args.size() % 2: return false
	for i in range(0, value.args.size(), 2):
		if not value.args[i].get("value") is String: return false
		var image: Dictionary = value.args[i + 1]
		var path: String
		if image.get("type") == "Constant" and image.get("value") is String:
			path = image.value
			if images.has(path): return false
		else:
			if image.get("type") != "Call" or image.func.get("id") != "Image" or image.args.size() != 1 or not image.args[0].get("value") is String: return false
			for kw in image.keywords:
				if kw.arg not in ["xalign", "yalign"] or not (kw.value.get("value") is float or kw.value.get("value") is int): return false
			path = image.args[0].value
		var resource_path := Catalog.resolve(assets, path)
		if resource_path.is_empty() or resource_path.get_extension().to_lower() not in Catalog.IMAGE_EXTENSIONS: return false
	return true
