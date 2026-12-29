@tool
extends RefCounted
## Reversible instance overrides shared by the runtime and the CG editor.
var active := ""
var changes := {}
var stamp := []

static func members(rig: Node3D) -> Dictionary:
	var out := {}
	for part: MeshInstance3D in rig.find_children("*","MeshInstance3D",true,false):
		if not part.mesh or part.get_viewport() != rig.get_viewport(): continue
		if part.mesh is QuadMesh and part.extra_cull_margin > 0: continue
		if is_zero_approx(part.global_basis.determinant()): continue
		out[str(rig.get_path_to(part))] = part
	return out

static func box(node: MeshInstance3D) -> AABB:
	return node.global_transform * node.mesh.get_aabb()

func apply(node: MeshInstance3D, state: Dictionary) -> void:
	if not node.has_meta("scene_original"):
		node.set_meta("scene_original",[node.global_transform,node.visible,node.material_override])
	if state.has("placement"):
		node.global_transform = state.placement
		# Only world-fixed projections need a UV fallback. Local detail and
		# its shadow receiver move with the mesh.
		var paint := node.material_override as ShaderMaterial
		if paint and not paint.get_meta("mesh_local_paint", false) and paint.get_shader_parameter("atlas") != null:
			node.get_meta("scene_original")[2] = paint
			node.material_override = null
	if state.has("visible"): node.visible = state.visible

func sync(rig, force := false) -> void:
	if changes.is_empty() or not rig: return
	var current := [rig.get_instance_id(),rig.loaded.hash(),rig.view_id,rig.revision]
	if not force and stamp == current: return
	stamp = current
	var nodes := members(rig)
	for id in changes:
		var state: Dictionary = changes[id]
		if not nodes.has(id) and (state.has("source") or state.has("shape")):
			var mesh: Mesh
			if state.has("shape"): mesh = primitive(state)
			elif nodes.has(state.source): mesh = nodes[state.source].mesh
			if not mesh or not String(id).is_valid_ascii_identifier() or rig.has_node(NodePath(id)): continue
			var copy := MeshInstance3D.new()
			copy.mesh = mesh
			copy.name = id
			copy.set_meta("scene_copy",true)
			rig.add_child(copy)
			nodes[id] = copy
		if nodes.has(id): apply(nodes[id], state)

func reset(id: String, node: MeshInstance3D) -> void:
	changes.erase(id)
	if not node: return
	if node.has_meta("scene_copy"):
		node.free()
	elif node.has_meta("scene_original"):
		var original: Array = node.get_meta("scene_original")
		node.global_transform = original[0]
		node.visible = original[1]
		if node.material_override == null: node.material_override = original[2]
		node.remove_meta("scene_original")

static func primitive(args: Dictionary) -> Mesh:
	var size: Vector3 = args.size
	if size[size.min_axis_index()] < 0.001 or size.length() > 100: return null
	var tint := str(args.get("tint","adadad"))
	if not Color.html_is_valid(tint): return null
	var mesh: PrimitiveMesh
	match args.get("shape"):
		"box":
			var block := BoxMesh.new()
			block.size = size
			mesh = block
		"cylinder":
			if not is_equal_approx(size.x,size.z): return null
			var cylinder := CylinderMesh.new()
			cylinder.height = size.y
			cylinder.top_radius = size.x * 0.5
			cylinder.bottom_radius = cylinder.top_radius
			mesh = cylinder
		"sphere":
			if not is_equal_approx(size.x,size.z): return null
			var sphere := SphereMesh.new()
			sphere.radius = size.x * 0.5
			sphere.height = size.y
			mesh = sphere
		_: return null
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(tint)
	mesh.material = material
	return mesh

func clear(rig) -> void:
	var nodes := members(rig)
	for key in changes.keys(): reset(key,nodes.get(key))
	stamp.clear()

func select(rig, id: String, layouts: Dictionary) -> void:
	if active != id:
		if not changes.is_empty(): clear(rig)
		active = id
		if not id.is_empty(): changes = JSON.to_native(layouts[id])
	sync(rig)
