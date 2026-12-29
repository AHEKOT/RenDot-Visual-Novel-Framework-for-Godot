@tool
extends RefCounted
## PoseScript supplies SMPL-H rotations. Retargeting and capture run in Godot.
const Stage = preload("pose_studio/stage.gd")
const Morph = Stage.Rig.Morph
const BODY := ["pelvis", "thigh_l", "thigh_r", "spine_01", "calf_l", "calf_r", "spine_02",
	"foot_l", "foot_r", "spine_03", "ball_l", "ball_r", "neck_01", "clavicle_l",
	"clavicle_r", "head", "upperarm_l", "upperarm_r", "lowerarm_l", "lowerarm_r", "hand_l", "hand_r"]
const DIGITS := ["index", "middle", "pinky", "ring", "thumb"]
const FLOOR_JOINTS := ["foot_l", "foot_r", "ball_l", "ball_r", "calf_l", "calf_r"]

static func valid_row(row: Variant) -> bool:
	return row is Array and row.size() == 3 and row.all(func(v): return (v is float or v is int) and is_finite(v))

static func retarget(rig: Stage.Rig, rotations: Variant) -> bool:
	if not rotations is Array or rotations.size() != 52: return false
	var names := BODY.duplicate()
	var correction := {}
	for side in ["l", "r"]:
		var outward := Vector3.RIGHT if side == "l" else Vector3.LEFT
		var arm := ["upperarm_" + side, "lowerarm_" + side, "hand_" + side, "middle_01_" + side]
		for i in 3:
			correction[arm[i]] = Quaternion(outward, rig.point(arm[i]).direction_to(rig.point(arm[i + 1])))
		var palm: Quaternion = correction[arm[2]]
		for digit in DIGITS:
			for i in range(1, 4):
				var bone := "%s_0%d_%s" % [digit, i, side]
				names.append(bone)
				if i == 3:
					correction[bone] = correction[names[-2]]
				else:
					var next := "%s_0%d_%s" % [digit, i + 1, side]
					correction[bone] = Quaternion(palm * outward, rig.point(bone).direction_to(rig.point(next))) * palm
	var ground := floor_height(rig)
	var world := {"Root": Quaternion(Vector3.RIGHT, -PI / 2)}
	for i in names.size():
		var m = rotations[i]
		if not m is Array or m.size() != 3 or not m.all(valid_row): return false
		var matrix := Basis(row_vector(m[0]), row_vector(m[1]), row_vector(m[2])).transposed()
		if matrix.determinant() < 0.0001: return false
		var bone: String = names[i]
		var index := rig.find_bone(bone)
		var parent := rig.get_bone_parent(index)
		world[bone] = world[String(rig.get_bone_name(parent))] * matrix.orthonormalized().get_rotation_quaternion()
		var basis: Quaternion = correction.get(bone, Quaternion.IDENTITY)
		var local: Quaternion = rig.frame_of(parent).basis.get_rotation_quaternion().inverse() * world[bone] * basis.inverse()
		rig.set_bone_pose_rotation(index, local.normalized())
	rig.root_offset.y = ground - floor_height(rig)
	rig.proportions(rig.params)
	return true

static func row_vector(row: Array) -> Vector3:
	return Vector3(row[0], row[1], row[2])

static func floor_height(rig: Stage.Rig) -> float:
	var y := INF
	for bone in FLOOR_JOINTS: y = minf(y, rig.point(bone).y)
	return y

static func render(parent: Node, rotations: Variant, prompt: String, character: Dictionary) -> Dictionary:
	var stage := Stage.new()
	parent.add_child(stage)
	var age = character.get("age")
	var params := Morph.defaults(float(age) if age != null else 25.0, character.get("sex", ""))
	var shape := Morph.new().solve(params)
	if shape.is_empty():
		stage.queue_free()
		return {"error": "Could not load the local Pose Studio MakeHuman asset."}
	stage.rig.build(shape, params)
	if not retarget(stage.rig, rotations):
		stage.queue_free()
		return {"error": "PoseScript returned invalid joint rotations."}
	var image := await stage.capture()
	stage.queue_free()
	if image == null or image.is_empty(): return {"error": "Pose Studio needs a Godot graphics renderer to capture the mannequin."}
	return {"image": image, "prompt": "Draw character from image2\n" + prompt}
