@tool
extends "res://addons/rendot/presentation/image_movie.gd"
## Import constant Movie declarations into editable native media resources.
const Geometry = preload("res://addons/rendot/editor/native_proxy_import.gd")
const Options = preload("res://addons/rendot/runtime/movie_options.gd")
var error := ""

func fail(message: String) -> void:
	if error.is_empty(): error = message

func read(expression: Dictionary, values) -> Dictionary:
	var props := {}
	if not expression.get("args", []).is_empty(): fail("Movie accepts keyword arguments only.")
	for keyword in expression.get("keywords", []):
		if props.has(keyword.arg): fail("Duplicate Movie option: " + str(keyword.arg))
		if keyword.arg in Options.ADAPT and not (keyword.value.get("type") == "Constant" and keyword.value.get("value") in [null, false]):
			fail(Options.ADAPT[keyword.arg])
		props[keyword.arg] = values.pure(keyword.value)
	if not values.error.is_empty(): fail(values.error)
	for key in props:
		if key not in Options.ADAPT and key not in Options.FIELDS and key not in Geometry.PROPERTIES: fail("Movie property requires native adaptation: " + str(key))
	var result := Options.normalize(props)
	if result.has("error"):
		fail(result.error)
		return {}
	for key in ["image", "start_image"]:
		if props.get(key) != null and (not props[key] is String or "[" in props[key]): fail("Movie poster images require constant texture paths or registered texture names.")
		result[key] = props.get(key)
	var geometry := props.duplicate(true)
	for key in Options.FIELDS + Options.ADAPT.keys(): geometry.erase(key)
	# size is a fixed pixel pair in the source Movie constructor.
	if props.get("size") != null: geometry["size"] = props.size
	var validator := Geometry.new(); validator.validate(geometry)
	if not validator.error.is_empty(): fail(validator.error)
	result.geometry = geometry
	var paths := []; Numbers.collect(result, [], paths); result["integer_paths"] = paths
	return result
