@tool
extends RefCounted
## Native alternative names and the framework's self-voicing text extraction.
static func store_tags(control: Control, parsed: Dictionary) -> void:
	if control == null: return
	if parsed.get("active", false): control.set_meta("rendot_spoken_text", parsed.spoken)
	elif control.has_meta("rendot_spoken_text"): control.remove_meta("rendot_spoken_text")

static func apply(control: Control, value, host = null) -> bool:
	if value != null and not value is String:
		if host != null: host.binding_failure("Alternative text requires a string or None.")
		return false
	if not control.has_meta("rendot_original_alt"):
		control.set_meta("rendot_original_alt", {"name": control.accessibility_name, "explicit": control.get_meta("rendot_alt_defined", false)})
	var original: Dictionary = control.get_meta("rendot_original_alt")
	control.accessibility_name = original.name if value == null else value
	control.set_meta("rendot_alt_defined", original.explicit if value == null else true)
	return true

static func text(control: Control, player = null, include_hidden := false) -> String:
	if not is_instance_valid(control): return ""
	if not include_hidden and (not control.visible or control.is_inside_tree() and not control.is_visible_in_tree()): return ""
	var parts: Array[String] = []
	if control.has_meta("rendot_spoken_text") and not (control is LineEdit and control.secret): parts.append(control.get_meta("rendot_spoken_text"))
	elif control is RichTextLabel: parts.append(control.get_parsed_text())
	elif control is Button: parts.append(preload("res://addons/rendot/presentation/native_ui/text_breaks.gd").caption(control))
	elif control is Label: parts.append(control.text)
	elif control is LineEdit and not control.secret: parts.append(control.text)
	for child in preload("res://addons/rendot/presentation/native_ui/child_order.gd").children(control):
		if child is Control and not child.get_meta("rendot_background", false) and not child.get_meta("rendot_decoration", false) and not child.get_meta("rendot_button_artwork", false):
			parts.append(text(child, player))
	parts = parts.filter(func(value): return not value.strip_edges().is_empty())
	var result := ": ".join(parts)
	if control.get_meta("rendot_alt_defined", false) or not control.accessibility_name.is_empty():
		var alternative: String = player.translated(control.accessibility_name) if player != null else control.accessibility_name
		return alternative.replace("[text]", result)
	return result
