@tool
extends RefCounted
## Flow commands are serializable, layer-local stage state. The runner only
## needs the small parameter catalog, even when there is no renderer.
const NAMES := ["flow.play", "flow.set", "flow.reset"]
const Images = preload("res://addons/rendot/runtime/image_attributes.gd")
const Stage = preload("res://addons/rendot/runtime/stage_state.gd")

static func catalog(variants: Dictionary, tag := "") -> Dictionary:
	var result := {}
	for id in variants:
		var model = variants[id].model
		result[id] = {"parameters": model.parameters, "motions": model.motions.keys(), "motion_attributes": Images.FlowAttributes.motion_names(model, tag)}
	return result

static func configure(profile: Dictionary, variants: Dictionary, aliases: Dictionary, tag: String) -> String:
	profile.flow = catalog(variants, tag)
	profile.aliases = aliases
	profile.motion_names = {}
	for item in profile.flow.values():
		if item.motion_attributes.size() != item.motions.size():
			return "Use distinct motion identifiers, ignoring case and .motion3.json."
		profile.motion_names.merge(item.motion_attributes)
	if profile.motion_names.has("still") or profile.motion_names.has("null"):
		return "The motion words still and null are reserved."
	for word in profile.attributes:
		if word in ["still", "null"] or profile.motion_names.has(word.to_lower()):
			return "Reserved or ambiguous Flow attribute " + word
	for word in aliases:
		if not word is String or not word.is_valid_identifier() or aliases[word] not in profile.attributes or word in profile.attributes or word in ["still", "null"] or profile.motion_names.has(word.to_lower()):
			return "Invalid Flow alias " + str(word)
	return ""

static func shape_error(name: String, count: int, keywords: Array) -> String:
	if count != (1 if name == "flow.reset" else 2) or keywords.any(func(key): return key != "layer"):
		return "Use flow.play(tag, motion), flow.set(tag, parameters) or flow.reset(tag), optionally with layer=."
	return ""

static func value_error(name: String, args: Array, options: Dictionary) -> String:
	var error := shape_error(name, args.size(), options.keys())
	if not error.is_empty(): return error
	for id in [args[0], options.get("layer", "master")]:
		if not id is String or not id.is_valid_identifier(): return "Flow requires a tag and layer identifier."
	if name == "flow.play" and args[1] != null and (not args[1] is String or args[1].is_empty()): return "Expected a motion name or None."
	if name == "flow.set" and (not args[1] is Dictionary or args[1].is_empty()): return "Expected a dictionary of Flow parameters."
	return ""

static func variant(appearance: Dictionary) -> Dictionary:
	var profile: Dictionary = appearance.get("profile", {})
	if not profile.has("flow"): return {}
	return Images.FlowAttributes.costume(profile, appearance.attributes)

static func parameter_error(limits: Dictionary, pins: Dictionary, allow_release := false) -> String:
	for id in pins:
		if not id is String or not limits.has(id): return "Unknown Flow parameter " + str(id)
		var value = pins[id]
		if allow_release and value == null: continue
		var p: Dictionary = limits[id]
		if not (value is float or value is int) or not is_finite(value) or value < p.min or value > p.max:
			return "%s must be between %s and %s." % [id, p.min, p.max]
	return ""

static func preset_error(variant: Dictionary) -> String:
	var model = variant.model
	if variant.has("portrait_crop"):
		var crop = variant.portrait_crop
		if not crop is Rect2 or not crop.has_area() or not Rect2(0, 0, 1, 1).encloses(crop):
			return "Portrait crop must be a positive rectangle inside the normalized canvas."
	for field in ["poses", "emotions"]:
		var presets = variant.get(field, {})
		if not presets is Dictionary: return "Expected named " + field + " for this costume."
		for id in presets:
			var entry = presets[id]
			if not id is String or not id.is_valid_identifier() or not entry is Dictionary:
				return "Expected a named preset in " + field
			for key in entry:
				if key == "bones" and field == "poses" and entry[key] is Dictionary:
					var ids: Dictionary = model.body.get("ids", {})
					for joint in entry.bones:
						var angles = entry.bones[joint]
						if not ids.has(joint) or not angles is Array or angles.size() != 3 or not angles.all(func(v): return (v is float or v is int) and is_finite(v)):
							return id + " needs a body joint and [x, y, z] rotation in degrees for " + str(joint)
					continue
				if key not in ["parameters", "layers", "sprites"] or not entry[key] is Dictionary:
					return id + " expects parameters, layers or sprites dictionaries."
			var error := parameter_error(model.parameters, entry.get("parameters", {}))
			if not error.is_empty(): return id + " / " + error
			for layer in entry.get("layers", {}):
				if not model.images.has(layer) or not entry.layers[layer] is bool:
					return id + " requires a known layer and boolean visibility for " + str(layer)
			for layer in entry.get("sprites", {}):
				var sprite = entry.sprites[layer]
				if not model.images.has(layer): return id + " refers to unknown layer " + str(layer)
				if not sprite is String or not (model.sprites.has(sprite) or model.images.has(sprite)):
					return id + " refers to unknown sprite " + str(sprite)
	return ""

static func portrait_error(family: String, size: Vector2, aliases: Dictionary, profile: Dictionary) -> String:
	if family.is_empty(): return ""
	var parts := Images.words(family)
	if parts.size() != 2 or not parts[0].is_valid_identifier() or not parts[1].is_valid_identifier() or family != " ".join(parts):
		return "The side image requires a prefix and a character image tag."
	if not size.is_finite() or size.x <= 0 or size.y <= 0: return "Portrait size must be positive."
	for id in aliases:
		if not id is String or not id.is_valid_identifier() or aliases[id] not in profile.groups.get("emotion", []):
			return "Unknown side emotion mapping for " + str(id)
		if id in profile.attributes or id in ["still", "null"] or profile.motion_names.has(id.to_lower()):
			return "Reserved or ambiguous Flow side emotion alias " + id
	return ""

## Resolve side attributes against this model alone, even if the game also
## contains static images with exactly the same names.
static func portrait_selection(profile: Dictionary, prior: String, requested: Array = []) -> Dictionary:
	return Images.FlowAttributes.choose(profile, Images.words(prior).slice(1), requested)

static func play(stage: Dictionary, tag: String, appearance: Dictionary, motions: Array) -> void:
	if motions.is_empty(): return
	var state := _controls(stage, tag, appearance)
	state.clip = motions[0]
	state.start = state.get("time", stage.get("tag_clocks", {}).get(tag, 0.0))
	if motions.size() > 1: state.queue = motions.slice(1)
	else: state.erase("queue")

static func _controls(stage: Dictionary, tag: String, appearance: Dictionary) -> Dictionary:
	var side: bool = appearance.profile.has("flow_actor")
	var state: Dictionary = stage.get_or_add("flow_side" if side else "flow", {}).get_or_add(tag, {"parameters": {}})
	if side:
		state.family = appearance.name
		state.get_or_add("time", 0.0)
		change_costume(state, appearance)
	return state

static func command(stage: Dictionary, tag: String, appearance: Dictionary, name: String, args: Array) -> String:
	var model := variant(appearance)
	if model.is_empty() or stage.get("visual_overrides", {}).has(tag): return "No visible VNCCS Flow actor for " + tag
	if name == "flow.play" and args[1] != null and not args[1] in model.motions: return "Unknown Flow animation " + str(args[1])
	if name == "flow.set":
		var error := parameter_error(model.parameters, args[1], true)
		if not error.is_empty(): return error
	if name == "flow.play":
		play(stage, tag, appearance, [args[1]])
		return ""
	var state := _controls(stage, tag, appearance)
	match name:
		"flow.set":
			for id in args[1]:
				if args[1][id] == null: state.parameters.erase(id)
				else: state.parameters[id] = args[1][id]
		"flow.reset": state.parameters.clear()
	return ""

static func show(stage: Dictionary, tag: String, appearance: Dictionary, reused: bool, motions: Array) -> void:
	var portrait: Dictionary = stage.get("flow_side", {}).get(tag, {})
	stage.get("flow_side", {}).erase(tag)
	if not reused: stage.get("flow", {}).erase(tag)
	if not appearance.get("profile", {}).has("flow"): return
	if not portrait.is_empty() and portrait.family == appearance.profile.get("flow_side"):
		# Continue the same timeline when the speaker moves onto the stage.
		stage.get_or_add("tag_clocks", {})[tag] = portrait.time
		var state := portrait.duplicate(true)
		state.erase("time")
		state.erase("family")
		stage.get_or_add("flow", {})[tag] = state
	if stage.get("flow", {}).has(tag): change_costume(stage.flow[tag], appearance)
	play(stage, tag, appearance, motions)

static func change_costume(state: Dictionary, appearance: Dictionary) -> void:
	var model := variant(appearance)
	if model.is_empty(): return
	for id in state.parameters.keys():
		if not parameter_error(model.parameters, {id: state.parameters[id]}).is_empty(): state.parameters.erase(id)
	var incompatible: bool = state.get("clip") != null and state.clip not in model.motions
	if incompatible or state.get("queue", []).any(func(id): return id not in model.motions):
		state.erase("queue")
		state.erase("clip")
		state.erase("start")

## A temporary motion replaces the visible queue only for the current line.
## The original continues on its tag clock, including across save/load.
static func restore_temporary(stage: Dictionary, record: Dictionary) -> void:
	var table: Dictionary = stage.get("flow_side" if record.image.is_empty() else "flow", {})
	if not table.has(record.key): return
	var state: Dictionary = table[record.key]
	var previous: Dictionary = record.get("flow", {})
	if previous.is_empty():
		for field in ["clip", "queue", "start"]: state.erase(field)
	else:
		var time = state.get("time")
		state.assign(previous)
		if time != null: state.time = time

static func valid_temporary(record: Dictionary, images: Dictionary) -> bool:
	if not record.flow is Dictionary: return false
	if not record.image.is_empty():
		return not record.flow.has("time") and _valid_controls(variant(Images.appearance(images, record.image)), record.flow)
	var family = record.flow.get("family")
	if not family is String or not _valid_time(record.flow.get("time")): return false
	if family.get_slice(" ", 1) != record.key.split("::")[-1]: return false
	var profile: Dictionary = images.get(family, {}).get("appearance", {})
	if not profile.has("flow_actor"): return false
	var selected := portrait_selection(profile, record.attributes if record.attributes != null else "")
	return selected.matches and _valid_controls(Images.FlowAttributes.costume(profile, selected.attributes), record.flow)

static func valid(stage: Dictionary, images: Dictionary, attributes := {}, layers := ["master"]) -> bool:
	var actors = stage.get("flow", {})
	if not actors is Dictionary: return false
	for tag in actors:
		if not tag is String or tag.is_empty() or stage.get("visual_overrides", {}).has(tag): return false
		var image = stage.background if tag == stage.get("background_tag") else stage.sprites.get(tag)
		if not image is String: return false
		var model := variant(Images.appearance(images, image))
		if not _valid_controls(model, actors[tag]): return false
	var portraits = stage.get("flow_side", {})
	if not portraits is Dictionary: return false
	for key in portraits:
		var state = portraits[key]
		if not key is String or not state is Dictionary or not state.get("family") is String: return false
		var tag: String = state.family.get_slice(" ", 1)
		var layer: String = key.get_slice("::", 0) if key.contains("::") else "master"
		if layer not in layers or key != Stage.key(tag, layer): return false
		var profile: Dictionary = images.get(state.family, {}).get("appearance", {})
		if not profile.has("flow_actor") or not _valid_time(state.get("time")): return false
		var selected := portrait_selection(profile, attributes.get(key, tag))
		if not selected.matches or not _valid_controls(variant({"profile": profile, "attributes": selected.attributes}), state): return false
	return true

static func _valid_time(value) -> bool:
	return (value is int or value is float) and is_finite(value) and value >= 0

static func _valid_controls(model: Dictionary, state) -> bool:
	if model.is_empty() or not state is Dictionary or not state.get("parameters") is Dictionary: return false
	if not parameter_error(model.parameters, state.parameters).is_empty(): return false
	if state.get("clip") != null and not state.clip in model.motions: return false
	if state.has("queue"):
		if state.get("clip") == null or not state.queue is Array or state.queue.any(func(id): return id not in model.motions): return false
	return _valid_time(state.get("start", 0))
