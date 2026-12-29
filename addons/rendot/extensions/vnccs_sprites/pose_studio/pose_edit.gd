@tool
extends RefCounted
## A bounded edit of an existing Pose Studio snapshot. No gesture templates.
const Surface = preload("pose_surface.gd")
const Rig = preload("rig.gd")
const Hands = preload("hands.gd")
const CM = Surface.CM
const MAX_GOALS := 12
var rig: Rig
var mesh: Surface
var goals := []
var fingers := []
var report := {"goals":[], "fingers":[], "warnings":[], "met":true}

func _init(data: Surface) -> void:
	mesh = data
	rig = mesh.rig

static func unknown(data: Dictionary, keys: Array) -> bool:
	for k in data:
		if k not in keys: return true
	return false

func configure(goal: Variant) -> String:
	if not goal is Dictionary or unknown(goal, ["point", "to", "delta_cm", "joints", "pole_cm", "direction", "tolerance_cm", "gap_cm"]):
		return "Unknown goal field."
	if not mesh.valid(goal.get("point")) or goal.point.has("cm"): return "Choose a point attached to the moving body."
	if goal.has("to") and not mesh.valid(goal.to): return "Invalid destination point."
	var contact: bool = goal.get("to", {}).has("triangle") and not goal.point.has("bone")
	if contact and mesh.driver(goal.point) == mesh.driver(goal.to): contact = false
	if goal.has("gap_cm") and (not contact or not Surface.number(goal.gap_cm) or goal.gap_cm < 0 or goal.gap_cm > 5):
		return "gap_cm needs a skin tip or anchor, a different target triangle and 0 to 5 cm."
	if not Surface.vector(goal.get("delta_cm", [0,0,0])): return "Expected a displacement in cm."
	if goal.has("pole_cm") and not Surface.vector(goal.pole_cm): return "Expected an absolute bend pole in cm."
	var tolerance = goal.get("tolerance_cm", 0.25)
	if not Surface.number(tolerance) or tolerance < 0 or tolerance > 100: return "Invalid tolerance in cm."
	if not goal.get("joints") is Array or goal.joints.is_empty() or goal.joints.size() > 12: return "List the movable joints."
	var chain := []
	var idx := rig.find_bone(mesh.driver(goal.point))
	while idx >= 0:
		var name := String(rig.get_bone_name(idx))
		if name in goal.joints: chain.append(name)
		idx = rig.get_bone_parent(idx)
	if chain.size() != goal.joints.size(): return "Each allowed joint must occur once on the moving point's parent chain."
	var limb := ""
	for end: String in Rig.LIMBS:
		var pair: Array = Rig.LIMBS[end]
		if pair[0] in chain and pair[1] in chain and (end in chain or goal.point.get("bone") == end or rig.chain(mesh.driver(goal.point)) == end):
			limb = end
			break
	if goal.has("pole_cm") and limb.is_empty(): return "A pole needs a movable two-bone limb."
	if goal.has("direction"):
		if limb not in ["hand_l", "hand_r"] or limb not in chain or goal.point.get("bone") == limb:
			return "Direction needs a hand surface or digit and a movable wrist, elbow and shoulder."
		if not Surface.vector(goal.direction) or not Surface.xyz(goal.direction).is_finite() or Surface.xyz(goal.direction).is_zero_approx():
			return "Expected a nonzero wrist-to-point direction."
	var delta := Surface.xyz(goal.get("delta_cm", [0,0,0])) / CM
	if not delta.is_finite() or delta.length() > 1000: return "Invalid target offset."
	var start := mesh.at(goal.point)
	goals.append({"point":goal.point, "to":goal.get("to", {}), "initial":start,
		"delta":delta, "chain":chain, "limb":limb, "pole":goal.get("pole_cm"),
		"direction":goal.get("direction"), "tolerance":tolerance, "contact":contact,
		"gap":goal.get("gap_cm"), "lift":0.0})
	return ""

func destination(g: Dictionary) -> Vector3:
	var result: Vector3 = (g.initial if g.to.is_empty() else mesh.at(g.to)) + g.delta
	if g.lift != 0.0: result += mesh.normal(int(g.to.triangle) * 3) * (g.lift / CM)
	return result

func skin_gap(g: Dictionary) -> float:
	var radius: float = (2.0 + g.lift) / CM
	var segment := rig.find_bone(mesh.driver(g.point))
	var region := mesh.region(mesh.driver(g.to), radius, mesh.driver(g.to).right(2) != mesh.driver(g.point).right(2))
	return mesh.finger_gap([segment], region, radius) * CM

func fit_gaps() -> void:
	# Lift the selected contact along the posed surface normal only on explicit request.
	for step in 6:
		var changed := false
		for g in goals:
			if g.gap == null: continue
			var gap := skin_gap(g)
			if not is_finite(gap) or absf(g.gap - gap) < 0.01: continue
			var lift := clampf(g.lift + g.gap - gap, 0, g.gap + 1.5)
			if is_equal_approx(lift, g.lift): continue
			g.lift = lift
			changed = true
		if not changed: break
		solve()

func steer(g: Dictionary) -> void:
	var goal := destination(g)
	var end: String = g.limb
	if not end.is_empty():
		var wrist := rig.point(end)
		var offset := mesh.at(g.point) - wrist
		if g.direction != null and not offset.is_zero_approx():
			rig.rotate_world(end, Quaternion(offset.normalized(), Surface.xyz(g.direction).normalized()))
			mesh.refresh()
			offset = mesh.at(g.point) - wrist
		var basis := rig.frame_of(rig.find_bone(end)).basis.orthonormalized()
		if g.pole != null: rig.poles[end] = Surface.xyz(g.pole) / CM
		rig.solve_limb(end, goal - offset)
		# Keep fingertip orientation through the reach only when the wrist is editable.
		if end in g.chain:
			var after := rig.frame_of(rig.find_bone(end)).basis.orthonormalized()
			rig.rotate_world(end, (basis * after.inverse()).get_rotation_quaternion())
		mesh.refresh()
	for name: String in g.chain:
		if not end.is_empty() and (name == end or name in Rig.LIMBS[end]): continue
		var source := mesh.at(g.point)
		goal = destination(g)
		if source.distance_to(goal) * CM <= maxf(0.005, g.tolerance * 0.25): break
		var pivot := rig.point(name)
		var a := pivot.direction_to(source)
		var b := pivot.direction_to(goal)
		if a.is_zero_approx() or b.is_zero_approx(): continue
		var q := Quaternion(a, b)
		var angle := q.get_angle()
		if angle > 0.35: q = Quaternion.IDENTITY.slerp(q, 0.35 / angle)
		rig.rotate_world(name, q)
		mesh.refresh()

func solve() -> void:
	for step in 14:
		for g in goals: steer(g)
		var finished := true
		for g in goals:
			if mesh.at(g.point).distance_to(destination(g)) * CM > maxf(0.005, g.tolerance * 0.25):
				finished = false
				break
		if finished: break

func set_flex(bones: Array, start: Array, end: Array, t: float) -> void:
	for i in bones.size():
		var q: Quaternion = start[i]
		rig.set_bone_pose_rotation(bones[i], q.slerp(end[i], t))
	mesh.refresh()

func bend(data: Variant) -> String:
	if not data is Dictionary or unknown(data, ["tip", "curl", "spread", "against", "gap_cm"]): return "Unknown finger field."
	if not data.get("tip") is String or not mesh.tips.has(data.tip): return "Choose a distal finger bone, e.g. index_03_r."
	var curl = data.get("curl", 1.0)
	var spread = data.get("spread", 0.16)
	var gap = data.get("gap_cm", 0.0)
	for v in [curl, spread]:
		if not Surface.number(v) or v < 0 or v > 1: return "Finger curl and spread must be in [0, 1]."
	if not Surface.number(gap) or gap < 0 or gap > 5: return "Finger gap must be 0 to 5 cm."
	var against = data.get("against", "")
	if not against is String or (not against.is_empty() and not mesh.faces.has(rig.find_bone(against))):
		return "Choose a body segment with skin triangles."
	var side: String = data.tip.right(1)
	var digit: String = data.tip.get_slice("_", 0)
	var bones := []
	var start := []
	var end := []
	for i in range(1, 4):
		var key := digit + "_0" + str(i)
		var bone := key + "_" + side
		if bone == against: return "Choose a surface outside the moving finger."
		bones.append(rig.find_bone(bone))
		start.append(rig.rotation_of(bone))
		var opened := Hands.blend(Hands.SHAPES["chop_" + side][key], Hands.SHAPES["open_" + side][key], spread)
		end.append(opened.slerp(Hands.SHAPES["fist_" + side][key], curl))
	var travel := 1.0
	if not against.is_empty():
		var radius: float = (gap + 1.5) / CM
		var target := mesh.region(against, radius, against.right(2) != data.tip.right(2))
		var limit: float = gap / CM
		if mesh.finger_gap(bones, target, radius) <= limit:
			travel = 0.0
		else:
			# Sweep from the current shape. Bisect the first crossing, never a later exit.
			for step in range(1, 33):
				var high := step / 32.0
				set_flex(bones, start, end, high)
				if mesh.finger_gap(bones, target, radius) > limit: continue
				var low := (step - 1) / 32.0
				for j in 8:
					var mid := (low + high) * 0.5
					set_flex(bones, start, end, mid)
					if mesh.finger_gap(bones, target, radius) > limit: low = mid
					else: high = mid
				travel = low
				break
	set_flex(bones, start, end, travel)
	fingers.append({"tip":data.tip, "against":against, "wanted":gap, "bones":bones, "travel":travel})
	return ""

func apply(edit: Dictionary) -> String:
	if unknown(edit, ["revision","local","shift_cm","roll_deg","goals","fingers","require_contact"]):
		return "Unknown edit field."
	if not edit.get("require_contact", false) is bool: return "require_contact must be boolean."
	var constraints = edit.get("goals", [])
	var curls = edit.get("fingers", [])
	if not constraints is Array or constraints.size() > MAX_GOALS: return "Use at most 12 point goals."
	if not curls is Array or curls.size() > 10: return "Use at most ten finger controls."
	for goal in constraints:
		var error := configure(goal)
		if not error.is_empty(): return error
	var local = edit.get("local", {})
	var roll = edit.get("roll_deg", {})
	if not local is Dictionary or not roll is Dictionary: return "Expected joint and roll maps."
	if local.is_empty() and roll.is_empty() and constraints.is_empty() and curls.is_empty() and not edit.has("shift_cm"):
		return "Provide a pose change."
	for key in local:
		if not key is String or rig.find_bone(key) < 0 or not Surface.vector(local[key]): return "Invalid local joint or XYZ degrees."
		var degrees := Surface.xyz(local[key])
		if not degrees.is_finite() or degrees.length() > 3600: return "Invalid local rotation."
		rig.set_bone_pose_rotation(rig.find_bone(key), Basis.from_euler(degrees * PI / 180.0, EULER_ORDER_XYZ).get_rotation_quaternion())
	if edit.has("shift_cm"):
		if not Surface.vector(edit.shift_cm) or Surface.xyz(edit.shift_cm).length() > 1000: return "Invalid pelvis shift."
		var parent := rig.get_bone_parent(rig.find_bone("pelvis"))
		rig.shift += rig.frame_of(parent).basis.inverse() * (Surface.xyz(edit.shift_cm) / CM)
		rig.proportions(rig.params)
	for side in roll:
		if side not in ["l","r"] or not Surface.number(roll[side]) or absf(roll[side]) > 360: return "Use l or r for forearm roll in degrees."
		var elbow: String = "lowerarm_" + side
		var axis := rig.point(elbow).direction_to(rig.point("hand_" + side))
		if not axis.is_zero_approx(): rig.rotate_world(elbow, Quaternion(axis, deg_to_rad(roll[side])))
	mesh.refresh()
	if not goals.is_empty():
		solve()
		fit_gaps()
	for digit in curls:
		var error := bend(digit)
		if not error.is_empty(): return error
	evaluate()
	return ""

func evaluate() -> void:
	report = {"goals":[], "fingers":[], "warnings":[], "met":true}
	for g in goals:
		var actual := mesh.at(g.point)
		var target := destination(g)
		var distance := actual.distance_to(target) * CM
		var met: bool = distance <= maxf(g.tolerance, 0.001)
		var detail := {"point":g.point, "target_cm":Surface.triplet(target * CM), "actual_cm":Surface.triplet(actual * CM),
			"remaining_cm":Surface.triplet((target - actual) * CM), "error_cm":snappedf(distance, 0.001)}
		if g.contact:
			var gap := skin_gap(g)
			detail.gap_cm = snappedf(gap, 0.001) if is_finite(gap) else null
			detail.lift_cm = snappedf(g.lift, 0.001)
			detail.anchor_distance_cm = snappedf(actual.distance_to(mesh.at(g.to)) * CM, 0.001)
			if gap < -0.05:
				report.warnings.append(mesh.driver(g.point) + " may penetrate " + mesh.driver(g.to))
				met = false
			if g.gap != null and (not is_finite(gap) or absf(gap - g.gap) > 0.05): met = false
		detail.met = met
		if not met: report.met = false
		report.goals.append(detail)
	for finger in fingers:
		var row := {"tip":finger.tip, "travel":snappedf(finger.travel, 0.001)}
		if not finger.against.is_empty():
			var radius: float = (finger.wanted + 1.5) / CM
			var region := mesh.region(finger.against, radius, finger.tip.right(2) != finger.against.right(2))
			var gap := mesh.finger_gap(finger.bones, region, radius) * CM
			row.against = finger.against
			row.gap_cm = snappedf(gap, 0.001) if is_finite(gap) else null
			row.met = is_finite(gap) and absf(gap - finger.wanted) <= 0.05
			if not row.met: report.met = false
			if gap < -0.05: report.warnings.append(finger.tip + " may penetrate " + finger.against)
		report.fingers.append(row)
