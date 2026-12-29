@tool
extends RefCounted

const Syntax = preload("res://addons/rendot/extensions/text_decorators/syntax.gd")
const Settings = preload("res://addons/rendot/extensions/text_decorators/settings.gd")
const GlyphEffect = preload("res://addons/rendot/extensions/text_decorators/glyph_effect.gd")

var settings: Settings

func _init(configuration: Settings = null) -> void:
	settings = configuration if configuration != null else Settings.new()

func install(label: RichTextLabel, cps := 0.0) -> void:
	var effect = label.get_meta("rendot_decorator_effect") if label.has_meta("rendot_decorator_effect") else null
	if effect == null:
		effect = GlyphEffect.new()
		effect.label = weakref(label)
		label.install_effect(effect)
		label.set_meta("rendot_decorator_effect", effect)
	effect.settings = settings
	effect.characters_per_second = cps

func format_tag(raw: String, stack: Array) -> Dictionary:
	var tag := Syntax.tag(raw, settings)
	if tag.has("error") or tag.is_empty(): return tag
	if tag.has("paragraph"): return {"text": "\n", "count": 1}
	if tag.has("close"):
		if stack.is_empty() or stack.back().name != tag.close: return {"error": "Unmatched text decorator: " + raw}
		var entry: Dictionary = stack.pop_back()
		return {"text": entry.end}
	if not stack.is_empty() and stack.back().redacted:
		stack.append({"name": tag.open, "end": "", "redacted": true})
		return {"text": ""}
	var background := Syntax.VisualStyle.background(tag.effects)
	var opening := "[bgcolor=%s]" % background if not background.is_empty() else ""
	var closing := "[/bgcolor]" if not background.is_empty() else ""
	if not tag.effects.is_empty():
		opening += "[rendot_decorate data=%s]" % Syntax.encode_effects(tag.effects)
		closing = "[/rendot_decorate]" + closing
	# Godot runs inner effects first. Skip their extra glyph layers under a redaction.
	var redacted: bool = tag.effects.any(func(effect): return effect.kind == "redact")
	stack.append({"name": tag.open, "end": closing, "redacted": redacted})
	return {"text": opening}

func rich_text(source: String, label: RichTextLabel) -> String:
	install(label)
	var escaped := source.replace("{{", "\u0004")
	var stack := []
	var output := ""
	var cursor := 0
	for token in Syntax.tags.search_all(escaped):
		var value := format_tag(token.get_string(1), stack)
		if not value.has("text"): continue
		output += escaped.substr(cursor, token.get_start() - cursor) + value.text
		cursor = token.get_end()
	return (output + escaped.substr(cursor)).replace("\u0004", "{")
