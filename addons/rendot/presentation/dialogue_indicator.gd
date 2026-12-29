extends RefCounted
## A character's click prompt belongs to the visible text, never to saved story state.
var marker: Control
var active_kind := ""
var options := {}

func clear() -> void:
	if is_instance_valid(marker):
		marker.hide()
		marker.queue_free()
	marker = null
	active_kind = ""

func configure(properties: Dictionary) -> void:
	clear()
	options = properties if properties.has("ctc") or properties.has("ctc_pause") or properties.has("ctc_timedpause") else {}

func update(player) -> void:
	if options.is_empty(): return
	var reading = player.reading
	var kind := ""
	if reading.complete:
		if not reading.no_wait: kind = "ctc"
	elif reading.index < reading.phases.size():
		var phase: Dictionary = reading.phases[reading.index]
		if reading.visible >= phase.end and phase.wait != 0:
			kind = "ctc_timedpause" if phase.wait > 0 and options.get("ctc_timedpause") != null else "ctc_pause"
	var image = options.get(kind)
	if image == null or image is Dictionary and image.get("constructor") == "Null":
		clear()
		return
	var label: RichTextLabel = player.nvl_text if player.nvl_text.visible else player.dialogue_text
	for current in player.system_screens.current_texts:
		if is_instance_valid(current) and current.is_visible_in_tree():
			label = current
			break
	if not label.is_visible_in_tree():
		clear()
		return
	var fixed: bool = options.get("ctc_position") == "fixed"
	var parent: Control = player.ui if fixed else label
	if kind != active_kind or not is_instance_valid(marker) or marker.get_parent() != parent:
		clear()
		var plan: Array = player.reading_plan
		var automatic: bool = player.reading_auto
		marker = player.displayable(image)
		player.reading_plan = plan
		player.reading_auto = automatic
		if not is_instance_valid(marker): return
		active_kind = kind
		marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
		marker.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
		parent.add_child(marker)
		if marker is ColorRect and marker.size == player.design_size and not fixed:
			marker.size = Vector2.ONE * label.get_theme_font_size("normal_font_size")
	if fixed: return
	var count := mini(label.get_total_character_count(), label.visible_characters) if label.visible_characters >= 0 else label.get_total_character_count()
	if label.has_meta("rendot_paragraph_flow"):
		var flow = label.get_meta("rendot_paragraph_flow")
		flow.measure(label.size[int(flow.vertical)])
		for i in range(flow.lines.size() - 1, -1, -1):
			var row: Dictionary = flow.lines[i]
			if row.index >= count and i > 0: continue
			var origin: Vector2 = flow.line_origin(row)
			var prefix: String = row.value.left(maxi(0, count - row.index))
			var size: Vector2 = row.line.get_size()
			var advance := size[int(flow.vertical)]
			if prefix != row.value: advance = flow.shape(prefix).get_size()[int(flow.vertical)] if not prefix.is_empty() else 0
			if flow.vertical:
				marker.position = origin + Vector2((size.x - marker.size.x) * 0.5, advance)
			else:
				if origin.x + advance + marker.size.x > label.size.x and options.get("ctc_position") != "nestled-close":
					origin = Vector2(0, origin.y + size.y)
					advance = 0
				marker.position = origin + Vector2(advance, (size.y - marker.size.y) * 0.5)
			break
		return
	var line := maxi(0, label.get_character_line(maxi(0, count - 1)))
	var width := float(label.get_line_width(line))
	var span := label.get_line_range(line)
	if count < span.y:
		var partial := label.get_parsed_text().substr(span.x, maxi(0, count - span.x))
		width = label.get_theme_font("normal_font").get_string_size(partial, HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size("normal_font_size")).x
	var y := float(label.get_line_offset(line))
	var height := float(label.get_line_height(line))
	if width + marker.size.x > label.size.x and options.get("ctc_position") != "nestled-close":
		y += height
		width = 0.0
	marker.position = Vector2(width, y + (height - marker.size.y) * 0.5)
