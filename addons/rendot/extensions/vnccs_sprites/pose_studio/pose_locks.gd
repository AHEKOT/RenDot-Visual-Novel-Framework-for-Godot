@tool
extends RefCounted
## Compare the original and final world frames, including changes inherited from parents.
const Surface = preload("pose_surface.gd")
var fixed := {}
var pins := []

func remember(mesh: Surface, locks: Variant) -> String:
	if not locks is Dictionary: return "Use locks with bones, chains or points."
	for field in locks:
		if field not in ["bones","chains","points"] or not locks[field] is Array or locks[field].size() > 64:
			return "Invalid lock list."
	var names: Array = locks.get("bones",[]).duplicate()
	for tip in locks.get("chains",[]):
		if not tip is String or not mesh.rig.LIMBS.has(tip): return "Lock a hand or foot chain."
		names.append_array(mesh.rig.LIMBS[tip])
		names.append(tip)
		if tip.begins_with("hand_"):
			for key in mesh.tips:
				if key.right(1) == tip.right(1):
					for i in range(1,4): names.append(key.replace("_03_","_0"+str(i)+"_"))
	for bone in names:
		if not bone is String or mesh.rig.find_bone(bone) < 0: return "Unknown locked joint."
		fixed[bone] = mesh.rig.frame_of(mesh.rig.find_bone(bone))
	for p in locks.get("points",[]):
		if not p is Dictionary or p.has("cm") or not mesh.valid(p): return "Lock a joint, skin anchor or fingertip."
		pins.append({"point":p,"position":mesh.at(p)})
	return ""

func verify(mesh: Surface, report: Dictionary) -> void:
	var moved := []
	for bone in fixed:
		if not mesh.rig.frame_of(mesh.rig.find_bone(bone)).is_equal_approx(fixed[bone]): moved.append(bone)
	for pin in pins:
		if mesh.at(pin.point).distance_to(pin.position)*Surface.CM > 0.01: moved.append(mesh.driver(pin.point))
	report.locks = {"joints":fixed.size(),"points":pins.size(),"moved":moved}
	if not moved.is_empty():
		report.met = false
		report.warnings.append("Locked pose changed: "+", ".join(moved))
