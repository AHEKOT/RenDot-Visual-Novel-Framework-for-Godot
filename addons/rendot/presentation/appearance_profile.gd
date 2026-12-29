@tool
class_name RenDotAppearanceProfile
extends Resource
## Native attribute vocabulary, exclusive groups and visible defaults.
@export var attributes: PackedStringArray = []:
	set(value): attributes = value; emit_changed()
@export var exclusive_groups: Dictionary[String, PackedStringArray] = {}:
	set(value): exclusive_groups = value; emit_changed()
@export var default_attributes: PackedStringArray = []:
	set(value): default_attributes = value; emit_changed()

func data() -> Dictionary:
	var groups := {}
	for name in exclusive_groups: groups[name] = Array(exclusive_groups[name])
	return {"attributes": Array(attributes), "groups": groups, "defaults": Array(default_attributes)}

static func data_error(profile: Dictionary) -> String:
	if not profile.get("attributes") is Array or not profile.get("groups") is Dictionary or not profile.get("defaults") is Array: return "Appearance profiles require attributes, groups and defaults."
	if profile.attributes.size() > 1024 or profile.groups.size() > 64: return "Appearance profiles support up to 1024 attributes and 64 exclusive groups."
	var seen := {}
	for attribute in profile.attributes:
		if not attribute is String or not attribute.is_valid_identifier() or seen.has(attribute): return "Appearance attributes require unique identifiers."
		seen[attribute] = true
	for name in profile.groups:
		var members = profile.groups[name]
		if not name is String or not name.is_valid_identifier() or not members is Array or members.is_empty(): return "Exclusive groups require named nonempty attribute lists."
		var members_seen := {}
		for attribute in members:
			if not attribute is String or not seen.has(attribute) or members_seen.has(attribute): return "Exclusive groups require unique known attributes."
			members_seen[attribute] = true
	var defaults_seen := {}
	for attribute in profile.defaults:
		if not attribute is String or not seen.has(attribute) or defaults_seen.has(attribute): return "Appearance defaults require unique known attributes."
		defaults_seen[attribute] = true
	for members in profile.groups.values():
		if members.filter(func(attribute): return attribute in profile.defaults).size() > 1: return "An exclusive group can have only one default attribute."
	return ""

static func choose(profile: Dictionary, required: Array, optional: Array) -> Dictionary:
	var error := data_error(profile)
	if not error.is_empty(): return {"matches": false, "attributes": [], "error": error}
	if required.any(func(attribute): return attribute not in profile.attributes): return {"matches": false, "attributes": [], "error": ""}
	var banned := []
	for name in profile.groups:
		var members: Array = profile.groups[name]
		var selected := members.filter(func(attribute): return attribute in required)
		if selected.size() > 1: return {"matches": false, "attributes": [], "error": "Conflicting appearance attributes in group " + str(name) + ": " + ", ".join(selected)}
		if not selected.is_empty():
			for attribute in members:
				if attribute != selected[0] and attribute not in banned: banned.append(attribute)
	var selected: Array = required.duplicate()
	for attribute in optional:
		if attribute in profile.attributes and attribute not in banned and attribute not in selected: selected.append(attribute)
	return {"matches": true, "attributes": profile.attributes.filter(func(attribute): return attribute in selected), "error": ""}

static func visible_attributes(profile: Dictionary, selected: Array) -> Array:
	var result := selected.duplicate()
	for attribute in profile.defaults:
		var banned := false
		for members in profile.groups.values():
			if attribute in members and members.any(func(member): return member != attribute and member in selected): banned = true; break
		if not banned and attribute not in result: result.append(attribute)
	return result
