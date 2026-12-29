@tool
extends RefCounted
## Inspection uses a disposable stage. Pixel coordinates belong to the returned image.
const Stage = preload("stage.gd")
const Surface = preload("pose_surface.gd")
const Edit = preload("pose_edit.gd")
const CM = Surface.CM
var mesh: Surface
var stage: Stage
var eye: Vector3
var basis: Basis
var half: Vector2
var pixels: Vector2
var focal: float

func _init(data: Surface, viewport: Stage) -> void:
	mesh = data
	stage = viewport

func view(settings: Variant) -> String:
	if not settings is Dictionary or Edit.unknown(settings, ["yaw","pitch","zoom","focus"]): return "Invalid view."
	for key in ["yaw","pitch","zoom"]:
		if settings.has(key) and not Surface.number(settings[key]): return "View settings must be finite."
	if settings.has("focus"):
		if not mesh.valid(settings.focus): return "Invalid camera focus point."
		stage.center = mesh.rig.transform * mesh.at(settings.focus)
	if absf(settings.get("yaw", 0)) > 360 or absf(settings.get("pitch", 0)) > 89: return "Invalid orbit angle."
	var factor: float = settings.get("zoom", 1)
	if factor < 0.25 or factor > 20: return "Use a zoom factor from 0.25 to 20."
	stage.lens.yaw += settings.get("yaw", 0)
	stage.lens.pitch = clampf(stage.lens.pitch + settings.get("pitch", 0), -89, 89)
	stage.zoom *= factor
	basis = stage.output_basis()
	half = stage.half_frame()
	pixels = Vector2(stage.output)
	focal = stage.lens.distance
	eye = stage.center + basis.z * focal
	return ""

func project(p: Vector3) -> Dictionary:
	var local := basis.transposed() * (mesh.rig.transform * p - eye)
	var result := {"cm":Surface.triplet(p * CM), "px":null}
	if local.z >= -0.00001: return result
	var norm := Vector2(local.x, -local.y) * (-focal / local.z) / half
	var pixel := (norm + Vector2.ONE) * pixels * 0.5
	result.px = [snappedf(pixel.x, 0.01), snappedf(pixel.y, 0.01)]
	result.in_frame = absf(norm.x) <= 1 and absf(norm.y) <= 1
	return result

func pick(xy: Array) -> Dictionary:
	var uv := (Vector2(xy[0], xy[1]) / pixels * 2 - Vector2.ONE) * half
	var ray := basis * Vector3(uv.x, -uv.y, -focal)
	var inverse := mesh.rig.transform.affine_inverse()
	var hit := mesh.pick(inverse * eye, (inverse.basis * ray).normalized())
	hit.px = xy
	hit.hit = hit.has("anchor")
	return hit

func describe(args: Dictionary, report: Dictionary) -> Dictionary:
	var picks = args.get("picks", [])
	var measure = args.get("measure", [])
	var checks = args.get("clearance", [])
	if not picks is Array or picks.size() > 12 or not measure is Array or measure.size() > 24 or not checks is Array or checks.size() > 12:
		return {"error":"Use up to 12 pixel picks, 24 measurements and 12 clearance checks."}
	var data := {"image_size":[stage.output.x,stage.output.y], "units":"model cm, +X character left, +Y up, +Z forward. Pixels from top left.",
		"joints":{}, "tips":{}, "hands":{}, "picks":[], "measure":[], "clearance":[], "feedback":report}
	var rig := mesh.rig
	for i in rig.get_bone_count():
		var bone := String(rig.get_bone_name(i))
		data.joints[bone] = project(rig.point(bone))
	for name in mesh.tips:
		data.tips[name] = project(mesh.at({"tip":name}))
	for side in ["l", "r"]:
		var wrist := rig.point("hand_" + side)
		var elbow := rig.point("lowerarm_" + side)
		var shoulder := rig.point("upperarm_" + side)
		var forearm := elbow.direction_to(wrist)
		var fingers := wrist.direction_to(rig.point("middle_01_" + side))
		var a := rig.point("pinky_01_" + side) - wrist
		var b := rig.point("index_01_" + side) - wrist
		var normal := a.cross(b).normalized() * (1.0 if side == "l" else -1.0)
		var bend := rad_to_deg(forearm.angle_to(fingers))
		data.hands[side] = {"palm_normal":Surface.triplet(normal), "finger_direction":Surface.triplet(fingers),
			"forearm_direction":Surface.triplet(forearm), "wrist_bend_deg":snappedf(bend,0.1),
			"elbow_flex_deg":snappedf(rad_to_deg(shoulder.direction_to(elbow).angle_to(forearm)),0.1)}
		if bend > 80: report.warnings.append("Check the " + side + " wrist bend.")
	for xy in picks:
		if not xy is Array or xy.size() != 2 or not xy.all(Surface.number) or xy[0] < 0 or xy[1] < 0 or xy[0] >= pixels.x or xy[1] >= pixels.y:
			return {"error":"Pick a pixel inside the returned view."}
		data.picks.append(pick(xy))
	for pair in measure:
		if not pair is Array or pair.size() != 2 or not mesh.valid(pair[0]) or not mesh.valid(pair[1]):
			return {"error":"Measure expects pairs of valid points."}
		var delta := (mesh.at(pair[1]) - mesh.at(pair[0])) * CM
		data.measure.append({"distance_cm":snappedf(delta.length(), 0.001), "delta_cm":Surface.triplet(delta)})
	for pair in checks:
		if not pair is Array or pair.size() != 2 or not pair[0] is String or not pair[1] is String or pair[0] == pair[1]:
			return {"error":"Clearance expects two different bone names."}
		var from := rig.find_bone(pair[0])
		if not mesh.by_bone.has(from) or not mesh.faces.has(rig.find_bone(pair[1])):
			return {"error":"Choose two segments with visible geometry."}
		var gap := mesh.finger_gap([from], mesh.region(pair[1], 0.3), 0.3) * CM
		data.clearance.append({"bones":pair, "gap_cm":snappedf(gap,0.001) if is_finite(gap) else null, "search_cm":3})
		if gap < -0.05: report.warnings.append("%s may penetrate %s." % pair)
	return data
