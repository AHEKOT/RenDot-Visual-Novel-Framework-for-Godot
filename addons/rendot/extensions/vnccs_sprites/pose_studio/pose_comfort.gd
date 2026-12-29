@tool
extends RefCounted
## Pose Studio authoring ranges in degrees, relative to the morphed rig.
## They are tunable staging heuristics, not clinical limits.
const Rig = preload("rig.gd")
const Surface = preload("pose_surface.gd")

static func palm(rig: Rig, s: String) -> Vector3:
	var w := rig.point("hand_" + s)
	return (rig.point("pinky_01_" + s) - w).cross(rig.point("index_01_" + s) - w).normalized() * (1.0 if s == "l" else -1.0)

static func twist(rig: Rig, name: String, child: String) -> float:
	var axis: Vector3 = rig.joints[name].direction_to(rig.joints[child])
	var q := rig.rotation_of(name)
	return wrapf(2.0 * atan2(Vector3(q.x,q.y,q.z).dot(axis), q.w), -PI, PI)

static func joint_turn(rig: Rig, name: String) -> float:
	return rad_to_deg(rig.rotation_of(name).angle_to(Quaternion.IDENTITY))

static func zone(report: Dictionary, key: String, angle: float, soft: float, hard: float) -> void:
	var over := maxf(0.0, (absf(angle) - soft) / (hard - soft))
	report.cost += over * over + 0.025 * pow(angle / soft, 2)
	report.degrees[key] = snappedf(angle, 0.1)
	if absf(angle) > hard:
		report.blocked.append(key)
	elif over > 0.0:
		report.strained.append(key)

static func arm(rig: Rig, s: String) -> Dictionary:
	var report := {"degrees":{}, "strained":[], "blocked":[], "cost":0.0}
	var upper := "upperarm_" + s
	var lower := "lowerarm_" + s
	var hand := "hand_" + s
	var u := rig.point(upper).direction_to(rig.point(lower))
	var f := rig.point(lower).direction_to(rig.point(hand))
	var d := rig.point(hand).direction_to(rig.point("middle_01_" + s))
	var n := palm(rig,s)
	var elbow := rad_to_deg(u.angle_to(f))
	var bend := rad_to_deg(f.angle_to(d))
	var flat := Quaternion(d,f) * n.slide(d).normalized()
	var perpendicular := flat.cross(f).normalized()
	var hinge := u.cross(f).normalized()
	var neutral := hinge * (1.0 if s == "l" else -1.0)
	# A straight elbow cannot establish a reliable rotation reference.
	var roll := rad_to_deg(neutral.signed_angle_to(flat,f)) if elbow > 12 and elbow < 165 else 0.0
	var flex := rad_to_deg(asin(clampf(flat.dot(d), -1, 1)))
	var deviation := rad_to_deg(asin(clampf(perpendicular.dot(d), -1, 1)))
	zone(report,"shoulder_twist",rad_to_deg(twist(rig,upper,lower)),72,155)
	zone(report,"shoulder_swing",rad_to_deg(u.angle_to(-rig.frame_of(rig.find_bone("spine_03")).basis.y.normalized())),95,178)
	zone(report,"elbow_flex",elbow,133,157)
	zone(report,"forearm_roll",roll,66,115)
	zone(report,"wrist_twist",rad_to_deg(twist(rig,hand,"middle_01_" + s)),16,46)
	zone(report,"wrist_flex",flex,34,78)
	zone(report,"wrist_deviation",deviation,20,45)
	zone(report,"wrist_bend",bend,40,82)
	# Avoid stacking near-limit forearm roll and lateral wrist flexion.
	var combined := sqrt(pow(roll / 110.0,2) + pow(flex / 80.0,2) + pow(deviation / 47.0,2))
	report.combined = snappedf(combined,0.001)
	report.cost += 4.0 * pow(maxf(0,combined - 0.72),2)
	if combined > 1.28: report.blocked.append("combined_rotation")
	elif combined > 0.9: report.strained.append("combined_rotation")
	report.roll_reliable = elbow > 12 and elbow < 165
	report.cost = snappedf(report.cost,0.001)
	return report

static func body(rig: Rig) -> Dictionary:
	var report := {"degrees":{}, "strained":[], "blocked":[], "cost":0.0}
	for key in ["spine_01","spine_02","spine_03","neck_01","head"]:
		var head: bool = key in ["neck_01","head"]
		zone(report,key,joint_turn(rig,key),38 if head else 20,78 if head else 52)
	for s in ["l","r"]:
		zone(report,"clavicle_" + s,joint_turn(rig,"clavicle_" + s),25,58)
		zone(report,"thigh_" + s,joint_turn(rig,"thigh_" + s),90,150)
		var u := rig.point("thigh_" + s).direction_to(rig.point("calf_" + s))
		var f := rig.point("calf_" + s).direction_to(rig.point("foot_" + s))
		zone(report,"knee_" + s,rad_to_deg(u.angle_to(f)),120,162)
		zone(report,"foot_" + s,joint_turn(rig,"foot_" + s),34,75)
		for digit in ["thumb","index","middle","ring","pinky"]:
			for i in range(1,4):
				var key: String = digit + "_0" + str(i) + "_" + s
				zone(report,key,joint_turn(rig,key),90,130)
	report.cost = snappedf(report.cost,0.001)
	return report

static func assess(rig: Rig) -> Dictionary:
	var data := {"l":arm(rig,"l"), "r":arm(rig,"r"), "body":body(rig), "blocked":[], "strained":[]}
	for key in ["l","r","body"]:
		for state in ["blocked","strained"]:
			for joint in data[key][state]: data[state].append(key + "." + joint)
	data.zone = "limit" if not data.blocked.is_empty() else ("strained" if not data.strained.is_empty() else "comfortable")
	return data

# Split axial rotation across the humerus and radius without moving the wrist
# or rotating the hand in world space. Operate only on explicitly editable arms.
static func balance(rig: Rig, s: String) -> void:
	var upper := "upperarm_" + s
	var lower := "lowerarm_" + s
	var hand := "hand_" + s
	var u := rig.point(upper).direction_to(rig.point(lower))
	var f := rig.point(lower).direction_to(rig.point(hand))
	var bend := u.cross(f)
	if bend.length() > 0.25:
		var a: Vector3 = rig.joints[upper].direction_to(rig.joints[lower])
		var b: Vector3 = rig.joints[lower].direction_to(rig.joints[hand])
		var rest := rig.frame_of(rig.find_bone(upper)).basis * a.cross(b)
		if not rest.is_zero_approx():
			var q := Quaternion(u,rest.normalized().signed_angle_to(bend.normalized(),u))
			rig.rotate_world(upper,q)
			rig.rotate_world(lower,q.inverse())
	var side := "middle_01_" + s
	var rest_dir: Vector3 = rig.joints[hand].direction_to(rig.joints[side])
	var ref: Vector3 = (rig.joints["pinky_01_" + s] - rig.joints[hand]).cross(rig.joints["index_01_" + s] - rig.joints[hand])
	var basis := rig.frame_of(rig.find_bone(lower)).basis.orthonormalized()
	var d := rig.point(hand).direction_to(rig.point(side))
	var now := (rig.point("pinky_01_" + s) - rig.point(hand)).cross(rig.point("index_01_" + s) - rig.point(hand))
	var from := Quaternion(basis * rest_dir,f) * (basis * ref).normalized()
	var to := Quaternion(d,f) * now.normalized()
	var delta := Quaternion(f,from.signed_angle_to(to,f))
	rig.rotate_world(lower,delta)
	rig.rotate_world(hand,delta.inverse())
