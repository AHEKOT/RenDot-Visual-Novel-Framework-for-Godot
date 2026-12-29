@tool
extends Skeleton3D
## Pose Studio uses unrotated local frames at rest. Bone offsets and skin binds
## come from the same morphed mesh, before any length or pose overrides.
const Morph = preload("morph.gd")
const LIMBS := {
	"hand_l": ["upperarm_l", "lowerarm_l"], "hand_r": ["upperarm_r", "lowerarm_r"],
	"foot_l": ["thigh_l", "calf_l"], "foot_r": ["thigh_r", "calf_r"],
}
const SPINE := ["neck_01", "spine_03", "spine_02", "spine_01"]
const TARGETS := {"pelvis": "Hips", "head": "Spine", "hand_l": "Left arm", "hand_r": "Right arm",
	"foot_l": "Left leg", "foot_r": "Right leg", "upperarm_l": "Left shoulder", "upperarm_r": "Right shoulder"}
var surface := MeshInstance3D.new()
var bounds: AABB
var params: Dictionary
var joints: Dictionary
var disabled := {}
var poles := {}
var ik := true
var shift := Vector3.ZERO
var root_offset := Vector3.ZERO
var arrays: Array

func build(shape: Dictionary, settings: Dictionary) -> void:
	if surface.get_parent() == null:
		add_child(surface)
		surface.skeleton = ^".."
		var material := StandardMaterial3D.new()
		material.albedo_color = Color("aaaaaa")
		material.roughness = 0.8
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
		surface.material_override = material
		for bone in shape.bones:
			var index := add_bone(bone.name)
			if bone.parent != null: set_bone_parent(index, find_bone(bone.parent))
	bounds = shape.bounds
	joints = shape.heads
	for bone in shape.bones:
		var point: Vector3 = joints[bone.name]
		if bone.parent != null: point -= joints[bone.parent]
		set_bone_rest(find_bone(bone.name), Transform3D(Basis.IDENTITY, point))
	arrays = shape.arrays
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	surface.mesh = mesh
	surface.skin = create_skin_from_rest_transforms()
	surface.custom_aabb = bounds.grow(bounds.size.y * 3)
	proportions(settings)

func proportions(settings: Dictionary) -> void:
	params = settings.duplicate()
	for i in get_bone_count():
		var bone := String(get_bone_name(i))
		var part := bone.get_slice("_", 0)
		var length := 1.0
		if Morph.LENGTHS.has(part):
			length = 0.5 + params[Morph.LENGTHS[part] + "_" + bone.right(1) + "_length"]
		elif bone in ["spine_02", "spine_03"]:
			length = 0.5 + params.spine_length
		var size: float = params[Morph.SIZES[part]] if Morph.SIZES.has(part) else 1.0
		set_bone_pose_scale(i, Vector3.ONE * size)
		var offset := get_bone_rest(i).origin * length
		if bone == "pelvis": offset += shift
		if bone == "Root": offset += root_offset
		set_bone_pose_position(i, offset)

func frame_of(index: int) -> Transform3D:
	# Godot only invalidates the global pose cache for a skeleton inside the tree.
	if is_inside_tree(): return get_bone_global_pose(index)
	var frame := Transform3D.IDENTITY
	while index >= 0:
		frame = get_bone_pose(index) * frame
		index = get_bone_parent(index)
	return frame

func point(bone: String) -> Vector3:
	return frame_of(find_bone(bone)).origin

func rotation_of(bone: String) -> Quaternion:
	return get_bone_pose_rotation(find_bone(bone))

func snapshot() -> Dictionary:
	var rotations := {}
	for i in get_bone_count():
		var q := get_bone_pose_rotation(i)
		if not q.is_equal_approx(Quaternion.IDENTITY): rotations[String(get_bone_name(i))] = q
	return {"rotations": rotations, "shift": shift, "root": root_offset,
		"disabled": disabled.duplicate(), "poles": poles.duplicate(), "ik": ik}

func restore(state: Dictionary) -> void:
	shift = state.get("shift", Vector3.ZERO)
	root_offset = state.get("root", Vector3.ZERO)
	disabled = state.get("disabled", {}).duplicate()
	poles = state.get("poles", {}).duplicate()
	ik = state.get("ik", true)
	var rotations: Dictionary = state.get("rotations", {})
	for i in get_bone_count():
		set_bone_pose_rotation(i, rotations.get(String(get_bone_name(i)), Quaternion.IDENTITY))
	proportions(params)

func reset_joint(bone: String) -> void:
	set_bone_pose_rotation(find_bone(bone), Quaternion.IDENTITY)
	if bone == "pelvis": shift = Vector3.ZERO
	if bone == "Root": root_offset = Vector3.ZERO
	proportions(params)

func chain(bone: String) -> String:
	if bone in SPINE: return "head"
	if bone.begins_with("clavicle_") or bone.begins_with("upperarm_"): return "hand_" + bone.right(1)
	if TARGETS.has(bone): return bone
	for tip in LIMBS:
		if bone in LIMBS[tip]: return tip
	return ""

func active(tip: String) -> bool:
	return ik and TARGETS.has(tip) and not disabled.has(tip)

func rotate_world(bone: String, delta: Quaternion) -> void:
	var index := find_bone(bone)
	var parent := get_bone_parent(index)
	var frame := Quaternion.IDENTITY if parent < 0 else frame_of(parent).basis.get_rotation_quaternion()
	set_bone_pose_rotation(index, (frame.inverse() * delta * frame * get_bone_pose_rotation(index)).normalized())

func aim(bone: String, child: String, target: Vector3, limit := PI) -> void:
	var origin := point(bone)
	var from := (point(child) - origin).normalized()
	var to := (target - origin).normalized()
	if from.is_zero_approx() or to.is_zero_approx(): return
	var delta := Quaternion(from, to)
	if delta.get_angle() > limit: delta = Quaternion.IDENTITY.slerp(delta, limit / delta.get_angle())
	rotate_world(bone, delta)

func default_pole(tip: String) -> Vector3:
	var joint := point(LIMBS[tip][1])
	var frame := frame_of(find_bone("pelvis")).basis
	var side := 1.0 if tip.ends_with("_l") else -1.0
	var direction := Vector3(side, 0, -0.8) if tip.begins_with("hand") else Vector3(0.3 * side, 0, 0.5)
	return joint + frame * direction * bounds.size.y / 14.0

func solve_limb(tip: String, target: Vector3) -> void:
	var first: String = LIMBS[tip][0]
	var mid: String = LIMBS[tip][1]
	var origin := point(first)
	var elbow := point(mid)
	var a := origin.distance_to(elbow)
	var b := elbow.distance_to(point(tip))
	if minf(a, b) < 0.0001: return
	var axis := (target - origin).normalized()
	if axis.is_zero_approx(): axis = (point(tip) - origin).normalized()
	if axis.is_zero_approx(): axis = Vector3.DOWN
	var reach := clampf(origin.distance_to(target), maxf(absf(a - b), 0.0001), a + b)
	var pole: Vector3 = poles.get(tip, elbow)
	var bend := (pole - origin).slide(axis)
	if bend.length_squared() < 0.001:
		var parent := get_bone_parent(find_bone(first))
		var forward := frame_of(parent).basis.z
		bend = forward.slide(axis)
	if bend.is_zero_approx(): bend = axis.cross(Vector3.RIGHT if absf(axis.x) < 0.9 else Vector3.UP)
	var along := (a * a - b * b + reach * reach) / (2 * reach)
	var height := sqrt(maxf(0, a * a - along * along))
	aim(first, mid, origin + axis * along + bend.normalized() * height)
	aim(mid, tip, origin + axis * reach)

func drag(bone: String, target: Vector3, anchors: Dictionary = {}) -> void:
	var tip := chain(bone)
	if not active(tip): return
	if tip in LIMBS:
		if bone == LIMBS[tip][1]:
			aim(LIMBS[tip][0], bone, target)
		else:
			solve_limb(tip, target)
	elif tip == "pelvis":
		var feet := {"foot_l": point("foot_l"), "foot_r": point("foot_r")}
		var i := find_bone("pelvis")
		shift = frame_of(get_bone_parent(i)).affine_inverse() * target - get_bone_rest(i).origin
		set_bone_pose_position(i, get_bone_rest(i).origin + shift)
		for foot in feet:
			if active(foot):
				var goal: Vector3 = anchors.get(foot, feet[foot])
				goal.y = maxf(point("Root").y, goal.y)
				solve_limb(foot, goal)
	elif tip == "head":
		for step in 20:
			for joint in SPINE:
				if point(tip).distance_to(target) < 0.01: return
				aim(joint, tip, target, PI / 4)
	else:
		aim("clavicle_" + tip.right(1), tip, target)

# Compute tight camera framing without waiting for a renderer readback.
func posed_bounds(view: Basis) -> AABB:
	var transforms: Array[Transform3D] = []
	for i in get_bone_count():
		transforms.append(Transform3D(view, Vector3.ZERO) * frame_of(i) * surface.skin.get_bind_pose(i))
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var ids: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	var box := AABB(view * point("pelvis"), Vector3.ZERO)
	for i in vertices.size():
		if normals[i] == Vector3.ZERO: continue
		var v := Vector3.ZERO
		for j in range(i * 4, i * 4 + 4):
			if weights[j] > 0: v += (transforms[ids[j]] * vertices[i]) * weights[j]
		box = box.expand(v)
	return box
