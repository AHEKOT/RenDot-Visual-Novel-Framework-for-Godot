@tool
extends RefCounted
## Bake a named crop transition into clips. The controller supplies coordinates
## from the screen scope without evaluating ATL or Python during playback.
const Values = preload("res://addons/rendot/editor/native_proxy_import.gd")
const Named = preload("res://addons/rendot/editor/native_atl_transform_import.gd")
const Motion = preload("res://addons/rendot/presentation/native_ui/motion.gd")
const Layout = preload("res://addons/rendot/presentation/native_ui/layout.gd")
const WindowClip = preload("res://addons/rendot/presentation/native_ui/crop_window.gd")
const ATL = preload("res://addons/rendot/presentation/atl.gd")
const Expr = preload("res://addons/rendot/language/expression_parser.gd")
var named := Named.new()
var parameters := {}
var positions := {}
var frames := {}
var clips := AnimationLibrary.new()
var error := ""

static func has_crop(block: Dictionary) -> bool:
	for step in block.get("fields", {}).get("statements", []):
		if step.type == "RawOn" and step.fields.handlers.values().any(has_crop): return true
		if step.type == "RawMultipurpose" and step.fields.properties.any(func(pair): return pair[0] == "crop"): return true
	return false

func substitute(node: Dictionary) -> Dictionary:
	match node.type:
		"Name":
			if parameters.has(node.id): return parameters[node.id]
		"Tuple", "List":
			var result := node.duplicate()
			result.elts = node.elts.map(substitute)
			return result
		"BinOp":
			var result := node.duplicate()
			result.left = substitute(node.left)
			result.right = substitute(node.right)
			return result
		"UnaryOp":
			var result := node.duplicate()
			result.operand = substitute(node.operand)
			return result
		"Constant": return node
	return Expr.constant(named.evaluate(node, named.values.context))

func clip(event: String, field: String, transition: Dictionary) -> void:
	var animation := Animation.new()
	animation.resource_name = event
	var track := animation.add_track(Animation.TYPE_VALUE)
	animation.track_set_path(track, NodePath(".:values:" + field))
	animation.track_set_interpolation_loop_wrap(track, false)
	var curve = transition.get("warper")
	if curve == null:
		animation.length = 0.001
		animation.track_insert_key(track, 0, 1.0)
	else:
		var duration = named.evaluate(transition.duration, named.values.context)
		if curve not in ATL.CURVES or not (duration is float or duration is int) or not is_finite(duration) or duration <= 0:
			error = "GUI crop animation requires a supported curve and positive constant duration."
			return
		animation.length = duration
		var count := 1 if curve in ["linear", "pause", "instant"] else 256
		if curve == "pause": animation.value_track_set_update_mode(track, Animation.UPDATE_DISCRETE)
		for i in count + 1:
			var ratio := float(i) / count
			animation.track_insert_key(track, duration * ratio, ATL.warp(ratio, curve))
	clips.add_animation(event, animation)

func read_steps(steps: Array, event: String) -> void:
	for step in steps:
		var fields: Dictionary = step.fields
		if step.type != "RawMultipurpose" or fields.revolution != null or not fields.expressions.is_empty() or fields.properties.is_empty():
			error = "GUI crop transitions require direct properties."
			return
		for pair in fields.properties:
			var value := substitute(named.node(pair[1]))
			if pair[0] != "crop":
				if not event.is_empty() or fields.warper != null or pair[0] not in Layout.POSITIONS + Layout.POSITION_ALIASES + ["offset", "xoffset", "yoffset"]:
					error = "Unsupported GUI crop transition property: " + str(pair[0])
					return
				positions[pair[0]] = value
				continue
			if value.type in ["Tuple", "List"] and value.elts.size() != 4 or value.type == "Constant" and not (value.value is Array and value.value.size() == 4):
				error = "A GUI crop needs four coordinates."
				return
			var key := event
			if key in ["", "show"]: key = "start" if fields.warper == null else "end"
			if frames.has(key) or key == "end" and not frames.has("start") or key == "hide" and fields.warper == null or key == "replace" and fields.warper != null:
				error = "Use an initial crop, one optional reveal, a static replacement and one timed hide."
				return
			frames[key] = value
			if key == "end": clip("show", "reveal", fields)
			if key == "hide": clip("hide", "conceal", fields)
			if key == "replace": clip("replace", "replacement", fields)

func parse(expression: Dictionary, program: Dictionary) -> bool:
	var name := Named.name_of(expression)
	if name.is_empty(): return false
	var definition: Dictionary = program.get("transforms", {}).get(name, {})
	if not has_crop(definition.get("atl", {})): return false
	named.program = program
	named.values = Values.new()
	for record in program.get("native_initialization", []): named.values.capture(record)
	var args: Array = expression.get("args", [])
	var formal: Array = definition.get("parameters", [])
	if named.values.atl_errors.has(name): error = named.values.atl_errors[name]; return true
	if not named.values.named_atl.has(name): error = "Missing named crop transform: " + name; return true
	if args.size() > formal.size(): error = "Too many transform arguments: " + name; return true
	for i in args.size(): parameters[formal[i].name] = args[i]
	for kw in expression.get("keywords", []):
		if parameters.has(kw.arg) or not formal.any(func(item): return item.name == kw.arg):
			error = "Invalid transform argument: " + str(kw.arg)
			return true
		parameters[kw.arg] = kw.value
	for parameter in formal:
		if parameter.name == "child": error = "Child-bound crop transforms require native composition."; return true
		if parameters.has(parameter.name): continue
		if parameter.required: error = "Missing transform argument: " + parameter.name; return true
		parameters[parameter.name] = Expr.constant(named.values.atl_defaults[name][parameter.name])
	var steps: Array = definition.atl.fields.statements.duplicate()
	var handlers := {}
	if not steps.is_empty() and steps.back().type == "RawOn": handlers = steps.pop_back().fields.handlers
	if handlers.keys().any(func(key): return key not in ["show", "replace", "hide"]):
		error = "Unsupported GUI crop lifecycle handler."
		return true
	read_steps(steps, "")
	for event in ["show", "replace", "hide"]:
		if handlers.has(event) and error.is_empty(): read_steps(handlers[event].fields.statements, event)
	if not named.error.is_empty(): error = named.error
	if not error.is_empty(): return true
	if not frames.has("start"): error = "GUI crop requires a starting rectangle."; return true
	if not clips.has_animation("show"): clip("show", "reveal", {})
	if clips.has_animation("hide"):
		for key in ["show", "replace"]:
			if clips.has_animation(key): clips.get_animation(key).set_meta("rendot_hide", "hide")
	return true

func dictionary(gui, node: Dictionary, entries: Dictionary) -> String:
	var pieces := PackedStringArray()
	for key in entries: pieces.append(JSON.stringify(key) + ": " + gui.gd(entries[key], node))
	return "{" + ", ".join(pieces) + "}"

func mount(gui, node: Dictionary, window: Control, root: Control, code: Array[String], reference: String) -> void:
	var layout := Layout.new()
	layout.name = "Layout"
	window.add_child(layout)
	layout.owner = root
	var motion := Motion.new()
	motion.name = "Motion"
	window.add_child(motion)
	motion.owner = root
	motion.add_animation_library("", clips)
	motion.prepare_players(root)
	code.append("\t" + reference + ".configure(" + dictionary(gui, node, positions) + ", " + dictionary(gui, node, frames) + ", self)")
