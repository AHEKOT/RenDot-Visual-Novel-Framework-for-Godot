@tool
extends RefCounted

const Catalog = preload("res://addons/rendot/presentation/visual_filters/catalog.gd")
const ATL = preload("res://addons/rendot/presentation/atl.gd")
const PARAMETERS := {
	"filters.enable": ["handle", "effect", "scope", "strength", "parameters"],
	"filters.animate": ["handle", "keyframes"],
	"filters.disable": ["handle"],
	"filters.enable_block": ["id"],
	"filters.disable_block": ["id"],
}
const EASINGS := ["linear", "ease", "easein", "easeout", "step"]
static var parameter_words := RegEx.create_from_string("[^a-z0-9]+")

static func shape_error(name: String, count: int, keywords: Array) -> String:
	var fields: Array = PARAMETERS[name]
	if count > fields.size():
		return "Too many arguments for " + name + "."
	for key in keywords:
		if key not in fields:
			return "Unknown argument for %s: %s." % [name, key]
		if fields.find(key) < count:
			return "Argument supplied twice: " + key
	var required := 2 if name in ["filters.enable", "filters.animate"] else 1
	for index in range(count, required):
		if fields[index] not in keywords:
			return "%s requires %s." % [name, fields[index]]
	return ""

static func parse(name: String, args: Array, kwargs: Dictionary) -> Dictionary:
	var problem := shape_error(name, args.size(), kwargs.keys())
	if not problem.is_empty():
		return {"error": problem}
	var options := kwargs.duplicate()
	for index in args.size():
		options[PARAMETERS[name][index]] = args[index]
	var key: String = PARAMETERS[name][0]
	if not Catalog.identifier(options[key]):
		return {"error": "%s requires an identifier string for %s." % [name, key]}
	if name == "filters.animate":
		problem = keyframes_error(options.keyframes)
		return options if problem.is_empty() else {"error": problem}
	if name != "filters.enable":
		return options
	var effect: Variant = options.effect
	if not effect is String or not Catalog.FILTERS.has(effect):
		return {"error": "Unknown visual filter: " + str(effect)}
	options["scope"] = options.get("scope", "stage")
	if not options.scope is String or not Catalog.SCOPES.has(options.scope):
		return {"error": "Unknown visual filter scope: " + str(options.scope)}
	var strength: Variant = options.get("strength", 100)
	if not strength_valid(strength):
		return {"error": "Filter strength requires a number from 0 to 100."}
	options["strength"] = strength
	var result := parse_parameters(effect, options.get("parameters", {}))
	if result.has("error"):
		return result
	options["parameters"] = result.value
	return options

static func strength_valid(value: Variant) -> bool:
	return (value is int or value is float) and value >= 0 and value <= 100

static func parse_parameters(effect: String, supplied: Variant) -> Dictionary:
	if not supplied is Dictionary:
		return {"error": "Filter parameters require a dictionary."}
	var schema: Dictionary = Catalog.FILTERS[effect][2]
	var keys := {}
	for field in schema:
		keys[parameter_name(schema[field][0])] = field
	var parameters := {}
	for field in supplied:
		var canonical: Variant = field if schema.has(field) else keys.get(field)
		if canonical == null:
			return {"error": "Unknown parameter for %s: %s." % [effect, field]}
		if parameters.has(canonical):
			return {"error": "Filter parameter supplied twice: " + str(field)}
		var result := parameter(schema[canonical], supplied[field])
		if result.has("error"):
			return {"error": "%s.%s %s" % [effect, field, result.error]}
		parameters[canonical] = result.value
	return {"value": parameters}

static func parameter_name(label: String) -> String:
	return parameter_words.sub(label.to_lower().get_slice(" (", 0), "_", true).strip_edges().trim_suffix("_")

static func parameter(field: Array, value: Variant) -> Dictionary:
	if field[1] is Color:
		if value is String and value.begins_with("#") and value.length() in [7, 9] and Color.html_is_valid(value):
			return {"value": value}
		return {"error": "requires a #RRGGBB or #RRGGBBAA color."}
	if field[1] == null:
		if value == null or value is String and value.begins_with("res://") and value.length() > 6 and value.simplify_path() == value:
			return {"value": value}
		return {"error": "requires a res:// texture path or None."}
	if field.size() == 3:
		var index: int = field[2].find(value) if value is String else value if value is int else -1
		if index >= 0 and index < field[2].size():
			return {"value": index}
		return {"error": "requires a listed choice name or its zero-based index."}
	if (value is int or value is float) and is_finite(float(value)) and value >= field[2] and value <= field[3]:
		return {"value": value}
	return {"error": "requires a number in [%s, %s]." % [field[2], field[3]]}

static func keyframes_error(frames: Variant) -> String:
	if not frames is Array or frames.is_empty():
		return "Filter animation requires a nonempty list of keyframes."
	var previous := -1.0
	for frame in frames:
		if not frame is Dictionary or frame.keys().any(func(key): return key not in ["time", "strength", "parameters", "easing"]):
			return "Filter keyframes accept time, strength, parameters and easing."
		var time: Variant = frame.get("time")
		if not (time is int or time is float) or not is_finite(float(time)) or time < 0 or time <= previous:
			return "Filter keyframe times must be finite, nonnegative seconds in strictly increasing order."
		if not strength_valid(frame.get("strength", 100)):
			return "Filter keyframe strength requires a number from 0 to 100."
		if not frame.get("parameters", {}) is Dictionary:
			return "Filter keyframe parameters require a dictionary."
		if frame.get("easing", "linear") not in EASINGS:
			return "Filter keyframe easing must be linear, ease, easein, easeout or step."
		previous = float(time)
	return ""

static func texture_error(parameters: Dictionary) -> String:
	var texture: Variant = parameters.get("texture_a")
	return "Filter texture is unavailable: " + texture if texture is String and not ResourceLoader.exists(texture, "Texture2D") else ""

static func apply(state: Dictionary, name: String, options: Dictionary, block_ids: PackedStringArray) -> String:
	if name.ends_with("_block"):
		if options.id not in block_ids:
			return "Unknown saved filter block: " + options.id
		state.get_or_add("blocks", {})[options.id] = name == "filters.enable_block"
		return ""
	if name == "filters.enable":
		var problem := texture_error(options.parameters)
		if not problem.is_empty():
			return problem
	var filters: Array = state.get("filters", [])
	var index := filters.find_custom(func(filter): return filter.handle == options.handle)
	if name == "filters.animate":
		if index < 0:
			return "Enable the filter before animating its handle: " + options.handle
		return start_animation(state, filters[index], options.keyframes)
	clear_animation(state, options.handle)
	if name == "filters.disable":
		if index >= 0:
			filters.remove_at(index)
		return ""
	if index >= 0:
		filters[index] = options
	else:
		filters.append(options)
	state["filters"] = filters
	return ""

static func start_animation(state: Dictionary, entry: Dictionary, keyframes: Array) -> String:
	var prior: Dictionary = state.get("animations", {}).get(entry.handle, {})
	var initial := entry if prior.is_empty() else sample(entry.effect, prior)
	var parameters: Dictionary = Catalog.new_filter(entry.effect).parameters
	for key in parameters:
		if parameters[key] is Color:
			parameters[key] = "#" + parameters[key].to_html()
	parameters.merge(initial.parameters, true)
	var frames: Array[Dictionary] = [{"time": 0.0, "strength": initial.strength, "parameters": parameters, "easing": "linear"}]
	for frame in keyframes:
		var result := parse_parameters(entry.effect, frame.get("parameters", {}))
		if result.has("error"):
			return result.error
		var problem := texture_error(result.value)
		if not problem.is_empty():
			return problem
		var target := {
			"time": float(frame.time), "strength": frame.get("strength", frames.back().strength),
			"parameters": frames.back().parameters.merged(result.value, true),
			"easing": frame.get("easing", "linear")
		}
		if target.time == 0:
			frames[0] = target
		else:
			frames.append(target)
	if frames.size() == 1:
		entry.strength = frames[0].strength
		entry.parameters = frames[0].parameters
		clear_animation(state, entry.handle)
	else:
		state.get_or_add("animations", {})[entry.handle] = {"keyframes": frames, "elapsed": 0.0}
	return ""

static func clear_animation(state: Dictionary, handle: String) -> void:
	if state.has("animations"):
		state.animations.erase(handle)
		if state.animations.is_empty():
			state.erase("animations")

static func sample(effect: String, animation: Dictionary) -> Dictionary:
	var frames: Array = animation.keyframes
	var elapsed: float = animation.elapsed
	var index := 0
	while index + 1 < frames.size() and frames[index + 1].time <= elapsed:
		index += 1
	var before: Dictionary = frames[index]
	if index + 1 == frames.size() or elapsed == before.time:
		return before
	var after: Dictionary = frames[index + 1]
	if after.easing == "step":
		return before
	var weight := ATL.warp((elapsed - before.time) / (after.time - before.time), after.easing)
	var schema: Dictionary = Catalog.FILTERS[effect][2]
	var parameters: Dictionary = before.parameters.duplicate()
	for key in parameters:
		var from: Variant = parameters[key]
		var to: Variant = after.parameters[key]
		if from == to:
			continue
		if schema[key][1] is Color:
			parameters[key] = "#" + Color.html(from).lerp(Color.html(to), weight).to_html()
		elif schema[key].size() == 6:
			parameters[key] = lerpf(from, to, weight)
	return {"strength": lerpf(before.strength, after.strength, weight), "parameters": parameters}

static func tick(state: Dictionary, delta: float) -> bool:
	var animations: Dictionary = state.get("animations", {})
	if animations.is_empty() or delta <= 0:
		return false
	for entry in state.filters:
		if not animations.has(entry.handle):
			continue
		var animation: Dictionary = animations[entry.handle]
		var last: Dictionary = animation.keyframes.back()
		animation.elapsed += delta
		if animation.elapsed >= last.time:
			entry.strength = last.strength
			entry.parameters = last.parameters
			clear_animation(state, entry.handle)
	return true

static func valid(state: Variant) -> bool:
	if not state is Dictionary or not state.get("blocks", {}) is Dictionary or not state.get("filters", []) is Array or not state.get("animations", {}) is Dictionary:
		return false
	for id in state.get("blocks", {}):
		if not Catalog.identifier(id) or not state.blocks[id] is bool:
			return false
	var handles := {}
	for filter in state.get("filters", []):
		if not filter is Dictionary or parse("filters.enable", [], filter) != filter or handles.has(filter.handle):
			return false
		handles[filter.handle] = filter.effect
	for handle in state.get("animations", {}):
		var animation: Variant = state.animations[handle]
		if not handles.has(handle) or not animation is Dictionary or not keyframes_error(animation.get("keyframes")).is_empty():
			return false
		var frames: Array = animation.keyframes
		var elapsed: Variant = animation.get("elapsed")
		if frames.size() < 2 or frames[0].time != 0 or not (elapsed is int or elapsed is float) or not (elapsed >= 0 and elapsed < frames.back().time):
			return false
		for frame in frames:
			if not frame.has_all(["strength", "parameters", "easing"]):
				return false
			var result := parse_parameters(handles[handle], frame.parameters)
			if result.get("value") != frame.parameters or frame.parameters.size() != Catalog.FILTERS[handles[handle]][2].size():
				return false
	return true

static func render_state(state: Dictionary) -> Dictionary:
	var animations: Dictionary = state.get("animations", {})
	if animations.is_empty():
		return state
	var filters := []
	for entry in state.filters:
		if animations.has(entry.handle):
			var current := sample(entry.effect, animations[entry.handle])
			filters.append(entry.merged({"strength": current.strength, "parameters": current.parameters, "animated": true}, true))
		else:
			filters.append(entry)
	return {"blocks": state.get("blocks", {}), "filters": filters}

static func chains(blocks: Array, state: Dictionary) -> Dictionary:
	var result := Catalog.chains(blocks, state.get("blocks", {}))
	for entry in state.get("filters", []):
		if entry.strength <= 0 and not entry.get("animated", false):
			continue
		var filter := Catalog.new_filter(entry.effect)
		filter.strength = entry.strength
		for field in entry.parameters:
			var value: Variant = entry.parameters[field]
			if filter.parameters[field] is Color:
				value = Color.html(value)
			elif field == "texture_a" and value is String:
				value = ResourceLoader.load(value) as Texture2D if ResourceLoader.exists(value, "Texture2D") else null
			filter.parameters[field] = value
		result.get_or_add(entry.scope, []).append(filter)
	return result
