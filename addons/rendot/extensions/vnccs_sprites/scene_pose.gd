@tool
extends RefCounted
## Anatomical Pose Studio edits on the actual CG skeleton, in the staged world.
const Shot = preload("scene_view.gd")
const V = preload("pose_studio/pose_surface.gd")
const Edit = preload("pose_studio/pose_edit.gd")
const Comfort = preload("pose_studio/pose_comfort.gd")
const Props = Shot.Props
var shot: Shot
var item: Dictionary
var pivot: Node3D
var body: Shot.Body
var skin: V

func _init(view: Shot, index: int) -> void:
	shot = view
	item = view.cast[index]
	pivot = view.figures.get_child(index)
	body = pivot.get_child(0)
	skin = V.new(body)

func joint(name: String) -> Vector3:
	return body.to_global(body.point(name))

func describe() -> Dictionary:
	var joints := {}
	var rotations := {}
	for i in body.get_bone_count():
		var key := String(body.get_bone_name(i))
		joints[key] = V.triplet(joint(key))
		var angles := body.get_bone_pose_rotation(i).get_euler(EULER_ORDER_XYZ)
		if not angles.is_zero_approx(): rotations[key] = V.triplet(angles * (180.0 / PI))
	var tips := {}
	for name in skin.tips: tips[name] = V.triplet(body.to_global(skin.at({"tip":name})))
	return {"joints":joints,"local_degrees":rotations,"tips":tips,"comfort":Comfort.assess(body)}

func edit(args: Dictionary) -> Dictionary:
	var patch = args.get("edit",{})
	var targets = args.get("world_goals",[])
	if not patch is Dictionary or not targets is Array or targets.size() > 12 or not patch.get("goals",[]) is Array:
		return {"error":"Expected an edit object and a list of world goals."}
	patch = patch.duplicate(true)
	for goal in targets:
		if not goal is Dictionary or not V.vector(goal.get("to")) or not V.vector(goal.get("pole",[0,0,0])):
			return {"error":"Use a world-space target and optional pole in metres."}
		var constraint := {"point":goal.get("point"),"joints":goal.get("joints"),
			"to":{"cm":V.triplet(body.to_local(V.xyz(goal.to)) * V.CM)}}
		if goal.has("pole"): constraint.pole_cm = V.triplet(body.to_local(V.xyz(goal.pole)) * V.CM)
		patch.get_or_add("goals",[]).append(constraint)
	var original := body.snapshot()
	var solver := Edit.new(skin)
	var issue := solver.apply(patch)
	if not issue.is_empty() or (patch.get("require_contact",false) and not solver.report.met):
		body.restore(original)
		skin.refresh()
		return {"error":issue if not issue.is_empty() else "Missed contact. Pose unchanged.","report":solver.report}
	shot.store_pose(pivot.get_index())
	var errors := []
	for goal in targets:
		var actual := body.to_global(skin.at(goal.point))
		errors.append({"point":goal.point,"actual":V.triplet(actual),"error_m":actual.distance_to(V.xyz(goal.to))})
	return {"report":solver.report,"world_goals":errors,"comfort":Comfort.assess(body)}

# Lowest skinned vertex of the named segments, restricted to the seat footprint
# for the hips. Excludes unreferenced rig helpers and joint markers.
func lowest(names: Array, footprint := AABB()) -> float:
	var y := INF
	var frame := body.global_transform
	for name in names:
		for i in skin.by_bone.get(body.find_bone(name),[]):
			var point := frame * skin.vertex(i)
			if footprint.has_surface() and (point.x < footprint.position.x or point.x > footprint.end.x or point.z < footprint.position.z or point.z > footprint.end.z): continue
			y = minf(y,point.y)
	return y

func leg(side: String, forward: Vector3, floor_y: float) -> void:
	var foot := "foot_" + side
	var hip := joint("thigh_" + side)
	var knee := joint("calf_" + side)
	var ankle := joint(foot)
	var target := hip + forward * hip.distance_to(knee) * 0.95
	target.y = floor_y + ankle.y - lowest([foot])
	body.poles[foot] = body.to_local(hip + forward * item.height)
	body.solve_limb(foot,body.to_local(target))
	var frame := body.frame_of(body.find_bone(foot)).basis.orthonormalized()
	body.rotate_world(foot,frame.inverse().get_rotation_quaternion())
	skin.refresh()

func arm(side: String, target: Vector3, top_y: float) -> float:
	var hand := "hand_" + side
	var prefix := "_" + side
	var digits := [hand]
	for finger in V.Hands.DIGITS:
		for i in range(1,4): digits.append(finger + "_0" + str(i) + prefix)
	var sign_x := 1.0 if side == "l" else -1.0
	body.poles[hand] = body.point("upperarm_" + side) + Vector3(sign_x * 1.8,-4,-1)
	target.y = top_y + 0.04
	for attempt in 6:
		body.solve_limb(hand,body.to_local(target))
		body.aim(hand,"middle_01_" + side, body.point(hand) + Vector3(-0.28 * sign_x,0,1))
		var axis := body.point(hand).direction_to(body.point("middle_01_" + side))
		body.rotate_world(hand,Quaternion(axis,Comfort.palm(body,side).signed_angle_to(Vector3.DOWN,axis)))
		Comfort.balance(body,side)
		skin.refresh()
		var gap := lowest(digits) - top_y
		if absf(gap) < 0.002: break
		target.y -= gap * 0.6
	return lowest(digits) - top_y

func seat(args: Dictionary) -> Dictionary:
	var nodes := Props.members(shot.rig)
	var chair := str(args.get("chair",""))
	var table := str(args.get("table",""))
	if not nodes.has(chair) or not nodes[chair].is_visible_in_tree(): return {"error":"Choose a visible chair id."}
	if not table.is_empty() and (table == chair or not nodes.has(table) or not nodes[table].is_visible_in_tree()):
		return {"error":"Choose a different visible table id."}
	if not args.get("pull",false) is bool: return {"error":"pull must be boolean."}
	var box := Props.box(nodes[chair])
	var point := V.xyz(args.at) if args.has("at") else box.get_center()
	var hit := Props.top(shot,chair,nodes[chair],point)
	if hit.is_empty() or hit.normal.y < 0.7: return {"error":"No level seat here. Specify at on the cushion."}
	var seat_point: Vector3 = hit.point
	var floor_y: float = args.get("floor_y",box.position.y)
	var height: float = item.height
	if seat_point.y - floor_y < height * 0.1 or seat_point.y - floor_y > height * 0.5:
		return {"error":"Check the seat and floor heights."}
	var yaw: float = args.get("yaw",item.yaw)
	var forward := Basis(Vector3.UP,deg_to_rad(yaw)).z
	var gap := 0.0
	var top_y := 0.0
	var delta := Vector3.ZERO
	if not table.is_empty():
		var desk := Props.box(nodes[table])
		var edge := seat_point.clamp(desk.position,desk.end)
		edge.y = seat_point.y
		if not args.has("yaw"):
			if edge.is_equal_approx(seat_point): return {"error":"Move the chair outside the table footprint or supply yaw."}
			forward = seat_point.direction_to(edge)
			yaw = rad_to_deg(atan2(forward.x,forward.z))
		gap = (edge - seat_point).dot(forward)
		var top := Props.top(shot,table,nodes[table],edge + forward * 0.08)
		if top.is_empty() or top.normal.y < 0.7 or top.point.y <= seat_point.y:
			return {"error":"No tabletop ahead. Check the seat, table and facing."}
		top_y = top.point.y
		if args.get("pull",false):
			delta = -forward * maxf(0.0,height * 0.155 - gap)
			seat_point += delta
			gap += delta.length()
			box.position += delta
	for other in shot.cast:
		if not is_same(other,item) and other.pose.get("chair","") == chair and other.position.distance_to(seat_point) < height * 0.5:
			return {"error":"This seat is already occupied."}
	var saved := body.snapshot()
	var before := pivot.transform
	var rest := body.transform
	body.restore({})
	body.basis = Basis.IDENTITY
	pivot.global_basis = Basis(Vector3.UP,deg_to_rad(yaw)).scaled(Vector3.ONE * (height / body.bounds.size.y))
	pivot.global_position += seat_point + Vector3.UP * height * 0.055 - (joint("thigh_l") + joint("thigh_r")) * 0.5
	var hips := ["pelvis","thigh_l","thigh_r"]
	for attempt in 4:
		body.restore({})
		skin.refresh()
		for side in ["l","r"]: leg(side,forward,floor_y)
		var y := lowest(hips,box)
		if not is_finite(y):
			body.restore(saved)
			pivot.transform = before
			body.transform = rest
			return {"error":"The hips miss the seat. Pick a point nearer the center."}
		pivot.global_position.y += seat_point.y - y
		if absf(seat_point.y-y) < 0.001: break
	var right := Vector3.UP.cross(forward)
	var contacts := {"seat":lowest(hips,box)-seat_point.y}
	var warnings := []
	var knees := {}
	for side in ["l","r"]:
		var sign_x := 1.0 if side == "l" else -1.0
		var target := seat_point + right * sign_x * height * 0.106
		target += forward * (gap + 0.035 if table else height * 0.16)
		var support := top_y if table else seat_point.y + height * 0.115
		var hand_gap := arm(side,target,support)
		if table:
			contacts["hand_"+side] = hand_gap
			if (joint("hand_"+side) - target).slide(Vector3.UP).length() > 0.04: warnings.append("Check reach of hand_" + side)
			# Check the underside above the knee, including any apron on the same mesh.
			var knee := joint("calf_"+side)
			var ray: Array[Vector3] = [knee,Vector3.UP]
			var contact := shot.surface_hit(ray,[Props.part(table,nodes[table])],height)
			if not contact.is_empty():
				var high := knee.y
				for segment in ["calf_"+side,"thigh_"+side]:
					for vertex in skin.by_bone.get(body.find_bone(segment),[]):
						var p := body.to_global(skin.vertex(vertex))
						if (p-knee).slide(Vector3.UP).length() < height * 0.05: high = maxf(high,p.y)
				knees[side] = contact.point.y - high
				if knees[side] < 0.01: warnings.append("Check knee clearance on " + side)
		contacts["foot_"+side] = lowest(["foot_"+side]) - floor_y
	for key in contacts:
		if absf(contacts[key]) > 0.012: warnings.append("Check vertical clearance at " + key)
	if not delta.is_zero_approx(): shot.props.move_parts(shot.props.parts_for(chair,nodes),delta)
	item.yaw = yaw
	shot.store_pose(pivot.get_index())
	item.pose.chair = chair
	return {"seat":V.triplet(seat_point),"floor_y":floor_y,"chair_delta":V.triplet(delta),
		"table_y":top_y if table else null,"vertical_gaps_m":contacts,"knee_clearance_m":knees,
		"warnings":warnings,"comfort":Comfort.assess(body)}
