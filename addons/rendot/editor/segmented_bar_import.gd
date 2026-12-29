@tool
extends RefCounted
## Resolve literal artwork to native resources, retaining live skin selectors.
const Bar = preload("res://addons/rendot/presentation/native_ui/segmented_bar.gd")
const Standard = preload("res://addons/rendot/editor/native_range_import.gd")

static func required(properties: Dictionary, passive: bool, adjustment: bool, vertical: bool) -> bool:
	for key in properties:
		var name := Bar.field(key)
		if name.is_empty(): continue
		var expression: Dictionary = properties[key]
		if expression.get("value") is bool and expression.get("type") == "Constant":
			if key == "bar_vertical" and expression.value == vertical: continue
			if key == "bar_invert" and expression.value == (adjustment and vertical): continue
		if adjustment and key in ["left_bar", "right_bar", "top_bar", "bottom_bar", "insensitive_thumb"]: return true
		if name == "thumb" and (passive or not adjustment and expression.get("type") == "Call"): return true
		if key not in Standard.SKIN: return true
	return false

static func configure(gui, control: Bar, properties: Dictionary, node: Dictionary, reference: String, code: Array[String]) -> Array:
	var handled := []
	var entries: Array[String] = []
	for key in properties:
		var name := Bar.field(key)
		if name.is_empty(): continue
		handled.append(key)
		var expression: Dictionary = properties[key]
		var binding: String
		if name in Bar.TRACKS:
			binding = artwork(gui, control, key, expression, node, reference)
		else:
			if gui.is_literal(expression):
				var error := Bar.option_error(name, gui.theme_import.literal(expression))
				if not error.is_empty(): gui.problem(node, error); continue
			binding = gui.gd(expression, node)
		entries.append(JSON.stringify(key) + ": " + binding)
	code.append("\t" + reference + ".configure({" + ", ".join(entries) + "}, self)")
	return handled

static func artwork(gui, control: Bar, key: String, expression: Dictionary, node: Dictionary, reference: String) -> String:
	if expression.get("type") == "IfExp":
		var yes := artwork(gui, control, key, expression.body, node, reference)
		var no := artwork(gui, control, key, expression.orelse, node, reference)
		return "(" + yes + " if " + gui.gd(expression.test, node, true) + " else " + no + ")"
	if expression.get("type") == "Constant" and expression.get("value") == null: return "null"
	if not gui.literal_resource(expression): return gui.gd(expression, node)
	var framed: bool = expression.get("type") == "Call" and expression.func.get("id") == "Frame" and not expression.args.is_empty()
	var image: Dictionary = expression.args[0] if framed else expression
	var alias: Dictionary = gui.image_alias(image)
	if not alias.is_empty(): image = alias
	var turns := 0
	if image.get("type") == "Call" and image.func.get("id") == "Transform":
		var angle = null
		var padded := true
		if image.args.size() == 1:
			for kw in image.keywords:
				if kw.arg == "rotate": angle = kw.value.get("value")
				elif kw.arg == "rotate_pad": padded = not kw.value.get("value") is bool or kw.value.value
				else: angle = null; break
		if padded or not (angle is int or angle is float) or fmod(float(angle), 90.0) != 0:
			gui.problem(node, "Rotated bar artwork requires a fixed quarter turn and rotate_pad False.")
			return "null"
		turns = posmod(int(angle / 90.0), 4)
		image = image.args[0]
	var spec := image
	if framed:
		spec = expression.duplicate(true)
		spec.args[0] = image
	var state := "hover" if key.begins_with("hover_") else "disabled" if key.begins_with("insensitive_") else "normal"
	var box: StyleBox = gui.theme_import.box(spec, state)
	if box == null: return "null"
	if turns:
		# Rotate the panel at draw time, retaining the imported source texture.
		# Margins refer to the rotated image, so map them back to source sides.
		box.set_meta("rendot_quarter_turns", turns)
		if box is StyleBoxTexture:
			var margins := []
			for side in 4: margins.append(box.get_texture_margin(side))
			for side in 4: box.set_texture_margin(side, margins[(side + turns) % 4])
	var slot := key + "_" + str(control.artwork.size())
	control.artwork[slot] = box
	return reference + ".artwork[" + JSON.stringify(slot) + "]"
