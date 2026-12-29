@tool
extends "res://addons/rendot/presentation/image_composition.gd"
## Reads source geometry and builds native Controls on display.
const Names = preload("res://addons/rendot/language/expressions.gd")
const Geometry = preload("res://addons/rendot/editor/native_proxy_import.gd")
const FileImage = preload("res://addons/rendot/editor/native_file_image_import.gd")
const CANDIDATES := ["Composite", "LiveComposite", "Crop", "im.Crop", "Solid", "Image", "Tile", "Frame"]
const FRAME_PARAMETERS := ["image", "left", "top", "right", "bottom", "xborder", "yborder", "bilinear", "tile", "tile_ratio"]
var count := 0

func read(node: Dictionary, values, depth := 0) -> Dictionary:
	count += 1
	if depth > 16 or count > 2048: fail("Image compositions exceed the native import expansion bound."); return {}
	if node.get("type") != "Call":
		var value = values.pure(node)
		if not values.error.is_empty(): fail(values.error)
		if not value is String or value.is_empty(): fail("Composition parts require pure image names or supported image constructors."); return {}
		# Source filename children implicitly use Image's ordered texture policies.
		if "." in value and not ":" in value:
			var reader := FileImage.new()
			var descriptor := reader.read({"args": [{"type": "Constant", "value": value}], "keywords": []}, values)
			if not reader.error.is_empty(): fail(reader.error)
			return descriptor
		return {"kind": "reference", "name": value}
	var name := Names.new().call_name(node.func)
	if values.context.has(name.get_slice(".", 0)) or values.bound_names.has(name.get_slice(".", 0)): fail("Composition constructor names must not be reassigned.")
	var positional: Array = node.args.duplicate()
	var properties := {}
	var result := {}
	match name:
		"Image":
			var reader := FileImage.new(); result = reader.read(node, values)
			if not reader.error.is_empty(): fail(reader.error); return {}
			properties = result.geometry
		"Composite", "LiveComposite":
			if positional.is_empty() or positional.size() % 2 != 1: fail("Composite requires a size and position/displayable pairs."); return {}
			var size = values.pure(positional[0])
			if not pair(size) or size.any(func(value): return not value is int or value <= 0): fail("Composite requires positive integer canvas dimensions; proportional canvas sizes need native adaptation."); return {}
			result = {"kind": "composite", "size": size, "parts": []}
			for index in range(1, positional.size(), 2):
				var position = values.pure(positional[index])
				if not pair(position): fail("Composite requires finite coordinate pairs."); return {}
				result.parts.append({"position": position, "visual": read(positional[index + 1], values, depth + 1)})
		"Crop", "im.Crop":
			if name == "im.Crop" and positional.size() == 5:
				positional = [positional[0], {"type": "Tuple", "elts": positional.slice(1)}]
			if positional.size() != 2: fail(name + " requires a child image and a rectangle."); return {}
			var region = values.pure(positional[0 if name == "Crop" else 1])
			if not region is Array or region.size() != 4 or not region.all(func(value): return (value is int or value is float) and is_finite(float(value))) or region[2] <= 0 or region[3] <= 0:
				fail("Crop requires a finite rectangle with positive width and height."); return {}
			if name == "im.Crop" and region.any(func(value): return not value is int): fail("im.Crop requires integer texture coordinates; other image-buffer policies need adaptation."); return {}
			result = {"kind": "crop", "region": region, "visual": read(positional[1 if name == "Crop" else 0], values, depth + 1), "texture_only": name == "im.Crop"}
		"Transform":
			if positional.size() != 1: fail("Composition Transform requires one child."); return {}
			result = {"kind": "transform", "visual": read(positional[0], values, depth + 1)}
		"Tile":
			var child: Dictionary = positional[0] if not positional.is_empty() else {}
			var style = values.pure(positional[1]) if positional.size() == 2 else "tile"
			if positional.size() > 2: fail("Tile accepts a child and optional style."); return {}
			var supplied_child := not positional.is_empty(); var supplied_style := positional.size() == 2
			for keyword in node.keywords:
				if keyword.arg == "child":
					if supplied_child: fail("Duplicate Tile child.")
					child = keyword.value; supplied_child = true
				elif keyword.arg == "style":
					if supplied_style: fail("Duplicate Tile style.")
					style = values.pure(keyword.value); supplied_style = true
			if not supplied_child: fail("Tile requires a child."); return {}
			if not style is String or style != "tile": fail("Custom Tile styles require native adaptation."); return {}
			result = {"kind": "tile", "visual": read(child, values, depth + 1)}
		"Frame":
			result = read_frame(node, values, depth)
		"Solid":
			if positional.size() != 1: fail("Composition Solid requires one color."); return {}
			var color = values.pure(positional[0])
			if not color is String or not Color.html_is_valid(color): fail("Composition Solid requires a constant HTML color."); return {}
			result = {"kind": "solid", "color": color}
		"Null":
			if positional.size() > 2: fail("Composition Null accepts width and height."); return {}
			var size := [0, 0]
			for index in positional.size(): size[index] = values.pure(positional[index])
			if not pair(size) or size.any(func(value): return value < 0): fail("Composition Null requires nonnegative dimensions."); return {}
			result = {"kind": "null", "size": size}
		_: fail("Composition child requires native adaptation: " + name); return {}
	var supplied_style := false
	for keyword in [] if name == "Image" else node.keywords:
		if name == "Tile" and keyword.arg in ["child", "style"]: continue
		if name == "Frame" and keyword.arg in FRAME_PARAMETERS: continue
		if name == "Frame" and keyword.arg == "style":
			if supplied_style: fail("Duplicate Frame style.")
			supplied_style = true
			var style = values.pure(keyword.value)
			if not style is String or style != "default": fail("Custom Frame styles require native adaptation.")
			continue
		if properties.has(keyword.arg): fail("Duplicate composition property: " + str(keyword.arg))
		properties[keyword.arg] = values.pure(keyword.value)
	if not values.error.is_empty(): fail(values.error)
	var validator := Geometry.new(); validator.validate(properties)
	if not validator.error.is_empty(): fail(validator.error)
	if depth == 0 and result.get("kind") == "solid":
		for key in ["xsize", "ysize", "xysize"]:
			if not properties.has(key): continue
			var dimensions: Array = properties[key] if properties[key] is Array else [properties[key]]
			if dimensions.any(func(value): return value is float): result["relative_size"] = true
	if result.get("kind") == "crop" and properties.has("crop"): fail("Crop rectangle was supplied more than once.")
	# Resolve ordered pair setters before sorted compiled JSON loses key order.
	if name in ["Tile", "Frame"]: properties = Geometry.normalized(properties)
	result["geometry"] = properties
	if depth == 0:
		var paths := []; Geometry.Numbers.collect(result, [], paths); result["integer_paths"] = paths
	return {} if not error.is_empty() else result

func read_frame(call: Dictionary, values, depth: int) -> Dictionary:
	if call.args.size() > FRAME_PARAMETERS.size(): fail("Too many Frame arguments."); return {}
	var supplied := {}
	for index in call.args.size(): supplied[FRAME_PARAMETERS[index]] = call.args[index]
	for keyword in call.keywords:
		if keyword.arg not in FRAME_PARAMETERS: continue
		if supplied.has(keyword.arg): fail("Duplicate Frame argument: " + str(keyword.arg)); return {}
		supplied[keyword.arg] = keyword.value
	if not supplied.has("image"): fail("Frame requires a child image."); return {}
	var inputs := {"left": null, "top": null, "right": null, "bottom": null, "xborder": 0, "yborder": 0, "bilinear": true, "tile": false, "tile_ratio": 0.5}
	for key in inputs:
		if not supplied.has(key): continue
		var input: Dictionary = supplied[key]
		if input.get("type") == "Call" and Names.new().call_name(input.func) == "Borders" and (values.context.has("Borders") or values.bound_names.has("Borders")):
			fail("Frame Borders constructor must not be reassigned."); return {}
		inputs[key] = values.pure(input)
	if not values.error.is_empty(): fail(values.error); return {}
	var borders := []
	if inputs.left is Dictionary and inputs.left.get("constructor") == "Borders": borders = inputs.left.args
	else:
		var left = inputs.xborder if inputs.left == null else inputs.left
		var top = inputs.yborder if inputs.top == null else inputs.top
		borders = [left, top, left if inputs.right == null else inputs.right, top if inputs.bottom == null else inputs.bottom]
	if borders.size() != 4 or borders.any(func(value): return not value is int or value < 0 or value > 2147483647): fail("Frame requires nonnegative 32-bit integer borders."); return {}
	if not inputs.tile is bool and (not inputs.tile is String or inputs.tile != "integer"): fail("Frame tile must be a Boolean or 'integer'."); return {}
	if not inputs.bilinear is bool: fail("Frame bilinear compatibility argument must be a Boolean."); return {}
	if not (inputs.tile_ratio is int or inputs.tile_ratio is float) or not is_finite(float(inputs.tile_ratio)): fail("Frame tile_ratio must be finite."); return {}
	if inputs.tile is String and inputs.tile_ratio != 0.5: fail("Custom Frame integer tile thresholds require native adaptation."); return {}
	return {"kind": "frame", "borders": borders, "tile": inputs.tile, "visual": read(supplied.image, values, depth + 1)}

static func pair(value) -> bool:
	return value is Array and value.size() == 2 and value.all(func(item): return (item is int or item is float) and is_finite(float(item)))

static func references(tree: Dictionary, custom_svg := false) -> Array:
	if tree.get("kind") == "reference": return [] if custom_svg else [tree.name]
	if tree.get("kind") == "image":
		return [tree.filename] if not custom_svg or tree.get("dpi", 96) != 96 else []
	var result := references(tree.visual, custom_svg) if tree.has("visual") else []
	for part in tree.get("parts", []): result.append_array(references(part.visual, custom_svg))
	return result
