@tool
extends RefCounted
## Optional story settings for the existing native Director controls.
const TAG_FIELDS := ["scene_tags", "show_tags", "tag_blacklist", "blacklist_prefixed_tags"]
const FIELDS := TAG_FIELDS + ["transforms"]

static func handles(key: String) -> bool:
	return key.begins_with("director.") and key.substr(9) in FIELDS

static func error(settings: Dictionary) -> String:
	for field in FIELDS:
		if not settings.has(field): continue
		var value = settings[field]
		if field == "blacklist_prefixed_tags":
			if not value is bool: return "director.blacklist_prefixed_tags requires a Boolean."
		elif not value is Array or not value.all(func(item): return item is String and not item.is_empty() and item == item.strip_edges() and not " " in item):
			return "director." + field + " requires a collection of names."
	return ""

# A single OptionButton serves all three commands. Keep a tag available for
# Hide even when it cannot be added to the scene by the Show command.
static func commands(settings: Dictionary, tags: Dictionary, showing: Dictionary) -> Dictionary:
	var filtered := TAG_FIELDS.any(func(field): return settings.has(field))
	var scenes: Array = settings.get("scene_tags", ["bg"])
	var actors: Array = settings.get("show_tags", [])
	var blocked: Array = settings.get("tag_blacklist", ["black", "text", "vtext", "side"])
	var result := {}
	for tag: String in tags:
		if tag.begins_with("_") or tag.is_empty(): continue
		if not filtered:
			result[tag] = ["scene", "show", "hide"]
			continue
		if tag in blocked: continue
		if settings.get("blacklist_prefixed_tags", true) and tag not in scenes and tag not in actors:
			var prefix := tag
			while prefix.contains("_"):
				prefix = prefix.left(prefix.rfind("_"))
				if tags.has(prefix): break
			if prefix != tag and tags.has(prefix): continue
		var allowed := []
		if tag in scenes: allowed.append("scene")
		if (tag not in scenes if actors.is_empty() else tag in actors): allowed.append("show")
		if tag in showing and tag not in scenes: allowed.append("hide")
		if not allowed.is_empty(): result[tag] = allowed
	return result
