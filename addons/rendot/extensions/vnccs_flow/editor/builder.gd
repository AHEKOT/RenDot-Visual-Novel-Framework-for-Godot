@tool
extends RefCounted
## Compile an editable drawing or stack of cels into a native Flow resource.
## Only embedded pixels and canvas coordinates survive a successful edit.
const Model = preload("res://addons/rendot/extensions/vnccs_flow/model.gd")
const HybridImporter = preload("res://addons/rendot/extensions/vnccs_flow/editor/hybrid_importer.gd")
const Importer = preload("res://addons/rendot/extensions/vnccs_flow/editor/importer.gd")
const Deformers = preload("res://addons/rendot/extensions/vnccs_flow/editor/deformers.gd")
const State = preload("res://addons/rendot/extensions/vnccs_flow/state.gd")
const Rig = preload("res://addons/rendot/extensions/vnccs_flow/rig.gd")
const BORDER := Importer.BORDER
const LAYER_FIELDS := ["source", "region", "role", "at", "size", "pivot", "order", "depth", "masks", "invert", "multiply", "bindings", "visible"]
const ATTACHED_FIELDS := ["source", "region", "attach", "at", "size", "order", "masks", "invert", "multiply", "visible"]
var error := ""

func build(base: Model, args: Dictionary) -> Model:
	var result: Model
	var source: String = args.get("source", "")
	if args.has("source") and source.is_empty(): return _fail("Expected a local source path.")
	if source != "" and DirAccess.dir_exists_absolute(source):
		if source.trim_suffix("/").ends_with(".mochi"):
			var importer := Importer.new()
			result = importer.read(source)
			if not result: return _fail(importer.error)
		else:
			var hybrid := HybridImporter.new()
			result = hybrid.read(source)
			if not result: return _fail(hybrid.error)
			if base:
				for clip in base.motions:
					if not result.motions.has(clip) and result.parameters.has_all(base.motions[clip].tracks.keys()):
						result.motions[clip] = base.motions[clip].duplicate(true)
				# Keep authored facial attachments when a replacement head
				# contains the same drawing under a new texture identifier.
				var preserve := {}
				for id in base.recipe.get("layers", {}):
					var layer: Dictionary = base.recipe.layers[id]
					var texture = layer.get("attach")
					if not base.images.has(texture):
						for shape in base.shapes:
							if shape.id == texture and shape.kind == "artMesh":
								texture = shape.layer
								break
					if not base.images.has(texture): continue
					var match_id = result.images.find_key(base.images[texture])
					if match_id == null: continue
					preserve[id] = layer.merged({"attach": match_id}, true)
					result.images[id] = base.images[id]
				if not preserve.is_empty():
					result.recipe = {"imported": true, "layers": preserve, "landmarks": {}, "controls": {}}
					result = _draw(result, "", {"layers": {}})
					if not result: return null
		if args.has("rig"):
			result = _draw(result, "", args.rig)
			if not result: return null
	elif source != "" or args.has("rig"):
		result = _draw(null if source != "" else base, source, args.get("rig", {}))
		if not result: return null
	elif base: result = base.duplicate(true)
	else: return _fail("Supply source or rig.layers with a canvas.")
	for id in args.get("sprites", {}):
		if not id.is_valid_identifier(): return _fail("Use an identifier for sprite " + id)
		if args.sprites[id] == null:
			result.sprites.erase(id)
			continue
		var image := _load_image(args.sprites[id])
		if not image: return null
		result.sprites[id] = _encode(image)
	for id in result.sprites:
		if result.images.has(id): return _fail("Sprite name conflicts with a layer " + id)
	for id in args.get("textures", {}):
		if result.body.get("textures",{}).has(id):
			var chart := _load_image(args.textures[id])
			if not chart: return null
			var original := Image.new()
			if original.load_png_from_buffer(result.body.textures[id]) != OK or original.get_size() != chart.get_size():
				return _fail("Replacement must match the original chart dimensions for " + id)
			result.body.textures[id] = chart.save_png_to_buffer()
			continue
		if not result.images.has(id): return _fail("Unknown texture " + id)
		var image := _load_image(args.textures[id])
		if not image: return null
		var previous := Image.new()
		if previous.load_png_from_buffer(result.images[id]) != OK or image.get_size() + Vector2i.ONE * BORDER * 2 != previous.get_size():
			return _fail("Replacement must match the unpadded texture dimensions for " + id)
		result.images[id] = _encode(image)
	for id in args.get("motions", {}):
		if args.motions[id] == null: result.motions.erase(id)
		elif not _motion(result, id, args.motions[id]): return null
		if id == "Idle" and not result.recipe.is_empty(): result.recipe.custom_idle = true
		if id == "Idle" and not result.body.is_empty(): result.body.custom_idle = true
	return result

func _fail(message: String) -> Model:
	error = message
	return null

static func _number(n: Variant) -> bool:
	return (n is int or n is float) and is_finite(n) and absf(n) <= 1000000

static func _pair(value: Variant, positive := false) -> bool:
	return value is Array and value.size() == 2 and _number(value[0]) and _number(value[1]) and (not positive or minf(value[0], value[1]) > 0)

func _load_image(path: Variant) -> Image:
	if path is String and path.is_absolute_path() and path.get_extension().to_lower() in ["png", "webp", "jpg", "jpeg"]:
		var image := Image.new()
		if FileAccess.file_exists(path) and image.load(path) == OK and image.get_used_rect().has_area():
			image.convert(Image.FORMAT_RGBA8)
			return image
	error = "Expected a readable local PNG, WebP or JPEG with visible pixels."
	return null

static func _encode(image: Image) -> PackedByteArray:
	var size := image.get_size() + Vector2i.ONE * BORDER * 2
	var padded := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
	padded.blit_rect(image, Rect2i(Vector2i.ZERO, image.get_size()), Vector2i.ONE * BORDER)
	padded.fix_alpha_edges()
	return padded.save_png_to_buffer()

func _draw(base: Model, source: String, patch: Dictionary) -> Model:
	var imported: bool = base != null and (base.recipe.is_empty() or base.recipe.get("imported", false))
	var model: Model = base.duplicate(true) if imported else Model.new()
	if not imported and base: model.recipe = base.recipe.duplicate(true)
	if model.recipe.is_empty(): model.recipe = {"layers": {}, "landmarks": {}, "controls": {}}
	var recipe := model.recipe
	var original := {}
	if imported:
		if patch.size() != 1 or not patch.has("layers"): return _fail("Use rig.layers with attach for an imported costume.")
		recipe.imported = true
		# Rebuild only the added parts. Protect every imported mesh and texture.
		model.shapes = model.shapes.filter(func(shape): return not recipe.layers.has(shape.id))
		for shape in model.shapes:
			original[shape.id] = true
			if shape.kind == "artMesh": original[shape.layer] = true
	elif base:
		model.images = base.images.duplicate()
		model.sprites = base.sprites.duplicate()
	for key in patch:
		if key == "canvas":
			if not _pair(patch.canvas, true): return _fail("Expected a positive canvas size [width, height].")
		elif key not in ["landmarks", "layers", "controls"] or not patch[key] is Dictionary: return _fail("Unknown rig field or invalid dictionary " + key)
		else:
			for id in patch[key]:
				var item = patch[key][id]
				if original.has(id): return _fail("Cannot overwrite an imported part " + id)
				if item == null:
					recipe[key].erase(id)
					if key == "layers": model.images.erase(id)
				elif key == "layers":
					if not item is Dictionary or not id.is_valid_identifier(): return _fail("Expected a named layer object.")
					for field in item:
						if field not in (ATTACHED_FIELDS if imported else LAYER_FIELDS): return _fail("Unknown layer field " + str(field))
					var layer: Dictionary = recipe.layers.get(id, {"order": recipe.layers.size(), "role": "body", "at": [0, 0]})
					if imported and not recipe.layers.has(id): layer = {"at": [0, 0], "visible": false}
					recipe.layers[id] = layer.merged(item, true)
				else: recipe[key][id] = item
	for key in recipe.landmarks:
		var value = recipe.landmarks[key]
		if key == "radius":
			if not _number(value) or value < 1: return _fail("Head radius must be positive.")
		elif key not in Deformers.LANDMARKS or not _pair(value): return _fail("Unknown or invalid landmark " + key)
	var canvas = patch.get("canvas")
	if source != "":
		var layer: Dictionary = recipe.layers.get("drawing", {"role": "figure", "order": -1, "at": [0, 0]})
		layer.source = source
		recipe.layers.drawing = layer
	if imported and recipe.layers.is_empty():
		model.recipe = {}
		return model
	if recipe.layers.is_empty() or recipe.layers.size() > 256: return _fail("Supply 1 to 256 named layers.")
	var bounds := Rect2()
	var rects := {}
	var uvs := {}
	for id in recipe.layers:
		var layer: Dictionary = recipe.layers[id]
		if layer.has("region") and not layer.has("source"): return _fail("Supply source with a region.")
		if layer.has("source"):
			var image := _load_image(layer.source)
			if not image: return null
			layer.erase("source")
			if layer.has("region"):
				var region = layer.region
				if not region is Array or region.size() != 4 or not region.all(_number): return _fail("Expected region [x,y,width,height].")
				var crop := Rect2i(region[0], region[1], region[2], region[3])
				if not crop.has_area() or not Rect2i(Vector2i.ZERO, image.get_size()).encloses(crop): return _fail("Region outside source.")
				image = image.get_region(crop)
				layer.erase("region")
			var used := image.get_used_rect()
			if not used.has_area(): return _fail("Empty layer " + id)
			layer.pixels = [used.size.x, used.size.y]
			layer.crop = [float(used.position.x) / image.get_width(), float(used.position.y) / image.get_height(),
				float(used.size.x) / image.get_width(), float(used.size.y) / image.get_height()]
			if not layer.has("size"): layer.size = [image.get_width(), image.get_height()]
			model.images[id] = _encode(image.get_region(used))
		if not model.images.has(id): return _fail("Missing source for layer " + id)
		if layer.get("role", "body") not in Deformers.ROLES or not _pair(layer.at) or not _pair(layer.size, true) or not _pair(layer.get("pivot", [0, 0])):
			return _fail("Check role, at, size and pivot for " + id)
		if not _number(layer.get("order", 0)) or not _number(layer.get("depth", 1)) or not layer.get("bindings", {}) is Dictionary:
			return _fail("Check order, depth and bindings for " + id)
		if not layer.get("visible", true) is bool: return _fail("Expected a boolean visible flag for " + id)
		var masks = layer.get("masks", [])
		if not masks is Array or not recipe.layers.has_all(masks) or id in masks or not layer.get("multiply", false) is bool or not layer.get("invert", false) is bool:
			return _fail("Check masks and blending on " + id)
		var size := Vector2(layer.size[0], layer.size[1])
		var pixels := Vector2(layer.pixels[0], layer.pixels[1])
		var origin := Vector2(layer.at[0], layer.at[1]) + size * Vector2(layer.crop[0], layer.crop[1])
		var rect := Rect2(origin, size * Vector2(layer.crop[2], layer.crop[3]))
		if layer.get("visible", true): bounds = bounds.merge(rect) if bounds.has_area() else rect
		# Extend one transparent texel beyond the visible silhouette.
		rects[id] = rect.grow_individual(rect.size.x / pixels.x, rect.size.y / pixels.y, rect.size.x / pixels.x, rect.size.y / pixels.y)
		var total := pixels + Vector2.ONE * BORDER * 2
		uvs[id] = Rect2(Vector2.ONE * (BORDER - 1) / total, (pixels + Vector2.ONE * 2) / total)
	if imported: return _attach(model, rects, uvs)
	if not bounds.has_area(): return _fail("The default costume needs a visible layer.")
	if canvas != null: model.canvas = Vector2(canvas[0], canvas[1])
	elif base: model.canvas = base.canvas
	elif source != "": model.canvas = Vector2(recipe.layers.drawing.size[0], recipe.layers.drawing.size[1])
	else: return _fail("Set rig.canvas for a stack of layers.")
	var rig := Deformers.new()
	rig.setup(model, bounds)
	for id in recipe.controls:
		var spec = recipe.controls[id]
		if not id.is_valid_identifier() or id.begins_with("Param") or not spec is Array or spec.size() != 3 or not spec.all(_number):
			return _fail("Use a custom ID outside the Param namespace and [min, default, max] for " + id)
		if spec[0] >= spec[2] or spec[1] < spec[0] or spec[1] > spec[2]: return _fail("Invalid control range " + id)
		model.parameters[id] = {"min": spec[0], "default": spec[1], "max": spec[2]}
	for id in recipe.layers:
		var layer: Dictionary = recipe.layers[id]
		for key in layer.get("bindings", {}):
			var b = layer.bindings[key]
			if not recipe.controls.has(key) or not b is Dictionary or b.is_empty(): return _fail("Expected a binding for a custom control " + key)
			for field in b:
				match field:
					"move", "scale":
						if not _pair(b[field]): return _fail("Expected a pair for " + field)
					"radius", "opacity", "rotate":
						if not _number(b[field]): return _fail("Expected a number for " + field)
					_: return _fail("Unknown binding field " + field)
			if b.get("radius", 1) <= 0 or b.get("opacity", 1) < 0 or b.get("opacity", 1) > 1: return _fail("Invalid radius or opacity.")
		rig.mesh(id, layer, rects[id], uvs[id])
	_defaults(model)
	if base:
		if base.recipe.get("custom_idle", false): model.motions.erase("Idle")
		for id in base.motions:
			if id != "Idle" or base.recipe.get("custom_idle", false):
				if not model.parameters.has_all(base.motions[id].tracks.keys()): return _fail("Remove motion " + id + " before removing its controls.")
				model.motions[id] = base.motions[id]
	return model

func _attach(model: Model, rects: Dictionary, uvs: Dictionary) -> Model:
	var values := {}
	for key in model.parameters: values[key] = model.parameters[key].default
	var rest := Rig.evaluate(model, values)
	var rig := Deformers.new()
	var anchors := {}
	var meshes := {}
	for shape in model.shapes:
		if shape.kind != "artMesh": continue
		meshes[shape.id] = shape
		if not anchors.has(shape.layer): anchors[shape.layer] = shape
		elif anchors[shape.layer] and anchors[shape.layer].parent != shape.parent: anchors[shape.layer] = null
	for id in model.recipe.layers:
		var layer: Dictionary = model.recipe.layers[id]
		var target = layer.get("attach")
		var anchor = anchors.get(target, meshes.get(target))
		if not anchor: return _fail("Set attach to an original mesh or a texture with a single parent for " + id)
		var shape := rig.grid(id, layer.merged({"order": rest[anchor.id].order}), rects[id], uvs[id])
		shape.parent = anchor.parent
		var form: Dictionary = shape.forms[0]
		var points: PackedVector2Array = form.points
		if shape.parent != null:
			var parent: Dictionary = rest[shape.parent]
			if parent.has("transform"): form.points = parent.transform.affine_inverse() * points
			else:
				for i in points.size():
					var local := _warp_coordinate(points[i], parent)
					if not local.is_finite(): return _fail("Cannot fit " + id + " to " + layer.attach)
					points[i] = local
		model.shapes.append(shape)
	return model

# Invert the parent's rest grid once at authoring time. At runtime the new
# silhouette follows the same animated warp as the original part.
static func _warp_coordinate(point: Vector2, parent: Dictionary) -> Vector2:
	var uv := Vector2(0.5, 0.5)
	const STEP := 0.001
	for i in 12:
		var sample := Rig._map(PackedVector2Array([uv, uv + Vector2.RIGHT * STEP, uv + Vector2.DOWN * STEP]), parent)
		if sample[0].distance_to(point) < 0.01: return uv
		var basis := Transform2D((sample[1] - sample[0]) / STEP, (sample[2] - sample[0]) / STEP, Vector2.ZERO)
		if is_zero_approx(basis.determinant()): break
		uv += basis.affine_inverse() * (point - sample[0])
		if not uv.is_finite(): break
	return Vector2.INF

func _defaults(model: Model) -> void:
	var defaults := {"smile": {"ParamMouthForm": 0.85, "ParamCheek": 0.4},
		"wink": {"ParamEyeLOpen": 0, "ParamMouthForm": 0.7}, "sad": {"ParamMouthForm": -0.8, "ParamBrowLY": 0.4, "ParamBrowRY": 0.4},
		"surprised": {"ParamMouthOpenY": 0.85, "ParamBrowLY": 1, "ParamBrowRY": 1}}
	for name in defaults:
		var entries := []
		for id in defaults[name]:
			if model.parameters.has(id): entries.append({"parameter": id, "blend": "Overwrite", "value": defaults[name][id]})
		if not entries.is_empty(): model.expressions[name] = entries
	var blink := [[0, 1], [2.3, 1], [2.39, 0], [2.52, 1], [6.4, 1], [6.49, 0], [6.65, 1], [8, 1]]
	var tracks := {"ParamBreath": [[0, 0], [2, 1], [4, 0], [6, 1], [8, 0]],
		"ParamAngleX": [[0, 0], [1.8, 3], [4, 0], [6.1, -4], [8, 0]],
		"ParamAngleY": [[0, 0], [2, 1.5], [5, -1.5], [8, 0]],
		"ParamBodyAngleZ": [[0, 0], [3, -0.6], [6, 0.8], [8, 0]],
		"ParamEyeLOpen": blink, "ParamEyeROpen": blink, "ParamEyeBallX": [[0, 0], [4, 0], [4.2, 0.18], [5.2, 0.18], [5.4, 0], [8, 0]]}
	for key in tracks.keys():
		if not model.parameters.has(key): tracks.erase(key)
	_motion(model, "Idle", {"duration": 8, "loop": true, "tracks": tracks})

func _motion(model: Model, id: String, spec: Variant) -> bool:
	error = "Expected duration, loop and nonempty parameter tracks for " + id
	if not id.is_valid_identifier() or not spec is Dictionary or not _number(spec.get("duration")) or spec.duration <= 0 or not spec.get("loop", false) is bool: return false
	if not spec.get("tracks") is Dictionary or spec.tracks.is_empty(): return false
	var tracks := {}
	for key in spec.tracks:
		var keys = spec.tracks[key]
		if not keys is Array or keys.is_empty(): return false
		var points := PackedFloat32Array()
		for pair in keys:
			error = "Use strictly increasing [seconds, value] keys within the clip and parameter range for " + key
			if not _pair(pair) or pair[0] < 0 or pair[0] > spec.duration or not State.parameter_error(model.parameters, {key: pair[1]}).is_empty(): return false
			if not points.is_empty():
				var dt: float = (pair[0] - points[-2]) / 3.0
				if dt <= 0: return false
				points.append_array([1, points[-2] + dt, points[-1], pair[0] - dt, pair[1]])
			points.append_array(pair)
		tracks[key] = points
	model.motions[id] = {"duration": spec.duration, "loop": spec.get("loop", false), "tracks": tracks}
	error = ""
	return true
