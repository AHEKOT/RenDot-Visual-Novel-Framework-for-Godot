extends RefCounted
## Samples ATL from explicit elapsed time. Checkpoints store clocks, never Tween objects.
var evaluate: Callable
var transforms: Dictionary
var area := Vector2(1280, 720)
var error := ""
var event_steps := 0
const CURVES := ["linear", "ease", "easein", "easeout", "easein_back", "easeout_back", "ease_back",
	"ease_quad", "easein_quad", "easeout_quad", "ease_cubic", "easein_cubic", "easeout_cubic",
	"ease_quart", "easein_quart", "easeout_quart", "ease_quint", "easein_quint", "easeout_quint",
	"ease_circ", "easein_circ", "easeout_circ", "ease_expo", "easein_expo", "easeout_expo",
	"ease_elastic", "easein_elastic", "easeout_elastic", "ease_bounce", "easein_bounce", "easeout_bounce",
	"instant", "pause"]
const TWEEN_TYPES := {"quad": Tween.TRANS_QUAD, "cubic": Tween.TRANS_CUBIC, "quart": Tween.TRANS_QUART,
	"quint": Tween.TRANS_QUINT, "circ": Tween.TRANS_CIRC, "bounce": Tween.TRANS_BOUNCE}
const FLOAT_PROPERTIES := ["zpos", "alpha", "blur", "zoom", "xzoom", "yzoom", "rotate", "xoffset", "yoffset", "angle", "radius", "xpan", "ypan", "additive"]

static func warp(weight: float, warper: Variant) -> float:
	match warper:
		"easein": return sin(weight * PI / 2.0)
		"easeout": return 1.0 - cos(weight * PI / 2.0)
		"ease": return 0.5 - cos(weight * PI) * 0.5
		"pause": return 0.0 if weight < 1.0 else 1.0
		"instant": return 1.0
	if not warper is String or warper == "linear": return weight
	var family: String = warper.get_slice("_", 1)
	var direction: String = warper.get_slice("_", 0)
	# Ren'Py easein decelerates towards the end. Godot calls this EASE_OUT.
	if family in TWEEN_TYPES:
		var easing := Tween.EASE_OUT if direction == "easein" else Tween.EASE_IN if direction == "easeout" else Tween.EASE_IN_OUT
		return Tween.interpolate_value(0.0, 1.0, weight, 1.0, TWEEN_TYPES[family], easing)
	# The source overshoot, oscillation and exponential endpoints differ from Tween's.
	if direction == "easein": return 1.0 - _accelerate(family, 1.0 - weight)
	if direction == "easeout": return _accelerate(family, weight)
	if weight < 0.5: return _accelerate(family, weight * 2.0) * 0.5
	return 1.0 - _accelerate(family, (1.0 - weight) * 2.0) * 0.5

static func _accelerate(family: String, t: float) -> float:
	match family:
		"back": return t * t * (2.7015 * t - 1.7015)
		"expo": return pow(2.0, 10.0 * (t - 1.0))
		"elastic": return pow(2.0, 10.0 * (t - 1.0)) * cos((1.0 - t) * TAU / 0.3)
	return t

func sample(block: Dictionary, elapsed: float, initial := {}, seed_value := 1, depth := 0, event := "show") -> Dictionary:
	if depth == 0:
		error = ""
		event_steps = 0
	var result := {"properties": _normalize(initial), "keys": {}, "image": null, "complete": true, "duration": 0.0}
	if not error.is_empty(): return result
	if depth > 40:
		error = "ATL nesting limit exceeded."
		return result
	var statements: Array = block.fields.statements
	var cursor := 0.0
	for index in statements.size():
		var statement: Dictionary = statements[index]
		var fields: Dictionary = statement.fields
		var local := maxf(elapsed - cursor, 0)
		match statement.type:
			"RawMultipurpose":
				var duration := float(evaluate.call(fields.duration))
				var old_image = result.image
				var target: Dictionary = result.properties.duplicate(true)
				for pair in fields.properties:
					var expanded := _normalize({pair[0]: evaluate.call(pair[1])})
					if not error.is_empty(): return result
					for key in expanded:
						if key in FLOAT_PROPERTIES and (expanded[key] is int or expanded[key] is float): expanded[key] = float(expanded[key])
					target.merge(expanded, true)
					for key in expanded: result.keys[key] = true
				for pair in fields.expressions:
					var value = evaluate.call(pair[0])
					if value is String or value is Dictionary and value.has("constructor"): result.image = value
					elif value is Dictionary and value.has("transform"):
						var placement: Dictionary = _normalize({"left": {"xalign": 0.0, "yalign": 1.0}, "center": {"xalign": 0.5, "yalign": 1.0}, "right": {"xalign": 1.0, "yalign": 1.0}}.get(value.transform, {}))
						target.merge(placement, true)
						for key in placement: result.keys[key] = true
						if transforms.has(value.transform):
							var nested := sample(transforms[value.transform].atl, local, target, seed_value, depth + 1)
							if not error.is_empty(): return result
							target.merge(nested.properties, true)
							result.keys.merge(nested.keys, true)
					if pair[1] != null:
						var transition = evaluate.call(pair[1])
						duration = float(transition.args[0]) if transition is Dictionary and transition.get("constructor") == "Dissolve" else 0.5
				if duration > 0 and local < duration:
					var weight := warp(clampf(local / duration, 0, 1), fields.warper)
					var start: Dictionary = result.properties.duplicate() if fields.get("revolution") != null else {}
					for key in target:
						# This selects the coordinate system for the interpolated values.
						if key == "polar_active":
							result.properties[key] = target[key]
							continue
						var before = result.properties.get(key, default_value(key, target[key]))
						if key == "blur" and before == null and target[key] != null: before = 0.0
						result.properties[key] = interpolate_coordinate(before, target[key], weight) if key in ["xpos", "ypos", "xanchor", "yanchor"] else interpolate(before, target[key], weight)
					if fields.get("revolution") != null:
						var center: Array = target.get("around", [0.0, 0.0])
						var origin := Vector2(pixel(center[0], area.x), pixel(center[1], area.y))
						var from_point := Vector2(pixel(start.get("xpos", 0.5), area.x), pixel(start.get("ypos", 1.0), area.y)) - origin
						var to_point := Vector2(pixel(target.get("xpos", 0.5), area.x), pixel(target.get("ypos", 1.0), area.y)) - origin
						var angle_from := from_point.angle()
						var angle_to := to_point.angle()
						var clockwise: bool = fields.revolution == "clockwise"
						var difference := fposmod(angle_to - angle_from, TAU) if clockwise else -fposmod(angle_from - angle_to, TAU)
						var turns = evaluate.call(fields.circles)
						if not (turns is int or turns is float) or not is_finite(float(turns)):
							error = "ATL circles requires a finite number."
							return result
						difference += float(turns) * TAU * (1 if clockwise else -1)
						var point := origin + Vector2.RIGHT.rotated(angle_from + difference * weight) * lerpf(from_point.length(), to_point.length(), weight)
						result.properties.xpos = {"absolute": point.x, "relative": 0.0}
						result.properties.ypos = {"absolute": point.y, "relative": 0.0}
						result.properties["polar_active"] = false
					if old_image != null and result.image != old_image: result["blend"] = {"from": old_image, "to": result.image, "progress": weight}
					result.complete = false
					result.duration = cursor + duration
					return result
				result.properties = target
				cursor += duration
			"RawTime":
				cursor = float(evaluate.call(fields.time))
				if elapsed < cursor:
					result.complete = false
					result.duration = cursor
					return result
			"RawRepeat":
				if cursor <= 0:
					error = "ATL repeat has no duration."
					return result
				var count := int(evaluate.call(fields.repeats)) if fields.repeats != null else -1
				var iteration := int(elapsed / cursor)
				if count < 0 or iteration < count:
					var repeated := sample(block, fmod(elapsed, cursor), initial, seed_value + iteration * 7919, depth + 1, event)
					repeated.complete = false
					repeated.duration = INF if count < 0 else cursor * count
					return repeated
				cursor *= count
			"RawEvent":
				result["event"] = fields.name
				result.duration = cursor
				return result
			"RawBlock", "RawParallel", "RawChoice", "RawOn":
				var branches := []
				if statement.type == "RawBlock": branches = [statement]
				elif statement.type == "RawParallel": branches = fields.blocks
				elif statement.type == "RawOn":
					branches = [statement]
				else:
					var rng := RandomNumberGenerator.new()
					rng.seed = seed_value + index * 53
					var total := 0.0
					var weights := PackedFloat64Array()
					for choice in fields.choices:
						var weight = evaluate.call(choice[0])
						if not (weight is float or weight is int) or not is_finite(float(weight)) or weight < 0:
							error = "ATL choice requires finite nonnegative weights."
							return result
						total += weight
						weights.append(weight)
					if total <= 0 or not is_finite(total):
						error = "ATL choice requires a positive finite total weight."
						return result
					var pick := rng.randf() * total
					for i in weights.size():
						if weights[i] == 0: continue
						branches = [fields.choices[i][1]]
						pick -= weights[i]
						if pick < 0: break
				var deadline := INF
				for later in range(index + 1, statements.size()):
					if statements[later].type == "RawTime":
						deadline = float(evaluate.call(statements[later].fields.time)) - cursor
						break
				var complete := true
				var duration := 0.0
				var base: Dictionary = result.properties.duplicate(true)
				for child in branches:
					var nested: Dictionary
					if statement.type == "RawOn":
						nested = sample_handlers(fields.handlers, event, minf(local, deadline), base, seed_value + index * 17, depth)
						# An idle on group waits for another event or an enclosing time cutoff.
						if nested.complete and not nested.has("event"):
							nested.complete = false
							nested.duration = INF
					else:
						nested = sample(child, minf(local, deadline), base, seed_value + index * 17, depth + 1, event)
					if not error.is_empty(): return result
					for key in nested.keys: result.properties[key] = nested.properties[key]
					result.keys.merge(nested.keys, true)
					if nested.image != null: result.image = nested.image
					if nested.has("blend"): result["blend"] = nested.blend
					if nested.has("event"):
						result["event"] = nested.event
						result.duration = cursor + nested.duration
						return result
					complete = complete and nested.complete
					duration = maxf(duration, nested.duration)
				if not complete and local < deadline:
					result.complete = false
					result.duration = cursor + minf(duration, deadline)
					return result
				cursor += minf(duration, deadline)
			_:
				error = "Unsupported ATL node: " + statement.type
				return result
	result.duration = cursor
	return result

# Exit handlers run from the current pose, without replaying the entrance.
func sample_exit(handlers: Dictionary, event: String, elapsed: float, initial: Dictionary, seed_value: int) -> Dictionary:
	error = ""
	event_steps = 0
	return sample_handlers(handlers, event, elapsed, initial, seed_value, 0)

# A handler may switch to a sibling at the exact time of an event. An
# unmatched event bubbles up with the time already consumed and the pose.
func sample_handlers(handlers: Dictionary, event: String, elapsed: float, initial: Dictionary, seed_value: int, depth: int) -> Dictionary:
	var current := event if handlers.has(event) else "start"
	var result := {"properties": initial, "keys": {}, "image": null, "complete": true, "duration": 0.0}
	var visited := {}
	while handlers.has(current):
		if visited.has(current):
			var prior: Dictionary = visited[current]
			var period: float = result.duration - prior.time
			if period <= 0:
				error = "ATL event cycle has no duration: " + current
				return result
			if prior.pose == result.properties:
				# Repeated deterministic poses allow direct seeking even after a long wait.
				result.duration += floor((elapsed - result.duration) / period) * period
				visited.clear()
		visited[current] = {"time": result.duration, "pose": result.properties}
		event_steps += 1
		if event_steps > 4096:
			error = "ATL event dispatch limit exceeded."
			return result
		var part := sample(handlers[current], maxf(0.0, elapsed - result.duration), result.properties, seed_value, depth + 1, "")
		if not error.is_empty(): return result
		result.properties = part.properties
		result.keys.merge(part.keys, true)
		result.duration += part.duration
		if part.image != null: result.image = part.image
		if part.has("blend"): result["blend"] = part.blend
		if part.has("event"):
			current = part.event
			if not handlers.has(current): result["event"] = current
			continue
		if not part.complete:
			result.complete = false
			return result
		if current in ["default", "hide", "replaced"] or event in ["hide", "replaced"]: break
		current = "default"
	return result

func normalize(properties: Dictionary) -> Dictionary:
	error = ""
	return _normalize(properties)

func _normalize(properties: Dictionary) -> Dictionary:
	if not error.is_empty(): return {}
	var result := preload("res://addons/rendot/presentation/stage_placement.gd").normalize_properties(properties)
	if result.has("error"): error = result.error; return {}
	return result

func pixel(value, extent: float) -> float:
	var split := parts(value)
	return split.x + split.y * extent

func parts(value) -> Vector2:
	if value is Dictionary: return Vector2(float(value.get("absolute", 0)), float(value.get("relative", 0)))
	return Vector2(0, float(value)) if value is float else Vector2(float(value), 0)

func interpolate_coordinate(before, after, weight: float):
	var value := parts(before).lerp(parts(after), weight)
	return {"absolute": value.x, "relative": value.y}

func default_value(key: String, target):
	if key == "rotate_pad": return true
	if key in ["perspective", "gl_depth", "zzoom", "nearest", "subpixel"]: return false
	if target == null: return null
	if target is Array:
		var result := []
		for element in target: result.append(default_value(key, element))
		return result
	if key in ["zoom", "xzoom", "yzoom", "alpha", "xtile", "ytile"]: return 1.0
	return 0.0

func interpolate(before, after, weight: float):
	if before is Array and after is Array:
		var result := []
		for i in after.size(): result.append(interpolate(before[i], after[i], weight))
		return result
	if (before is int or before is float) and (after is int or after is float):
		var mixed := lerpf(float(before), float(after), weight)
		return int(mixed) if before is int and after is int else mixed
	return after if weight >= 1.0 else before
