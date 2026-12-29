@tool
extends RefCounted
## Queries on the same deformed triangles used for the Pose Studio capture.
const Rig = preload("rig.gd")
const Hands = preload("hands.gd")
# MakeHuman's native length unit is a decimetre. Work in model space before staging.
const CM := 10.0

var rig: Rig
var vertices: PackedVector3Array
var indices: PackedInt32Array
var ids: PackedInt32Array
var weights: PackedFloat32Array
var drivers := PackedInt32Array()
var skin: Array[Transform3D] = []
var tips := {}
var by_bone := {}
var faces := {}
var seams := {}
var areas := PackedFloat32Array()
var points := PackedVector3Array()

func _init(skeleton: Rig) -> void:
	rig = skeleton
	vertices = rig.arrays[Mesh.ARRAY_VERTEX]
	indices = rig.arrays[Mesh.ARRAY_INDEX]
	ids = rig.arrays[Mesh.ARRAY_BONES]
	weights = rig.arrays[Mesh.ARRAY_WEIGHTS]
	skin.resize(rig.get_bone_count())
	drivers.resize(vertices.size())
	drivers.fill(-1)
	areas.resize(vertices.size())
	for v: int in indices:
		if drivers[v] >= 0: continue
		var start := v * 4
		var best := start
		for k in range(start + 1, start + 4):
			if weights[k] > weights[best]: best = k
		drivers[v] = ids[best]
		by_bone.get_or_add(ids[best], []).append(v)
	for t in range(0, indices.size(), 3):
		var a := drivers[indices[t]]
		var b := drivers[indices[t + 1]]
		var c := drivers[indices[t + 2]]
		var owner := b if b == c else a
		faces.get_or_add(owner, []).append(t)
		# Include boundary triangles in both segments. Otherwise the nearest edge
		# can have the wrong sign near the wrist, elbow or base of a finger.
		if a != b or a != c:
			for adjacent in [a,b,c]:
				if adjacent != owner: seams.get_or_add(adjacent,{} )[t] = true
		var pa := vertices[indices[t]]
		var amount := (vertices[indices[t+1]]-pa).cross(vertices[indices[t+2]]-pa).length() * CM * CM / 6.0
		for j in range(t,t+3): areas[indices[j]] += amount
	# Select a real skin vertex beyond the distal joint. Helper cubes aren't indexed.
	for side in ["l", "r"]:
		for digit in Hands.DIGITS:
			var name: String = digit + "_03_" + side
			var index := rig.find_bone(name)
			var origin: Vector3 = rig.joints[name]
			var axis := origin.direction_to(rig.joints[digit + "_02_" + side]) * -1.0
			var best := -INF
			for v: int in by_bone.get(index, []):
				var d := (vertices[v] - origin).dot(axis)
				if d > best:
					best = d
					tips[name] = v
	refresh()

func refresh() -> void:
	for i in skin.size():
		skin[i] = rig.frame_of(i) * rig.surface.skin.get_bind_pose(i)
	points = PackedVector3Array()

func vertex(i: int) -> Vector3:
	if not points.is_empty(): return points[i]
	var result := Vector3.ZERO
	for j in range(i * 4, i * 4 + 4):
		if weights[j] > 0: result += (skin[ids[j]] * vertices[i]) * weights[j]
	return result

func bake() -> void:
	if not points.is_empty(): return
	var current := PackedVector3Array()
	current.resize(vertices.size())
	for i in vertices.size():
		if drivers[i] >= 0: current[i] = vertex(i)
	points = current

static func number(v: Variant) -> bool:
	return (v is float or v is int) and is_finite(v)

static func vector(v: Variant) -> bool:
	return v is Array and v.size() == 3 and v.all(number)

static func xyz(v: Array) -> Vector3:
	return Vector3(v[0], v[1], v[2])

static func triplet(v: Vector3) -> Array:
	return [snappedf(v.x, 0.00001), snappedf(v.y, 0.00001), snappedf(v.z, 0.00001)]

func valid(p: Variant) -> bool:
	if not p is Dictionary: return false
	if p.size() == 1:
		if p.has("bone"): return p.bone is String and rig.find_bone(p.bone) >= 0
		if p.has("tip"): return p.tip is String and tips.has(p.tip)
		if p.has("cm"): return vector(p.cm) and xyz(p.cm).length() < 10000.0
	if p.size() != 2 or not number(p.get("triangle")) or not vector(p.get("weights")): return false
	if p.triangle < 0 or p.triangle >= indices.size() / 3.0 or p.triangle != floor(p.triangle): return false
	var w := xyz(p.weights)
	return w.x >= 0 and w.y >= 0 and w.z >= 0 and absf(w.x + w.y + w.z - 1) < 0.0001

func at(p: Dictionary) -> Vector3:
	if p.has("bone"): return rig.point(p.bone)
	if p.has("tip"): return vertex(tips[p.tip])
	if p.has("cm"): return xyz(p.cm) / CM
	var i := int(p.triangle) * 3
	var w := xyz(p.weights)
	return (vertex(indices[i]) * w.x + vertex(indices[i + 1]) * w.y + vertex(indices[i + 2]) * w.z) / (w.x + w.y + w.z)

func driver(p: Dictionary) -> String:
	if p.has("bone"): return p.bone
	if p.has("tip"): return p.tip
	if p.has("cm"): return ""
	var k := int(p.triangle) * 3
	var w := xyz(p.weights)
	return String(rig.get_bone_name(drivers[indices[k + w.max_axis_index()]]))

func normal(i: int) -> Vector3:
	var a := vertex(indices[i])
	return (vertex(indices[i + 2]) - a).cross(vertex(indices[i + 1]) - a).normalized()

# Return the first visible surface, in the same pixel coordinates as the returned PNG.
func pick(origin: Vector3, direction: Vector3) -> Dictionary:
	bake()
	var nearest := INF
	var result := {}
	for i in range(0, indices.size(), 3):
		var a := points[indices[i]]
		var b := points[indices[i + 1]]
		var c := points[indices[i + 2]]
		var hit = Geometry3D.ray_intersects_triangle(origin, direction, a, b, c)
		if hit == null: continue
		var depth := origin.distance_to(hit)
		if depth >= nearest: continue
		var w := Geometry3D.get_triangle_barycentric_coords(hit, a, b, c)
		if not w.is_finite() or w.is_zero_approx(): continue
		nearest = depth
		w = w.max(Vector3.ZERO)
		var anchor := {"triangle": int(i / 3.0), "weights": triplet(w / (w.x + w.y + w.z))}
		result = {"anchor":anchor, "bone":driver(anchor), "cm":triplet(hit * CM),
			"normal":triplet(normal(i)), "depth_cm":snappedf(depth * CM, 0.001)}
	return result

# Narrow phase for a specified body region. Build once while moving a different finger.
class Region:
	const CELL := 0.4
	var buckets := {}
	var mesh: PackedVector3Array
	var idx: PackedInt32Array

	func key(p: Vector3) -> Vector3i:
		return Vector3i((p / CELL).floor())

	func _init(data: PackedVector3Array, triangles: PackedInt32Array, subset: Array, radius: float) -> void:
		mesh = data
		idx = triangles
		for i: int in subset:
			var a := mesh[idx[i]]
			var b := mesh[idx[i + 1]]
			var c := mesh[idx[i + 2]]
			var lo := key(a.min(b).min(c) - Vector3.ONE * radius)
			var hi := key(a.max(b).max(c) + Vector3.ONE * radius)
			for x in range(lo.x, hi.x + 1):
				for y in range(lo.y, hi.y + 1):
					for z in range(lo.z, hi.z + 1):
						buckets.get_or_add(Vector3i(x, y, z), []).append(i)

	# Estimate the signed gap from the nearest oriented triangle, including its edges.
	func gap(p: Vector3, radius: float) -> float:
		var best := radius * radius
		var sign_value := 1.0
		for i: int in buckets.get(key(p), []):
			var a := mesh[idx[i]]
			var b := mesh[idx[i + 1]]
			var c := mesh[idx[i + 2]]
			var n := (c - a).cross(b - a).normalized()
			if n.is_zero_approx(): continue
			var h := (p - a).dot(n)
			if h * h >= best: continue
			var planar := p - h * n
			var w := Geometry3D.get_triangle_barycentric_coords(planar, a, b, c)
			var d := h * h
			if w.x < 0 or w.y < 0 or w.z < 0 or w.is_zero_approx():
				d = minf(p.distance_squared_to(Geometry3D.get_closest_point_to_segment(p, a, b)),
					minf(p.distance_squared_to(Geometry3D.get_closest_point_to_segment(p, b, c)),
					p.distance_squared_to(Geometry3D.get_closest_point_to_segment(p, c, a))))
			if d < best:
				best = d
				# A grazing projection past a cut edge cannot establish penetration.
				sign_value = -1.0 if h < 0 and h*h > 0.25*d else 1.0
		return sign_value * sqrt(best) if best < radius * radius else INF

func region(bone: String, radius: float, neighbors := false) -> Region:
	var idx := rig.find_bone(bone)
	var subset: Array = faces.get(idx, []).duplicate()
	for t in seams.get(idx,{}): subset.append(t)
	if neighbors:
		var group := []
		if bone.begins_with("upperarm_") or bone.begins_with("lowerarm_") or bone.begins_with("hand_"):
			for prefix in ["upperarm_", "lowerarm_", "hand_"]: group.append(prefix + bone.right(1))
		elif bone.begins_with("spine_") or bone == "pelvis":
			group = ["spine_01","spine_02","spine_03","pelvis"]
		for key in group:
			if key != bone: subset.append_array(faces.get(rig.find_bone(key), []))
	if not points.is_empty(): return Region.new(points, indices, subset, radius)
	var current := PackedVector3Array()
	current.resize(vertices.size())
	for i: int in subset:
		for j in range(i, i + 3):
			var v := indices[j]
			current[v] = vertex(v)
	return Region.new(current, indices, subset, radius)

func finger_gap(bones: Array, target: Region, radius: float) -> float:
	var best := INF
	for bone: int in bones:
		for v: int in by_bone.get(bone, []):
			best = minf(best, target.gap(vertex(v), radius))
	return best

func contact_kind(bone: String, p: Vector3) -> String:
	if bone.begins_with("hand_"):
		var side := bone.right(1)
		var wrist := rig.point(bone)
		var center := rig.point("middle_01_" + side)
		var normal := (rig.point("pinky_01_" + side)-wrist).cross(rig.point("index_01_" + side)-wrist)
		if (p - wrist).dot(normal) * (1 if side == "l" else -1) > 0: return "palm"
		return "knuckle" if p.distance_to(wrist) > 0.8 * center.distance_to(wrist) else "back_of_hand"
	if tips.has(bone):
		var tip := vertex(tips[bone])
		return "tip" if tip.distance_to(p) < 0.38 * tip.distance_to(rig.point(bone)) else "pad_or_side"
	if "_01_" in bone or "_02_" in bone: return "knuckle_or_phalanx"
	return "surface"

# Use the same triangle region for a whole hand, with an approximate contact
# patch weighted by vertex area. The patch is a visual guide for clothing.
func patch(bone: String, target: String, radius_cm: float, gap_cm := 0.0, whole := false) -> Dictionary:
	var radius := radius_cm / CM
	var idx := rig.find_bone(bone)
	var segments := [idx]
	if whole and bone.begins_with("hand_"):
		for key in tips:
			if key.right(1) == bone.right(1):
				for i in range(1,4): segments.append(rig.find_bone(key.replace("_03_", "_0" + str(i) + "_")))
	var adjacent := target.right(2) != bone.right(2)
	var zone := region(target,radius,adjacent)
	var best := INF
	var nearest := Vector3.ZERO
	var segment := ""
	var area := 0.0
	var count := 0
	var center := Vector3.ZERO
	var areas_by_part := {}
	var gaps_by_part := {}
	for joint: int in segments:
		var label := String(rig.get_bone_name(joint))
		for v: int in by_bone.get(joint,[]):
			var p := vertex(v)
			var d := zone.gap(p,radius) * CM
			if not is_finite(d): continue
			var part := label.get_slice("_",0)
			if part == "hand": part = contact_kind(label,p)
			gaps_by_part[part] = minf(gaps_by_part.get(part,INF),d)
			if absf(d-gap_cm) <= 0.15: areas_by_part[part] = areas_by_part.get(part,0.0)+areas[v]
			if d < best:
				nearest = p
				best = d
				segment = String(rig.get_bone_name(joint))
			if absf(d - gap_cm) <= 0.15:
				count += 1
				area += areas[v]
				center += p * areas[v]
	var result := {"bones":[bone,target], "search_cm":radius_cm, "gap_cm":null, "samples":count,
		"area_cm2_estimate":snappedf(area,0.01), "whole_hand":whole, "clothing_cm":gap_cm,
		"part_areas_cm2":areas_by_part, "part_gaps_cm":gaps_by_part,"penetration_cm":maxf(0.0,-best)}
	if is_finite(best):
		result.gap_cm = snappedf(best,0.001)
		result.segment = segment
		result.contact = contact_kind(segment,nearest)
		result.nearest_cm = triplet(nearest * CM)
		if area > 0: result.patch_center_cm = triplet(center * CM / area)
	return result
