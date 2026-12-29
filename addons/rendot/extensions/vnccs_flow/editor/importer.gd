@tool
extends RefCounted
## Read the editable Kirie rig. No source paths, executable commands or viewer
## libraries are needed by the game.
const Model = preload("res://addons/rendot/extensions/vnccs_flow/model.gd")

const BORDER := Model.BORDER

var folder: String
var error := ""
var model := Model.new()
var ids := {}
var layers := {}
var meshes := {}
var drawable_ids := {}

func _read(relative: String) -> Dictionary:
	var file := FileAccess.open(folder.path_join(relative), FileAccess.READ)
	if file and file.get_length() <= 128 * 1024 * 1024:
		var json := JSON.new()
		if json.parse(file.get_as_text()) == OK and json.data is Dictionary: return json.data
	if error.is_empty(): error = "Cannot read Mochi file " + relative
	return {}

func _items(directory: String) -> Array:
	var result := []
	var dir := DirAccess.open(folder.path_join(directory))
	if dir:
		for file in dir.get_files():
			if file.get_extension() == "json": result.append(_read(directory.path_join(file)))
	return result

func read(path: String) -> Model:
	folder = path.trim_suffix("/")
	var problem := _load_model()
	if not problem.is_empty(): error = problem
	return model if error.is_empty() else null

func _load_model() -> String:
	if not folder.is_absolute_path() or not folder.ends_with(".mochi") or not DirAccess.dir_exists_absolute(folder): return "Select an existing .mochi project directory."
	var header := _read("mochi-project.json")
	if header.get("format") != "mochi-maker-project": return "Expected a Mochi Maker project."
	var canvas: Dictionary = header.get("project", {}).get("canvas", {})
	model.canvas = Vector2(canvas.get("width", 0), canvas.get("height", 0))
	if model.canvas.x <= 0 or model.canvas.y <= 0: return "Invalid model canvas."
	for p in _read("parameters.json").get("parameters", []):
		var id: String = p.get("exportId", "")
		if id.is_empty() or model.parameters.has(id) or not p.has_all(["uid", "min", "max", "default"]) or p.min > p.default or p.default > p.max: return "Invalid model parameter " + id
		ids[p.uid] = id
		model.parameters[id] = {"min": p.min, "max": p.max, "default": p.default}
	for layer in _read("layers.json").get("layers", []):
		if layer.has_all(["uid", "asset", "width", "height"]): layers[layer.uid] = layer
	var pending := _items("deformers") + _items("meshes")
	if not error.is_empty(): return error
	var resolved := {null: true}
	while not pending.is_empty():
		var count := pending.size()
		for item in pending.duplicate():
			var parent = item.get("parent", item.get("deformer"))
			if not resolved.has(parent): continue
			if not item.has_all(["uid", "kind", "rig"]) or resolved.has(item.uid): return "Invalid or duplicate shape."
			var shape := _shape(item, parent)
			if not error.is_empty(): return error
			resolved[item.uid] = true
			model.shapes.append(shape)
			pending.erase(item)
		if pending.size() == count: return "Missing or circular deformer reference."
	if meshes.is_empty(): return "The rig has no meshes."
	for mesh in meshes.values():
		if not meshes.has_all(mesh.masks): return "Missing mask on " + mesh.id
	for seam in _read("glues.json").get("glues", []):
		if not seam.has_all(["meshA", "meshB", "rig", "pairs"]) or not meshes.has_all([seam.meshA, seam.meshB]): return "Missing seam mesh."
		var data := _rig(seam, 0)
		if not error.is_empty(): return error
		data.a = seam.meshA
		data.b = seam.meshB
		data.pairs = PackedVector4Array()
		for pair in seam.pairs:
			if pair.size() != 4 or pair[0] < 0 or pair[0] >= meshes[data.a].uv.size() or pair[2] < 0 or pair[2] >= meshes[data.b].uv.size(): return "Invalid seam indices."
			data.pairs.append(Vector4(pair[0], pair[1], pair[2], pair[3]))
		model.seams.append(data)
	for expression in _items("expressions"):
		if not expression.has_all(["name", "entries"]) or not str(expression.name).is_valid_identifier(): return "Expression names must be appearance identifiers."
		for entry in expression.entries:
			if not entry.has_all(["parameter", "blend", "value"]) or not ids.has(entry.parameter) or entry.blend not in ["Add", "Multiply", "Overwrite"]: return "Invalid expression " + expression.name
			entry.parameter = ids[entry.parameter]
		model.expressions[expression.name] = expression.entries
	for motion in _items("motions"):
		if not motion.has_all(["name", "duration", "loop", "curves"]) or motion.duration <= 0: return "Invalid motion."
		var tracks := {}
		for curve in motion.curves:
			if curve.get("target") != "parameter" or not ids.has(curve.get("object")): return "Expected parameter motion tracks."
			var points := PackedFloat32Array(curve.get("segments", []))
			if points.size() < 2: return "Empty motion curve."
			var i := 2
			while i < points.size():
				if points[i] not in [0.0, 1.0, 2.0, 3.0]: return "Unsupported motion segment."
				i += 7 if points[i] == 1 else 3
				if i > points.size(): return "Incomplete motion segment."
			tracks[ids[curve.object]] = points
		var name: String = motion.get("group", "")
		if name.is_empty() or model.motions.has(name): name = motion.name
		if model.motions.has(name): return "Duplicate motion " + name
		model.motions[name] = {"duration": motion.duration, "loop": motion.loop, "tracks": tracks}
	for setting in _read("physics.json").get("settings", []):
		if not setting.has_all(["uid", "inputs", "outputs", "particles", "normalization"]) or setting.particles.is_empty(): return "Invalid physics chain."
		for kind in ["position", "angle"]:
			if not setting.normalization.get(kind, {}).has_all(["min", "max", "default"]): return "Missing physics range."
		for part in setting.particles:
			if not part.has_all(["x", "y", "mobility", "delay", "acceleration", "radius"]): return "Incomplete physics particle."
		for channel in setting.inputs + setting.outputs:
			if not channel.has_all(["parameter", "type", "weight", "reflect"]) or not ids.has(channel.parameter): return "Unknown physics parameter."
			channel.parameter = ids[channel.parameter]
		for output in setting.outputs:
			if not output.has_all(["particle", "scale"]) or output.particle < 1 or output.particle >= setting.particles.size(): return "Invalid physics particle."
		model.physics.append(setting)
	return error

func _shape(item: Dictionary, parent) -> Dictionary:
	var size := 0
	var data := {"id": item.uid, "parent": parent, "kind": item.kind}
	match item.kind:
		"rotation": data.base_angle = item.get("baseAngle", 0)
		"warp":
			if item.get("cellMode") != "bilinear" or item.get("cols", 0) <= 0 or item.get("rows", 0) <= 0:
				error = "Expected a bilinear warp grid."
				return {}
			data.cols = int(item.cols)
			data.rows = int(item.rows)
			size = (data.cols + 1) * (data.rows + 1)
		"artMesh":
			if not layers.has(item.get("layer")) or not item.has_all(["uv", "triangles"]) or item.uv.is_empty() or item.triangles.is_empty():
				error = "Missing mesh texture or geometry."
				return {}
			var layer: Dictionary = layers[item.layer]
			data.layer = item.layer
			drawable_ids[item.get("exportId", item.uid)] = item.uid
			if item.get("legacyBlend", "normal") not in ["normal", "multiplicative"]:
				error = "Unsupported blend mode on " + item.uid
				return {}
			data.multiply = item.get("legacyBlend") == "multiplicative"
			var clip: Dictionary = item.clip if item.get("clip") != null else {}
			data.masks = clip.get("masks", [])
			data.invert = clip.get("invert", false)
			if not model.images.has(item.layer):
				var hash_id := str(layer.asset)
				if hash_id.length() != 64 or not hash_id.is_valid_hex_number():
					error = "Invalid texture asset ID."
					return {}
				var png := FileAccess.get_file_as_bytes(folder.path_join("assets/sha256-" + hash_id + ".png"))
				var image := Image.new()
				if png.is_empty() or image.load_png_from_buffer(png) != OK or image.get_size() != Vector2i(layer.width, layer.height):
					error = "Missing or invalid layer texture " + str(layer.uid)
					return {}
				# Kirie meshes can extend beyond a tightly cropped layer. Keep
				# the outer texels transparent at the sprite's mip levels.
				image.convert(Image.FORMAT_RGBA8)
				var padded := Image.create_empty(layer.width + BORDER * 2, layer.height + BORDER * 2, false, Image.FORMAT_RGBA8)
				padded.blit_rect(image, Rect2i(Vector2i.ZERO, image.get_size()), Vector2i.ONE * BORDER)
				padded.fix_alpha_edges()
				model.images[item.layer] = padded.save_png_to_buffer()
			size = item.uv.size()
			data.uv = _points(item.uv, Vector2(layer.width, layer.height) + Vector2.ONE * BORDER * 2, Vector2.ONE * BORDER)
			var indices := PackedInt32Array()
			for triangle in item.triangles:
				if not triangle is Array or triangle.size() != 3 or triangle.min() < 0 or triangle.max() >= size:
					error = "Invalid triangle in " + item.uid
					return {}
				indices.append_array(PackedInt32Array(triangle))
			data.indices = indices
			meshes[item.uid] = data
		_:
			error = "Unsupported shape " + str(item.kind)
			return {}
	data.merge(_rig(item, size))
	return data

func _rig(item: Dictionary, size: int) -> Dictionary:
	var axes := []
	var stride := 1
	for axis in item.rig.get("bindings", []):
		var keys := PackedFloat32Array(axis.get("keys", []))
		if not ids.has(axis.get("parameter")) or keys.is_empty():
			error = "Invalid rig binding."
			return {}
		for j in range(1, keys.size()):
			if keys[j] <= keys[j - 1]:
				error = "Rig keys must be increasing."
				return {}
		axes.append({"id": ids[axis.parameter], "values": keys, "stride": stride})
		stride *= keys.size()
	if item.rig.get("keyforms", []).size() != stride or not item.get("blendShapes", []).is_empty():
		error = "Expected a complete grid of ordinary keyforms."
		return {}
	var forms := []
	for key in item.rig.keyforms:
		var form := {"opacity": key.get("opacity", 1.0), "order": key.get("drawOrder", 0.0)}
		if size:
			var array: Array = key.get("positions", key.get("grid", []))
			if array.size() != size:
				error = "Keyform vertex count does not match the rig."
				return {}
			form.points = _points(array)
		elif item.kind == "glue":
			form.intensity = key.intensity
		else:
			if not key.has_all(["originX", "originY", "angle", "scale", "mirrorX", "mirrorY"]):
				error = "Incomplete rotation key."
				return {}
			form.origin = Vector2(key.originX, key.originY)
			form.angle = key.angle
			form.scale = key.scale
			form.mirror = Vector2(-1 if key.mirrorX else 1, -1 if key.mirrorY else 1)
		forms.append(form)
	return {"axes": axes, "forms": forms}

func _points(array: Array, scale := Vector2.ONE, offset := Vector2.ZERO) -> PackedVector2Array:
	var points := PackedVector2Array()
	points.resize(array.size())
	for i in array.size():
		var p: Array = array[i]
		if p.size() != 2:
			error = "Expected a two-dimensional point."
			return PackedVector2Array()
		points[i] = (Vector2(p[0], p[1]) + offset) / scale
	return points
