@tool
extends RefCounted
## Native reader and sparse target solver for VNCCS Pose Studio's CC0 MakeHuman pack.
const PACK := "res://addons/rendot/extensions/vnccs_sprites/pose_studio/pose_studio_makehuman.v2.bin.gz"
const SIZES := {"head": "head_size", "upperarm": "arm_size", "hand": "hand_size", "foot": "foot_size"}
const LENGTHS := {"upperarm": "shoulder", "thigh": "hip", "lowerarm": "upper_arm",
	"hand": "forearm", "calf": "thigh", "foot": "shin"}
const BASE := ["age", "gender", "weight", "muscle", "height", "breast_size", "firmness",
	"show_genitals", "penis_len", "penis_circ", "penis_test"]
var header: Dictionary
var data: PackedByteArray
var offset: int
var indices: PackedInt32Array
var weights: PackedFloat32Array
var influences: PackedInt32Array
var base: PackedVector3Array

func read() -> bool:
	if not data.is_empty(): return true
	var bytes := FileAccess.get_file_as_bytes(PACK)
	if bytes.size() < 18: return false
	var size := bytes.decode_u32(bytes.size() - 4)
	if size < 12 or size > 128 * 1024 * 1024: return false
	var raw := bytes.decompress(size, FileAccess.COMPRESSION_GZIP)
	if raw.size() != size or raw.slice(0, 8).get_string_from_ascii() != "VNMHJS02": return false
	var end := 12 + raw.decode_u32(8)
	var metadata = JSON.parse_string(raw.slice(12, end).get_string_from_utf8())
	if not metadata is Dictionary or metadata.get("version") != 2: return false
	header = metadata
	data = raw
	offset = (end + 3) & ~3
	base = block(header.base_vertices).to_vector3_array()
	indices = block(header.base_indices).to_int32_array()
	weights = block(header.skin_weights).to_float32_array()
	var skin := block(header.skin_indices, 2)
	influences.resize(int(header.skin_indices.length))
	for i in influences.size(): influences[i] = skin.decode_u16(2 * i)
	return true

func block(info: Dictionary, stride := 4) -> PackedByteArray:
	var start := offset + int(info.offset)
	return data.slice(start, start + int(info.length) * stride)

static func defaults(age: float, sex: String) -> Dictionary:
	var params := {"age": clampf(age, 1, 90), "gender": {"male": 1.0, "female": 0.0}.get(sex, 0.5),
		"show_genitals": false, "spine_length": 0.5}
	for key in BASE: params.get_or_add(key, 0.5)
	for key in SIZES.values(): params[key] = 1.0
	for group in LENGTHS.values():
		for side in ["l", "r"]: params[group + "_" + side + "_length"] = 0.5
	return params

static func factors(params: Dictionary) -> Dictionary:
	var age := clampf((params.age - 1.0) / 89.0, 0, 1)
	var values := {"male": params.gender, "female": 1.0 - params.gender,
		"african": 0.333, "asian": 0.333, "caucasian": 0.334, "universal": 1.0,
		"baby": maxf(0, 1 - 5.333 * age), "old": maxf(0, 2 * age - 1)}
	values.young = maxf(0, (age - 0.1875) * 3.2) if age < 0.5 else 1 - values.old
	values.child = maxf(0, minf(1, 5.333 * age) - values.young) if age < 0.5 else 0.0
	for key in ["muscle", "weight", "height", "breast_size", "firmness"]:
		var name: String = "cup" if key == "breast_size" else key
		var v: float = (params[key] - 0.5) * 2
		values["max" + name] = maxf(0, v)
		values["min" + name] = maxf(0, -v)
		values["average" + name] = 1.0 - absf(v)
	if include_detail(params):
		for key in ["penis_len", "penis_circ", "penis_test"]:
			var name: String = {"penis_len": "length", "penis_circ": "circ", "penis_test": "testicles"}[key]
			var v: float = (params[key] - 0.5) * 2
			values["penis-" + name + "-incr"] = maxf(0, v)
			values["penis-" + name + "-decr"] = maxf(0, -v)
	return values

static func include_detail(params: Dictionary) -> bool:
	return params.age >= 18 and params.gender >= 0.99 and params.show_genitals

func solve(params: Dictionary) -> Dictionary:
	if not read(): return {}
	var values := factors(params)
	var vertices := base.duplicate()
	for target: Dictionary in header.targets:
		var weight := 1.0
		for key in target.factor_values:
			weight *= values.get(key, 0.0)
			if weight < 0.001: break
		if weight < 0.001: continue
		var ids := block(target.indices).to_int32_array()
		var changes := block(target.deltas).to_vector3_array()
		for i in ids.size(): vertices[ids[i]] += changes[i] * weight
	var heads := {}
	for bone in header.bones:
		var center := Vector3.ZERO
		var points: Array = header.joints[bone.head_joint]
		for id in points: center += vertices[int(id)]
		heads[bone.name] = center / points.size()
	var triangles := indices
	if include_detail(params): triangles += block(header.genital_indices).to_int32_array()
	var normals := PackedVector3Array()
	normals.resize(vertices.size())
	var bounds := AABB(vertices[triangles[0]], Vector3.ZERO)
	# MakeHuman faces are counterclockwise. Godot front faces are clockwise.
	for i in range(0, triangles.size(), 3):
		var a := triangles[i]
		var b := triangles[i + 1]
		var c := triangles[i + 2]
		var normal := (vertices[b] - vertices[a]).cross(vertices[c] - vertices[a])
		normals[a] += normal
		normals[b] += normal
		normals[c] += normal
		triangles[i + 1] = c
		triangles[i + 2] = b
	for i in vertices.size():
		if normals[i] == Vector3.ZERO: continue
		normals[i] = normals[i].normalized()
		bounds = bounds.expand(vertices[i])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = triangles
	arrays[Mesh.ARRAY_BONES] = influences
	arrays[Mesh.ARRAY_WEIGHTS] = weights
	return {"arrays": arrays, "heads": heads, "bounds": bounds, "bones": header.bones}
