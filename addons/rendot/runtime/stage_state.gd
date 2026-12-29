@tool
extends RefCounted
## Layer-local identities and stable draw order, independent of Godot presentation.
const INTERFACE_LAYERS := ["transient", "screens", "overlay"]
const TAG_DEFAULTS := {
	"default_tag_layer":"master", "tag_layer":{}, "tag_zorder":{}, "tag_transform":{},
	"sticky_layers":["master"], "menu_clear_layers":[], "transient_layers":["transient"], "preserve_zorder":true, "sticky_positions":false,
	"scene_clears_layer_at_list":true
}

# The player adds the reserved transient image layer just below the interface.
static func image_layers(configured) -> Array:
	return Array(configured) + ["transient"]

# Only user-configurable layers are stored on GameConfig.
static func stage_list(source) -> Array:
	if not source is Array: return []
	var result := []
	var last := -1
	for layer_name in source:
		if layer_name in INTERFACE_LAYERS:
			var index := INTERFACE_LAYERS.find(layer_name)
			if index <= last: return []
			last = index
		elif last >= 0: return []
		else: result.append(layer_name)
	return result if layer_error(result).is_empty() else []

static func default_layer(config: Dictionary, sticky: Dictionary, tag: String) -> String:
	var fallback: String = config.get("default_tag_layer", "master")
	if tag.is_empty(): return fallback
	var selected = sticky.get(tag, config.get("tag_layer", {}).get(tag, fallback))
	return selected if selected is String else fallback

static func op_layer(config: Dictionary, sticky: Dictionary, op: Dictionary) -> String:
	if op.get("layer") is String: return op.layer
	if op.op == "scene" and op.get("tag") == null and op.image.is_empty() and op.get("image_expression") == null: return "master"
	var tag: String = op.tag if op.get("tag") != null else (op.image.get_slice(" ", 0) if op.get("image_expression") == null or op.has("text_image") else "")
	return default_layer(config, sticky, tag)

static func key(tag: String, layer := "master") -> String:
	return tag if layer == "master" else layer + "::" + tag

static func layer_error(layers) -> String:
	if not (layers is Array or layers is PackedStringArray) or layers.is_empty() or layers.size() > 64 or "master" not in layers: return "Stage layers require 1–64 unique names including master."
	var seen := {}
	for layer in layers:
		if not layer is String or not RegEx.create_from_string("^[A-Za-z_][A-Za-z_0-9]*$").search(layer) or layer in ["screens", "overlay", "transient"] or seen.has(layer): return "Stage layers require unique identifiers; screens, overlay and transient belong to native GUI/interaction ownership."
		seen[layer] = true
	return ""

static func layer(state: Dictionary, tag: String) -> String:
	return state.get("layers", {}).get(tag, "master")

static func release_displayable(state: Dictionary, image: String) -> void:
	if state.get("displayables", {}).has(image) and state.get("background") != image and not state.sprites.values().has(image):
		state.displayables.erase(image)

static func erase(state: Dictionary, tag: String) -> void:
	var image: String = state.background if tag == state.get("background_tag", "") else state.sprites.get(tag, "")
	var plain := tag.get_slice("::", 1) if tag.contains("::") else tag
	if state.get("sticky_tags", {}).get(plain) == layer(state, tag): state.sticky_tags.erase(plain)
	state.sprites.erase(tag)
	for field in ["transforms", "live_properties", "origins", "layers", "zorders", "scene_tags", "visual_overrides", "native_actors", "flow", "tag_clocks", "missing_preview_sprites"]: state.get(field, {}).erase(tag)
	state.get("order", []).erase(tag)
	state.get("draw_order", []).erase(tag)
	for field in ["animation_clocks", "media_clocks"]:
		var clocks: Dictionary = state.get(field, {})
		for clock in clocks.keys():
			if str(clock).begins_with(tag + "/"): clocks.erase(clock)
	if tag == state.get("background_tag", ""):
		state.background = "black"; state["background_tag"] = ""
	release_displayable(state, image)

static func handlers(block) -> Dictionary:
	if block is Dictionary:
		for statement in block.get("fields", {}).get("statements", []):
			if statement.type == "RawOn": return statement.fields.handlers
	return {}

static func clear_layer(state: Dictionary, name: String, clear_transform := true) -> void:
	var exits: Dictionary = state.get("exits", {})
	for key in exits.keys():
		if exits[key].layer == name: exits.erase(key)
	if clear_transform: state.get("layer_transforms", {}).erase("layer/" + name)
	var tags: Array = state.sprites.keys()
	if not str(state.get("background_tag", "")).is_empty(): tags.append(state.background_tag)
	for tag in tags:
		if layer(state, tag) == name: erase(state, tag)

static func ordered(state: Dictionary, layers: Array) -> Array:
	var tags: Array = state.get("draw_order", state.get("order", state.sprites.keys())).duplicate()
	var background: String = state.get("background_tag", "")
	if not background.is_empty() and background not in tags: tags.push_front(background)
	var ranks := {}
	for index in tags.size(): ranks[tags[index]] = index
	tags.sort_custom(func(a, b):
		var left := layers.find(layer(state, a)); var right := layers.find(layer(state, b))
		if left != right: return left < right
		var az: int = state.get("zorders", {}).get(a, 0); var bz: int = state.get("zorders", {}).get(b, 0)
		return az < bz if az != bz else ranks[a] < ranks[b])
	return tags

static func change_zorder(state: Dictionary, layers: Array, tag: String, priority: int) -> void:
	if not state.sprites.has(tag) and tag != state.get("background_tag", ""): return
	# Ties retain the previous visual order, including actors formerly at other priorities.
	state["draw_order"] = ordered(state, layers)
	state.get_or_add("zorders", {})[tag] = priority
	state.draw_order = ordered(state, layers)
	state["order"] = state.draw_order.filter(func(actor): return state.sprites.has(actor))

static func valid(state: Dictionary, layers: Array) -> bool:
	var tag_clocks = state.get("tag_clocks", {})
	if not tag_clocks is Dictionary: return false
	for tag in tag_clocks:
		var time = tag_clocks[tag]
		if not tag is String or tag.is_empty() or not (state.sprites.has(tag) or tag == state.get("background_tag")): return false
		if not (time is int or time is float) or not is_finite(float(time)) or time < 0: return false
	for field in ["layers", "zorders", "scene_tags"]:
		var records = state.get(field, {})
		if not records is Dictionary: return false
		for tag in records:
			if not tag is String or tag.is_empty() or not (state.sprites.has(tag) or tag == state.get("background_tag")): return false
			if field == "layers" and (not records[tag] is String or records[tag] not in layers): return false
			if field == "zorders" and not records[tag] is int: return false
			if field == "scene_tags" and not records[tag] is bool: return false
	var temporary = state.get("transient_tags", {})
	if not temporary is Dictionary: return false
	for actor in temporary:
		if not actor is String or actor.is_empty() or not temporary[actor] is bool or not temporary[actor]: return false
		# A tag can be hidden and shown again before the interaction ends.
		var parts: PackedStringArray = actor.split("::")
		if parts.size() > 2 or not parts[-1].is_valid_identifier(): return false
		if parts.size() == 2 and (parts[0] == "master" or parts[0] not in layers): return false
	var sticky = state.get("sticky_tags", {})
	if not sticky is Dictionary: return false
	for tag in sticky:
		if not tag is String or tag.is_empty() or tag.contains("::") or not sticky[tag] is String or sticky[tag] not in layers: return false
		var actor := key(tag, sticky[tag])
		if not state.sprites.has(actor) and actor != state.get("background_tag"): return false
	var order = state.get("order", state.sprites.keys())
	if not order is Array or order.size() != state.sprites.size(): return false
	var seen := {}
	for tag in order:
		if not tag is String or not state.sprites.has(tag) or seen.has(tag): return false
		seen[tag] = true
	if state.has("draw_order"):
		var draw = state.draw_order
		var background: String = state.get("background_tag", "")
		if not draw is Array or draw.size() != state.sprites.size() + (0 if background.is_empty() else 1): return false
		var draw_seen := {}
		for tag in draw:
			if not tag is String or draw_seen.has(tag) or not (state.sprites.has(tag) or tag == background and not background.is_empty()): return false
			draw_seen[tag] = true
		if order != draw.filter(func(tag): return state.sprites.has(tag)): return false
	for tag in state.sprites:
		var owner := layer(state, tag)
		if owner != "master" and not str(tag).begins_with(owner + "::"): return false
		if owner == "master" and str(tag).contains("::"): return false
	return true
