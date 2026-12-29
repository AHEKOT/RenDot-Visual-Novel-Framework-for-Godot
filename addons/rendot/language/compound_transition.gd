@tool
extends RefCounted
## Validate serialized inputs before constructing any transition surfaces.
const Geometry = preload("res://addons/rendot/runtime/transition_geometry.gd")
const PARAMETERS := {"MultipleTransition": ["args"], "ComposeTransition": ["trans", "before", "after"]}
const MOTION := ["move", "moveinleft", "moveinright", "moveintop", "moveinbottom", "moveoutleft", "moveoutright", "moveouttop", "moveoutbottom",
	"ease", "easeinleft", "easeinright", "easeintop", "easeinbottom", "easeoutleft", "easeoutright", "easeouttop", "easeoutbottom"]
const SIMPLE := ["swing", "dissolve", "fade", "pixellate", "blinds", "squares"] + Geometry.PUSH + Geometry.CROP
const EFFECTS := ["Swing", "Dissolve", "Fade", "Pause", "ImageDissolve", "AlphaDissolve", "PushMove", "CropMove", "Pixellate"]

static func shape_error(kind: String, count: int, keys: Array) -> String:
	var fields: Array = PARAMETERS[kind]
	if count > fields.size() or count == 0 and not keys.has(fields[0]) or keys.any(func(key): return fields.find(key) < count):
		return "Use " + kind + "(" + ", ".join(fields) + ")."
	return ""

static func options(spec: Dictionary) -> Dictionary:
	var result: Dictionary = spec.kwargs.duplicate()
	for index in spec.args.size(): result[PARAMETERS[spec.constructor][index]] = spec.args[index]
	return result

static func kind(spec: Dictionary) -> String:
	return str(spec.args[0]) if spec.constructor == "BuiltinTransition" else spec.constructor

static func scene_error(scene) -> String:
	if scene is bool or scene is String and not scene.is_empty(): return ""
	if scene is Dictionary and scene.get("constructor") in ["Solid", "Image", "Text", "Null", "Frame", "Composite", "LiveComposite", "AlphaMask", "AlphaBlend", "Flatten", "ConditionSwitch", "ShowingSwitch"] and scene.get("args") is Array and scene.get("kwargs") is Dictionary:
		return preload("res://addons/rendot/language/call_contracts.gd").value_error(scene.constructor, scene.args, scene.kwargs)
	return "MultipleTransition scene slots require False, True, an image name or a supported displayable."

static func error(spec, allow_motion := false, depth := 0, whole_stage := true) -> String:
	if depth > 24: return "Transition nesting is too deep."
	if not spec is Dictionary or not spec.get("constructor") is String or not spec.get("args") is Array or not spec.get("kwargs") is Dictionary:
		return "Expected a transition between scenes."
	var name: String = spec.constructor
	if name == "BuiltinTransition":
		if spec.args.size() != 1 or not spec.kwargs.is_empty() or not spec.args[0] is String: return "Invalid built-in transition."
		if spec.args[0] in SIMPLE or allow_motion and spec.args[0] in MOTION: return ""
		return "Unsupported transition in this position: " + str(spec.args[0])
	if name in EFFECTS or allow_motion and name == "MoveTransition":
		return preload("res://addons/rendot/language/call_contracts.gd").value_error(name, spec.args, spec.kwargs)
	if name not in PARAMETERS: return "Unsupported compound transition step: " + name
	var problem := shape_error(name, spec.args.size(), spec.kwargs.keys())
	if not problem.is_empty(): return problem
	var params := options(spec)
	if name == "MultipleTransition":
		if not params.args is Array or params.args.size() < 3 or params.args.size() % 2 != 1:
			return "MultipleTransition requires an odd-length list of at least three alternating scenes and transitions."
		for index in params.args.size():
			var item = params.args[index]
			problem = scene_error(item) if index % 2 == 0 else error(item, false, depth + 1, whole_stage)
			if not problem.is_empty(): return "MultipleTransition item %d: %s" % [index + 1, problem]
	else:
		for key in ["trans", "before", "after"]:
			if key != "trans" and params.get(key) == null: continue
			problem = error(params[key], whole_stage and key != "trans", depth + 1, whole_stage)
			if not problem.is_empty(): return "ComposeTransition %s: %s" % [key, problem]
	return ""
