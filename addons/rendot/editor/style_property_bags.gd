@tool
extends RefCounted
## Expands known property keys without freezing their initialization-time values.
const Helpers = preload("res://addons/rendot/runtime/gui_properties.gd")
const Colors = preload("res://addons/rendot/presentation/native_ui/color_states.gd")
var gui_names: Array = []
var errors: Array[String] = []

func expand(expression: Dictionary, value: Dictionary, inherited: Dictionary) -> Dictionary:
	var keys: Array = []
	if expression.get("type") == "Dict":
		for key in expression.keys:
			if key.get("type") != "Constant" or not key.get("value") is String:
				errors.append("GUI property dictionaries require literal string keys during migration."); return {}
			keys.append(key.value)
	elif expression.get("type") == "Call":
		var name: String = preload("res://addons/rendot/language/expressions.gd").new().call_name(expression.func)
		var text := name in ["gui.text_properties", "gui.button_text_properties", "ui.text_properties", "ui.button_text_properties"]
		if not text and name not in ["gui.button_properties", "ui.button_properties"]:
			errors.append("Custom GUI property dictionaries require an explicit native binding: " + name); return {}
		if not expression.args.all(func(arg): return arg.get("type") == "Constant") or not expression.keywords.all(func(kw): return kw.value.get("type") == "Constant"):
			errors.append("Computed GUI property kinds require an explicit native binding."); return {}
		var args: Array = expression.args.map(func(arg): return arg.value)
		var kwargs := {}
		for kw in expression.keywords: kwargs[kw.arg] = kw.value.value
		var error := Helpers.arguments_error(not text, args, kwargs)
		if not error.is_empty(): errors.append(error); return {}
		var kind = args[0] if not args.is_empty() else kwargs.get("kind")
		if text:
			var prefix := (str(kind) + "_" if kind != null else "") + "text_"
			for variable in gui_names:
				if str(variable).begins_with(prefix) and Helpers.text_key(str(variable).trim_prefix(prefix), kind != null): keys.append(str(variable).trim_prefix(prefix))
			if (args[1] if args.size() > 1 else kwargs.get("accent", false)): keys.append("color")
			if kind != null and prefix + "xalign" in gui_names: keys.append_array(["xalign", "textalign", "text_align", "layout"])
		else:
			keys.append("background")
			for pair in [["borders", "padding"], ["width", "xsize"], ["height", "ysize"]]:
				if str(kind) + "_" + pair[0] in gui_names: keys.append(pair[1])
	else:
		errors.append("GUI property dictionaries require known keys or a native binding."); return {}
	var result := {}
	for key in keys:
		result[key] = member(value, [key], inherited.get(key, {"type": "Constant", "value": null}))
	# Missing dictionary entries inherit. A supplied color must still override
	# its parent's state colors according to the source style search order.
	for index in Colors.PREFIXES.size():
		var candidates: Array = []
		for prefix in Colors.FALLBACKS[index]:
			if prefix + "color" in keys: candidates.append(prefix + "color")
		if not candidates.is_empty():
			var key: String = Colors.PREFIXES[index] + "color"
			result[key] = member(value, candidates, inherited.get(key, inherited.get("color", {"type": "Constant", "value": null})))
	return result

static func member(value: Dictionary, keys: Array, fallback: Dictionary) -> Dictionary:
	return {"type": "NativeStyleMember", "value": value, "keys": keys, "fallback": fallback}

static func slot(record: Dictionary) -> String:
	return "_properties_" + JSON.stringify([record.get("file", ""), record.get("line", 0), record.get("name", "")]).sha256_text().left(16)
