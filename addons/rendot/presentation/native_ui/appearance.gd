@tool
extends RefCounted
## Resolved visual bindings. No source-language expressions are evaluated here.
const Paragraph = preload("res://addons/rendot/presentation/native_ui/paragraph_style.gd")
const KEYS := ["alt", "font", "size", "color", "bold", "italic", "language", "textalign", "text_align", "line_spacing", "text_font", "text_size", "text_color", "text_bold", "text_italic", "text_language", "spacing", "idle_color", "hover_color", "selected_color", "selected_idle_color", "selected_hover_color", "insensitive_color", "selected_insensitive_color", "text_idle_color", "text_hover_color", "text_selected_color", "text_selected_idle_color", "text_selected_hover_color", "text_insensitive_color", "text_selected_insensitive_color"]
const COLORS := {"color": ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_disabled_color", "rendot_disabled_color", "rendot_selected_disabled_color"], "idle_color": ["font_color"], "hover_color": ["font_hover_color", "font_focus_color"], "selected_color": ["font_pressed_color", "font_hover_pressed_color"], "selected_idle_color": ["font_pressed_color"], "selected_hover_color": ["font_hover_pressed_color"], "insensitive_color": ["font_disabled_color", "rendot_disabled_color"], "selected_insensitive_color": ["rendot_selected_disabled_color"]}
const TEXT_LAYOUT_KEYS := ["layout", "text_layout", "kerning", "text_kerning"]
const TEXT_PLACEMENT_KEYS := ["text_xalign", "text_yalign", "text_textalign", "text_text_align"]

static func normalized(properties: Dictionary) -> Dictionary:
	var result := properties.duplicate()
	for key in properties:
		if key.begins_with("text_") and key != "text_align": result[key.substr(5)] = properties[key]; result.erase(key)
	return result

static func apply(control: Control, properties: Dictionary, host = null) -> void:
	var previous: Dictionary = control.get_meta("rendot_visual_values", {})
	if previous == properties: return
	if not control.has_meta("rendot_original_theme_overrides"):
		var originals := {}
		for property in control.get_property_list():
			if str(property.name).begins_with("theme_override_"): originals[property.name] = control.get(property.name)
		control.set_meta("rendot_original_theme_overrides", originals)
		control.set_meta("rendot_original_text_options", {"alignment": control.get("horizontal_alignment" if control is RichTextLabel else "alignment")})
		if control is RichTextLabel or control is Button: control.set_meta("rendot_original_autowrap", control.autowrap_mode)
		if control is RichTextLabel: control.set_meta("rendot_original_justification", control.justification_flags)
		if control is RichTextLabel: control.set_meta("rendot_original_vertical_alignment", control.vertical_alignment)
		if control.has_method("separation"): control.set_meta("rendot_original_spacing", control.spacing)
	var original_overrides: Dictionary = control.get_meta("rendot_original_theme_overrides")
	for property in control.get_meta("rendot_owned_theme_overrides", []): control.set(property, original_overrides.get(property))
	var original_options: Dictionary = control.get_meta("rendot_original_text_options")
	if control is RichTextLabel or control is Button or control is LineEdit:
		control.set("horizontal_alignment" if control is RichTextLabel else "alignment", original_options.alignment)
	if control is RichTextLabel or control is Button: control.autowrap_mode = control.get_meta("rendot_original_autowrap", TextServer.AUTOWRAP_OFF)
	if control is RichTextLabel: control.justification_flags = control.get_meta("rendot_original_justification", control.justification_flags)
	if control is RichTextLabel: control.vertical_alignment = control.get_meta("rendot_original_vertical_alignment", VERTICAL_ALIGNMENT_TOP)
	if control.has_meta("rendot_original_spacing"): control.spacing = control.get_meta("rendot_original_spacing")
	control.remove_meta("rendot_base_font")
	control.set_meta("rendot_visual_values", properties.duplicate(true))
	var props := normalized(properties)
	if properties.has("alt") or previous.has("alt"):
		if not preload("res://addons/rendot/presentation/accessibility_text.gd").apply(control, properties.get("alt"), host): return
	if properties.get("text_yalign") != null and control is RichTextLabel:
		var vertical_value = properties.text_yalign
		if not (vertical_value is int or vertical_value is float) or float(vertical_value) not in [0.0, 0.5, 1.0]:
			if host != null: host.binding_failure("Native label text_yalign supports top (0.0), center (0.5) or bottom (1.0).")
			return
		control.vertical_alignment = VERTICAL_ALIGNMENT_TOP if vertical_value == 0 else VERTICAL_ALIGNMENT_CENTER if vertical_value == 0.5 else VERTICAL_ALIGNMENT_BOTTOM
	if properties.get("text_xalign") != null:
		var alignment_value = properties.text_xalign
		if not (alignment_value is int or alignment_value is float) or float(alignment_value) not in [0.0, 0.5, 1.0]:
			if host != null: host.binding_failure("Native button text_xalign supports left (0.0), center (0.5) or right (1.0).")
			return
		if not props.has("textalign") and not props.has("text_align"): props["text_align"] = alignment_value
	for key in props.keys():
		if props[key] == null: props.erase(key)
	if props.has("kerning") and not ((props.kerning is int or props.kerning is float) and is_finite(float(props.kerning))):
		if host != null: host.binding_failure("Text kerning requires a finite number.")
		return
	var rich := control is RichTextLabel
	if rich:
		for key in Paragraph.KEYS:
			var issue := Paragraph.error(key, props.get(key))
			if not issue.is_empty():
				if host != null: host.binding_failure(issue)
				return
	if props.has("outlines"):
		var resolved := preload("res://addons/rendot/presentation/native_ui/text_outline.gd").resolve(props.outlines, rich)
		if resolved.has("error"):
			if host != null: host.binding_failure(resolved.error)
			return
		for key in resolved.constants: control.add_theme_constant_override(key, resolved.constants[key])
		for key in resolved.colors: control.add_theme_color_override(key, resolved.colors[key])
		if rich:
			var base_box := control.get_theme_stylebox("normal") if control.has_theme_stylebox("normal") else StyleBoxEmpty.new()
			control.add_theme_stylebox_override("normal", preload("res://addons/rendot/presentation/native_ui/text_outline.gd").text_box(base_box, resolved))
	var raster: bool = rich and (props.has("antialias") or props.get("adjust_spacing", false))
	if props.has("font") or props.has("bold") or props.has("italic") or props.has("kerning") or props.has("line_leading") or raster:
		var font: Font = control.get_meta("rendot_base_font", control.get_theme_font("normal_font" if rich else "font"))
		if props.has("font"):
			if props.font is Font: font = props.font
			else:
				var path: String = str(props.font)
				if host != null and host.player != null: path = host.player.resolve_asset(path)
				if path.is_empty() or not ResourceLoader.exists(path, "Font"):
					if host != null: host.binding_failure("Missing native UI font: " + str(props.font))
					return
				font = load(path) as Font
		const Bitmap = preload("res://addons/rendot/presentation/bitmap_family.gd")
		if raster and not font is Bitmap: font = Paragraph.raster_font(font, props)
		control.set_meta("rendot_base_font", font)
		Bitmap.bind(control, font as Bitmap, props)
		if font is Bitmap: font = font.styled(props)
		elif props.get("bold", false) or props.get("italic", false) or props.has("kerning") or props.has("line_leading"):
			var variant := FontVariation.new()
			variant.base_font = font
			if props.has("line_leading"): variant.spacing_top = props.line_leading
			if props.get("bold", false): variant.variation_embolden = 0.8
			if props.get("italic", false): variant.variation_transform = Transform2D(Vector2(1, 0), Vector2(-0.2, 1), Vector2.ZERO)
			if props.has("kerning"):
				variant.spacing_glyph = roundi(float(props.kerning))
			font = variant
		for key in ["normal_font", "bold_font", "italics_font", "bold_italics_font"] if rich else ["font"]: control.add_theme_font_override(key, font)
	if props.has("size"):
		for key in ["normal_font_size", "bold_font_size", "italics_font_size", "bold_italics_font_size"] if rich else ["font_size"]: control.add_theme_font_size_override(key, int(props.size))
	for property in COLORS:
		if not props.has(property): continue
		var color := Color(str(props[property]))
		if rich:
			if property == "color": control.add_theme_color_override("default_color", color)
			var states: Array = ["normal", "hover", "pressed", "hover_pressed", "disabled", "rendot_selected_disabled"] if property == "color" else {"idle_color": ["normal"], "hover_color": ["hover"], "selected_color": ["pressed", "hover_pressed"], "selected_idle_color": ["pressed"], "selected_hover_color": ["hover_pressed"], "insensitive_color": ["disabled"], "selected_insensitive_color": ["rendot_selected_disabled"]}[property]
			for state in states: control.add_theme_color_override("rendot_text_" + state, color)
		else:
			for key in COLORS[property]: control.add_theme_color_override(key, color)
			if control is LineEdit and property in ["color", "idle_color"]: control.add_theme_color_override("font_uneditable_color", color)
	if props.has("textalign") or props.has("text_align"):
		var value := float(props.get("textalign", props.get("text_align", 0)))
		var alignment := HORIZONTAL_ALIGNMENT_LEFT if value < 0.25 else HORIZONTAL_ALIGNMENT_RIGHT if value > 0.75 else HORIZONTAL_ALIGNMENT_CENTER
		if rich: control.horizontal_alignment = alignment
		elif control is Button or control is LineEdit: control.alignment = alignment
	if props.has("line_spacing") and rich: control.add_theme_constant_override("line_separation", int(props.line_spacing))
	if (rich or control is Button) and props.has("layout"):
		var layout: String = str(props.layout)
		if layout not in preload("res://addons/rendot/presentation/native_ui/text_breaks.gd").LAYOUTS:
			if host != null: host.binding_failure("Unknown native text layout: " + layout)
			return
		control.set_meta("rendot_text_layout", layout)
		control.autowrap_mode = TextServer.AUTOWRAP_OFF if layout == "nobreak" else TextServer.AUTOWRAP_WORD
	elif (rich or control is Button) and (previous.has("layout") or previous.has("text_layout")):
		control.remove_meta("rendot_text_layout")
	if (properties.has("language") or previous.has("language")) and (rich or control is Button or control is LineEdit):
		if not control.has_meta("rendot_original_language"): control.set_meta("rendot_original_language", control.language)
		var mode: String = props.get("language", "")
		control.language = control.get_meta("rendot_original_language")
		if mode == "anywhere": control.set_meta("rendot_break_anywhere", true)
		elif control.has_meta("rendot_break_anywhere"): control.remove_meta("rendot_break_anywhere")
		if mode.begins_with("japanese-"): control.language = "ja"
		elif mode == "korean-with-spaces": control.language = "ko"
		elif mode == "thaic90": control.language = "th"
		elif mode == "anywhere" and (rich or control is Button) and control.get_meta("rendot_text_layout", "greedy") != "nobreak":
			control.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	if rich: Paragraph.apply(control, props)
	if props.has("spacing"):
		if control.has_method("separation"): control.spacing = Vector2.ONE * float(props.spacing)
		else: control.add_theme_constant_override("separation", int(props.spacing))
	for key in ["first_spacing", "xspacing", "yspacing"]:
		if props.has(key) and not props[key] is int:
			if host != null: host.binding_failure(key + " requires an integer pixel distance or None.")
			return
	if properties.has("first_spacing") or previous.has("first_spacing"):
		control.set_meta("rendot_first_spacing", props.get("first_spacing"))
	if control.has_meta("rendot_grid_spacing"): control.remove_meta("rendot_grid_spacing")
	if props.has("xspacing") or props.has("yspacing"):
		var gap: Vector2 = control.separation()
		control.set_meta("rendot_grid_spacing", Vector2(props.get("xspacing", gap.x), props.get("yspacing", gap.y)))
	control.update_minimum_size()
	var owned: Array[String] = []
	for property in control.get_property_list():
		if str(property.name).begins_with("theme_override_") and control.get(property.name) != original_overrides.get(property.name): owned.append(property.name)
	control.set_meta("rendot_owned_theme_overrides", owned)
	var state_style := control.get_node_or_null("StateStyle")
	if state_style != null: state_style.refresh(true)
	if control is BaseButton: update_disabled_color(control)
	if control is Container: control.queue_sort()

static func update_disabled_color(control: BaseButton) -> void:
	var key := "rendot_selected_disabled_color" if control.button_pressed else "rendot_disabled_color"
	if control.has_theme_color(key):
		var color := control.get_theme_color(key)
		if control.get_theme_color("font_disabled_color") != color: control.add_theme_color_override("font_disabled_color", color)
