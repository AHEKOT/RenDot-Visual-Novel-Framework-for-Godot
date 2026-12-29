@tool
extends RefCounted
## Canonical dialogue spelling used by translation IDs and script queries.

static func quote(text: String) -> String:
	var encoded := text.replace("\\", "\\\\").replace("\n", "\\n").replace('"', '\\"')
	return '"' + RegEx.create_from_string("(?<= ) ").sub(encoded, "\\ ", true) + '"'

static func say(line: Dictionary, explicit := false, transition := "", multiple := "") -> String:
	var words := PackedStringArray()
	if line.has("name"): words.append(quote(line.name))
	elif not line.get("who", "").is_empty(): words.append(line.who)
	words.append_array(PackedStringArray(line.get("attributes", [])))
	if not line.get("temporary_attributes", []).is_empty():
		words.append("@")
		words.append_array(PackedStringArray(line.temporary_attributes))
	words.append(quote(line.text))
	if not line.get("interact", true): words.append("nointeract")
	if explicit: words.append("id " + line.identifier)
	if not multiple.is_empty(): words.append("(multiple=" + multiple + ")")
	if not transition.is_empty(): words.append("with " + transition)
	return " ".join(words)

static func statement(line: Dictionary, explicit: bool) -> String:
	var transition := ""
	if line.has("transition"):
		transition = preload("res://addons/rendot/language/native_writer.gd").new().expression(line.transition)
	return say(line, explicit, transition, str(line.get("multiple", "")))
