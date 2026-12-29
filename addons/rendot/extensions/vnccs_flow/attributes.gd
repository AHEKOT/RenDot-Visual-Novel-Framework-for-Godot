@tool
extends RefCounted
## Motion words are ordered events. Only persistent attributes belong in
## the image name used by the stage, save files and portrait selection.
const Profile = preload("res://addons/rendot/presentation/appearance_profile.gd")

static func motion_names(model, tag: String) -> Dictionary:
	var result := {}
	for clip: String in model.motions:
		var word := clip.get_file().to_lower().trim_suffix(".motion3.json")
		if not tag.is_empty(): word = word.trim_prefix(tag.to_lower() + "_")
		if word.is_valid_identifier(): result[word] = clip
	return result

static func costume(profile: Dictionary, selected: Array) -> Dictionary:
	for id in Profile.visible_attributes(profile, selected):
		if profile.flow.has(id): return profile.flow[id]
	return {}

static func _alias(profile: Dictionary, word: String) -> String:
	if word in profile.attributes or profile.get("motion_names", {}).has(word.to_lower()): return word
	var aliases: Dictionary = profile.get("aliases", {})
	if not aliases.is_empty():
		var base := word.rstrip("0123456789")
		return aliases.get(word, aliases.get(base, base))
	return word

static func choose(profile: Dictionary, previous: Array, requested: Array, check_costume := true) -> Dictionary:
	var optional := []
	var required := []
	var motions := []
	var names: Dictionary = profile.get("motion_names", {})
	for word in previous:
		var id := _alias(profile, word)
		if id in profile.attributes and id not in optional: optional.append(id)
	for word: String in requested:
		var remove := word.begins_with("-")
		var id := _alias(profile, word.trim_prefix("-"))
		if remove:
			optional.erase(id)
			required.erase(id)
			# config.speaking_attribute can itself be a motion.
			if names.has(id.to_lower()):
				while id.to_lower() in motions: motions.erase(id.to_lower())
		elif id == "null":
			for emotion in profile.groups.get("emotion", []):
				optional.erase(emotion)
				required.erase(emotion)
		elif id == "still":
			motions = [null]
		elif id in profile.attributes:
			if id not in required: required.append(id)
		elif names.has(id.to_lower()):
			if motions == [null]: motions.clear()
			motions.append(id.to_lower())
		# A separate speaker may also have attributes only its static sprite understands.
		elif profile.get("flow_actor") == profile.get("speaker"):
			return {"matches": false, "attributes": [], "error": "Unknown Flow attribute " + word}
	var choice := Profile.choose(profile, required, optional)
	choice.motions = []
	if not choice.matches or motions.is_empty() or not check_costume: return choice
	var active: Dictionary = costume(profile, choice.attributes).get("motion_attributes", {})
	for word in motions:
		if word != null and not active.has(word):
			choice.matches = false
			choice.error = "Motion %s is unavailable for this costume." % word
			return choice
		choice.motions.append(active.get(word) if word != null else null)
	return choice
