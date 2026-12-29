@tool
extends RefCounted
## Composition measurements always use the original sprite camera.
const Feedback = preload("pose_feedback.gd")
const Surface = preload("pose_surface.gd")
const Comfort = preload("pose_comfort.gd")
const Rig = preload("rig.gd")
var camera: Feedback
var rig: Rig
var mesh: Surface

func _init(view: Feedback) -> void:
	camera = view
	mesh = view.mesh
	rig = mesh.rig

func pixel(p: Vector3) -> Vector2:
	var xy = camera.project(p).px
	return Vector2(xy[0],xy[1]) if xy != null else Vector2(-10000,-10000)

func marker(bone: String) -> Vector2:
	return pixel(rig.point(bone))

func metrics(s: String) -> Dictionary:
	var wrist := rig.point("hand_" + s)
	var elbow := rig.point("lowerarm_" + s)
	var d := wrist.direction_to(rig.point("middle_01_" + s))
	var normal := Comfort.palm(rig,s)
	var hand := pixel(wrist)
	var mid := marker("middle_01_" + s)
	var joint := pixel(elbow)
	var tips := []
	var samples := [hand,mid]
	var separation := INF
	for digit in ["thumb","index","middle","ring","pinky"]:
		var key: String = digit + "_03_" + s
		var tip := pixel(mesh.at({"tip":key}))
		for other: Vector2 in tips: separation = minf(separation,tip.distance_to(other))
		tips.append(tip)
		samples.append(tip)
		samples.append(marker(digit + "_01_" + s))
		samples.append(marker(digit + "_02_" + s))
	var thumb_up: float = tips[4].y - tips[0].y
	var across: Vector2 = tips[0] - tips[4]
	var shoulders := marker("upperarm_l").distance_to(marker("upperarm_r"))
	var chest := (marker("upperarm_l") + marker("upperarm_r")) * 0.5
	var axis := Geometry2D.get_closest_point_to_segment(joint, chest, marker("pelvis"))
	var gap := joint.distance_to(axis) - shoulders * 0.57
	var head := rig.point("head")
	var head_frame := rig.frame_of(rig.find_bone("head")).basis.orthonormalized()
	var length := head.distance_to(rig.point("neck_01"))
	var mouth := pixel(head + head_frame * Vector3(0,-0.34,0.92) * length)
	var mouth_gap := INF
	var reach := 0.0
	var edge := INF
	var frame := camera.pixels
	for p: Vector2 in samples:
		mouth_gap = minf(mouth_gap,p.distance_to(mouth) - shoulders * 0.14)
		reach = maxf(reach,p.distance_to(hand))
		edge = minf(edge,minf(minf(p.x,p.y),minf(frame.x-p.x,frame.y-p.y)))
	var px_unit := camera.pixels.y / (2.0 * camera.half.y)
	var scale := (camera.basis.transposed() * (rig.transform * wrist - camera.eye)).z
	var ratio := camera.focal / maxf(0.01,-scale)
	var forearm := joint.distance_to(hand) / maxf(0.001, px_unit * (rig.basis * (wrist-elbow)).length())
	return {"thumb_rise_px":snappedf(thumb_up,0.01), "hand_tilt_deg":snappedf(rad_to_deg(atan2(thumb_up,absf(across.x))),0.1),
		"elbow_px":[joint.x,joint.y], "elbow_clearance_px":snappedf(gap,0.1), "mouth_clearance_px":snappedf(mouth_gap,0.1),
		"finger_gap_px":snappedf(separation,0.1), "forearm_ratio":snappedf(forearm,0.001),
		"hand_scale":snappedf(ratio,0.001), "hand_extent_px":snappedf(reach,0.1), "frame_margin_px":snappedf(edge,0.1),
		"palm_facing":snappedf((rig.basis*normal).normalized().dot((rig.transform*wrist).direction_to(camera.eye)),0.001),
		"palm_normal":Surface.triplet(normal), "finger_direction":Surface.triplet(d)}

static func constraints(m: Dictionary, intent: Dictionary) -> Dictionary:
	var misses := []
	var cost := 0.0
	if intent.has("thumb_above_pinky"):
		var sign_up := 1.0 if intent.thumb_above_pinky else -1.0
		var rise: float = sign_up * m.thumb_rise_px
		if rise < 1.0: misses.append("thumb_above_pinky")
		cost += pow(maxf(0.0, 0.14 * m.hand_extent_px - rise) / maxf(2.0,0.12 * m.hand_extent_px),2)
	if intent.has("palm_facing"):
		var change := absf(intent.palm_facing-m.palm_facing)
		if change > 0.1: misses.append("palm_facing")
		cost += pow(change/0.1,2)
	if intent.has("tilt_deg"):
		var delta: float = absf(intent.tilt_deg - m.hand_tilt_deg)
		cost += pow(delta/12.0,2)
		if delta > 12: misses.append("tilt_deg")
	for key in ["palm_normal","finger_direction"]:
		if not intent.has(key): continue
		var angle := rad_to_deg(Surface.xyz(m[key]).angle_to(Surface.xyz(intent[key])))
		cost += pow(angle / 14.0,2)
		if angle > intent.get("orientation_tolerance_deg",25.0): misses.append(key)
	if intent.has("elbow_box_px"):
		var b: Array = intent.elbow_box_px
		var p: Array = m.elbow_px
		var distance := Vector2(p[0],p[1]).distance_to(Vector2(clampf(p[0],b[0],b[2]),clampf(p[1],b[1],b[3])))
		if distance > 0: misses.append("elbow_box_px")
		cost += pow(distance/12.0,2)
	var lower := {"frame_margin_px":0.0}
	if intent.get("avoid_mouth",false): lower.mouth_clearance_px = 0.0
	for key in ["finger_gap_px","elbow_clearance_px","forearm_ratio"]:
		if intent.has("min_" + key): lower[key] = intent["min_" + key]
	for key in lower:
		var missing: float = lower[key] - m[key]
		if missing > 0:
			misses.append(key)
			cost += pow(missing / (0.12 if key == "forearm_ratio" else 8.0),2)
	if intent.has("max_hand_scale") and m.hand_scale > intent.max_hand_scale:
		misses.append("hand_scale")
		cost += pow((m.hand_scale-intent.max_hand_scale)/0.05,2)
	return {"cost":cost, "misses":misses}
