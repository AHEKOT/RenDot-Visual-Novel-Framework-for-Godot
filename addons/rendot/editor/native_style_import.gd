@tool
extends RefCounted
## Resolves source style names during conversion. No source style tree is saved.
var styles: Dictionary = {}
var localized_styles := {}
var errors: Array[String] = []
var used: Dictionary = {}
var records: Array = []
var bags = preload("res://addons/rendot/editor/style_property_bags.gd").new()

func resolve(style_name: String, trail: Array[String] = []) -> Dictionary:
	return resolve_text(style_name, false, trail)

func resolve_text(style_name: String, text: bool, trail: Array[String] = []) -> Dictionary:
	if trail.has(style_name):
		errors.append("Cyclic style inheritance: " + " -> ".join(trail + [style_name]))
		return {}
	if styles.has(style_name): used[style_name] = true
	var definition: Dictionary = styles.get(style_name, {})
	var result := {}
	var parent = definition.get("parent", null)
	if parent == null and style_name != "default": parent = style_name.substr(style_name.find("_") + 1) if style_name.contains("_") else "default"
	if parent != null:
		var next := trail.duplicate()
		next.append(style_name)
		result = resolve_text(str(parent), text, next)
	# The standard viewport style expands to its offered area. Without this
	# inherited default, a scroll view's zero minimum collapses its ancestors.
	if style_name == "viewport":
		for axis in ["xfill", "yfill"]: result[axis] = {"type": "Constant", "value": true}
	if style_name in ["vbar", "vslider", "vscrollbar"]: result.bar_vertical = {"type": "Constant", "value": true}
	if style_name == "vscrollbar": result.bar_invert = {"type": "Constant", "value": true}
	var layers: Array = records.filter(func(record): return record.get("kind") == "style" and record.name == style_name)
	if layers.is_empty(): layers = [{"value": definition}]
	for layer in layers:
		if layer.value.get("variant") != null:
			if layer.value.get("parent") != null:
				errors.append("Conditional style inheritance requires a native binding: " + style_name); continue
			var keys: Dictionary = layer.value.get("properties", {}).duplicate()
			if keys.has("properties"):
				var expanded: Dictionary = bags.expand(keys.properties, keys.properties, {})
				keys.erase("properties")
				keys.merge(expanded, false)
			if layer.value.properties.values().any(func(value): return preload("res://addons/rendot/editor/style_capture.gd").has_switch(value)):
				errors.append("Conditional artwork in a variant style requires a native binding: " + style_name); continue
			var capture := {"type": "NativeStyleBlock", "style": style_name, "property": bags.slot(layer)}
			var dictionary := {"type": "Dict", "keys": keys.keys().map(func(key): return {"type": "Constant", "value": key})}
			result.merge(bags.expand(dictionary, capture, result), true)
			continue
		var own := {}
		for key in layer.value.get("properties", {}):
			var value: Dictionary = layer.value.properties[key]
			if key == "properties":
				var inherited := result.duplicate()
				inherited.merge(own, true)
				apply_state_colors(inherited, own)
				var captured := {"type": "NativeStyleValue", "style": style_name, "property": bags.slot(layer) if layer.has("file") else "properties", "expression": value}
				own.merge(bags.expand(value, captured, inherited), true)
			else:
				own[key] = {"type": "NativeStyleValue", "style": style_name, "property": key, "expression": value} if not layer.get("scene_properties", {}).has(key) and preload("res://addons/rendot/editor/style_capture.gd").computed(value) else value
		result.merge(own, true)
		apply_state_colors(result, own)
	if text and localized_styles.has(style_name):
		var overrides := {}
		for key in localized_styles[style_name]:
			overrides[key] = {"type": "LocalizedStyle", "style": style_name, "property": key, "fallback": result.get(key, {"type": "Constant", "value": null})}
		if overrides.has("color"):
			for prefix in preload("res://addons/rendot/presentation/native_ui/color_states.gd").PREFIXES:
				var state: String = prefix + "color"
				overrides[state] = overrides.color.duplicate()
				overrides[state].fallback = result.get(state, overrides.color.fallback)
		result.merge(overrides, true)
	errors.append_array(bags.errors)
	bags.errors.clear()
	return result

static func apply_state_colors(result: Dictionary, own: Dictionary) -> void:
	preload("res://addons/rendot/presentation/native_ui/color_states.gd").apply(result, own)

func literal_string(expression, description: String, fallback := "") -> String:
	if expression == null: return fallback
	if expression.get("type") == "Constant":
		if expression.get("value") == null: return ""
		if expression.value is String: return expression.value
	errors.append("Dynamic " + description + " requires a native theme binding.")
	return fallback

static func normalize_text_names(values: Dictionary) -> Dictionary:
	var result := {}
	for key in values:
		result[{"minwidth": "min_width", "text_minwidth": "text_min_width"}.get(key, key)] = values[key]
	return result

const AREA_ALIASES := ["pos", "anchor", "align", "xalign", "yalign", "xcenter", "ycenter", "xycenter", "xysize", "xminimum", "yminimum", "xmaximum", "ymaximum"]

func expand_area(values: Dictionary) -> void:
	if not values.has("area"): return
	var area: Dictionary = values.area
	values.erase("area")
	if area.get("type") not in ["Tuple", "List"] or area.elts.size() != 4:
		errors.append("A widget area requires (x, y, width, height).")
		return
	for key in AREA_ALIASES: values.erase(key)
	for index in 4: values[["xpos", "ypos", "xsize", "ysize"][index]] = area.elts[index]
	for key in ["xanchor", "yanchor"]: values[key] = {"type": "Constant", "value": 0}

func properties(widget: String, inline: Dictionary, inherited_prefix: String) -> Dictionary:
	# Resolve each finite style chain independently. Mixing their inheritance
	# before selection would retain properties from the inactive style.
	for selector in ["style", "text_style"]:
		var selected: Dictionary = inline.get(selector, {})
		if selected.get("type") != "IfExp": continue
		var branches: Array[Dictionary] = []
		for value in [selected.body, selected.orelse]:
			var branch := inline.duplicate()
			branch[selector] = value
			branches.append(properties(widget, branch, inherited_prefix))
		var names := branches[0].duplicate()
		names.merge(branches[1], false)
		var combined := {}
		for name in names:
			var empty := {"type": "Constant", "value": null}
			if name in ["box_reverse", "order_reverse", "box_wrap", "xfit", "yfit"]: empty.value = false
			elif name == "box_wrap_spacing": empty.value = 0
			var first: Dictionary = branches[0].get(name, empty)
			var second: Dictionary = branches[1].get(name, empty)
			combined[name] = first if first == second else {"type": "IfExp", "test": selected.test, "body": first, "orelse": second}
		return combined
	var prefix := literal_string(inline.get("style_prefix"), "style prefix", inherited_prefix)
	var explicit := literal_string(inline.get("style"), "style name")
	var role := "button" if widget == "textbutton" else "image_button" if widget == "imagebutton" else widget
	var names: Array[String] = [explicit if not explicit.is_empty() else (prefix + "_" if not prefix.is_empty() else "") + role]
	var result := {}
	for style_name in names: result.merge(normalize_text_names(resolve_text(style_name, widget in ["text", "input"])), true)
	if widget in ["textbutton", "label"]:
		# Label/button text has its own style chain. Container placement must
		# never be copied from that chain to the outer displayable.
		var text_names: Array[String] = ["default"]
		var selected_text := literal_string(inline.get("text_style"), "text style name")
		if not selected_text.is_empty():
			text_names = [selected_text]
		elif not explicit.is_empty(): text_names.append(explicit + "_text")
		else:
			text_names.append(role + "_text")
			if not prefix.is_empty(): text_names.append(prefix + "_" + role + "_text")
		for style_name in text_names:
			var text_properties := normalize_text_names(resolve_text(style_name, true))
			for property in text_properties:
				if property == "alt":
					var outer: Dictionary = result.get("alt", {"type": "Constant", "value": null})
					result[property] = {"type": "IfExp", "test": {"type": "Compare", "left": outer, "ops": [{"type": "IsNot"}], "comparators": [{"type": "Constant", "value": null}]}, "body": outer, "orelse": text_properties[property]}
					continue
				if widget == "label" and (property in preload("res://addons/rendot/presentation/native_ui/paragraph_style.gd").KEYS or property in preload("res://addons/rendot/presentation/text_reveal.gd").KEYS): result[property] = text_properties[property]
				if widget == "label" and property in ["xalign", "yalign"]: result["text_" + property] = text_properties[property]
				if property == "min_width": result["text_min_width" if widget == "textbutton" else "min_width"] = text_properties[property]
				if property in ["size", "color", "font", "bold", "italic", "language", "outlines", "line_spacing", "text_align", "textalign", "layout", "kerning"] or property.ends_with("_color"):
					result[property] = text_properties[property]
	if widget == "input" and not localized_styles.is_empty():
		for key in preload("res://addons/rendot/presentation/native_ui/paragraph_style.gd").KEYS:
			if result.get(key, {}).get("type") == "LocalizedStyle": result.erase(key)
	if inline.has("properties"):
		result.merge(bags.expand(inline.properties, inline.properties, result), true)
		errors.append_array(bags.errors)
		bags.errors.clear()
	result = normalize_text_names(result)
	if widget != "mousearea":
		expand_area(result)
		if inline.has("area"):
			inline = inline.duplicate()
			expand_area(inline)
			for key in AREA_ALIASES: result.erase(key)
	result.merge(normalize_text_names(inline), true)
	result.erase("properties")
	apply_state_colors(result, inline)
	# Prefixed inline text properties have the same precedence as ordinary
	# inline text colors, including their explicit hover/selected variants.
	var text_inline := {}
	for property in inline:
		if property.ends_with("color") and not property.begins_with("text_"):
			text_inline[property] = inline[property]
	for property in inline:
		if property.begins_with("text_") and property.ends_with("color"):
			text_inline[property.substr(5)] = inline[property]
	var text_states := {}
	apply_state_colors(text_states, text_inline)
	for property in text_states:
		result["text_" + property] = text_states[property]
	result.erase("style")
	result.erase("style_prefix")
	if widget in ["textbutton", "label"]: result.erase("text_style")
	return result
