@tool
extends RefCounted
## Shared argument contract and geometry for stage, window and menu surfaces.
const FIELDS := {
	"PushMove": ["time", "mode"],
	"CropMove": ["time", "mode", "startcrop", "startpos", "endcrop", "endpos", "topnew"],
}
const PUSH := ["pushleft", "pushright", "pushup", "pushdown"]
const CROP := ["wipeleft", "wiperight", "wipeup", "wipedown", "slideleft", "slideright", "slideup", "slidedown",
	"slideawayleft", "slideawayright", "slideawayup", "slideawaydown", "irisout", "irisin"]
const DEFAULTS := {"startcrop": [0, 0, 0, 1], "startpos": [0, 0], "endcrop": [0, 0, 1, 1], "endpos": [0, 0], "topnew": true}
const FULL := Vector4(0, 0, 1, 1)

static func shape_error(kind: String, count: int, keywords: Array) -> String:
	var fields: Array = FIELDS[kind]
	if count > fields.size() or count == 0 and not keywords.has("time"): return kind + " requires a time and optional geometry."
	for key in keywords:
		if fields.find(key) < count: return kind + " has an unknown or repeated argument: " + str(key)
	return ""

static func options(kind: String, args: Array, kwargs: Dictionary) -> Dictionary:
	var result := kwargs.duplicate()
	for index in args.size(): result[FIELDS[kind][index]] = args[index]
	if kind == "PushMove": result.get_or_add("mode", "pushright")
	else:
		result.get_or_add("mode", "slideright")
		result.merge(DEFAULTS)
	return result

static func value_error(kind: String, args: Array, kwargs: Dictionary) -> String:
	var problem := shape_error(kind, args.size(), kwargs.keys())
	if not problem.is_empty(): return problem
	var data := options(kind, args, kwargs)
	if not (data.time is int or data.time is float) or not is_finite(data.time) or data.time < 0: return kind + " requires a finite non-negative duration."
	if kind == "PushMove": return "" if data.mode in PUSH else "PushMove requires pushleft, pushright, pushup or pushdown."
	if data.mode in CROP: return ""
	if data.mode != "custom": return "Unknown CropMove mode: " + str(data.mode)
	if not data.topnew is bool: return "CropMove topnew requires a Boolean."
	for key in ["startcrop", "startpos", "endcrop", "endpos"]:
		var values = data[key]
		var length := 4 if key.ends_with("crop") else 2
		if not values is Array or values.size() != length or not values.all(func(v): return (v is float or v is int) and is_finite(v)):
			return "CropMove %s requires %d finite relative coordinates." % [key, length]
		if length == 4 and (values[2] < 0 or values[3] < 0): return "CropMove crop dimensions cannot be negative."
	return ""

static func configure(material: ShaderMaterial, spec: Dictionary) -> float:
	var data := {"mode": spec.args[0], "time": 1.0} if spec.constructor == "BuiltinTransition" else options(spec.constructor, spec.args, spec.kwargs)
	var mode: String = data.mode
	var start := FULL
	var end := FULL
	var origin := Vector2.ZERO
	var destination := Vector2.ZERO
	var top_new := true
	var push := Vector2.ZERO
	if mode == "custom":
		start = Vector4(data.startcrop[0], data.startcrop[1], data.startcrop[2], data.startcrop[3])
		end = Vector4(data.endcrop[0], data.endcrop[1], data.endcrop[2], data.endcrop[3])
		origin = Vector2(data.startpos[0], data.startpos[1])
		destination = Vector2(data.endpos[0], data.endpos[1])
		top_new = data.topnew
	elif mode == "irisout":
		origin = Vector2(0.5, 0.5)
		start = Vector4(0.5, 0.5, 0, 0)
	elif mode == "irisin":
		destination = Vector2(0.5, 0.5)
		end = Vector4(0.5, 0.5, 0, 0)
		top_new = false
	else:
		var axis := 0 if mode.ends_with("left") or mode.ends_with("right") else 1
		var negative := mode.ends_with("left") or mode.ends_with("up")
		if mode in PUSH: push[axis] = -1 if negative else 1
		elif mode.begins_with("slideaway"):
			top_new = false
			end[axis + 2] = 0
			if negative: end[axis] = 1
			else: destination[axis] = 1
		else:
			start[axis + 2] = 0
			if negative: origin[axis] = 1
			start[axis] = origin[axis] if mode.begins_with("wipe") else 1 - origin[axis]
	material.set_shader_parameter("crop_start", start)
	material.set_shader_parameter("crop_end", end)
	material.set_shader_parameter("offset_start", origin)
	material.set_shader_parameter("offset_end", destination)
	material.set_shader_parameter("top_new", top_new)
	material.set_shader_parameter("push_direction", push)
	return float(data.time)
