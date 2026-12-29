@tool
extends RefCounted
## Project the skinned cast through the same shifted lens used for capture.
const Pose = preload("scene_pose.gd")
const Shot = Pose.Shot
const V = Pose.V
const LANDMARKS := ["head","spine_03","pelvis","hand_l","hand_r","calf_l","calf_r","foot_l","foot_r"]
const FRAME := Rect2(0,0,1,1)

static func xy(point: Vector2) -> Array:
	return [snappedf(point.x,0.0001),snappedf(point.y,0.0001)]

static func pick(shot: Shot, uv: Vector2) -> Dictionary:
	return {"hit":shot.pick_visible(uv),"uv":xy(uv)}

static func composition(shot: Shot) -> Dictionary:
	var parts := shot.geometry()
	var camera := shot.draft
	var eye := camera.get_camera_transform().affine_inverse()
	var projection := shot.Stage.lens(camera)
	var actors := []
	var bounds := {}
	var overlaps := []
	var silhouettes := {}
	var poses := []
	for i in shot.cast.size():
		var pose := Pose.new(shot,i)
		poses.append(pose)
		pose.skin.bake()
		if shot.cast.size() < 2: continue
		var points := pose.body.global_transform * pose.skin.points
		var triangles := PackedVector3Array()
		triangles.resize(pose.skin.indices.size())
		for j in triangles.size(): triangles[j] = points[pose.skin.indices[j]]
		var mesh := TriangleMesh.new()
		if mesh.create_from_faces(triangles): silhouettes[pose.item.color] = mesh
	for pose: Pose in poses:
		var frame := eye * pose.body.global_transform
		var low := Vector2(INF,INF)
		var high := -low
		var clipped := false
		for k in pose.skin.points.size():
			if pose.skin.drivers[k] < 0: continue
			var point := frame * pose.skin.points[k]
			if -point.z <= camera.near or -point.z >= camera.far:
				clipped = true
				continue
			var clip := projection * Vector4(point.x,point.y,point.z,1)
			var uv := Vector2(0.5,0.5) + Vector2(clip.x,-clip.y) / (2 * clip.w)
			low = low.min(uv)
			high = high.max(uv)
		var row := {"tag":pose.item.tag,"color":pose.item.color,"in_frame":false,"landmarks":{}}
		if low.is_finite():
			var rect := Rect2(low,high-low)
			row.bounds_uv = [xy(low),xy(high)]
			row.in_frame = rect.intersects(FRAME)
			row.cropped = clipped or not FRAME.encloses(rect)
			var box := rect.intersection(FRAME)
			for other in bounds:
				var overlap := box.intersection(bounds[other])
				if overlap.has_area(): overlaps.append({"colors":[other,row.color],"frame_area":overlap.get_area()})
			bounds[row.color] = box
		for name in LANDMARKS:
			var point := pose.joint(name)
			var depth := -(eye * point).z
			var mark := {"world":V.triplet(point),"visible":false}
			if depth > camera.near and depth < camera.far:
				var uv := shot.project(point)
				mark.uv = xy(uv)
				if FRAME.has_point(uv):
					var ray := shot.ray(uv)
					var obstruction := shot.surface_hit(ray,parts,ray[0].distance_to(point))
					for color in silhouettes:
						if color == row.color: continue
						var hit: Dictionary = silhouettes[color].intersect_segment(ray[0],obstruction.get("point",point))
						if not hit.is_empty(): obstruction = {"point":hit.position,"id":color}
					if obstruction.is_empty(): mark.visible = true
					else: mark.blocked_by = obstruction.id
			row.landmarks[name] = mark
		actors.append(row)
	return {"actors":actors,"projected_box_overlaps":overlaps}

static func measure(pose: Pose, args: Dictionary) -> Dictionary:
	var id := str(args.get("object",""))
	var nodes := pose.Props.members(pose.shot.rig)
	var anchor = args.get("point")
	if not nodes.has(id) or not pose.skin.valid(anchor) or anchor.has("cm"):
		return {"error":"Specify an attached body point and an exact loaded object."}
	var node: MeshInstance3D = nodes[id]
	var point := pose.body.to_global(pose.skin.at(anchor))
	var best := INF
	var closest := Vector3.ZERO
	var faces := node.global_transform * node.mesh.get_faces()
	for i in range(0,faces.size(),3):
		var a := faces[i]
		var b := faces[i+1]
		var c := faces[i+2]
		var normal := (b-a).cross(c-a).normalized()
		if normal.is_zero_approx(): continue
		var p := point - normal * normal.dot(point-a)
		var weights := Geometry3D.get_triangle_barycentric_coords(p,a,b,c)
		if not weights.is_finite() or weights.is_zero_approx() or weights[weights.min_axis_index()] < 0:
			p = Geometry3D.get_closest_point_to_segment(point,a,b)
			for edge in [Geometry3D.get_closest_point_to_segment(point,b,c),Geometry3D.get_closest_point_to_segment(point,c,a)]:
				if point.distance_squared_to(edge) < point.distance_squared_to(p): p = edge
		var distance := point.distance_squared_to(p)
		if distance < best:
			best = distance
			closest = p
	if not is_finite(best): return {"error":"The object has no surface."}
	return {"world":V.triplet(point),"object":id,"nearest":V.triplet(closest),
		"delta":V.triplet(closest-point),"distance_m":sqrt(best)}
