@tool
extends RefCounted
## Finite public stage arguments; execution reuses the runner's stage operations.
const ImageAttributes = preload("res://addons/rendot/runtime/image_attributes.gd")
const FIXED_POSITIONS := ["left", "center", "right", "truecenter", "offscreenleft", "offscreenright", "reset"]
const TOP_ALIGNMENTS := {
	"topleft": {"xalign": 0.0, "yalign": 0.0},
	"top": {"xalign": 0.5, "yalign": 0.0},
	"topright": {"xalign": 1.0, "yalign": 0.0}
}
const TRANSITIONS := ["stage.queue_transition", "stage.queued_transition", "stage.ongoing_transition"]
const PARAMETERS := {
	"stage.queue_transition": ["trans", "layer", "always", "force", "priority"],
	"stage.queued_transition": ["layer"], "stage.ongoing_transition": ["layer"],
	"stage.image_bounds": ["tag", "width", "height", "layer"], "stage.placement": ["d"],
	"stage.check_attributes": ["tag", "attributes"], "stage.ordered_attributes": ["tag", "attributes", "sort"],
	"stage.clear_attributes": ["tag", "layer"],
	"stage.show_layer_at": ["at_list", "layer", "reset", "camera"],
	"stage.show": ["name", "at_list", "layer", "what", "zorder", "tag", "behind", "atl", "transient", "munge_name"],
	"stage.set_tag_attributes": ["name", "layer"], "stage.has_side_image": [],
	"stage.side_image": ["prefix_tag", "image_tag", "not_showing", "layer"],
	"stage.hide": ["name", "layer"], "stage.clear": ["layer", "tag"],
	"stage.showing": ["name", "layer"], "stage.showing_prefix": ["name", "layer"], "stage.at_list": ["name", "layer"], "stage.attributes": ["tag", "layer", "if_hidden"],
	"stage.showing_tags": ["layer", "sort"], "stage.hidden_tags": ["layer"], "stage.zorders": ["layer"],
	"stage.set_zorder": ["layer", "tag", "zorder"],
	"stage.can_show": ["name", "layer", "tag"], "stage.has_image": ["name", "exact"], "stage.registered_image": ["name"],
	"stage.images": [], "stage.image_tags": [], "stage.speaking_tag": [],
	"stage.seen_image": ["name"], "stage.mark_image_seen": ["name"], "stage.mark_image_unseen": ["name"]
}
const REQUIRED := ["stage.queue_transition", "stage.image_bounds", "stage.placement", "stage.registered_image", "stage.clear_attributes", "stage.ordered_attributes", "stage.show_layer_at", "stage.set_tag_attributes", "stage.side_image", "stage.show", "stage.hide", "stage.showing", "stage.showing_prefix", "stage.at_list", "stage.attributes", "stage.can_show", "stage.has_image", "stage.seen_image", "stage.mark_image_seen", "stage.mark_image_unseen", "stage.zorders"]
const INITIAL := ["stage.placement", "stage.registered_image", "stage.check_attributes", "stage.ordered_attributes", "stage.images", "stage.image_tags", "stage.has_image", "stage.seen_image"]

static func layer_issues(program: Dictionary, layers: PackedStringArray) -> Array:
	var issues := []
	var references: Array = program.get("stage_call_layers", []).duplicate()
	for record in program.get("native_initialization", []):
		var setting: String = record.get("name", "")
		var indexed := false
		if record.kind in ["set", "augment"] and record.get("target") is Dictionary:
			var target: Dictionary = record.target
			indexed = target.get("type") == "Subscript"
			if indexed: target = target.value
			if target.get("type") == "Attribute" and target.value.get("id") == "config": setting = "config." + target.attr
		elif record.kind != "define": continue
		var nodes := []
		match setting:
			"config.default_tag_layer": nodes.append(record.value)
			"config.tag_layer":
				if indexed: nodes.append(record.value)
				elif record.value.type == "Dict": nodes = record.value.values
			"config.sticky_layers", "config.menu_clear_layers", "config.transient_layers":
				if record.value.type in ["List", "Tuple"]: nodes = record.value.elts
		for node in nodes:
			if node.get("type") == "Constant" and node.value is String:
				references.append({"file": record.file, "line": record.line, "layer": node.value})
	for record in references:
		if record.layer != "transient" and record.layer not in layers: issues.append({"file": record.file, "line": record.line, "code": "stage-layers", "severity": "error", "message": "Unknown stage layer: " + record.layer + ". Configure GameConfig.stage_layers."})
	return issues

static func literal_name(node: Dictionary) -> String:
	# Capture syntax only: names produced by expressions or services stay live.
	var value = node.get("value") if node.get("type") == "Constant" else null
	if node.get("type") in ["Tuple", "List"]:
		var parts := []
		for child in node.get("elts", []):
			if child.get("type") != "Constant" or not child.get("value") is String: return ""
			parts.append(child.value)
		value = parts
	return image_name(value) if name_valid(value) else ""

static func character_binding(definitions: Dictionary, speaker: String) -> Dictionary:
	var seen := {}
	var layer := ""
	while definitions.has(speaker) and not seen.has(speaker):
		seen[speaker] = true
		var definition: Dictionary = definitions[speaker]
		if definition.get("type") == "Name":
			speaker = definition.id
			continue
		if definition.get("type") != "Call" or (definition.func.get("type") != "Name" or definition.func.get("id") not in ["Character", "DynamicCharacter"]): break
		var parent := ""
		var image := ""
		for keyword: Dictionary in definition.get("keywords", []):
			match keyword.arg:
				"image":
					var value = keyword.value.get("value")
					if value == null and keyword.value.get("type") == "Constant": return {}
					if value is String: image = value
				"image_layer":
					var value = keyword.value.get("value")
					if layer.is_empty() and value is String: layer = value
				"kind": parent = str(keyword.value.get("id", ""))
		if not image.is_empty(): return {"tag": image, "layer": layer if not layer.is_empty() else "master"}
		speaker = parent
	return {}

static func character_tags(program: Dictionary) -> Dictionary:
	var tags := {}
	var definitions: Dictionary = program.get("definitions", {})
	for speaker: String in definitions:
		var tag: String = character_binding(definitions, speaker).get("tag", "")
		if not tag.is_empty(): tags[tag] = true
	for character: Dictionary in program.get("characters", {}).values():
		var tag = character.get("properties", {}).get("image")
		if tag is String and not tag.is_empty(): tags[tag] = true
	return tags

static func is_optional_sprite(name: String, tags: Dictionary, images: Dictionary) -> bool:
	return tags.has(name.get_slice(" ", 0)) and ImageAttributes.appearance(images, name).is_empty()

static func registry_issues(program: Dictionary, layers: PackedStringArray, scenes: Dictionary, conflicts := {}) -> Array:
	var issues := layer_issues(program, layers)
	var catalog: Dictionary = program.get("images", {}).duplicate()
	for name in program.get("automatic_images", []): catalog.get_or_add(name, {})
	for name in program.get("native_appearances", {}): catalog[name] = {"appearance": program.native_appearances[name]}
	for name in scenes:
		if not catalog.has(name): catalog[name] = {}
	for record in program.get("stage_call_images", []):
		if not ImageAttributes.possible(catalog, record.name):
			issues.append({"file": record.file, "line": record.line, "code": "missing-image",
				"severity": "error" if conflicts.has(record.name) else "warning", "message": "Missing declared or native image for stage.show: " + record.name})
	return issues

static func seen_error(profile: Dictionary) -> String:
	var seen = profile.get("_rendot_seen_images", {})
	if not seen is Dictionary: return "Seen image history requires a dictionary."
	for image in seen:
		if not (image is String or image is StringName) or str(image).is_empty() or not seen[image] is bool or seen[image] != true: return "Seen image history requires nonempty names with true markers."
	return ""

static func shape_error(name: String, count: int, keywords: Array) -> String:
	var fields: Array = PARAMETERS[name]
	if count > fields.size(): return name + " received too many positional arguments."
	for field in keywords:
		if field not in fields: return name + " does not accept " + str(field) + "."
		if fields.find(field) < count: return name + " argument was supplied more than once: " + str(field)
	if name in REQUIRED and count == 0 and fields[0] not in keywords: return name + " requires " + fields[0] + "."
	if name in ["stage.set_zorder", "stage.check_attributes"]:
		for field in fields:
			if fields.find(field) >= count and field not in keywords: return name + " requires " + field + "."
	return ""

static func argument(name: String, args: Array, kwargs: Dictionary, field: String, fallback = null):
	var index: int = PARAMETERS[name].find(field)
	return args[index] if index >= 0 and index < args.size() else kwargs.get(field, fallback)

static func image_name(value) -> String:
	return " ".join(value) if value is Array else " ".join(str(value).split(" ", false))

static func name_valid(value) -> bool:
	if value is String: return not image_name(value).is_empty()
	return value is Array and not value.is_empty() and value.size() <= 256 and value.all(func(part): return part is String and not part.is_empty() and not part.contains(" "))

static func transition_targets(spec, layer) -> Dictionary:
	if spec is Dictionary and not spec.has("constructor"): return spec
	return {layer: spec}

static func value_error(name: String, args: Array, kwargs: Dictionary) -> String:
	var problem := shape_error(name, args.size(), kwargs.keys())
	if not problem.is_empty(): return problem
	# A transition map may use None for the whole stage. It is consumed
	# immediately, so validate its values without relaxing saved-store keys.
	var inputs := [args, kwargs]
	if name == "stage.queue_transition":
		var trans = argument(name, args, kwargs, "trans")
		if trans is Dictionary and trans.has(null) and not trans.has("constructor"):
			var other := kwargs.duplicate()
			other.erase("trans")
			inputs = [args.slice(1), other, trans.values()]
	if not preload("res://addons/rendot/language/native_api.gd").state_value_valid(inputs): return name + " requires finite serializable arguments."
	if "name" in PARAMETERS[name] and not name_valid(argument(name, args, kwargs, "name")): return name + " requires a nonempty image name or list of name components."
	if name == "stage.set_tag_attributes" and not image_name(argument(name, args, kwargs, "name")).get_slice(" ", 0).is_valid_identifier():
		return name + " requires an image tag."
	if name == "stage.side_image":
		for field in ["prefix_tag", "image_tag"]:
			var value = argument(name, args, kwargs, field)
			if field == "image_tag" and value == null: continue
			if not value is String or not value.is_valid_identifier(): return name + " requires a single tag for " + field + "."
		var hidden = argument(name, args, kwargs, "not_showing")
		if hidden != null and not hidden is bool: return name + " requires a Boolean not_showing or None."
	if name == "stage.queue_transition":
		for flag in ["always", "force"]:
			if not argument(name, args, kwargs, flag, false) is bool: return name + " requires a Boolean " + flag + "."
		var priority = argument(name, args, kwargs, "priority", 0)
		if not (priority is float or priority is int): return name + " requires a numeric priority."
		var requests := transition_targets(argument(name, args, kwargs, "trans"), argument(name, args, kwargs, "layer"))
		for layer in requests:
			if layer != null and not layer is String: return "Transition map keys must be layer names or None."
			if requests[layer] == null: continue
			problem = preload("res://addons/rendot/language/compound_transition.gd").error(requests[layer], layer == null, 0, layer == null)
			if not problem.is_empty(): return problem
	if name == "stage.placement":
		var subject = argument(name, args, kwargs, "d")
		if subject is Dictionary and (subject.has("transform") or subject.get("constructor") == "Position"): return transform_error(subject)
		return "" if visual_error(subject).is_empty() else "stage.placement requires a displayable or transform."
	if name == "stage.image_bounds":
		for field in ["width", "height"]:
			var extent = argument(name, args, kwargs, field)
			if extent != null and (not (extent is int or extent is float) or extent < 0): return "Image bounds require nonnegative dimensions or None."
	if "tag" in PARAMETERS[name]:
		var tag = argument(name, args, kwargs, "tag")
		if name == "stage.image_bounds":
			if not tag is String or tag.strip_edges().is_empty(): return "Image bounds require a tag."
			tag = tag.strip_edges().get_slice(" ", 0)
		if (name in ["stage.attributes", "stage.set_zorder", "stage.check_attributes", "stage.clear_attributes", "stage.ordered_attributes"] or tag != null) and (not tag is String or not RegEx.create_from_string("^[A-Za-z_][A-Za-z_0-9]*$").search(tag)): return name + " requires an identifier tag."
	if "layer" in PARAMETERS[name]:
		var layer = argument(name, args, kwargs, "layer")
		if layer != null and not layer is String: return name + " requires a string layer or None."
	if "attributes" in PARAMETERS[name]:
		var attributes = argument(name, args, kwargs, "attributes", [])
		if not attributes is Array or not attributes.all(func(item): return item is String and not item.is_empty() and not item.contains(" ")):
			return name + " requires a list of attribute names."
		var order = argument(name, args, kwargs, "sort")
		if order is Dictionary: order = order.get("native_function", false)
		if order != null and (not order is String or order.is_empty()): return name + " requires a sort key or None."
		return ""
	for field in ["sort", "exact"]:
		if field in PARAMETERS[name] and not argument(name, args, kwargs, field, false) is bool: return name + " requires a Boolean " + field + "."
	if name == "stage.set_zorder" and not argument(name, args, kwargs, "zorder") is int: return name + " requires a native integer zorder."
	if name == "stage.show_layer_at":
		var reset = argument(name, args, kwargs, "reset")
		if reset != null and not reset is bool: return "stage.show_layer_at reset requires a Boolean or None."
		if not argument(name, args, kwargs, "camera", false) is bool: return "stage.show_layer_at camera requires a Boolean."
		return placement_error(layer_placement(argument(name, args, kwargs, "at_list")))
	if name != "stage.show": return ""
	var tag = argument(name, args, kwargs, "tag", image_name(argument(name, args, kwargs, "name")).get_slice(" ", 0))
	if tag == null: tag = image_name(argument(name, args, kwargs, "name")).get_slice(" ", 0)
	if not RegEx.create_from_string("^[A-Za-z_][A-Za-z_0-9]*$").search(tag): return "stage.show requires an identifier actor tag."
	var zorder = argument(name, args, kwargs, "zorder")
	if zorder != null and not zorder is int: return "stage.show zorder requires a native integer or None."
	var placement := placement_error(argument(name, args, kwargs, "at_list", []))
	if not placement.is_empty(): return placement
	var behind = argument(name, args, kwargs, "behind", [])
	if not behind is Array or behind.size() > 256 or not behind.all(func(tag): return tag is String and RegEx.create_from_string("^[A-Za-z_][A-Za-z_0-9]*$").search(tag) != null): return "stage.show behind requires a list of identifier tags."
	var what = argument(name, args, kwargs, "what")
	if what != null:
		var problem_what := visual_error(what)
		if not problem_what.is_empty(): return problem_what
	var atl = argument(name, args, kwargs, "atl")
	if atl != null and (not atl is Dictionary or not atl.get("transform") is String): return "stage.show atl requires a named ATL transform."
	if not argument(name, args, kwargs, "transient", false) is bool: return "stage.show transient requires a Boolean."
	if argument(name, args, kwargs, "munge_name", true) != true: return "Unmodified source image names require native stage adaptation."
	return ""

static func layer_placement(value) -> Array:
	if value == null: return []
	return value if value is Array else [value]

static func placement_error(transforms) -> String:
	if not transforms is Array or transforms.size() > 64: return "at_list requires at most 64 native transforms."
	for transform in transforms:
		if not transform is Dictionary or not (transform.get("transform") is String or transform.get("constructor") in ["Transform", "Position"]): return "at_list requires native transform descriptors."
		var problem := transform_error(transform)
		if not problem.is_empty(): return problem
	return ""

static func visual_error(visual) -> String:
	if name_valid(visual): return ""
	if not visual is Dictionary or not visual.get("args") is Array or not visual.get("kwargs") is Dictionary or visual.get("constructor") not in [
		"ConditionSwitch", "ShowingSwitch", "Image", "Transform", "Solid", "Text", "Null", "HBox", "VBox", "Fixed",
		"AlphaMask", "AlphaBlend", "Flatten", "Composite", "LiveComposite", "Frame", "Movie"
	]: return "stage.show what requires an image name or a native displayable."
	var contracts = preload("res://addons/rendot/language/call_contracts.gd")
	var problem: String = contracts.count_error(visual.constructor, visual.args.size(), visual.kwargs.keys())
	if not problem.is_empty(): return problem
	return contracts.value_error(visual.constructor, visual.args, visual.kwargs)

static func transform_error(transform: Dictionary) -> String:
	if not transform.get("args", []) is Array or not transform.get("kwargs", {}) is Dictionary: return "Native transforms require argument lists and keyword dictionaries."
	if transform.has("constructor") and transform.constructor in ["Transform", "Position"]:
		var args: Array = transform.get("args", [])
		if not args.is_empty() and not (transform.constructor == "Transform" and args == [null]): return "Stage Transform/Position uses keyword properties; child displayables require native scene adaptation."
		return preload("res://addons/rendot/presentation/stage_placement.gd").properties_error(transform.get("kwargs", {}), true)
	if transform.get("transform") in FIXED_POSITIONS and (not transform.get("args", []).is_empty() or not transform.get("kwargs", {}).is_empty()): return "Built-in stage positions take no arguments."
	return ""

static func operation(name: String, args: Array, kwargs: Dictionary, identity: String) -> Dictionary:
	var image := image_name(argument(name, args, kwargs, "name", "")) if name != "stage.clear" else ""
	var transforms: Array = argument(name, args, kwargs, "at_list", [])
	var what = argument(name, args, kwargs, "what")
	if what is Array: what = image_name(what)
	return {"what": what, "call_atl": argument(name, args, kwargs, "atl"), "op": "scene" if name == "stage.clear" else name.get_slice(".", 1), "image": image, "tag": argument(name, args, kwargs, "tag"), "layer": argument(name, args, kwargs, "layer"), "zorder": argument(name, args, kwargs, "zorder"), "transient": argument(name, args, kwargs, "transient", false), "image_expression": null, "at": transforms.map(func(item): return {"type": "Constant", "value": item}), "atl": null, "behind": argument(name, args, kwargs, "behind", []), "id": identity, "file": "", "line": 1}
