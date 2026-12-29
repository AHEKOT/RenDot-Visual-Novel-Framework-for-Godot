@tool
extends RefCounted
## Choose full-paragraph line breaks using Godot's shaped glyph advances.
const BALANCED := ["tex", "subtitle", "tex-subtitle"]
const LAYOUTS := BALANCED + ["greedy", "nobreak"]

static func balanced(text: String, line: TextLine, flags: int, first: float, rest: float, layout: String) -> PackedInt32Array:
	if text.is_empty() or line.get_size()[int(line.orientation)] <= first: return [0, text.length()]
	var server := TextServerManager.get_primary_interface()
	var rid := line.get_rid()
	# Asking TextServer for the narrowest lines keeps Unicode word and
	# grapheme boundaries, including scripts without space separators.
	var pieces := server.shaped_text_get_line_breaks(rid, 1, 0, flags)
	var ends := PackedInt32Array([0])
	for i in range(1, pieces.size(), 2):
		var at := pieces[i]
		if at <= ends[-1] or at >= text.length() or text[at] in [" ", "\t"]: continue
		ends.append(at)
	ends.append(text.length())
	if ends.size() == 2: return ends

	# Glyphs can be in visual order (RTL). Accumulate in source order so
	# ranges also index the original caption and its reveal cursor.
	var widths := PackedFloat64Array()
	widths.resize(text.length() + 1)
	for glyph in server.shaped_text_get_glyphs(rid):
		if glyph.start >= 0 and glyph.start < text.length():
			widths[glyph.start + 1] += glyph.advance * glyph.repeat
	for i in text.length(): widths[i + 1] += widths[i]

	var costs := PackedFloat64Array()
	var previous := PackedInt32Array()
	costs.resize(ends.size())
	previous.resize(ends.size())
	for end in range(1, ends.size()):
		var trimmed := ends[end]
		while trimmed > ends[end - 1] and text[trimmed - 1] in [" ", "\t"]: trimmed -= 1
		costs[end] = INF
		for start in range(end - 1, -1, -1):
			var available := first if start == 0 else rest
			var width := ceilf(widths[trimmed] - widths[ends[start]])
			if width > available and start < end - 1:
				if start == 0 or first <= rest or width > first: break
				continue
			# An indivisible word may overflow. Never split it just to
			# improve the score. TeX leaves the final line ragged.
			var slack := 0.0 if layout == "tex" and end == ends.size() - 1 else maxf(0, available - width)
			var cost := costs[start] + slack * slack
			if cost <= costs[end]:
				costs[end] = cost
				previous[end] = start

	var result := PackedInt32Array()
	var index := ends.size() - 1
	while index > 0:
		result.append(ends[index])
		index = previous[index]
		result.append(ends[index])
	result.reverse()
	return result

# A Button draws its own caption. Keep the unbroken value for translation,
# speech and later resizes, and let the theme draw all button states.
static func caption(button: Button) -> String:
	var saved: Dictionary = button.get_meta("rendot_wrapped_caption", {})
	if not saved.is_empty() and saved.display == button.text: return saved.source
	return button.text

static func wrap_button(button: Button, available: float) -> void:
	var layout: String = button.get_meta("rendot_text_layout", "greedy")
	var source := caption(button)
	if layout not in BALANCED or source.is_empty() or available <= 0:
		if button.has_meta("rendot_wrapped_caption"):
			button.remove_meta("rendot_wrapped_caption")
			if button.text != source: button.text = source
		return
	var font := button.get_theme_font("font")
	var size := button.get_theme_font_size("font_size")
	var limit := available - button.get_theme_stylebox("normal").get_minimum_size().x
	if button.icon and button.icon_alignment != HORIZONTAL_ALIGNMENT_CENTER:
		limit -= button.icon.get_width() + button.get_theme_constant("h_separation")
	limit = maxf(1, limit)
	var flags := TextServer.BREAK_GRAPHEME_BOUND if button.get_meta("rendot_break_anywhere", false) else TextServer.BREAK_WORD_BOUND
	var key := [source, layout, limit, font, size, button.language, flags]
	var saved: Dictionary = button.get_meta("rendot_wrapped_caption", {})
	if saved.get("key") == key and button.text == saved.display: return
	var rows := PackedStringArray()
	for paragraph in source.split("\n"):
		var line := TextLine.new()
		line.add_string(paragraph, font, size, button.language)
		var spans := balanced(paragraph, line, flags, limit, limit, layout)
		for i in range(0, spans.size(), 2):
			var part := paragraph.substr(spans[i], spans[i + 1] - spans[i])
			rows.append(part.rstrip(" \t") if spans[i + 1] < paragraph.length() else part)
	var display := "\n".join(rows)
	button.set_meta("rendot_wrapped_caption", {"key":key, "source":source, "display":display})
	if button.text != display: button.text = display
