@tool
extends RefCounted
## Resolve image declarations in source order, then link proxy chains.
var program: Dictionary
var issue: Callable

func import_image_source(record: Dictionary, reader, importer, source: String, output: String, code: String, conditional: String) -> void:
	reader.error = ""
	var definition: Dictionary = record.value
	definition[output] = importer.read(definition[source], reader)
	var message: String = conditional if record.has("guards") else importer.error
	if not message.is_empty():
		definition.native_ready = false
		issue.call(message, code, "error", record.file, record.line)

func resolve(compiled: Dictionary, report: Callable) -> void:
	program = compiled
	issue = report
	var available := {}
	var transforms := {}
	var reader := preload("res://addons/rendot/editor/native_proxy_import.gd").new()
	# Only static values enter image timelines. Later source definitions can override these defaults.
	var geometry = preload("res://addons/rendot/runtime/transition_geometry.gd")
	for mode in geometry.PUSH + geometry.CROP:
		reader.context[mode] = {"constructor": "BuiltinTransition", "args": [mode], "kwargs": {}}
	reader.context.dissolve = {"constructor": "Dissolve", "args": [0.5], "kwargs": {}}
	reader.context.swing = {"constructor":"Swing", "args":[], "kwargs":{}}
	reader.context.pixellate = {"constructor": "Pixellate", "args": [1.0, 5], "kwargs": {}}
	reader.context._warper = {}
	for curve in preload("res://addons/rendot/presentation/atl.gd").CURVES: reader.context._warper[curve] = curve
	for record in program.native_initialization:
		reader.capture(record)
		if record.kind == "transform" and not record.has("guards"): transforms[record.name] = record.value
		if record.kind == "image_copy": available[record.name] = true
		if record.kind == "copy_images":
			for copy in record.copies: available[copy.name] = true
		if record.kind != "image": continue
		var definition: Dictionary = record.value
		if definition.has("source_data"):
			import_image_source(record, reader, preload("res://addons/rendot/editor/native_data_image_import.gd").new(),
				"source_data", "embedded_image", "native-image-data", "Conditional embedded image registration requires native adaptation.")
		if definition.has("source_movie"):
			import_image_source(record, reader, preload("res://addons/rendot/editor/native_movie_import.gd").new(),
				"source_movie", "movie", "native-movie", "Conditional Movie registration requires native scene adaptation.")
		if definition.has("source_frames"):
			import_image_source(record, reader, preload("res://addons/rendot/editor/native_frame_import.gd").new(),
				"source_frames", "frame_animation", "native-frame-animation", "Conditional Animation registration requires explicit native scene adaptation.")
		if definition.has("source_atl_frames"):
			reader.error = ""
			var plain_frames := preload("res://addons/rendot/editor/native_atl_frame_import.gd").candidate(definition.source_atl_frames) and not preload("res://addons/rendot/editor/native_atl_transform_import.gd").has_references(definition.source_atl_frames, program.expressions)
			var frames = preload("res://addons/rendot/editor/native_atl_frame_import.gd").new() if plain_frames else preload("res://addons/rendot/editor/native_atl_motion_import.gd").new()
			definition["frame_animation"] = frames.read(definition.source_atl_frames, program, reader)
			var message: String = frames.error
			if record.has("guards"): message = "Conditional ATL image registration requires explicit native scene adaptation."
			if not message.is_empty():
				definition.native_ready = false
				issue.call(message, "native-atl-frame-animation", "error", record.file, record.line)
			elif frames.get_script() == preload("res://addons/rendot/editor/native_atl_motion_import.gd") and frames.approximated:
				issue.call("Native motion clips bake nonlinear curves into 256 linear samples. Review the editable native tracks.", "native-atl-motion-approximation", "warning", record.file, record.line)
		if definition.has("source_proxy"):
			definition["proxy"] = reader.read(definition.source_proxy, program, transforms)
			var problem: String = reader.error
			if not available.has(definition.proxy.target): problem = "Proxy target must already be registered: " + str(definition.proxy.target)
			if record.has("guards"): problem = "Conditional proxy registrations require explicit native scene adaptation."
			if not problem.is_empty():
				definition.native_ready = false
				issue.call(problem, "native-proxy", "error", record.file, record.line)
		if not record.has("guards"): available[record.name] = true
	for name in program.images:
		if program.images[name].has("proxy"): proxy_appearance(name, [])

func proxy_appearance(name: String, chain: Array) -> Dictionary:
	var definition: Dictionary = program.images.get(name, {})
	if not definition.has("proxy"): return definition.get("appearance", {})
	if chain.has(name) or chain.size() >= 32:
		definition.native_ready = false
		issue.call("Native proxy dependencies must be acyclic and at most 32 scenes deep: " + name, "native-proxy", "error", definition.file, definition.line)
		return {}
	var target: String = definition.proxy.target
	var profile := proxy_appearance(target, chain + [name])
	if profile.is_empty():
		definition.native_ready = false
		issue.call("Proxy target requires a complete layered image: " + target, "native-proxy", "error", definition.file, definition.line)
		return {}
	for component in target.split(" ", false).slice(1):
		if component in profile.attributes:
			definition.native_ready = false
			issue.call("Proxy target name components overlapping appearance attributes require native adaptation: " + component, "native-proxy", "error", definition.file, definition.line)
	if not program.images[target].get("native_ready", false): definition.native_ready = false
	definition["appearance"] = profile.duplicate(true)
	return definition.appearance
