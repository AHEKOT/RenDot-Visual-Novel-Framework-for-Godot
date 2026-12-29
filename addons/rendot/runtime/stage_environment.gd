extends RefCounted
## Optional VN-owned environment state. Host scenes stay outside this record.
const API = preload("res://addons/rendot/language/native_api.gd")

static func call_error(args: Array, kwargs: Dictionary) -> String:
	if args.size() != 1 or kwargs.keys().any(func(key): return key != "interactive"):
		return "stage.environment requires a registered scene name or None and optional interactive=True/False."
	if not (args[0] == null or args[0] is String and not args[0].is_empty()) or not kwargs.get("interactive", false) is bool:
		return "stage.environment requires a non-empty string or None and a boolean interactive flag."
	return ""

static func valid(record, names: PackedStringArray) -> bool:
	if not record is Dictionary: return false
	if record.is_empty(): return true
	if record.keys().any(func(key): return key not in ["scene", "interactive", "state", "media_clocks", "tag_clocks"]): return false
	if not record.get("scene") is String or record.scene not in names or not record.get("interactive") is bool: return false
	if record.has("state") and not API.actor_state_valid(record.state): return false
	if not record.get("tag_clocks", {}) is Dictionary: return false
	for key in record.get("tag_clocks", {}):
		var value = record.tag_clocks[key]
		if not key is String or not (value is int or value is float) or not is_finite(float(value)) or value < 0: return false
	return API.state_value_valid(record)

static func transition_error(args: Array, kwargs: Dictionary) -> String:
	if args.size() != 1 or kwargs.keys().any(func(key): return key != "target"):
		return "stage.transition requires one transition and optional target."
	var spec = args[0]
	if not spec is Dictionary or not spec.get("args") is Array or not spec.get("kwargs") is Dictionary:
		return "stage.transition requires a supported transition value."
	if not API.state_value_valid(spec) or spec.keys().any(func(key): return key not in ["constructor", "args", "kwargs"]): return "Targeted transition values require finite serializable constructor inputs."
	var kind = spec.get("constructor")
	if kind == "BuiltinTransition": kind = spec.args[0] if spec.args.size() == 1 else ""
	const Geometry = preload("res://addons/rendot/runtime/transition_geometry.gd")
	const Compound = preload("res://addons/rendot/language/compound_transition.gd")
	if kind in Compound.PARAMETERS:
		if kwargs.get("target", "stage") != "stage": return "Compound transitions require the whole stage."
		return Compound.error(spec)
	if kind not in Geometry.FIELDS and kind not in Geometry.CROP and kind not in Geometry.PUSH and kind not in ["Swing", "Dissolve", "ImageDissolve", "Pixellate", "AlphaDissolve", "dissolve", "blinds", "squares", "pixellate", "swing"]:
		return "Targeted transitions currently support Swing, Dissolve, ImageDissolve, AlphaDissolve, Pixellate, CropMove, PushMove and built-in dissolve, wipe, slide, push, iris, blinds, squares and pixellate."
	if kind in Geometry.FIELDS or kind in ["Swing", "Dissolve", "ImageDissolve", "Pixellate", "AlphaDissolve"]:
		var problem := preload("res://addons/rendot/language/call_contracts.gd").value_error(kind, spec.args, spec.kwargs)
		if not problem.is_empty(): return problem
	elif not spec.kwargs.is_empty(): return "This targeted transition does not support constructor keyword properties yet."
	var target = kwargs.get("target", "stage")
	if not target is String or target not in ["stage", "environment", "characters"] and not target.begins_with("layer:") and not target.begins_with("actor:"):
		return "Transition target must be stage, environment, characters, layer:<name> or actor:<layer-local tag>."
	return ""

static func image_dissolve_error(args: Array, kwargs: Dictionary) -> String:
	if args.size() < 2 or args.size() > 3: return "ImageDissolve requires a mask, duration and optional integer ramp length."
	if not (args[0] is String and not args[0].is_empty() or args[0] is Dictionary and args[0].get("constructor") in ["Image", "Solid", "Frame", "Composite", "LiveComposite", "Null", "Text"]): return "ImageDissolve requires a native mask name, image filename or supported displayable."
	if not API.state_value_valid(args[0]): return "ImageDissolve masks require finite serializable inputs."
	if args[0] is Dictionary:
		var mask: Dictionary = args[0]
		if not mask.get("args") is Array or not mask.get("kwargs") is Dictionary or mask.keys().any(func(key): return key not in ["constructor", "args", "kwargs"]): return "ImageDissolve mask displayable inputs are malformed."
		var bounds: Array = {"Image": [1, 1], "Solid": [1, 1], "Text": [1, 1], "Frame": [1, 5], "Composite": [3, 10001], "LiveComposite": [3, 10001], "Null": [0, 2]}[mask.constructor]
		if mask.args.size() < bounds[0] or mask.args.size() > bounds[1] or mask.constructor == "Frame" and mask.args.size() == 4 or mask.constructor in ["Composite", "LiveComposite"] and mask.args.size() % 2 != 1: return "ImageDissolve mask displayable arguments are invalid."
	if not (args[1] is int or args[1] is float) or not is_finite(float(args[1])) or args[1] < 0: return "ImageDissolve requires a finite non-negative duration."
	if args.size() == 3 and kwargs.has("ramplen"): return "ImageDissolve ramp length was supplied more than once."
	var ramp = args[2] if args.size() == 3 else kwargs.get("ramplen", 8)
	if not (ramp is int or ramp is float) or not is_finite(float(ramp)) or ramp < 0 or ramp is float and floor(ramp) != ramp: return "ImageDissolve ramp length must be a finite non-negative whole number."
	if kwargs.keys().any(func(key): return key not in ["ramplen", "reverse", "time_warp", "mipmap", "alpha"]): return "Unsupported ImageDissolve property."
	if not kwargs.get("reverse", false) is bool: return "ImageDissolve reverse must be boolean."
	return preload("res://addons/rendot/language/call_contracts.gd").transition_options_error(kwargs)

static func target_error(target: String, layers: Array) -> String:
	if target.begins_with("layer:") and target.trim_prefix("layer:") not in layers: return "Unknown transition layer: " + target.trim_prefix("layer:")
	if target.begins_with("actor:"):
		var key := target.trim_prefix("actor:")
		var tag := key.get_slice("::", 1) if key.contains("::") else key
		var layer := key.get_slice("::", 0) if key.contains("::") else "master"
		if not tag.is_valid_identifier() or layer not in layers or key != preload("res://addons/rendot/runtime/stage_state.gd").key(tag, layer): return "Invalid transition actor tag: " + key
	return ""
