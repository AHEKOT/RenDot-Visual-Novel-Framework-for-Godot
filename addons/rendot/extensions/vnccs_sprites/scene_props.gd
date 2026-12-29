@tool
extends "../../presentation/world_layout.gd"
## Overrides belong to one Scenes draft. No PackedScene or shared material is edited.
const V = preload("pose_studio/pose_surface.gd")
const Art = preload("mcp_art.gd")

func apply(node: MeshInstance3D, state: Dictionary) -> void:
	super(node,state)
	# Keep draft prop colors readable even in rooms lit only from above.
	if not state.has("shape") or not node.has_meta("scene_copy") or node.get_surface_override_material(0): return
	var material := ShaderMaterial.new()
	material.shader = preload("scene_figure.gdshader")
	material.set_shader_parameter("tint",Color(state.tint))
	node.set_surface_override_material(0,material)

func describe(id: String, node: MeshInstance3D) -> Dictionary:
	var bounds := box(node)
	return {"id":id,"group":group_name(id),"visible":node.is_visible_in_tree(),"added":node.has_meta("scene_copy"),
		"center":V.triplet(bounds.get_center()),"size":V.triplet(bounds.size),
		"min":V.triplet(bounds.position),"max":V.triplet(bounds.end)}

static func part(id: String, node: MeshInstance3D) -> Dictionary:
	return {"id":id,"mesh":node.mesh,"box":box(node),"transform":node.global_transform,
		"inverse":node.global_transform.affine_inverse()}

static func top(shot, id: String, node: MeshInstance3D, point: Vector3) -> Dictionary:
	var bounds := box(node)
	point.y = bounds.end.y + 0.05
	var line: Array[Vector3] = [point,Vector3.DOWN]
	return shot.surface_hit(line, [part(id,node)], bounds.size.y + 0.1)

func group_name(id: String) -> String:
	return changes.get(id,{}).get("group","")

func parts_for(id: String, nodes: Dictionary) -> Dictionary:
	var group := group_name(id)
	if group.is_empty(): return {id:nodes[id]}
	var parts := {}
	for key in nodes:
		if group_name(key) == group: parts[key] = nodes[key]
	parts.sort()
	return parts

static func placements(parts: Dictionary) -> Dictionary:
	var result := {}
	for key in parts: result[key] = parts[key].global_transform
	return result

# Measure in one stable local frame so a rotated fork keeps the same pivot
# when it is selected again by a different tine.
static func center_of(parts: Dictionary) -> Vector3:
	var primary: MeshInstance3D = parts.values()[0]
	if parts.size() == 1: return box(primary).get_center()
	var frame := primary.global_transform.orthonormalized()
	var inverse := frame.affine_inverse()
	var bounds := (inverse * primary.global_transform) * primary.mesh.get_aabb()
	for part: MeshInstance3D in parts.values():
		bounds = bounds.merge((inverse * part.global_transform) * part.mesh.get_aabb())
	return frame * bounds.get_center()

func transform_parts(parts: Dictionary, initial: Dictionary, change: Transform3D) -> void:
	for key in parts:
		var state: Dictionary = changes.get_or_add(key,{})
		state.placement = change * initial[key]
		apply(parts[key],state)

func move_parts(parts: Dictionary, delta: Vector3, yaw := 0.0) -> void:
	var center := center_of(parts)
	var rotation := Basis(Vector3.UP,deg_to_rad(yaw))
	transform_parts(parts,placements(parts),Transform3D(rotation,center + delta - rotation * center))

func restore_changes(rig: Node3D, data: Dictionary) -> void:
	var nodes := members(rig)
	for id in changes.keys():
		if not data.has(id):
			reset(id,nodes.get(id))
		elif changes[id] != data[id] and nodes.has(id):
			if not nodes[id].has_meta("scene_copy"): reset(id,nodes[id])
			elif not data[id].has("visible"): nodes[id].visible = true
	changes.merge(data.duplicate(true),true)
	sync(rig,true)

func route(shot, args: Dictionary) -> Dictionary:
	var nodes := members(shot.rig)
	var id := str(args.get("id",""))
	var action := str(args.action)
	if action == "list":
		var rows := []
		var query := str(args.get("query",""))
		for key: String in nodes:
			if query.is_empty() or key.findn(query) >= 0: rows.append(describe(key,nodes[key]))
		return Art.page(rows,int(args.get("offset",0)),25)
	if action == "reset_all":
		clear(shot.rig)
		return {"restored":true}
	if action == "group":
		var group := str(args.get("name","")).strip_edges()
		var ids = args.get("ids",[])
		if group.is_empty() or not ids is Array or ids.size() < 2 or not ids.all(func(key): return key is String and nodes.has(key)):
			return {"error":"Provide a group name and at least two loaded object ids."}
		var unique := {}
		for key in ids: unique[key] = true
		if unique.size() != ids.size(): return {"error":"Choose distinct object ids."}
		for key in ids: changes.get_or_add(key,{}).group = group
		return {"group":group,"ids":ids}
	var node := nodes.get(id) as MeshInstance3D
	if not node and action != "add": return {"error":"Choose an exact loaded object id from list."}
	var yaw = args.get("yaw_delta",0)
	if not V.number(yaw) or absf(yaw) > 360: return {"error":"Invalid yaw delta."}
	match action:
		"inspect":
			var result := describe(id,node)
			var at := box(node).get_center()
			if args.has("at"): at = V.xyz(args.at)
			var hit := top(shot,id,node,at)
			if not hit.is_empty():
				result.surface = V.triplet(hit.point)
				result.normal = V.triplet(hit.normal)
			return result
		"add","duplicate":
			var name := str(args.get("name",""))
			if not name.is_valid_ascii_identifier() or shot.rig.has_node(NodePath(name)) or changes.has(name) or not args.has("center"):
				return {"error":"Use a new identifier for name and supply center."}
			var state := {}
			if action == "add":
				if not V.vector(args.get("size")): return {"error":"Specify XYZ size."}
				state = {"shape":args.get("shape",""),"size":V.xyz(args.size),"tint":str(args.get("tint","adadad"))}
			else:
				var original: Dictionary = changes.get(id,{})
				if original.has("shape"):
					state = {"shape":original.shape,"size":original.size,"tint":original.tint}
				else: state.source = original.get("source",id)
			var mesh := primitive(state) if state.has("shape") else node.mesh
			if not mesh: return {"error":"Specify shape, positive XYZ size (equal X/Z for round shapes) and an HTML tint."}
			var placement := Transform3D.IDENTITY if action == "add" else node.global_transform
			placement.origin += V.xyz(args.center) - placement * mesh.get_aabb().get_center()
			state.placement = placement
			changes[name] = state
			sync(shot.rig,true)
			id = name
			node = members(shot.rig)[name]
			if yaw: move_parts({id:node},Vector3.ZERO,yaw)
		"move":
			if args.has("center") and args.has("delta"): return {"error":"Use center or delta."}
			var parts := parts_for(id,nodes)
			var delta := V.xyz(args.center) - center_of(parts) if args.has("center") else V.xyz(args.get("delta",[0,0,0]))
			move_parts(parts,delta,yaw)
		"hide","show","remove","reset":
			if action == "reset" or (action == "remove" and node.has_meta("scene_copy")):
				reset(id,node)
				return {"restored":id} if is_instance_valid(node) else {"removed":id}
			var state: Dictionary = changes.get_or_add(id,{})
			state.visible = action == "show"
			apply(node,state)
		_: return {"error":"Unknown scene object action."}
	return describe(id,node)
