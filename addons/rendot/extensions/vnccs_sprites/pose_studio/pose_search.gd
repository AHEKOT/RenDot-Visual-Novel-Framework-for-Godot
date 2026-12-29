@tool
extends RefCounted
## Bounded, deterministic search around the authored pose. Never select a gesture.
const Edit = preload("pose_edit.gd")
const Comfort = preload("pose_comfort.gd")
const Screen = preload("pose_screen.gd")
const Surface = preload("pose_surface.gd")
const Rig = preload("rig.gd")
const OPTIONS := ["hand","palm_normal","palm_facing","finger_direction","rotation_freedom_deg","elbow_freedom_deg",
	"orientation_tolerance_deg","comfort_weight","thumb_above_pinky","tilt_deg","avoid_mouth",
	"elbow_box_px","min_elbow_clearance_px","min_finger_gap_px","min_forearm_ratio","max_hand_scale"]
var solver: Edit
var mesh: Surface
var rig: Rig
var screen: Screen
var hands := {}
var checks := []
var summary := {}

func _init(edit: Edit, projection: Screen) -> void:
	solver = edit
	mesh = solver.mesh
	rig = mesh.rig
	screen = projection

func configure(args: Dictionary) -> String:
	var options = args.get("hands",[])
	if not options is Array or options.size() > 2: return "Supply at most two hand intents."
	for opt in options:
		if not opt is Dictionary or Edit.unknown(opt,OPTIONS) or opt.get("hand") not in ["l","r"] or hands.has(opt.hand):
			return "Use one intent per hand, l or r."
		for key in opt:
			var v = opt[key]
			match key:
				"hand": continue
				"palm_normal","finger_direction":
					if not Surface.vector(v) or not Surface.xyz(v).is_finite() or Surface.xyz(v).is_zero_approx(): return "Use a nonzero direction."
				"palm_facing":
					if not Surface.number(v) or absf(v)>1.0: return "Use a palm facing from -1 to 1."
				"thumb_above_pinky","avoid_mouth":
					if not v is bool: return "Expected a boolean hand constraint."
				"elbow_box_px":
					if not v is Array or v.size() != 4 or not v.all(Surface.number) or v[0] >= v[2] or v[1] >= v[3]:
						return "Use [left, top, right, bottom] for the elbow box."
				_:
					if not Surface.number(v) or absf(v) > 16384: return "Invalid hand limit."
					if key not in ["tilt_deg","min_elbow_clearance_px"] and v < 0: return "Use a nonnegative limit."
					if key == "comfort_weight" and v > 1: return "Comfort weight must be between 0 and 1."
					if key.ends_with("_deg") and absf(v) > 180: return "Angles cannot exceed 180 degrees."
		hands[opt.hand] = opt
	for g in solver.goals:
		if not g.limb.begins_with("hand_"): continue
		var side: String = g.limb.right(1)
		if g.limb in g.chain: hands.get_or_add(side,{"hand":side})
		elif hands.has(side): return "A hand search needs an editable wrist."
	for g in solver.goals:
		for side in hands:
			var wrist: String = "hand_" + side
			if g.limb == wrist: continue
			for key in [wrist,"upperarm_" + side,"lowerarm_" + side]:
				if key in g.chain: return "Search requires a complete movable arm on every related goal."
	var contacts = args.get("contacts",[])
	if not contacts is Array or contacts.size() > 8: return "Check up to eight contact surfaces."
	for c in contacts:
		if not c is Dictionary or Edit.unknown(c,["from","against","gap_cm","tolerance_cm","whole_hand","min_area_cm2","parts"]):
			return "Unknown contact field."
		for key in ["from","against"]:
			if not c.get(key) is String or not mesh.faces.has(rig.find_bone(c[key])): return "Contact requires visible bone regions."
		if c.from == c.against or not c.get("whole_hand",false) is bool: return "Invalid contact pair."
		for key in ["gap_cm","tolerance_cm"]:
			if c.has(key) and (not Surface.number(c[key]) or c[key] < 0 or c[key] > 5): return "Use 0 to 5 cm for contact settings."
		if c.get("whole_hand",false) and not c.from.begins_with("hand_"): return "Whole hand requires a wrist."
		if c.has("min_area_cm2") and (not Surface.number(c.min_area_cm2) or c.min_area_cm2 <= 0): return "Expected a positive area."
		if c.has("parts"):
			if not c.parts is Array or c.parts.is_empty() or not c.get("whole_hand",false): return "Choose parts of a whole hand."
			for part in c.parts:
				if part not in ["palm","thumb","index","middle","ring","pinky","knuckle","back_of_hand"]: return "Unknown contact part."
		checks.append(c)
	for g in solver.goals:
		if not g.contact: continue
		var side: String = mesh.driver(g.point).right(1)
		if side in ["l","r"] and mesh.driver(g.point).contains("_0"):
			add_hand_check(side,mesh.driver(g.to))
	for finger in solver.fingers:
		if not finger.against.is_empty(): add_hand_check(finger.tip.right(1),finger.against)
	return ""

func add_hand_check(side: String, target: String) -> void:
	if target.ends_with("_" + side) and ("hand_" in target or "_0" in target): return
	for c in checks:
		if c.from == "hand_" + side and c.against == target and c.get("whole_hand",false): return
	checks.append({"from":"hand_" + side,"against":target,"whole_hand":true})

func contact_report() -> Array:
	var reports := []
	for c in checks:
		var goal: float = c.get("gap_cm",0)
		var data := mesh.patch(c.from,c.against,maxf(2.0,goal + c.get("tolerance_cm",0.2) + 0.2),goal,c.get("whole_hand",false))
		var gap = data.gap_cm
		data.met = gap == null or gap >= -0.05
		if c.has("gap_cm"):
			data.met = data.met and gap != null and absf(gap-goal) <= c.get("tolerance_cm",0.2)
		data.missing_parts = []
		for part in c.get("parts",[]):
			if data.part_areas_cm2.get(part,0.0) <= 0.0: data.missing_parts.append(part)
		data.met = data.met and data.missing_parts.is_empty() and data.area_cm2_estimate >= c.get("min_area_cm2",0.0)
		reports.append(data)
	return reports

func restore_pose(state: Dictionary) -> void:
	rig.restore(state)
	mesh.refresh()

func costs() -> float:
	var loss := 0.0
	for g in solver.goals:
		var offset := mesh.at(g.point).distance_to(solver.destination(g)) * Surface.CM
		loss += 10.0 * pow(offset / maxf(0.02,g.tolerance),2)
		if g.direction != null:
			var axis := rig.point(g.limb).direction_to(mesh.at(g.point))
			loss += pow(rad_to_deg(axis.angle_to(Surface.xyz(g.direction))) / 2.0,2)
	return loss

func rotate_arm(s: String, aim: Quaternion, roll: float, swivel: float) -> void:
	var hand := "hand_" + s
	var upper := "upperarm_" + s
	var base := rig.point(upper)
	var wrist := rig.point(hand)
	var axis := base.direction_to(wrist)
	var d := wrist.direction_to(rig.point("middle_01_" + s))
	var pole := rig.point("lowerarm_" + s)
	if not axis.is_zero_approx(): pole = base + Quaternion(axis,swivel) * (pole-base)
	var desired := Quaternion(aim * d,roll) * aim
	rig.rotate_world(hand,desired)
	mesh.refresh()
	# Preserve an attached goal through reorientation, even for a fingertip.
	var target := wrist
	for g in solver.goals:
		if g.limb == hand:
			target = solver.destination(g) - (mesh.at(g.point) - wrist)
			break
	var old := rig.frame_of(rig.find_bone(hand)).basis.orthonormalized()
	rig.poles[hand] = pole
	rig.solve_limb(hand,target)
	var changed := rig.frame_of(rig.find_bone(hand)).basis.orthonormalized()
	rig.rotate_world(hand,(old * changed.inverse()).get_rotation_quaternion())
	Comfort.balance(rig,s)
	mesh.refresh()

func search_hand(s: String) -> void:
	var opt: Dictionary = hands[s]
	var saved := rig.snapshot()
	var w := rig.point("hand_" + s)
	var e := rig.point("lowerarm_" + s)
	var d := w.direction_to(rig.point("middle_01_" + s))
	var axis := Surface.xyz(opt.finger_direction).normalized() if opt.has("finger_direction") else d
	var freedom := deg_to_rad(opt.get("rotation_freedom_deg",50.0))
	var elbow_limit := deg_to_rad(opt.get("elbow_freedom_deg",20.0))
	var aim := Quaternion(d,axis)
	if aim.get_angle() > freedom: aim = Quaternion.IDENTITY.slerp(aim,freedom/aim.get_angle())
	var center := 0.0
	if opt.has("palm_normal"):
		var a := (aim * Comfort.palm(rig,s)).slide(aim*d)
		var b := Surface.xyz(opt.palm_normal).slide(aim*d)
		if not a.is_zero_approx() and not b.is_zero_approx():
			center = clampf(a.normalized().signed_angle_to(b.normalized(),aim*d),-freedom,freedom)
	var angles := [0.0]
	if freedom > 0.0:
		if absf(center) > 0.001: angles.append(center)
		for factor in [-1.0,-0.75,-0.5,-0.25,0.25,0.5,0.75,1.0]:
			if not angles.has(factor * freedom): angles.append(factor * freedom)
	var elbows := [0.0] if elbow_limit < 0.001 else [0.0,-elbow_limit,elbow_limit,-0.5*elbow_limit,0.5*elbow_limit]
	var shortlist := []
	var original := screen.metrics(s)
	var before := Comfort.arm(rig,s)
	for angle: float in angles:
		for arc: float in elbows:
			restore_pose(saved)
			rotate_arm(s,aim,angle,arc)
			var metrics := screen.metrics(s)
			# Off-frame pixels are a camera concern. Never pull an elbow in just to fit.
			var scoring := metrics.duplicate()
			scoring.frame_margin_px = maxf(0,scoring.frame_margin_px)
			var composition := Screen.constraints(scoring,opt)
			var comfort := Comfort.arm(rig,s)
			var drift := rig.point("hand_" + s).distance_to(w) * Surface.CM
			var bend := rig.point("lowerarm_" + s).distance_to(e) * Surface.CM
			var score := costs() + 0.002 * (drift*drift + bend*bend) + 0.08 * (angle*angle + arc*arc)
			score += 4.0 * opt.get("comfort_weight",0.8) * comfort.cost + 100000.0 * comfort.blocked.size()
			score += composition.cost + 8000.0 * composition.misses.size()
			shortlist.append({"state":rig.snapshot(),"score":score,"roll_deg":rad_to_deg(angle),
				"elbow_deg":rad_to_deg(arc),"wrist_shift_cm":drift,"elbow_shift_cm":bend})
	shortlist.sort_custom(func(a,b): return a.score < b.score)
	var best := {}
	var best_score := INF
	var checked := 0
	# Expensive deformed-mesh distances are needed only on competitive candidates.
	for entry in shortlist:
		if checked >= 6 or entry.score >= best_score: break
		restore_pose(entry.state)
		solver.evaluate()
		var score: float = entry.score
		for row in contact_report():
			if not row.met: score += 20000.0 + absf(row.gap_cm if row.gap_cm != null else 5.0)
		if not solver.report.met: score += 30000.0
		for pair in [["lowerarm_" + s,"spine_02"],["hand_" + s,"spine_02"],["hand_" + s,"head"]]:
			var hit := mesh.patch(pair[0],pair[1],1.6,0.0,pair[0].begins_with("hand_"))
			if hit.gap_cm != null and hit.gap_cm < -0.05: score += 10000.0 + absf(hit.gap_cm)
		checked += 1
		if score < best_score:
			best = entry
			best_score = score
	if best.is_empty():
		restore_pose(saved)
		return
	restore_pose(best.state)
	summary[s] = {"candidates":shortlist.size(), "mesh_checked":checked,
		"roll_change_deg":snappedf(best.roll_deg,0.1),"elbow_orbit_deg":snappedf(best.elbow_deg,0.1),
		"wrist_shift_cm":snappedf(best.wrist_shift_cm,0.001),"elbow_shift_cm":snappedf(best.elbow_shift_cm,0.001),
		"before":original,"initial_comfort":before}

func run() -> void:
	for side in hands: search_hand(side)
	solver.evaluate()

func describe() -> void:
	var r := solver.report
	r.comfort = Comfort.assess(rig)
	r.search = summary
	r.screen = {}
	r.contacts = contact_report()
	for s in ["l","r"]:
		var metrics := screen.metrics(s)
		r.screen[s] = metrics
		if not hands.has(s): continue
		var constraints := Screen.constraints(metrics,hands[s])
		metrics.unmet = constraints.misses
		if not constraints.misses.is_empty():
			r.warnings.append(s + " screen or hand targets missed: " + ", ".join(constraints.misses))
			r.met = false
		for key in ["hand_","lowerarm_"]:
			var targets := ["spine_02","head"] if key == "hand_" else ["spine_02"]
			for target in targets:
				var hit := mesh.patch(key+s,target,1.6,0.0,key == "hand_")
				hit.met = hit.gap_cm == null or hit.gap_cm >= -0.05
				r.contacts.append(hit)
	if not r.comfort.strained.is_empty():
		r.warnings.append("Review joint tension: " + ", ".join(r.comfort.strained))
	if not r.comfort.blocked.is_empty():
		r.warnings.append("Outside staging limits: " + ", ".join(r.comfort.blocked))
		r.met = false
	for row in r.contacts:
		if not row.met:
			r.met = false
			r.warnings.append("Check surface gap: " + " / ".join(row.bones))
