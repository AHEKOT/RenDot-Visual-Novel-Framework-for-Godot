@tool
extends RefCounted
## Stage labels share fonts, text tags and vertical layout with screen text.
const Paragraph = preload("res://addons/rendot/presentation/native_ui/paragraph_style.gd")
const Placement = preload("res://addons/rendot/presentation/stage_placement.gd")
const POSITION := ["pos", "anchor", "align", "offset", "xpos", "ypos", "xanchor", "yanchor", "xalign", "yalign", "xoffset", "yoffset", "xcenter", "ycenter", "xycenter", "xsize", "ysize", "xysize"]

static func supports(key) -> bool:
	return key in POSITION or key in Paragraph.KEYS or key in ["style", "substitute", "font", "size", "color", "kerning", "line_spacing", "bold", "italic", "outlines", "textalign", "text_align", "alt"]

static func options_error(options: Dictionary) -> String:
	for key in options:
		var value = options[key]
		if key in Paragraph.KEYS:
			var problem := Paragraph.error(key, value)
			if not problem.is_empty(): return problem
		if key in POSITION:
			var problem := Placement.properties_error({key:value})
			if not problem.is_empty(): return problem
		if key in ["substitute", "bold", "italic"] and not value is bool: return key + " requires a Boolean."
		if key == "size" and (not value is int or value <= 0): return "Text size requires a positive integer."
		if key in ["textalign", "text_align", "kerning", "line_spacing"] and not Placement.numeric(value): return key + " requires a number."
		if key == "outlines":
			var outline := preload("res://addons/rendot/presentation/native_ui/text_outline.gd").resolve(value, true)
			if outline.has("error"): return outline.error
	return ""

static func changed(node: Control, spec, host) -> bool:
	return spec is Dictionary and spec.has("text_image") and (node.get_meta("stage_text", {}) != spec or node.get_meta("stage_language", "") != host.prefs.language)

static func create(host, spec: Dictionary) -> RichTextLabel:
	var label := RichTextLabel.new()
	label.bbcode_enabled = true
	label.fit_content = true
	label.scroll_active = false
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.autowrap_mode = TextServer.AUTOWRAP_OFF
	var style := str(spec.kwargs.get("style", "default"))
	var properties := {}
	if style in ["centered_text", "centered_vtext"]:
		properties = {"xalign":0.5, "yalign":0.5, "textalign":0.5, "vertical":style == "centered_vtext"}
	properties.merge(host.style_properties(style, host.vm.variables), true)
	properties.merge(spec.kwargs, true)
	var appearance := {"size":22, "color":"#ffffff"}
	var placement := {}
	for key in properties:
		if key in POSITION: placement[key] = properties[key]
		elif supports(key): appearance[key] = properties[key]
	appearance["font"] = host.styled_font({"font":properties.font} if properties.has("font") else {}, "")
	preload("res://addons/rendot/presentation/native_ui/appearance.gd").apply(label, appearance)
	var content: String = spec.args[0]
	if properties.get("substitute", true):
		content = host.interpolate(host.translated(content), host.vm.variables, spec.substitutions)
	var plan: Array = host.reading_plan
	var auto_read: bool = host.reading_auto
	var rendered: String = host.format_text(content, host.vm.variables, false, label)
	host.reading_plan = plan
	host.reading_auto = auto_read
	Paragraph.set_content(label, rendered)
	var flow := label.get_node_or_null("ParagraphFlow")
	label.size = flow.natural_size() if flow else label.get_combined_minimum_size()
	label.set_meta("rendot_source_visual", true)
	label.set_meta("rendot_image_placement", Placement.normalize_properties(placement))
	label.set_meta("stage_text", spec.duplicate(true))
	label.set_meta("stage_language", host.prefs.language)
	return label
