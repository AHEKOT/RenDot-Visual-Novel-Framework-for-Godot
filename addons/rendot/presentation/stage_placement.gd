@tool
extends RefCounted
## Pure native Control geometry shared by stage rendering and inert authoring previews.
const NUMERIC := ["zpos", "alpha", "blur", "zoom", "xzoom", "yzoom", "rotate", "xoffset", "yoffset", "xtile", "ytile", "additive", "xalign", "yalign", "xpan", "ypan", "angle", "radius"]
const COORDINATES := ["xpos", "ypos", "xanchor", "yanchor", "xsize", "ysize", "xmaximum", "ymaximum", "xcenter", "ycenter"]
const PAIRS := ["pos", "anchor", "offset", "align", "size", "xysize", "around", "alignaround", "xycenter"]
const BOOLEANS := ["subpixel", "zzoom", "gl_depth", "nearest", "rotate_pad", "polar_active"]

static func numeric(value) -> bool:
	return value is int or value is float and is_finite(value)

static func coordinate_valid(value) -> bool:
	if numeric(value): return true
	return value is Dictionary and not value.is_empty() and value.keys().all(func(key): return key in ["absolute", "relative"] and numeric(value[key]))

static func valid_planes(value) -> bool:
	return value is Array and value.size() == 3 and value.all(func(n): return numeric(n) and n > 0) and value[0] < value[2]

static func properties_error(props: Dictionary, strict := false) -> String:
	for key in props:
		var value = props[key]
		if key in NUMERIC:
			if value == null and key in ["rotate", "blur", "xpan", "ypan"]: continue
			if not numeric(value): return "Transform " + str(key) + " requires a finite number."
		elif key == "fit":
			if value != null and value not in ["contain", "cover", "fill", "scale-down", "scale-up"]: return "Unknown transform fit mode: " + str(value)
		elif key == "perspective":
			if value != null and not value is bool and not (numeric(value) and value > 0) and not valid_planes(value):
				return "Perspective requires a Boolean, a positive focal distance or (near, focal, far)."
		elif key in COORDINATES:
			if value == null and key in ["xsize", "ysize", "xmaximum", "ymaximum"]: continue
			if not coordinate_valid(value): return "Transform " + str(key) + " requires a finite native coordinate."
		elif key in PAIRS or key == "crop":
			# Shared displayable properties also carry Text's scalar font size.
			if key == "size" and not strict and numeric(value): continue
			if key == "crop" and value == null: continue
			if not value is Array or value.size() != (4 if key == "crop" else 2): return "Transform " + str(key) + " requires " + ("four" if key == "crop" else "two") + " coordinate components."
			for item in value:
				if item == null and key == "xysize": continue
				if not (coordinate_valid(item) if key in ["pos", "anchor", "xysize", "around", "alignaround", "xycenter"] else numeric(item)): return "Transform " + str(key) + " contains an invalid coordinate."
		elif key in BOOLEANS:
			if not value is bool: return "Transform " + str(key) + " requires a Boolean."
		elif strict: return "Transform property requires native adaptation: " + str(key)
	return ""

static func coordinate(value, extent: float) -> float:
	if value is Dictionary: return float(value.get("absolute", 0)) + float(value.get("relative", 0)) * extent
	return float(value) * extent if value is float else float(value)

static func transformed_size(size: Vector2, props: Dictionary) -> Vector2:
	size *= Vector2(float(props.get("zoom", 1)) * float(props.get("xzoom", 1)), float(props.get("zoom", 1)) * float(props.get("yzoom", 1))).abs()
	if props.get("rotate") != null:
		if props.get("rotate_pad", true): size = Vector2.ONE * size.length()
		else:
			var angle := deg_to_rad(float(props.rotate))
			size = Vector2(absf(cos(angle)) * size.x + absf(sin(angle)) * size.y, absf(sin(angle)) * size.x + absf(cos(angle)) * size.y)
	return size

static func normalize_properties(properties: Dictionary) -> Dictionary:
	var placement := {}
	for key in PAIRS + ["crop"]:
		if properties.has(key): placement[key] = properties[key]
	var problem: String = properties_error(placement)
	if not problem.is_empty(): return {"error": problem}
	var result := {}
	for key in properties:
		var value = properties[key]
		match key:
			"xysize":
				for axis in 2:
					if value[axis] != null: result["xsize" if axis == 0 else "ysize"] = value[axis]
			"xpos", "ypos":
				result[key] = value
				result["polar_active"] = false
			"angle", "radius":
				result[key] = value
				result["polar_active"] = true
			"alignaround":
				result["around"] = value
				result["xanchor"] = value[0]
				result["yanchor"] = value[1]
			"xalign": result.merge({"xpos": value, "xanchor": value, "polar_active": false}, true)
			"yalign": result.merge({"ypos": value, "yanchor": value, "polar_active": false}, true)
			"xcenter": result.merge({"xpos": value, "xanchor": 0.5}, true)
			"ycenter": result.merge({"ypos": value, "yanchor": 0.5}, true)
			"xycenter": result.merge(normalize_properties({"xcenter": value[0] if value is Array else null, "ycenter": value[1] if value is Array else null}), true)
			"pos", "anchor", "offset", "align", "size":
				if value is Array:
					var suffix: String = "size" if key == "size" else key
					result.merge(normalize_properties({"x" + suffix: value[0], "y" + suffix: value[1]}), true)
			_: result[key] = value
	return result

static func image_properties(control: Control, props: Dictionary) -> Dictionary:
	props = props.duplicate(true)
	if control.has_method("native_image_properties"):
		var native: Dictionary = control.native_image_properties().duplicate(true)
		var supplied := normalize_properties(props)
		if supplied.has("error"): supplied = {}
		for key in control.get_meta("rendot_image_default_keys", []):
			if native.has(key): supplied.erase(key)
		native.merge(supplied, true)
		props = native
	if control.has_meta("rendot_image_placement"):
		var inherited: Dictionary = control.get_meta("rendot_image_placement")
		var supplied := normalize_properties(props)
		if supplied.has("error"): supplied = {}
		props = inherited.duplicate(true)
		props.merge(supplied, true)
		for key in ["xoffset", "yoffset"]: props[key] = inherited.get(key, 0) + supplied.get(key, 0)
	return props

static func placement_coordinate(value):
	# ATL interpolates in absolute and relative components even at a keyframe.
	if value is Dictionary and value.has("absolute") and value.has("relative"):
		if value.absolute == 0: return float(value.relative)
		if value.relative == 0 and floor(value.absolute) == value.absolute: return int(value.absolute)
	return value

static func placement_record(props: Dictionary) -> Dictionary:
	var result := {}
	for field in ["pos", "anchor", "offset"]:
		var fallback = 0 if field == "offset" else null
		result["x" + field] = placement_coordinate(props.get("x" + field, fallback))
		result["y" + field] = placement_coordinate(props.get("y" + field, fallback))
		result[field] = [result["x" + field], result["y" + field]]
	result["subpixel"] = props.get("subpixel", false)
	return result

static func texture_size(texture: Texture2D) -> Vector2:
	return texture.get_meta("rendot_logical_size", texture.get_size()) if texture != null else Vector2.ZERO

static func texture_filter(texture: Texture2D, nearest := false) -> int:
	var mipmap: bool = texture != null and texture.get_meta("rendot_mipmap", false)
	if nearest: return CanvasItem.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS if mipmap else CanvasItem.TEXTURE_FILTER_NEAREST
	return CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS if mipmap else CanvasItem.TEXTURE_FILTER_LINEAR

static func fitted_size(natural: Vector2, extent: Vector2, props: Dictionary, area: Vector2) -> Vector2:
	var mode = props.get("fit")
	if mode == null or natural.x <= 0 or natural.y <= 0: return extent
	var pair: Array = props.xysize if props.get("xysize") is Array else [null, null]
	var width := props.get("xsize", pair[0]) != null or props.get("size") is Array
	var height := props.get("ysize", pair[1]) != null or props.get("size") is Array
	if not width and not height: extent = area
	if mode == "fill": return extent
	var ratio := extent / natural
	var factor := maxf(ratio.x, ratio.y) if mode in ["cover", "scale-up"] else minf(ratio.x, ratio.y)
	if width != height: factor = ratio.x if width else ratio.y
	if mode == "scale-down": factor = minf(1, factor)
	if mode == "scale-up": factor = maxf(1, factor)
	return natural * factor

static func place(control: Control, props: Dictionary, area: Vector2, bind_layout := true, render_only := false) -> void:
	if control.has_method("native_image_properties"):
		if bind_layout:
			control.set_meta("rendot_render_only", render_only)
			control.bind_native_layout(props, area)
	props = image_properties(control, props)
	if props.has("zpos"): control.set_meta("rendot_zpos", props.zpos)
	elif control.has_meta("rendot_zpos"): control.remove_meta("rendot_zpos")
	if props.get("zzoom", false): control.set_meta("rendot_zzoom", true)
	elif control.has_meta("rendot_zzoom"): control.remove_meta("rendot_zzoom")
	if numeric(props.get("blur")) and props.blur > 0: control.set_meta("rendot_blur", float(props.blur))
	elif control.has_meta("rendot_blur"): control.remove_meta("rendot_blur")
	if control.has_method("native_image_properties"): control.set("resolved_properties", props.duplicate(true))
	var extent: Vector2 = control.get_meta("rendot_intrinsic_size", control.size)
	var blending: bool = control.material is ShaderMaterial and control.material.shader == preload("res://addons/rendot/presentation/frame_blend.gdshader")
	if control is TextureRect and control.has_meta("source_texture"):
		var original: Texture2D = control.get_meta("source_texture")
		var natural := texture_size(original)
		if blending: natural = natural.max(control.material.get_shader_parameter("previous_size"))
		if props.get("crop") is Array:
			var region: Array = props.crop
			var cropped := AtlasTexture.new()
			cropped.atlas = original
			var ratio := original.get_size() / texture_size(original)
			cropped.region = Rect2(Vector2(region[0], region[1]) * ratio, Vector2(maxf(region[2], 1), maxf(region[3], 1)) * ratio)
			control.texture = cropped
			natural = cropped.get_size() / ratio
		elif props.has("crop"): control.texture = original
		if props.has("crop") or props.has("xsize") or props.has("ysize") or props.has("fit"): extent = natural
		if props.has("xtile") or props.has("ytile"):
			var tiles := Vector2(float(props.get("xtile", 1)), float(props.get("ytile", 1)))
			if tiles != Vector2.ONE:
				if not control.has_meta("rendot_tile_mode"): control.set_meta("rendot_tile_mode", [control.stretch_mode, control.texture_repeat])
				control.stretch_mode = TextureRect.STRETCH_TILE
				control.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
			elif control.has_meta("rendot_tile_mode"):
				var mode: Array = control.get_meta("rendot_tile_mode")
				control.stretch_mode = mode[0]
				control.texture_repeat = mode[1]
				control.remove_meta("rendot_tile_mode")
			extent = natural * tiles
		control.texture_filter = texture_filter(original, props.get("nearest", false))
	var unscaled := extent
	if props.has("xysize"):
		if props.xysize[0] != null: extent.x = coordinate(props.xysize[0], area.x)
		if props.xysize[1] != null: extent.y = coordinate(props.xysize[1], area.y)
	if props.get("size") is Array: extent = Vector2(props.size[0], props.size[1])
	if props.get("xsize") != null: extent.x = coordinate(props.xsize, area.x)
	if props.get("ysize") != null: extent.y = coordinate(props.ysize, area.y)
	if props.get("fit") != null: extent = fitted_size(unscaled, extent, props, area)
	if props.get("xmaximum") != null: extent.x = minf(extent.x, coordinate(props.xmaximum, area.x))
	if props.get("ymaximum") != null: extent.y = minf(extent.y, coordinate(props.ymaximum, area.y))
	control.size = extent
	var zoom := Vector2(float(props.get("zoom", 1)) * float(props.get("xzoom", 1)), float(props.get("zoom", 1)) * float(props.get("yzoom", 1)))
	var degrees := float(props.rotate) if props.get("rotate") != null else 0.0
	var layout_size := transformed_size(control.size, props)
	var anchor := Vector2.ZERO
	var pos := control.position
	if props.has("pos"): pos = Vector2(coordinate(props.pos[0], area.x), coordinate(props.pos[1], area.y))
	if props.has("anchor"): anchor = Vector2(coordinate(props.anchor[0], layout_size.x), coordinate(props.anchor[1], layout_size.y))
	if props.has("align"):
		pos = Vector2(props.align[0] * area.x, props.align[1] * area.y)
		anchor = Vector2(props.align[0] * layout_size.x, props.align[1] * layout_size.y)
	if props.has("xpos"): pos.x = coordinate(props.xpos, area.x)
	if props.has("ypos"): pos.y = coordinate(props.ypos, area.y)
	if props.has("xanchor"): anchor.x = coordinate(props.xanchor, layout_size.x)
	if props.has("yanchor"): anchor.y = coordinate(props.yanchor, layout_size.y)
	if props.has("xalign"):
		pos.x = float(props.xalign) * area.x
		anchor.x = float(props.xalign) * layout_size.x
	if props.has("yalign"):
		pos.y = float(props.yalign) * area.y
		anchor.y = float(props.yalign) * layout_size.y
	if props.has("xcenter"):
		pos.x = coordinate(props.xcenter, area.x)
		anchor.x = layout_size.x / 2
	if props.has("ycenter"):
		pos.y = coordinate(props.ycenter, area.y)
		anchor.y = layout_size.y / 2
	if props.has("around") and props.get("polar_active", false):
		var angle := deg_to_rad(float(props.get("angle", 0)))
		var radius := float(props.get("radius", 0))
		pos = Vector2(coordinate(props.around[0], area.x), coordinate(props.around[1], area.y)) + Vector2(sin(angle), -cos(angle)) * radius
	if props.has("offset"): pos += Vector2(props.offset[0], props.offset[1])
	control.position = pos - anchor + (layout_size - control.size) / 2 + Vector2(float(props.get("xoffset", 0)), float(props.get("yoffset", 0)))
	if render_only: control.position = (layout_size - control.size) / 2
	control.scale = zoom
	control.pivot_offset = control.size / 2
	control.rotation_degrees = degrees
	control.modulate.a = float(props.get("alpha", 1))

	if control is TextureRect:
		const PAN = preload("res://addons/rendot/presentation/pan.gdshader")
		var panoramic: bool = control.material is ShaderMaterial and control.material.shader == PAN
		var additive := clampf(float(props.get("additive", 0.0)), 0, 1)
		if blending or props.get("xpan") != null or props.get("ypan") != null or additive > 0:
			var material := control.material as ShaderMaterial if blending or panoramic else ShaderMaterial.new()
			if not blending and not panoramic:
				material.shader = PAN
				control.material = material
			material.set_shader_parameter("pan", Vector2(float(props.xpan) if props.get("xpan") != null else 0, float(props.ypan) if props.get("ypan") != null else 0) / 360.0)
			material.set_shader_parameter("additive", additive)
		elif panoramic:
			control.material = null
	if control.has_method("refresh_native_bounds"): control.refresh_native_bounds()
