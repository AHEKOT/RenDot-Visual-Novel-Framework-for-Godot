@tool
extends RefCounted
## Bake deformation keys once, in drawing coordinates. Body grids are shared
## by the entire stack. Facial and joint corrections touch only local vertices.
const Model = preload("res://addons/rendot/extensions/vnccs_flow/model.gd")
const ROLES := ["figure", "body", "head", "face", "eye_l", "eye_r", "iris_l", "iris_r",
	"lash_l", "lash_r", "closed_l", "closed_r", "brow_l", "brow_r", "cheek", "mouth",
	"lip_top", "lip_bottom", "lip_closed", "hair_front", "hair_back", "hair_side",
	"arm_l", "arm_r", "leg_l", "leg_r", "clothes", "accessory"]
const LANDMARKS := ["head", "neck", "eye_l", "eye_r", "mouth", "hips", "shoulder_l",
	"shoulder_r", "elbow_l", "elbow_r", "hip_l", "hip_r", "knee_l", "knee_r"]
var model: Model
var marks := {}
var r: float
var head: Vector2
var neck: Vector2
var hips: Vector2
var canvas: Vector2

func setup(target: Model, bounds: Rect2) -> void:
	model = target
	canvas = model.canvas
	var input: Dictionary = model.recipe.landmarks
	var tall := bounds.size.y / bounds.size.x
	r = input.get("radius", minf(bounds.size.x * 0.31, bounds.size.y * (0.075 if tall > 1.8 else 0.155)))
	head = _point("head", Vector2(bounds.get_center().x, bounds.position.y + 1.4 * r))
	neck = _point("neck", head + Vector2.DOWN * r * 1.1)
	hips = _point("hips", neck + Vector2.DOWN * r * 4.2)
	_point("mouth", head + Vector2.DOWN * r * 0.7)
	for side in ["l", "r"]:
		var sign_x := 1.0 if side == "l" else -1.0
		_point("eye_" + side, head + Vector2(0.42 * sign_x, 0.19) * r)
		var shoulder := _point("shoulder_" + side, neck + Vector2(1.32 * sign_x, 0.5) * r)
		_point("elbow_" + side, shoulder + Vector2(0.6 * sign_x, 1.85) * r)
		var hip := _point("hip_" + side, hips + Vector2(0.6 * sign_x, 0) * r)
		_point("knee_" + side, hip + Vector2(0.12 * sign_x, 2.9) * r)
	for axis in ["X", "Y", "Z"]:
		_control("ParamAngle" + axis, -30, 30)
		_control("ParamBodyAngle" + axis, -10, 10)
	_control("ParamBreath", 0, 1)
	# Use the same space for every body layer and all pivots.
	for id in ["ParamBodyAngleX", "ParamBodyAngleY", "ParamBodyAngleZ", "ParamBreath"]:
		var parent = null if model.shapes.is_empty() else model.shapes.back().id
		var warp := {"kind": "warp", "id": "@" + id, "parent": parent, "cols": 12, "rows": 24,
			"axes": [_axis(id)], "forms": []}
		for value in warp.axes[0].values:
			var grid := PackedVector2Array()
			for y in 25:
				for x in 13:
					var p := canvas * Vector2(x / 12.0, y / 24.0)
					var w := 1.0 - smoothstep(neck.y, hips.y + r, p.y)
					match id:
						"ParamBodyAngleX":
							var u := (p.x - hips.x) / r
							p.x += (0.38 - 0.06 * u * u) * r * value * 0.1 * (0.4 + w * 0.6) * (1.0 - smoothstep(hips.y, hips.y + 5.0 * r, p.y))
							p.x = lerpf(p.x, hips.x, absf(value) * 0.006 * w)
						"ParamBodyAngleY": p.y -= value * 0.018 * r * w
						"ParamBodyAngleZ": p = p.lerp(hips + (p - hips).rotated(deg_to_rad(value * 0.6)), w)
						"ParamBreath":
							p.y -= value * 0.045 * r * w
							p.x += (p.x - hips.x) * value * 0.017 * w * smoothstep(neck.y, neck.y + r, p.y)
					grid.append(p if parent == null else p / canvas)
			warp.forms.append({"opacity": 1.0, "order": 0.0, "points": grid})
		model.shapes.append(warp)
	var skull := {"kind": "rotation", "id": "@skull", "parent": "@ParamBreath", "base_angle": 0.0,
		"axes": [_axis("ParamAngleZ")], "forms": []}
	for angle in skull.axes[0].values:
		skull.forms.append({"opacity": 1.0, "order": 0.0, "origin": neck / canvas, "angle": angle * 0.5, "scale": 1.0, "mirror": Vector2.ONE})
	model.shapes.append(skull)

func _axis(id: String) -> Dictionary:
	var p: Dictionary = model.parameters[id]
	var keys := [p.min, p.max]
	if p.default > p.min and p.default < p.max: keys.insert(1, p.default)
	return {"id": id, "stride": 1, "values": PackedFloat32Array(keys)}

func _point(id: String, fallback: Vector2) -> Vector2:
	var v = model.recipe.landmarks.get(id)
	marks[id] = Vector2(v[0], v[1]) if v != null else fallback
	return marks[id]

func _control(id: String, low := -1.0, high := 1.0, rest := 0.0) -> void:
	model.parameters[id] = {"min": low, "max": high, "default": rest}

func _coordinates(lo: float, hi: float, divisions: int, axis: int, detail: bool) -> Array:
	var coords := []
	for i in divisions + 1: coords.append(lerpf(lo, hi, float(i) / divisions))
	if detail:
		for mark in [marks.eye_l, marks.eye_r, marks.mouth]:
			for i in range(-6, 7):
				var at: float = mark[axis] + r * i * 0.055
				if at > lo and at < hi and not coords.has(at): coords.append(at)
		coords.sort()
	return coords

func grid(id: String, layer: Dictionary, rect: Rect2, uv_rect: Rect2, single := false) -> Dictionary:
	var points := PackedVector2Array()
	var uv := PackedVector2Array()
	var indices := PackedInt32Array()
	var cols := _coordinates(rect.position.x, rect.end.x, 26 if single else 10, 0, single)
	var rows := _coordinates(rect.position.y, rect.end.y, 44 if single else 14, 1, single)
	for y in rows.size():
		for x in cols.size():
			var p := Vector2(cols[x], rows[y])
			points.append(p)
			uv.append(uv_rect.position + (p - rect.position) / rect.size * uv_rect.size)
			if x and y:
				var i := points.size() - 1
				var j := i - cols.size()
				indices.append_array([j - 1, j, i, j - 1, i, i - 1])
	return {"id": id, "layer": id, "kind": "artMesh",
		"axes": [], "forms": [{"points": points, "order": layer.order, "opacity": 1.0}],
		"morphs": [], "uv": uv, "indices": indices, "multiply": layer.get("multiply", false),
		"invert": layer.get("invert", false), "masks": layer.get("masks", [])}

func mesh(id: String, layer: Dictionary, rect: Rect2, uv_rect: Rect2) -> void:
	var role: String = layer.role
	var single := role == "figure"
	var on_head := role in ["head", "face", "cheek", "mouth", "lip_top", "lip_bottom", "lip_closed"] or role.get_slice("_", 0) in ["eye", "iris", "lash", "closed", "brow", "hair"]
	var scale := Vector2.ONE if on_head else Vector2.ONE / canvas
	var shape := grid(id, layer, rect, uv_rect, single)
	shape.parent = "@skull" if on_head else "@ParamBreath"
	var points: PackedVector2Array = shape.forms[0].points
	var rest := PackedVector2Array()
	for p in points: rest.append(p - neck if on_head else p / canvas)
	shape.forms[0].points = rest
	var pivot := rect.get_center()
	if layer.has("pivot"): pivot = Vector2(layer.pivot[0], layer.pivot[1])
	var channels := []
	if on_head or single: channels.append_array(["ParamAngleX", "ParamAngleY"])
	if single: channels.append("ParamAngleZ")
	for side in ["l", "r"]:
		var s: String = side.to_upper()
		if single or role in ["eye_" + side, "iris_" + side, "lash_" + side, "closed_" + side]:
			var eye := "ParamEye" + s + "Open"
			_control(eye, 0, 1, 1)
			channels.append(eye)
			if role == "closed_" + side:
				shape.axes = [_axis(eye)]
				var closed: Dictionary = shape.forms[0].duplicate()
				shape.forms[0].opacity = 1.0
				closed.opacity = 0.0
				shape.forms.append(closed)
		if single or role == "iris_" + side: channels.append_array(["ParamEyeBallX", "ParamEyeBallY"])
		if single or role == "brow_" + side: channels.append_array(["ParamBrow" + s + "Y", "ParamBrow" + s + "Angle"])
		if role == "arm_" + side or single:
			channels.append_array(["ParamArm" + s, "ParamElbow" + s])
		if role == "leg_" + side: channels.append_array(["ParamLeg" + s, "ParamKnee" + s])
	if single or role in ["mouth", "lip_top", "lip_bottom", "lip_closed"]:
		_control("ParamMouthOpenY", 0, 1)
		channels.append_array(["ParamMouthForm", "ParamMouthOpenY"])
	if role == "cheek":
		_control("ParamCheek", 0, 1)
		channels.append("ParamCheek")
	if role.begins_with("hair_"):
		var hair := "ParamHair" + role.get_slice("_", 1).capitalize()
		if not model.parameters.has(hair): _pendulum(hair)
		channels.append_array([hair, hair + "Tip"])
	for key in layer.get("bindings", {}): channels.append(key)
	var seen := {}
	for key in channels:
		if seen.has(key): continue
		seen[key] = true
		if not model.parameters.has(key): _control(key)
		var limits: Dictionary = model.parameters[key]
		for value in [limits.min, limits.max]:
			if value == limits.default: continue
			var direction := signf(value - limits.default)
			var target := {"id": key, "rest": limits.default, "factor": 1.0 / (value - limits.default),
				"offsets": PackedVector2Array(), "indices": PackedInt32Array(), "opacity": 1.0}
			var binding: Dictionary = layer.get("bindings", {}).get(key, {})
			if binding.has("opacity"): target.opacity = binding.opacity
			elif key == "ParamCheek" or (key == "ParamMouthOpenY" and role == "mouth"):
				_reveal(shape, key)
			elif (key.ends_with("Open") and role.get_slice("_", 0) in ["eye", "lash", "iris"]) or (key == "ParamMouthOpenY" and role == "lip_closed"):
				target.opacity = 0.0
			for i in points.size():
				var p := points[i]
				var delta := _custom(binding, pivot, p, direction) if not binding.is_empty() else _deform(key, direction, role, p, pivot, rect, layer)
				if delta.length_squared() < 0.000001: continue
				target.indices.append(i)
				target.offsets.append(delta * scale)
			if not target.indices.is_empty() or target.opacity != 1.0: shape.morphs.append(target)
	model.shapes.append(shape)

func _reveal(shape: Dictionary, id: String) -> void:
	shape.axes = [_axis(id)]
	shape.forms.append(shape.forms[0].duplicate())
	shape.forms[0].opacity = 0.0

func _custom(binding: Dictionary, pivot: Vector2, p: Vector2, t: float) -> Vector2:
	var d := p - pivot
	var move: Array = binding.get("move", [0, 0])
	var factor: Array = binding.get("scale", [1, 1])
	var diff := (d * Vector2.ONE.lerp(Vector2(factor[0], factor[1]), t)).rotated(deg_to_rad(binding.get("rotate", 0.0) * t)) - d
	diff += Vector2(move[0], move[1]) * t
	if binding.has("radius"): diff *= 1.0 - smoothstep(0.0, binding.radius, d.length())
	return diff

func _deform(id: String, t: float, role: String, p: Vector2, pivot: Vector2, rect: Rect2, layer: Dictionary) -> Vector2:
	var single := role == "figure"
	if id.begins_with("ParamAngle"):
		var w := 1.0 - smoothstep(neck.y - r * 0.28, neck.y + r * 0.48, p.y) if single else 1.0
		var d := (p - head) / r
		var depth: float = layer.get("depth", -0.28 if role == "hair_back" else 0.85)
		var z := (depth - 0.46 * minf(1.8, d.length_squared())) * r * t
		if id == "ParamAngleX": return Vector2(z * 0.46 - d.x * r * 0.09, -d.x * d.y * t * r * 0.035) * w
		if id == "ParamAngleY": return Vector2(d.x * d.y * t * r * 0.035, -z * 0.32 - d.y * r * 0.055) * w
		return ((p - neck).rotated(t * 0.18) - (p - neck)) * w
	if id.begins_with("ParamHair"):
		var root := Vector2(pivot.x, rect.position.y) if not layer.has("pivot") else pivot
		var q := clampf((p.y - root.y) / rect.size.y, 0, 1)
		var amount := 0.13 * q * q if not id.ends_with("Tip") else 0.08 * smoothstep(0.4, 1, q)
		return (p - root).rotated(-t * amount) - (p - root)
	if id.begins_with("ParamMouth"):
		var d: Vector2 = (p - marks.mouth) / r
		var w := 1.0 - smoothstep(0.15, 0.42, d.length()) if single else 1.0
		if id == "ParamMouthForm": return Vector2(0.13 * d.x, 0.02 - 1.2 * d.x * d.x) * t * w * r
		if role == "lip_closed": return Vector2.ZERO
		if role == "mouth": return Vector2.ZERO
		var offset := clampf(d.y * 1.9, -0.045, 0.087) if single else (-0.04 if role == "lip_top" else 0.09)
		return Vector2.DOWN * offset * r * w * (1.0 - smoothstep(0.03, 0.25, absf(d.x)))
	if id.begins_with("ParamEye") or id.begins_with("ParamBrow"):
		var gaze := id.begins_with("ParamEyeBall")
		var left := p.x > head.x if single else role.ends_with("_l")
		if not gaze: left = "EyeL" in id or "BrowL" in id
		var eye: Vector2 = marks.eye_l if left else marks.eye_r
		var d := (p - eye) / r
		if gaze:
			var w := 1.0 - smoothstep(0.055, 0.225, d.length()) if single else 1.0
			return (Vector2.RIGHT * 0.085 if id.ends_with("X") else Vector2.UP * 0.05) * r * t * w
		if id.ends_with("Open"):
			if role.begins_with("closed"): return Vector2.ZERO
			var w := 1.0 - smoothstep(0.16, 0.36, d.length()) if single else 1.0
			return Vector2.DOWN * (0.045 - 0.93 * d.y - d.x * d.x * 0.4) * r * w
		var w := 1.0 - smoothstep(0.08, 0.25, (d + Vector2.DOWN * 0.24).length()) if single else 1.0
		return Vector2.UP * t * w * r * (0.105 if id.ends_with("Y") else d.x * (0.38 if left else -0.38))
	if id == "ParamCheek": return Vector2.ZERO
	var side := "l" if id.ends_with("L") else "r"
	var arm := id.begins_with("ParamArm") or id.begins_with("ParamElbow")
	var root: Vector2 = marks[("shoulder_" if arm else "hip_") + side]
	var joint: Vector2 = marks[("elbow_" if arm else "knee_") + side]
	var bend := id.begins_with("ParamElbow") or id.begins_with("ParamKnee")
	var center := joint if bend else root
	var d := p - center
	var w := smoothstep(-0.28, 0.35, d.dot((joint - root).normalized()) / r)
	if single:
		w *= (1.0 - smoothstep(0.18, 0.72, p.distance_to(Geometry2D.get_closest_point_to_segment(p, root, joint * 2 - root)) / r))
	var angle := t * (1 if side == "l" else -1) * (0.1 if single else 0.6 if bend else 0.42)
	return (d.rotated(angle) - d) * w

func _pendulum(id: String) -> void:
	var setting := {"uid": id, "inputs": [], "outputs": [], "particles": [{"x": 0, "y": 0}],
		"normalization": {"position": {"min": -5, "max": 5, "default": 0}, "angle": {"min": -18, "max": 18, "default": 0}}}
	for key in ["ParamAngleX", "ParamBodyAngleX", "ParamAngleZ"]:
		setting.inputs.append({"parameter": key, "weight": 55, "type": "Angle" if key.ends_with("Z") else "X", "reflect": false})
	for i in [1, 2]:
		setting.particles.append({"x": 0, "y": 8 * i, "radius": 8, "mobility": 0.88, "delay": 0.9, "acceleration": 1.1})
		setting.outputs.append({"parameter": id if i == 1 else id + "Tip", "particle": i, "type": "Angle", "weight": 100, "reflect": false, "scale": 3})
	model.physics.append(setting)
