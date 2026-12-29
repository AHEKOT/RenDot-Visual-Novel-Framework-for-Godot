@tool
extends "res://addons/rendot/presentation/image_proxy.gd"
## Import-only static geometry shared by layered proxies and individual parts.
const Values = preload("res://addons/rendot/language/expressions.gd")
const PROPERTIES := ["crop", "zoom", "xzoom", "yzoom", "rotate", "rotate_pad", "alpha", "xoffset", "yoffset", "offset", "xsize", "ysize", "xysize", "size", "nearest", "xpos", "ypos", "pos", "xanchor", "yanchor", "anchor", "align", "xalign", "yalign", "xcenter", "ycenter"]
var error := ""
var context := {}
var bound_names := {}
var named_atl := {}
var atl_defaults := {}
var atl_errors := {}

func capture(record: Dictionary) -> void:
	if record.kind == "transform":
		var name: String = record.name
		bound_names[name] = true
		named_atl[name] = record.value
		atl_defaults[name] = {}
		atl_errors.erase(name)
		if record.has("guards"): atl_errors[name] = "Conditional transform registration requires native adaptation: " + name; return
		var evaluator := Values.new()
		var scope := context.duplicate(true)
		for parameter in record.value.get("parameters", []):
			if parameter.required: continue
			var value = evaluator.eval_node(parameter.default, scope)
			if not evaluator.error.is_empty(): atl_errors[name] = "Transform defaults require pure initialization values: " + evaluator.error; return
			atl_defaults[name][parameter.name] = value
			scope[parameter.name] = value
		return
	if record.kind not in ["define", "set", "augment"]: return
	var evaluator := Values.new()
	var path := str(record.name) if record.kind == "define" else evaluator.call_name(record.target)
	if not path.is_empty(): bound_names[path.get_slice(".", 0)] = true
	if named_atl.has(path): atl_errors[path] = "Reassigned transforms require native adaptation: " + path
	if path.is_empty():
		var root: Dictionary = record.target
		while root.get("type") in ["Attribute", "Subscript"]: root = root.value
		if root.get("type") != "Name": return
		bound_names[root.id] = true
		if record.has("guards"): context.erase(root.id); return
		if record.kind == "augment": evaluator.augment(record.target, record.operator, record.value, context)
		else:
			var value = evaluator.eval_node(record.value, context)
			if evaluator.error.is_empty(): evaluator.assign(record.target, value, context)
		if not evaluator.error.is_empty(): context.erase(root.id)
		return
	var names := path.split(".")
	var owner := context
	for index in names.size() - 1:
		if not owner.get(names[index]) is Dictionary: owner[names[index]] = {}
		owner = owner[names[index]]
	if record.has("guards"):
		owner.erase(names[-1]); return
	if record.kind == "augment": evaluator.augment(record.target, record.operator, record.value, context)
	else:
		var value = evaluator.eval_node(record.value, context)
		if evaluator.error.is_empty(): owner[names[-1]] = value
	if not evaluator.error.is_empty(): owner.erase(names[-1])

func transforms(value: Dictionary, program: Dictionary, named: Dictionary) -> Array:
	var result := []
	for transform in value.elts if value.get("type") in ["List", "Tuple"] else [value]:
		if transform.get("type") == "Constant" and transform.get("value") == null: continue
		result.append(read_transform(transform, program, named))
	return result

func read(node: Dictionary, program: Dictionary, transforms: Dictionary) -> Dictionary:
	error = ""
	var supplied := {}
	for index in node.args.size():
		if index > 1: fail("LayeredImageProxy accepts a name and optional transform."); break
		supplied["name" if index == 0 else "transform"] = node.args[index]
	for keyword in node.keywords:
		if keyword.arg not in ["name", "transform"] or supplied.has(keyword.arg): fail("Invalid or duplicate LayeredImageProxy argument: " + str(keyword.arg))
		supplied[keyword.arg] = keyword.value
	var target: Dictionary = supplied.get("name", {})
	if target.get("type") != "Constant" or not target.get("value") is String or target.value.strip_edges().is_empty() or "[" in target.value:
		fail("LayeredImageProxy requires a literal registered image name; dynamic names need native scene selection.")
	var result := {"target": str(target.get("value", "")), "transforms": []}
	var value: Dictionary = supplied.get("transform", {"type": "Constant", "value": null})
	result.transforms = self.transforms(value, program, transforms)
	var paths := []
	Numbers.collect(result, [], paths)
	result["integer_paths"] = paths
	return result

func fail(message: String) -> void:
	if error.is_empty(): error = message

func pure(node: Dictionary):
	var evaluator := Values.new()
	var result = evaluator.eval_node(node, context)
	if not evaluator.error.is_empty(): fail("Static geometry requires pure initialization values: " + evaluator.error)
	return result.duplicate(true) if result is Array or result is Dictionary else result

func read_transform(node: Dictionary, program: Dictionary, transforms: Dictionary) -> Dictionary:
	var props := {}
	if node.get("type") == "Name" and transforms.has(node.id):
		if not transforms[node.id].get("parameters", []).is_empty(): fail("Parameterized transforms require explicit native scene adaptation.")
		var block: Dictionary = transforms[node.id].get("atl", {})
		for statement in block.get("fields", {}).get("statements", []):
			var fields: Dictionary = statement.get("fields", {})
			if statement.get("type") != "RawMultipurpose" or fields.get("warper") != null or not fields.get("expressions", []).is_empty() or fields.get("revolution") != null:
				fail("Animated transforms require a native AnimationPlayer adaptation."); continue
			for pair in fields.get("properties", []):
				var evaluator := Values.new()
				props[pair[0]] = evaluator.eval_node(program.expressions.get(pair[1], {}), {})
				if not evaluator.error.is_empty(): fail("Named ATL geometry must be constant; live expressions require native animation adaptation: " + evaluator.error)
	elif node.get("type") == "Call" and node.func.get("id") == "Transform" and node.args.is_empty():
		for keyword in node.keywords:
			if props.has(keyword.arg): fail("Duplicate static transform property: " + str(keyword.arg))
			props[keyword.arg] = pure(keyword.value)
	elif node.get("type") == "Name" and node.id in preload("res://addons/rendot/runtime/stage_calls.gd").TOP_ALIGNMENTS:
		props = preload("res://addons/rendot/runtime/stage_calls.gd").TOP_ALIGNMENTS[node.id].duplicate()
	elif node.get("type") == "Name" and node.id in ["left", "center", "right", "truecenter"]:
		props = {"xalign": {"left": 0.0, "center": 0.5, "right": 1.0, "truecenter": 0.5}[node.id], "yalign": 0.5 if node.id == "truecenter" else 1.0}
	else: fail("Static transforms require Transform properties or an earlier static named transform.")
	validate(props)
	return normalized(props) if error.is_empty() else props

func validate(props: Dictionary) -> Dictionary:
	for key in props:
		var value = props[key]
		if key not in PROPERTIES: fail("Static transform property requires native adaptation: " + str(key)); continue
		if key in ["nearest", "rotate_pad"]:
			if not value is bool: fail(key + " requires a boolean.")
		elif key in ["crop", "offset", "xysize", "size", "pos", "anchor", "align"]:
			if not value is Array or value.size() != (4 if key == "crop" else 2) or not value.all(func(item): return item is int or item is float and is_finite(item)):
				fail(key + " requires a finite numeric coordinate list.")
			elif key == "crop" and (value[2] <= 0 or value[3] <= 0) or key in ["xysize", "size"] and (value[0] <= 0 or value[1] <= 0): fail(key + " requires positive dimensions.")
		elif not (value is int or value is float and is_finite(value)): fail(key + " requires a finite number.")
		elif key in ["zoom", "xsize", "ysize"] and value <= 0 or key in ["xzoom", "yzoom"] and value == 0: fail(key + " requires nonzero visual dimensions.")
	return props

static func scene(source: PackedScene, transforms: Array, scratch: String) -> PackedScene:
	var size := scene_size(source)
	if source.resource_path.is_empty() or not transforms.is_empty() and (size.x <= 0 or size.y <= 0): return null
	var frames := []
	var image_placement := placement(transforms, root_properties(source.get_state()).get("metadata/rendot_image_placement", {}))
	for transform in transforms:
		var item := frame(size, transform); frames.append(item); size = item.extent
	var path := ""
	for index in range(frames.size() - 1, -1, -1): path += "Transform" + str(index + 1) + "/"
	var text := '[gd_scene format=3]\n[ext_resource type="Script" path="res://addons/rendot/presentation/layered_actor_proxy.gd" id="1"]\n[ext_resource type="PackedScene" path=' + JSON.stringify(source.resource_path) + ' id="2"]\n[node name="Proxy" type="Control"]\nscript = ExtResource("1")\nsource_actor = NodePath(' + JSON.stringify(path + "Source") + ')\nmetadata/rendot_source_visual = true\noffset_right = ' + str(size.x) + '\noffset_bottom = ' + str(size.y) + '\n'
	if not image_placement.is_empty(): text += "metadata/rendot_image_placement = " + var_to_str(image_placement) + "\n"
	path = "."
	var offset := Vector2.ZERO
	for index in range(frames.size() - 1, -1, -1):
		var item: Dictionary = frames[index]
		var name := "Transform" + str(index + 1)
		var position: Vector2 = item.position + offset
		text += '[node name=' + JSON.stringify(name) + ' type="Control" parent=' + JSON.stringify(path) + ']\nmouse_filter = 2\noffset_left = ' + str(position.x) + '\noffset_top = ' + str(position.y) + '\noffset_right = ' + str(position.x + item.size.x) + '\noffset_bottom = ' + str(position.y + item.size.y) + '\nscale = ' + var_to_str(item.scale) + '\nrotation = ' + str(item.rotation) + '\npivot_offset = ' + var_to_str(item.pivot_offset) + '\nclip_contents = ' + str(item.clip).to_lower() + '\nmodulate = Color(1, 1, 1, ' + str(item.alpha) + ')\n'
		if item.nearest != null: text += "texture_filter = " + str(CanvasItem.TEXTURE_FILTER_NEAREST if item.nearest else CanvasItem.TEXTURE_FILTER_LINEAR) + "\n"
		path = name if path == "." else path + "/" + name
		offset = -item.origin
	text += '[node name="Source" parent=' + JSON.stringify(path) + ' instance=ExtResource("2")]\noffset_left = ' + str(offset.x) + '\noffset_top = ' + str(offset.y) + '\noffset_right = ' + str(offset.x + scene_size(source).x) + '\noffset_bottom = ' + str(offset.y + scene_size(source).y) + '\n'
	var file := FileAccess.open(scratch, FileAccess.WRITE)
	if file == null: return null
	file.store_string(text); file.close()
	return ResourceLoader.load(scratch, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE)
