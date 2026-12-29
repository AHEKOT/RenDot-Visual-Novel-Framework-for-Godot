@tool
extends RefCounted
## Split substituted source text into visible markup and plain speech.
static func has_done(text: String) -> bool:
	return text.contains("{done}") and text.replace("{{", "\u0004").contains("{done}")

static func split(text: String, reserve_layout := false) -> Dictionary:
	var source := text.replace("{{", "\u0004")
	var visible := ""
	var spoken := ""
	var active := false
	var done := false
	var stack: Array[String] = []
	var cursor := 0
	for token in RegEx.create_from_string("\\{([^}]+)\\}").search_all(source):
		var plain := source.substr(cursor, token.get_start() - cursor)
		if (not done or reserve_layout) and "alt" not in stack: visible += plain
		if not done and "noalt" not in stack: spoken += plain
		cursor = token.get_end()
		var tag := token.get_string(1)
		var key := tag.get_slice("=", 0)
		if tag == "done":
			active = true
			if not done and reserve_layout: visible += token.get_string()
			done = true
		elif key in ["alt", "noalt", "/alt", "/noalt"]:
			active = true
			if tag.contains("="): return {"error": "Speech text tags do not take arguments: " + tag}
			if key.begins_with("/"):
				if stack.is_empty() or stack.back() != key.substr(1): return {"error": "Unmatched speech text tag: " + tag}
				stack.pop_back()
			else: stack.append(key)
		elif not done or reserve_layout:
			if "alt" not in stack: visible += token.get_string()
			elif key in ["w", "p", "nw", "fast"]:
				# Dialogue control tags apply even inside invisible alternatives.
				visible += token.get_string().replace("{p", "{w") if key == "p" else token.get_string()
			if not done and tag == "fast":
				active = true
				spoken = ""
			if not done and key == "p" and "noalt" not in stack: spoken += "\n\n"
	var tail := source.substr(cursor)
	if (not done or reserve_layout) and "alt" not in stack: visible += tail
	if not done and "noalt" not in stack: spoken += tail
	# Open tags extend through the end of the text, as in ordinary source tags.
	return {"visible": visible, "spoken": spoken.replace("\u0004", "{"), "active": active}
