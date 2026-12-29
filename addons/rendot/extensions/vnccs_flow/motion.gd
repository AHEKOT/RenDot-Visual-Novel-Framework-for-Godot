@tool
extends RefCounted
const Model = preload("res://addons/rendot/extensions/vnccs_flow/model.gd")
const STEP := 1.0 / 60.0
var chains := {}
var remainder := 0.0
var body_time := 0.0
var sampled_idle := false

func sample(model: Model, clip: String, time: float, expression: String, overrides: Dictionary, delta: float, overlays := [], queue := []) -> Dictionary:
	remainder += clampf(delta, 0.0, 0.2)
	var steps := floori(remainder / STEP)
	remainder -= steps * STEP
	# Evaluate animation inputs between rendered frames, so displacement
	# does not arrive as a single impulse after a slow draw.
	for i in range(steps - 1, 0, -1):
		var frame := _pose(model, clip, maxf(time - i * STEP, 0.0), expression, overrides, overlays, queue)
		if not sampled_idle:
			for setting in model.physics: _swing(setting, model.parameters, frame, true, overrides)
	var values := _pose(model, clip, time, expression, overrides, overlays, queue)
	if not sampled_idle:
		for setting in model.physics: _swing(setting, model.parameters, values, steps > 0, overrides)
	return values

func _pose(model: Model, clip: String, time: float, expression: String, overrides: Dictionary, overlays: Array, queue: Array) -> Dictionary:
	var values := {}
	for id in model.parameters: values[id] = model.parameters[id].default
	# Durations are read from the active costume. Only the final clip loops.
	var elapsed := time
	for next in queue:
		if not model.motions.has(clip) or time < model.motions[clip].duration: break
		time -= model.motions[clip].duration
		clip = next
	body_time = time if clip != "" else 0.0
	# A sequence of head turns shares one continuous neck and body motion.
	if clip != "" and not queue.is_empty() and model.body.get("layers", {}).has("HeadMorph"):
		body_time = elapsed
	sampled_idle = clip == "Idle" and model.body.has("idle") and not model.body.get("custom_idle", false)
	if sampled_idle:
		var tick := fposmod(time, 8.0) * 30.0
		var frame := floori(tick)
		var a: Dictionary = model.body.idle[frame]
		var b: Dictionary = model.body.idle[(frame+1)%240]
		for key in a: values[key] = lerpf(a[key], b.get(key,a[key]), tick-frame)
	elif model.motions.has(clip):
		var motion: Dictionary = model.motions[clip]
		var t := fposmod(time, motion.duration) if motion.loop else minf(time, motion.duration)
		for id in motion.tracks: values[id] = _curve(motion.tracks[id], t)
	for id in [expression] + overlays:
		for entry in model.expressions.get(id, []):
			match entry.blend:
				"Add": values[entry.parameter] += entry.value
				"Multiply": values[entry.parameter] *= entry.value
				"Overwrite": values[entry.parameter] = entry.value
	values.merge(overrides, true)
	if not model.body.is_empty():
		_apply_body_channels(values, overrides)
	if model.body.has("fabric_data") and values.has("ParamAngleX") and not overrides.has("ParamAngleX"):
		values.ParamAngleX += .69 * values.yaw
	for id in model.parameters:
		var p: Dictionary = model.parameters[id]
		values[id] = clampf(values[id], p.min, p.max)
	return values

# Direct Kirie controls take precedence over corresponding 2.5D pins.
static func _apply_body_channels(values: Dictionary, pins: Dictionary) -> void:
	for channel in [["ParamBodyAngleX","yaw"],["ParamBodyAngleY","bend"],["ParamBodyAngleZ","lean"]]:
		if pins.has(channel[0]) and not pins.has(channel[1]): values[channel[1]] = pins[channel[0]]
	for side in ["L","R"]:
		var arm := "ParamArm" + str(side)
		for channel in [[arm+"A","UpperArm."+side],[arm+"B","Forearm."+side],["ParamHand"+side,"Hand."+side]]:
			if pins.has(channel[0]) and not pins.has(channel[1]) and values.has(channel[1]):
				values[channel[1]] = pins[channel[0]]

static func _curve(points: PackedFloat32Array, t: float) -> float:
	var i := 2
	if t <= points[0]: return points[1]
	while i < points.size():
		var kind := int(points[i])
		var end := i + (5 if kind == 1 else 1)
		if t < points[end]:
			var u := inverse_lerp(points[i - 2], points[end], t)
			match kind:
				0: return lerpf(points[i - 1], points[end + 1], u)
				2: return points[i - 1]
				3: return points[end + 1]
			# Restricted Beziers have equally spaced time handles. Invert
			# the time curve for motions with independently edited handles.
			if absf(bezier_interpolate(points[i - 2], points[i + 1], points[i + 3], points[end], u) - t) > 0.00001:
				var lo := 0.0
				var hi := 1.0
				for n in 14:
					if bezier_interpolate(points[i - 2], points[i + 1], points[i + 3], points[end], u) < t: lo = u
					else: hi = u
					u = (lo + hi) * 0.5
			return bezier_interpolate(points[i - 1], points[i + 2], points[i + 4], points[end + 1], u)
		i = end + 2
	return points[-1]

# Solve the authored pendulum chains in fixed time steps. Overrides drive
# their inputs, but a pinned output always wins over secondary motion.
func _swing(setting: Dictionary, limits: Dictionary, values: Dictionary, advance: bool, pins: Dictionary) -> void:
	var root := Vector2.ZERO
	var angle := 0.0
	for input in setting.inputs:
		var p: Dictionary = limits[input.parameter]
		var range_data: Dictionary = setting.normalization.angle if input.type == "Angle" else setting.normalization.position
		var v: float = values[input.parameter]
		var extent: float = (p.max - p.min) * 0.5
		var factor := (v - float(p.min) - extent) / extent if extent > 0.0 else 0.0
		var high := factor > 0.0
		var normalized: float = range_data.default + factor * (range_data.max - range_data.default if high else range_data.default - range_data.min)
		normalized *= input.weight * (0.01 if input.reflect else -0.01)
		match input.type:
			"Angle": angle += deg_to_rad(normalized)
			"X": root.x += normalized
			"Y": root.y += normalized
	var gravity := Vector2.DOWN.rotated(-angle)
	root = root.rotated(-angle)
	var parts: Array = setting.particles
	if not chains.has(setting.uid):
		var positions := PackedVector2Array()
		for part in parts: positions.append(root + Vector2(part.x, part.y).rotated(-angle))
		chains[setting.uid] = {"now": positions, "last": positions.duplicate(), "gravity": gravity}
	var chain: Dictionary = chains[setting.uid]
	var now: PackedVector2Array = chain.now
	var last: PackedVector2Array = chain.last
	if advance:
		var prior: Vector2 = chain.gravity
		var tilt := prior.angle_to(gravity) * 0.2
		chain.gravity = gravity
		last[0] = now[0]
		now[0] = root
		for i in range(1, parts.size()):
			var part: Dictionary = parts[i]
			var velocity := (now[i] - last[i]) * float(part.mobility)
			var delay := float(part.delay) * STEP * 30.0
			var offset := (now[i] - now[i - 1]).rotated(tilt)
			var trial := offset + velocity + gravity * float(part.acceleration) * delay * delay
			last[i] = now[i]
			now[i] = now[i - 1] + trial.normalized() * float(part.radius)
			if absf(now[i].x) < setting.normalization.position.max * 0.001: now[i].x = 0.0
	chain.now = now
	chain.last = last
	for output in setting.outputs:
		var id: String = output.parameter
		if pins.has(id): continue
		var i := int(output.particle)
		var axis := last[i] - last[i - 1]
		var reference := Vector2.DOWN if i == 1 else last[i - 1] - last[i - 2]
		var v := reference.angle_to(axis)
		if output.type == "X": v = axis.x
		if output.type == "Y": v = axis.y
		v *= output.scale * (-1 if output.reflect else 1)
		values[id] = lerpf(values[id], clampf(v, limits[id].min, limits[id].max), output.weight * 0.01)
