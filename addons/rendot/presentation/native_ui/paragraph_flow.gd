@tool
extends Control
## TextServer supplies Unicode break positions and upright vertical glyphs.
## The original RichTextLabel owns the caption, theme and reveal cursor.
const TextBreaks = preload("res://addons/rendot/presentation/native_ui/text_breaks.gd")
var label: RichTextLabel
var source := ""
var caption := ""
var style := {}
var vertical := false
var original_fit := true
var original_modulate := Color.WHITE
var lines := []
var extent := Vector2.ZERO
var unwrapped := Vector2.ZERO
var measured := []
var cursor := -1

func attach(parent: RichTextLabel) -> void:
	label = parent
	mouse_filter = MOUSE_FILTER_IGNORE
	original_fit = label.fit_content
	original_modulate = label.self_modulate
	label.fit_content = false
	label.self_modulate.a = 0
	self_modulate = original_modulate
	label.resized.connect(reflow)
	label.theme_changed.connect(invalidate)
	label.set_meta("rendot_paragraph_flow", self)

func detach() -> void:
	label.resized.disconnect(reflow)
	label.theme_changed.disconnect(invalidate)
	label.remove_meta("rendot_paragraph_flow")
	label.fit_content = original_fit
	label.self_modulate = original_modulate
	label.remove_child(self)
	queue_free()

func configure(value: String, properties: Dictionary) -> void:
	caption = label.text
	if source == value and style == properties: return
	source = value
	style = properties
	vertical = style.get("vertical", false)
	invalidate()

func invalidate() -> void:
	unwrapped = Vector2.ZERO
	measured.clear()
	label.update_minimum_size()
	queue_redraw()

func reflow() -> void:
	size = label.size
	queue_redraw()

func _process(_delta: float) -> void:
	# Catalogs and Godot bindings can update the native label directly.
	if caption != label.text:
		load("res://addons/rendot/presentation/native_ui/paragraph_style.gd").set_content(label, label.text)
	if label.visible_characters != cursor: queue_redraw()

func shape(value: String) -> TextLine:
	var line := TextLine.new()
	line.orientation = TextServer.ORIENTATION_VERTICAL if vertical else TextServer.ORIENTATION_HORIZONTAL
	line.add_string(value, label.get_theme_font("normal_font"), label.get_theme_font_size("normal_font_size"), label.language)
	return line

func natural_size() -> Vector2:
	var box := label.get_theme_stylebox("normal")
	var axis := int(vertical)
	if unwrapped == Vector2.ZERO: unwrapped = unwrapped_size(axis)
	var result := unwrapped
	if not measured.is_empty(): result[1 - axis] = extent[1 - axis]
	return result + box.get_minimum_size()

func unwrapped_size(axis: int) -> Vector2:
	var result := Vector2.ZERO
	var rows := source.split("\n")
	for index in rows.size():
		var metrics := shape(rows[index] if not rows[index].is_empty() else " ").get_size()
		result[axis] = maxf(result[axis], metrics[axis] + indent(index))
		result[1 - axis] += metrics[1 - axis]
	result[1 - axis] += (rows.size() - 1) * label.get_theme_constant("line_separation")
	return result

func indent(paragraph: int) -> float:
	return style.get("first_indent", 0) if paragraph == 0 or style.get("newline_indent", false) else style.get("rest_indent", 0)

func breaks(text: String, first: float, rest: float) -> PackedInt32Array:
	if text.is_empty() or label.get_meta("rendot_text_layout", "greedy") == "nobreak": return [0, text.length()]
	var server := TextServerManager.get_primary_interface()
	var line := shape(text)
	var flags := TextServer.BREAK_GRAPHEME_BOUND if label.get_meta("rendot_break_anywhere", false) else TextServer.BREAK_WORD_BOUND
	var layout: String = label.get_meta("rendot_text_layout", "greedy")
	if layout in TextBreaks.BALANCED:
		return TextBreaks.balanced(text, line, flags, maxf(1, first), maxf(1, rest), layout)
	var ranges := server.shaped_text_get_line_breaks_adv(line.get_rid(), [maxf(1, first)], 0, true, flags)
	if ranges.size() < 2: return [0, text.length()]
	if ranges[1] < text.length():
		ranges.append_array(server.shaped_text_get_line_breaks(line.get_rid(), maxf(1, rest), ranges[1], flags))
	return ranges

func measure(available: float) -> Vector2:
	var axis := int(vertical)
	var padding := label.get_theme_stylebox("normal").get_minimum_size()
	var limit := maxf(1, available - padding[axis])
	var key := [limit, label.horizontal_alignment, label.get_meta("rendot_text_layout", "greedy"), label.language, label.get_meta("rendot_break_anywhere", false)]
	if measured == key: return extent + padding
	measured = key
	lines.clear()
	var old := extent
	extent = Vector2.ZERO
	var offset := 0
	var paragraphs := source.split("\n")
	var rest: float = style.get("rest_indent", 0)
	for index in paragraphs.size():
		var text: String = paragraphs[index]
		var first := indent(index)
		var ranges := breaks(text, limit - first, limit - rest)
		for part in range(0, ranges.size(), 2):
			var fragment := text.substr(ranges[part], ranges[part + 1] - ranges[part]).rstrip(" \t")
			var start := first if part == 0 else rest
			var line := shape(fragment if not fragment.is_empty() else " ")
			var width := line.get_size()[axis]
			var remaining := maxf(0, limit - start - width)
			match label.horizontal_alignment:
				HORIZONTAL_ALIGNMENT_CENTER: start += remaining * 0.5
				HORIZONTAL_ALIGNMENT_RIGHT: start += remaining
				HORIZONTAL_ALIGNMENT_FILL:
					if part + 2 < ranges.size():
						line.alignment = HORIZONTAL_ALIGNMENT_FILL
						line.width = maxf(1, limit - start)
			if not lines.is_empty(): extent[1 - axis] += label.get_theme_constant("line_separation")
			lines.append({"line":line, "start":start, "cross":extent[1 - axis], "index":offset + ranges[part], "value":fragment})
			extent[axis] = maxf(extent[axis], start + line.get_size()[axis])
			extent[1 - axis] += line.get_size()[1 - axis]
		offset += text.length() + 1
	if old != extent:
		label.update_minimum_size()
		if label.get_parent() is Container: label.get_parent().queue_sort()
	queue_redraw()
	return extent + padding

func line_origin(row: Dictionary) -> Vector2:
	var box := label.get_theme_stylebox("normal")
	if vertical: return box.get_offset() + Vector2(extent.x - row.cross - row.line.get_size().x, row.start)
	var cross: float = row.cross
	var extra := maxf(0, label.size.y - box.get_minimum_size().y - extent.y)
	if label.vertical_alignment == VERTICAL_ALIGNMENT_CENTER: cross += extra * 0.5
	elif label.vertical_alignment == VERTICAL_ALIGNMENT_BOTTOM: cross += extra
	return box.get_offset() + Vector2(row.start, cross)

func _draw() -> void:
	if not is_instance_valid(label): return
	cursor = label.visible_characters
	var box := label.get_theme_stylebox("normal")
	draw_style_box(box, Rect2(Vector2.ZERO, label.size))
	measure(label.size[int(vertical)])
	var color := label.get_theme_color("default_color")
	var outline := label.get_theme_constant("outline_size")
	for row in lines:
		if cursor >= 0 and cursor <= row.index: break
		var line: TextLine = row.line
		if cursor >= 0 and cursor < row.index + row.value.length(): line = shape(row.value.left(cursor - row.index))
		var pos := line_origin(row)
		var shadow := label.get_theme_color("font_shadow_color")
		if shadow.a > 0:
			var offset := Vector2(label.get_theme_constant("shadow_offset_x"), label.get_theme_constant("shadow_offset_y"))
			var border := label.get_theme_constant("shadow_outline_size")
			if border > 0: line.draw_outline(get_canvas_item(), pos + offset, border, shadow)
			line.draw(get_canvas_item(), pos + offset, shadow)
		if outline > 0: line.draw_outline(get_canvas_item(), pos, outline, label.get_theme_color("font_outline_color"))
		line.draw(get_canvas_item(), pos, color)
		for key in ["underline", "strikethrough"]:
			if not style.get(key, false): continue
			var side := line.get_line_ascent() + line.get_line_underline_position() if key == "underline" else line.get_line_ascent() * 0.6
			var origin := pos + (Vector2.RIGHT if vertical else Vector2.DOWN) * side
			draw_line(origin, origin + (Vector2.DOWN if vertical else Vector2.RIGHT) * line.get_size()[int(vertical)], color, maxf(1, line.get_line_underline_thickness()))
