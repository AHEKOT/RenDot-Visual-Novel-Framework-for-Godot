@tool
extends "res://addons/rendot/presentation/file_image.gd"
## Source-only Image options. Published scenes use native textures and layout.
const Geometry = preload("res://addons/rendot/editor/native_proxy_import.gd")

func read(node: Dictionary, values) -> Dictionary:
	var arguments := preload("res://addons/rendot/editor/image_arguments.gd").read(node, values, "Image", ["filename", "dpi"], ["optimize_bounds", "oversample", "mipmap"], "Image accepts a filename and optional SVG DPI.")
	if arguments.has("error"): fail(arguments.error); return {}
	var supplied: Dictionary = arguments.supplied
	var geometry: Dictionary = arguments.geometry
	var options := {"filename": "", "optimize_bounds": true, "oversample": null, "dpi": 96, "mipmap": null}
	for key in supplied: options[key] = values.pure(supplied[key])
	if not values.error.is_empty(): fail(values.error)
	if not options.filename is String or options.filename.is_empty(): fail("Image requires a pure nonempty filename.")
	if not options.optimize_bounds is bool: fail("Image optimize_bounds requires a boolean.")
	if not options.mipmap is bool and options.mipmap != null and not (options.mipmap is String and options.mipmap == "auto"): fail("Image mipmap requires True, False, None or \"auto\".")
	if options.filename is String and "@" in options.filename.get_file().get_basename():
		var modifiers: String = options.filename.get_file().get_basename().rsplit("@", true, 1)[-1]
		for modifier in modifiers.split(","):
			if not modifier.is_valid_float(): fail("Unsupported Image filename modifier: " + modifier); break
			if not supplied.has("oversample") and options.oversample == null: options.oversample = float(modifier)
	if options.oversample == null: options.oversample = 1
	for key in ["oversample", "dpi"]:
		if not (options[key] is int or options[key] is float) or not is_finite(float(options[key])) or options[key] <= 0: fail("Image " + key + " requires a finite positive number.")
	var configuration = values.context.get("config", {})
	if not configuration is Dictionary: fail("Image requires a pure configuration namespace."); return {}
	for key in ["mipmap", "optimize_texture_bounds"]:
		if configuration.has(key) and not configuration[key] is bool and not (key == "mipmap" and configuration[key] is String and configuration[key] == "auto"): fail("Image config." + key + " requires a supported pure texture policy.")
	options.mipmap = configuration.get("mipmap", true) if options.mipmap == null else options.mipmap
	options.optimize_bounds = options.optimize_bounds and configuration.get("optimize_texture_bounds", true) if error.is_empty() else false
	options["padding"] = configuration.get("expand_texture_bounds", 8)
	if not options.padding is int or options.padding < 0: fail("Image config.expand_texture_bounds requires nonnegative integer pixels.")
	var validator := Geometry.new(); validator.validate(geometry)
	if not validator.error.is_empty(): fail(validator.error)
	options["kind"] = "image"; options["geometry"] = geometry
	return {} if not error.is_empty() else options
