@tool
extends RefCounted
## Additional properties of native screen text and label widgets.
const KEYS := ["first_indent", "rest_indent", "newline_indent", "line_leading", "justify", "underline", "strikethrough", "vertical", "antialias", "adjust_spacing"]
const Flow = preload("res://addons/rendot/presentation/native_ui/paragraph_flow.gd")

static func error(key: String, value) -> String:
	if value == null: return ""
	if key in ["first_indent", "rest_indent", "line_leading"]:
		return "" if value is int else key + " requires an integer pixel distance."
	return "" if value is bool else key + " requires a Boolean."

static func raster_font(source: Font, properties: Dictionary) -> Font:
	# Never change a shared theme resource or another label's font cache.
	if source is FontVariation and source.base_font != null:
		var variation := source.duplicate() as FontVariation
		variation.base_font = raster_font(source.base_font, properties)
		return variation
	if not source is FontFile: return source
	var font := source.duplicate() as FontFile
	if properties.has("antialias"):
		font.antialiasing = TextServer.FONT_ANTIALIASING_GRAY if properties.antialias else TextServer.FONT_ANTIALIASING_NONE
		if not properties.antialias: font.multichannel_signed_distance_field = false
	if properties.get("adjust_spacing", false):
		# Keep advances in design pixels rather than rounding each glyph.
		font.keep_rounding_remainders = true
		font.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_ONE_QUARTER
	return font

static func set_content(label: RichTextLabel, source: String) -> void:
	var properties: Dictionary = label.get_meta("rendot_paragraph", {})
	var rendered := source
	if properties.get("underline", false): rendered = "[u]" + rendered + "[/u]"
	if properties.get("strikethrough", false): rendered = "[s]" + rendered + "[/s]"
	if rendered != source: label.set_meta("rendot_plain_caption", source)
	elif label.has_meta("rendot_plain_caption"): label.remove_meta("rendot_plain_caption")
	if label.text != rendered: label.text = rendered
	var custom: bool = properties.has("layout") or properties.get("vertical", false) or properties.get("first_indent", 0) != 0 or properties.get("rest_indent", 0) != 0
	var flow := label.get_node_or_null("ParagraphFlow") as Flow
	if custom and source == label.get_parsed_text():
		if flow == null:
			flow = Flow.new()
			flow.name = "ParagraphFlow"
			label.add_child(flow)
			flow.attach(label)
		flow.configure(source, properties)
	else:
		if flow != null: flow.detach()
		if custom and not label.has_meta("rendot_rich_flow_warning"):
			label.set_meta("rendot_rich_flow_warning", true)
			push_warning("Inline markup uses native rich text without paragraph balancing, indents or vertical flow: " + str(label.name))

static func apply(label: RichTextLabel, props: Dictionary) -> void:
	var fields := {}
	for key in KEYS:
		if props.has(key): fields[key] = props[key]
	if props.get("layout") in preload("res://addons/rendot/presentation/native_ui/text_breaks.gd").BALANCED: fields.layout = props.layout
	if fields.is_empty() and not label.has_meta("rendot_paragraph"): return
	if fields.get("justify", false):
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_FILL
		label.justification_flags = TextServer.JUSTIFICATION_WORD_BOUND | TextServer.JUSTIFICATION_KASHIDA | TextServer.JUSTIFICATION_SKIP_LAST_LINE
	if fields.is_empty(): label.remove_meta("rendot_paragraph")
	else: label.set_meta("rendot_paragraph", fields)
	set_content(label, label.get_meta("rendot_plain_caption", label.text))
