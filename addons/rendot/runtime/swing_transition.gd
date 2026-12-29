@tool
extends RefCounted
## Rotate the outgoing and incoming planes on either side of the edge-on frame.
const FIELDS := ["delay", "vertical", "reverse", "background", "flatten"]
const DEFAULTS := {"delay":1.0, "vertical":false, "reverse":false, "background":"#000", "flatten":true}

static func shape_error(count: int, keywords: Array) -> String:
	if count > FIELDS.size(): return "Swing accepts up to five arguments."
	var supplied := FIELDS.slice(0, count)
	for key in keywords:
		if key not in FIELDS or key in supplied: return "Unknown or repeated Swing argument: " + str(key)
		supplied.append(key)
	return ""

static func options(args: Array, kwargs: Dictionary) -> Dictionary:
	var values := DEFAULTS.duplicate()
	for i in args.size(): values[FIELDS[i]] = args[i]
	values.merge(kwargs, true)
	return values

static func value_error(args: Array, kwargs: Dictionary) -> String:
	var issue := shape_error(args.size(), kwargs.keys())
	if not issue.is_empty(): return issue
	var values := options(args, kwargs)
	if not (values.delay is float or values.delay is int) or not is_finite(values.delay) or values.delay < 0:
		return "Swing requires a finite nonnegative delay."
	for key in ["vertical", "reverse", "flatten"]:
		if not values[key] is bool: return "Swing " + key + " must be Boolean."
	var background = values.background
	if background is String and background.begins_with("#"):
		return "" if Color.html_is_valid(background) else "Swing background needs a valid color."
	if background is bool or not preload("res://addons/rendot/language/compound_transition.gd").scene_error(background).is_empty():
		return "Swing background requires a color, image or displayable."
	return ""

static func settings(spec: Dictionary) -> Dictionary:
	return DEFAULTS if spec.constructor == "BuiltinTransition" else options(spec.args, spec.kwargs)

static func configure(material: ShaderMaterial, spec: Dictionary, size: Vector2, make_background: Callable) -> float:
	var values := settings(spec)
	material.set_shader_parameter("swing_vertical", values.vertical)
	material.set_shader_parameter("swing_reverse", values.reverse)
	material.set_shader_parameter("swing_aspect", size.y / maxf(1.0, size.x))
	if values.background is String and values.background.begins_with("#"):
		material.set_shader_parameter("swing_color", Color.html(values.background))
	else:
		if not make_background.is_valid(): return -1.0
		var texture: Texture2D = make_background.call(values.background)
		if texture == null: return -1.0
		material.set_shader_parameter("swing_backdrop", texture)
		material.set_shader_parameter("swing_has_backdrop", true)
	return float(values.delay)
