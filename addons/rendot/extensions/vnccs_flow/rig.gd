@tool
extends RefCounted
## All grids and seam constraints are evaluated in model pixels before stage placement.
const Model = preload("res://addons/rendot/extensions/vnccs_flow/model.gd")

static func evaluate(model: Model, values: Dictionary) -> Dictionary:
	var world := {}
	for shape in model.shapes:
		var weights := _corners(shape.axes, values)
		var parent: Dictionary = world.get(shape.parent, {})
		var pose := {"opacity": 0.0, "order": 0.0}
		for index in weights:
			var form: Dictionary = shape.forms[index]
			pose.opacity += form.opacity * weights[index]
			pose.order += form.order * weights[index]
		pose.opacity *= parent.get("opacity", 1.0)
		if shape.kind == "rotation":
			pose.transform = _rotation(shape, weights, parent)
			pose.scale = pose.transform.get_scale().abs().x
		else:
			var points := _blend(shape.forms, weights)
			for morph in shape.get("morphs", []):
				var strength: float = (values[morph.id] - morph.rest) * morph.factor
				if strength <= 0.0: continue
				var indices: PackedInt32Array = morph.indices
				var offsets: PackedVector2Array = morph.offsets
				for i in indices.size(): points[indices[i]] += offsets[i] * strength
				pose.opacity *= lerpf(1.0, morph.opacity, strength)
			pose.points = _map(points, parent)
			if shape.kind == "warp":
				pose.cols = shape.cols
				pose.rows = shape.rows
				pose.scale = parent.get("scale", 1.0)
		world[shape.id] = pose
	for seam in model.seams:
		var weights := _corners(seam.axes, values)
		var intensity := 0.0
		for index in weights: intensity += seam.forms[index].intensity * weights[index]
		var a: PackedVector2Array = world[seam.a].points
		var b: PackedVector2Array = world[seam.b].points
		for pair: Vector4 in seam.pairs:
			var i := int(pair.x)
			var j := int(pair.z)
			var delta := (b[j] - a[i]) * intensity
			a[i] += delta * pair.y
			b[j] -= delta * pair.w
		world[seam.a].points = a
		world[seam.b].points = b
	return world

# The first bound parameter varies fastest. Skip zero-weight corners at exact keys.
static func _corners(axes: Array, values: Dictionary) -> Dictionary:
	var weights := {0: 1.0}
	for axis in axes:
		var keys: PackedFloat32Array = axis.values
		var value := clampf(values[axis.id], keys[0], keys[-1])
		var hi := mini(keys.bsearch(value), keys.size() - 1)
		var lo := hi if keys[hi] == value else maxi(hi - 1, 0)
		var t := 0.0 if lo == hi else inverse_lerp(keys[lo], keys[hi], value)
		var next := {}
		for i in weights:
			if t < 1.0: next[i + lo * axis.stride] = weights[i] * (1.0 - t)
			if t > 0.0: next[i + hi * axis.stride] = weights[i] * t
		weights = next
	return weights

static func _blend(forms: Array, weights: Dictionary) -> PackedVector2Array:
	# Morphs and seam constraints edit vertices. Exact keys must not expose
	# the resource's packed array to those edits or to another instance.
	if weights.size() == 1: return forms[weights.keys()[0]].points.duplicate()
	var result := PackedVector2Array()
	result.resize(forms[0].points.size())
	for index in weights:
		var points: PackedVector2Array = forms[index].points
		var weight: float = weights[index]
		for i in points.size(): result[i] += points[i] * weight
	return result

static func _rotation(shape: Dictionary, weights: Dictionary, parent: Dictionary) -> Transform2D:
	var origin := Vector2.ZERO
	var angle: float = shape.base_angle
	var scale := 0.0
	for index in weights:
		var key: Dictionary = shape.forms[index]
		origin += key.origin * weights[index]
		angle += key.angle * weights[index]
		scale += key.scale * weights[index]
	# The parent carries the pivot and its local up direction. Child lengths
	# remain in pixels even when the parent uses normalized grid coordinates.
	var up := Vector2.UP * (10.0 if parent.has("transform") else 0.1)
	var probe := _map(PackedVector2Array([origin, origin + up]), parent)
	var tilt := Vector2.UP.angle_to(probe[1] - probe[0])
	var mirror: Vector2 = shape.forms[weights.keys()[0]].mirror
	return Transform2D(deg_to_rad(angle) + tilt, mirror * scale * parent.get("scale", 1.0), 0.0, probe[0])

static func _map(points: PackedVector2Array, parent: Dictionary) -> PackedVector2Array:
	if parent.is_empty(): return points
	if parent.has("transform"): return parent.transform * points
	var cols: int = parent.cols
	var rows: int = parent.rows
	var grid: PackedVector2Array = parent.points
	var result := PackedVector2Array()
	result.resize(points.size())
	for i in points.size():
		var u := points[i].x * cols
		var v := points[i].y * rows
		var x := clampi(floori(u), 0, cols - 1)
		var y := clampi(floori(v), 0, rows - 1)
		var a := y * (cols + 1) + x
		var b := a + cols + 1
		result[i] = grid[a].lerp(grid[a + 1], u - x).lerp(grid[b].lerp(grid[b + 1], u - x), v - y)
	return result
