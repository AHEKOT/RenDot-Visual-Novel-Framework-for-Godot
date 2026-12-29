@tool
extends RefCounted
## Import the data portion of a Kirie hybrid export. Viewer code never runs.
const Model = preload("res://addons/rendot/extensions/vnccs_flow/model.gd")
const Importer = preload("res://addons/rendot/extensions/vnccs_flow/editor/importer.gd")
const LIMIT := 192 * 1024 * 1024
const WIDTH := 2048
var error := ""

func _fail(reason: String) -> Model:
	error = reason
	return null

func _payload(root: String) -> Dictionary:
	var folder := root.path_join("model/export")
	var source := ""
	for file in DirAccess.get_files_at(folder):
		if file.ends_with(".payload"): source = folder.path_join(file)
	if source.is_empty():
		for file in DirAccess.get_files_at(root):
			if file.ends_with("-interactive.html"): source = root.path_join(file)
	if source.is_empty(): return {}
	var file := FileAccess.open(source, FileAccess.READ)
	if not file or file.get_length() > LIMIT: return {}
	var raw := file.get_as_text()
	if source.ends_with(".html"):
		var marker := "const data={\"rig\":"
		var start := raw.find(marker)
		if start < 0: return {}
		start += "const data=".length()
		var end := raw.find("\n", start)
		if end < 0: return {}
		raw = raw.substr(start, end - start)
	var json := JSON.new()
	if json.parse(raw) != OK or not json.data is Dictionary: return {}
	return json.data

func read(root: String) -> Model:
	var folder := root.path_join("model")
	var heads := Array(DirAccess.get_directories_at(folder)).filter(func(name): return name.ends_with(".mochi"))
	if heads.size() != 1: return _fail("Expected a Kirie run with a single editable head in model/.")
	var payload := _payload(root)
	if not payload.has_all(["rig", "body", "base", "hand", "idle"]) or not payload.rig is Dictionary:
		return _fail("Missing Kirie hybrid payload in model/export or the standalone viewer.")
	var rig: Dictionary = payload.rig
	if not rig.has_all(["bones", "action", "points", "indices"]) or not rig.bones is Array or rig.bones.size() > 64 or not rig.action is Dictionary:
		return _fail("Invalid Kirie body rig.")
	var importer := Importer.new()
	var model := importer.read(folder.path_join(heads[0]))
	if not model: return _fail(importer.error)
	var body := {"bones": [], "ids": {}, "parts": [], "textures": {}, "idle": [], "layers": {}}
	model.body = body
	# Kirie frames the full figure in 1995 world units at 3.2 head pixels per unit.
	model.canvas *= 1995.0 * 3.2 / model.canvas.y
	body.layers = importer.drawable_ids
	if body.layers.has("HeadMorph") and not model.parameters.has_all(["ParamAngleX", "ParamAngleY"]):
		return _fail("HeadMorph requires ParamAngleX and ParamAngleY.")
	for b in rig.bones:
		if not b is Dictionary or not b.has_all(["id","parent","head","tail"]) or not b.id is String or body.ids.has(b.id) or not _integer(b.parent, -1, body.bones.size() - 1) or not _vector(b.head, 3) or not _vector(b.tail, 3):
			return _fail("Invalid bone or parent in Kirie body.")
		var frames := PackedVector3Array()
		var keys = rig.action.get(b.id, [])
		if not keys is Array or keys.size() not in [0, 240]: return _fail("Expected an eight-second Kirie action.")
		for key in keys:
			if not _vector(key, 9): return _fail("Invalid bone rotation.")
			for col in 3: frames.append(Vector3(key[col], key[col + 3], key[col + 6]))
		body.ids[b.id] = body.bones.size()
		body.bones.append({"id": b.id, "parent": int(b.parent), "head": Vector3(b.head[0], b.head[1], b.head[2]),
			"tail": Vector3(b.tail[0], b.tail[1], b.tail[2]), "frames": frames})
	if not body.ids.has_all(["HeadPin", "Chest", "Spine"]): return _fail("The body needs Spine, Chest and HeadPin.")
	if not payload.idle is Array or payload.idle.size() < 240: return _fail("Missing Kirie Idle samples.")
	for frame in payload.idle.slice(0, 240):
		if not frame is Dictionary: return _fail("Invalid head animation sample.")
		var values := {}
		for key in frame:
			if not _number(frame[key]): return _fail("Invalid head parameter.")
			if model.parameters.has(key): values[key] = float(frame[key])
		if not body.idle.is_empty() and (values.size() != body.idle[0].size() or not values.has_all(body.idle[0].keys())):
			return _fail("Inconsistent Kirie head channels.")
		body.idle.append(values)
	if not _integer(rig.points, 3, 1000000) or not _integer(rig.indices, 3, 6000000): return _fail("Invalid body dimensions.")
	var surface := {"name": "Skin", "count": int(rig.points), "indices": int(rig.indices), "offset": 0}
	if not _geometry(body, payload.body, [surface], false): return _fail("Invalid Kirie skin geometry or weights.")
	var maps := {"base": payload.base, "hand": payload.hand}
	if payload.has("garments") or payload.has("patches"):
		if not payload.get("patches") is Array or payload.patches.is_empty() or not payload.get("colors") is Dictionary or not payload.colors.has("turnaround"):
			return _fail("Missing garment charts or profile texture.")
		if not body.ids.has_all(["Forearm.L", "Forearm.R", "Foot.L", "Foot.R", "Thigh.L", "Thigh.R", "Shin.L", "Shin.R", "UpperArm.L", "UpperArm.R"]):
			return _fail("Missing fabric attachment bones.")
		for patch in payload.patches:
			if not patch is Dictionary or not patch.has_all(["name","chart","dark"]) or not patch.name is String or not payload.colors.has(patch.chart) or not _number(patch.dark):
				return _fail("Unknown garment chart or invalid material.")
		if not _geometry(body, payload.get("garments"), payload.patches, true): return _fail("Invalid Kirie garment geometry or weights.")
		maps.merge(payload.colors)
	for id in maps:
		if not maps[id] is String: return _fail("Invalid body texture.")
		var data := Marshalls.base64_to_raw(maps[id])
		var img := Image.new()
		if data.is_empty() or img.load_png_from_buffer(data) != OK: return _fail("Missing PNG chart " + str(id))
		body.textures[id] = data
	var controls := {"yaw": [-28,28], "lean": [-16,16], "bend": [-18,24]}
	for side in [".L", ".R"]:
		var joints := {"UpperArm": [-8,65], "Forearm": [0,100], "Hand": [-28,28], "Thigh": [-16,53], "Shin": [0,83]}
		for bone in joints:
			if body.ids.has(bone + side): controls[bone + side] = joints[bone]
	for id in controls:
		model.parameters[id] = {"min": controls[id][0], "max": controls[id][1], "default": 0.0}
	return model

static func _number(x) -> bool:
	return (x is int or x is float) and is_finite(x)

static func _integer(x, lo: int, hi: int) -> bool:
	return _number(x) and x == int(x) and x >= lo and x <= hi

static func _vector(v, count: int) -> bool:
	return v is Array and v.size() == count and v.all(_number)

## Preserve full-precision UVs, normals, four influences and all four fabric
## modes. Vertex IDs index a float texture, avoiding packed normal/UV formats.
func _geometry(body: Dictionary, source, patches: Array, cloth: bool) -> bool:
	if not source is String: return false
	var total := 0
	var count := 0
	for p in patches:
		if not p.has_all(["count","indices","offset"]) or not _integer(p.count,3,1000000) or not _integer(p.indices,3,6000000) or int(p.indices) % 3 != 0 or p.offset != count: return false
		total += int(p.count)
		count += int(p.indices)
	if total > 1000000 or count > 6000000: return false
	var bytes := Marshalls.base64_to_raw(source)
	var stride := 32 if cloth else 21
	if bytes.size() != (total * stride + count) * 4: return false
	var indices := bytes.slice(total * stride * 4).to_int32_array()
	bytes.resize(total * stride * 4)
	var data := bytes.to_float32_array()
	var packed := PackedFloat32Array()
	var texels := 8 if cloth else 6
	var rows := ceili(float(total * texels) / WIDTH)
	packed.resize(rows * WIDTH * 4)
	var cursor := 0
	for p in patches:
		var vertices := PackedVector3Array()
		vertices.resize(int(p.count))
		for i in vertices.size():
			var src := (cursor + i) * stride
			var dst := (cursor + i) * texels * 4
			var first := src + (8 if cloth else 13)
			var weight := 0.0
			for k in 4:
				var joint := data[first + k]
				var w := data[first + k + 4]
				if joint < 0 or joint >= body.bones.size() or joint != int(joint) or w < 0: return false
				weight += w
			if absf(weight - 1.0) > 0.002: return false
			for j in stride:
				if not is_finite(data[src + j]): return false
				packed[dst + j] = data[src + j]
			vertices[i] = Vector3(data[src], data[src + 2], -data[src + 1])
		var local := indices.slice(int(p.offset), int(p.offset + p.indices))
		for i in local.size():
			if local[i] < cursor or local[i] >= cursor + vertices.size(): return false
			local[i] -= cursor
		# Godot uses clockwise front faces.
		for i in range(0, local.size(), 3):
			var old := local[i]
			local[i] = local[i + 1]
			local[i + 1] = old
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_INDEX] = local
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		body.parts.append({"mesh": mesh, "name": p.name, "start": cursor, "chart": p.get("chart","base"), "dark": p.get("dark",0.0)})
		cursor += vertices.size()
	body["fabric_data" if cloth else "skin_data"] = Image.create_from_data(WIDTH, rows, false, Image.FORMAT_RGBAF, packed.to_byte_array())
	return true
