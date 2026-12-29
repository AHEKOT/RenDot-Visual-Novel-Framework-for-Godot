@tool
extends Window

const Agent = preload("res://addons/rendot/extensions/localization_mcp/agent.gd")
const Catalog = preload("res://addons/rendot/editor/localization_catalog.gd")
const WORK_AREA_FRACTION := 0.82
const STAGES := {
	"preparing": "Preparing translation",
	"translating": "Translating",
	"reviewing": "Reviewing",
	"revising": "Revising",
	"paused": "Paused",
	"finished": "Translation run complete",
	"drafts_saved": "Drafts saved",
	"review_passed": "Review passed",
	"review_changes": "Review needs changes",
}

var panel: Control
var agent: RefCounted
var language_label: Label
var phase_label: Label
var detail_label: Label
var timestamp_label: Label
var open_entry: Button
var close_button: Button
var story_bar: ProgressBar
var interface_bar: ProgressBar
var story_count: Label
var interface_count: Label
var scene_meter: VBoxContainer
var scene_bar: ProgressBar
var scene_count: Label
var frame: PanelContainer
var inset: MarginContainer
var content: VBoxContainer
var lines: VBoxContainer
var lines_scroll: ScrollContainer
var line_rows: VBoxContainer
var line_limit: Label
var line_heading: Label
var shown_lines := {}
var counted_scene := ""
var compact := false
var jump_id := ""
var locale := ""
var registration := ""
var active_runs := {}
var label_style := StyleBoxEmpty.new()
var rule_style := StyleBoxLine.new()

func setup(localization: Control, backend: RefCounted) -> void:
	panel = localization
	agent = backend
	hide()

func _ready() -> void:
	title = "Translation Progress"
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	transient = true
	exclusive = false
	wrap_controls = false
	close_requested.connect(hide)
	window_input.connect(func(event: InputEvent):
		if event.is_action_pressed("ui_cancel"):
			set_input_as_handled()
			hide())

	frame = PanelContainer.new()
	add_child(frame)
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var surface := StyleBoxFlat.new()
	surface.bg_color = editor_color("base_color", Color("#282b33"))
	frame.add_theme_stylebox_override("panel", surface)
	rule_style.color = Color(editor_color("font_color", Color("#edf0f7")), 0.16)
	rule_style.thickness = panel.px(1)
	inset = MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		inset.add_theme_constant_override("margin_" + side, panel.px(14))
	frame.add_child(inset)
	content = panel.stack(inset, 10)

	var heading := HBoxContainer.new()
	heading.add_theme_constant_override("separation", panel.px(10))
	content.add_child(heading)
	phase_label = label(heading, "")
	phase_label.add_theme_font_size_override("font_size", panel.px(14))
	detail_label = label(heading, "")
	detail_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	language_label = label(heading, "")
	language_label.modulate.a = 0.82

	var meters := HBoxContainer.new()
	meters.add_theme_constant_override("separation", panel.px(16))
	content.add_child(meters)
	scene_meter = meter_column(meters)
	var story := meter_column(meters)
	var interface := meter_column(meters)
	scene_count = meter_heading(scene_meter, "Scene")
	story_count = meter_heading(story, "Story")
	interface_count = meter_heading(interface, "Interface")
	scene_bar = meter(scene_meter, "Current scene progress")
	story_bar = meter(story, "Story translation progress")
	interface_bar = meter(interface, "Interface translation progress")

	lines = panel.stack(content, 6)
	lines.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var column_inset := MarginContainer.new()
	lines.add_child(column_inset)
	var columns := line_columns(column_inset, "Speaker")
	var original_heading := line_text(columns, "Original")
	line_heading = line_text(columns, "Translation")
	original_heading.modulate.a = 0.82
	line_heading.modulate.a = 0.82
	lines_scroll = ScrollContainer.new()
	lines_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	lines_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE
	lines_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lines.add_child(lines_scroll)
	column_inset.add_theme_constant_override("margin_right", ceili(lines_scroll.get_v_scroll_bar().get_combined_minimum_size().x))
	line_rows = panel.stack(lines_scroll, 3)
	line_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line_limit = label(lines, "", true)
	line_limit.modulate.a = 0.82
	lines.hide()

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", panel.px(10))
	content.add_child(footer)
	open_entry = panel.button(footer, "Open in Localization", jump)
	timestamp_label = label(footer, "")
	timestamp_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	timestamp_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	timestamp_label.modulate.a = 0.82
	close_button = panel.button(footer, "Close", hide)

	panel.localization_agent_changed.connect(refresh_if_visible)
	agent.progress_reported.connect(on_progress_reported)
	size_changed.connect(func(): update_density(size.y))

func editor_color(key: String, fallback: Color) -> Color:
	return panel.get_theme_color(key, "Editor") if panel.has_theme_color(key, "Editor") else fallback

func label(parent: Control, text: String, wrap := false) -> Label:
	var result: Label = panel.label(parent, text, wrap)
	result.add_theme_stylebox_override("normal", label_style)
	if compact: set_label_density(result)
	return result

func meter_column(parent: Control) -> VBoxContainer:
	var column: VBoxContainer = panel.stack(parent, 4)
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return column

func meter_heading(column: VBoxContainer, caption: String) -> Label:
	var heading := HBoxContainer.new()
	heading.add_theme_constant_override("separation", panel.px(4))
	column.add_child(heading)
	label(heading, caption).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var count := label(heading, "")
	count.modulate.a = 0.82
	return count

func meter(parent: Control, caption: String) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.custom_minimum_size.y = panel.px(4)
	bar.accessibility_name = caption
	bar.show_percentage = false
	bar.tooltip_text = "Counts include AI drafts and current saved translations."
	var track := StyleBoxFlat.new()
	track.bg_color = editor_color("dark_color_3", Color("#181a21"))
	track.set_corner_radius_all(panel.px(3))
	var fill := track.duplicate() as StyleBoxFlat
	fill.bg_color = editor_color("accent_color", Color("#76a9ff"))
	bar.add_theme_stylebox_override("background", track)
	bar.add_theme_stylebox_override("fill", fill)
	parent.add_child(bar)
	return bar

func on_progress_reported(target_locale: String, phase: String) -> void:
	var key := [panel.registration, target_locale]
	if phase in ["paused", "finished"]:
		active_runs.erase(key)
	else:
		var starting := phase == "preparing" or not active_runs.has(key)
		active_runs[key] = true
		if starting:
			locale = target_locale
			registration = panel.registration
			if not visible:
				var requested := opening_size()
				min_size = Vector2i(panel.px(480), panel.px(260)).min(requested)
				update_density(requested.y)
				popup_centered_clamped(requested, WORK_AREA_FRACTION)
			refresh()
			return
	if target_locale == locale: refresh_if_visible(false)

func refresh_if_visible(recount := true) -> void:
	if not visible: return
	if panel.config == null or panel.registration != registration:
		hide()
		return
	refresh(recount)

func refresh(recount := true) -> void:
	var catalog: Translation = panel.config.translation_catalogs.get(agent.catalog_key(locale))
	var state: Dictionary = agent.load_state(locale)
	var history: Array = state.get("activity", [])
	var current: Dictionary = history.front() if not history.is_empty() else {}
	var phase: String = current.get("phase", "")
	language_label.text = Catalog.locale_name(locale)
	line_heading.text = language_label.text + " translation"
	phase_label.text = "Progress unavailable" if state.has("error") else STAGES.get(phase, "Waiting for translation")
	var color := editor_color("font_color", Color("#edf0f7"))
	match phase:
		"preparing", "translating", "reviewing": color = editor_color("accent_color", Color("#76a9ff"))
		"revising", "review_changes": color = editor_color("warning_color", Color("#f3bd73"))
		"review_passed", "finished": color = editor_color("success_color", Color("#7bd3a6"))
	phase_label.add_theme_color_override("font_color", color)
	detail_label.text = state.get("error", event_details(current))
	detail_label.tooltip_text = detail_label.text
	timestamp_label.text = "Updated " + local_time(current.at) if current.has("at") else ""

	var scene: String = current.get("scene", "")
	var ids: Array = panel.data.scenes.get(scene, {}).get("entries", [])
	var affected: Array = current.get("entries", ids)
	jump_id = current.get("entry", affected[0] if not affected.is_empty() else "")
	open_entry.disabled = catalog == null or not panel.data.entries.has(jump_id) or panel.index_dirty or panel.loading
	if recount or scene != counted_scene:
		update_counts(catalog, state, scene, ids.size())
		counted_scene = scene
	update_lines(current, ids, catalog, state)

func update_lines(event: Dictionary, scene_ids: Array, catalog: Translation, state: Dictionary) -> void:
	var ids: Array = event.get("entries", [])
	if ids.is_empty() and not scene_ids.is_empty():
		var start := maxi(scene_ids.find(jump_id), 0)
		var last: int = event.get("last", 0)
		var count: int = event.get("count", 0)
		if last > 0: ids = scene_ids.slice(start, last)
		elif count > 0: ids = scene_ids.slice(start, start + count)
		else: ids = scene_ids
	var notes := {}
	if event.get("phase") == "review_changes":
		for item: Dictionary in state.get("reviews", {}).get(event.get("scene", ""), {}).get("items", []):
			notes[item.id] = item.note
	var rows := []
	for id: String in ids.slice(0, Agent.PAGE):
		var entry: Dictionary = panel.data.entries.get(id, {})
		if entry.is_empty(): continue
		var saved := Catalog.reading(catalog, entry)
		var draft := Agent.valid_draft(state, entry, saved)
		var text := Catalog.segments(draft.get("values", saved))
		rows.append([entry.speaker, entry.source, panel.text_of(text), notes.get(id, "")])
	lines.visible = not rows.is_empty()
	line_limit.visible = ids.size() > Agent.PAGE
	line_limit.text = "Showing the first %d of %d rows." % [rows.size(), ids.size()]
	var next := {"ids": ids, "rows": rows}
	if shown_lines == next: return
	var previous_scroll := lines_scroll.scroll_vertical if shown_lines.get("ids") == ids else 0
	shown_lines = next
	for child in line_rows.get_children():
		line_rows.remove_child(child)
		child.queue_free()
	for row: Array in rows:
		var separator := HSeparator.new()
		separator.add_theme_stylebox_override("separator", rule_style)
		if compact: separator.add_theme_constant_override("separation", panel.px(1))
		line_rows.add_child(separator)
		var columns := line_columns(line_rows, row[0])
		line_text(columns, row[1])
		var translated := line_text(columns, row[2] if not row[2].is_empty() else "–")
		if row[2].is_empty(): translated.modulate.a = 0.62
		if not row[3].is_empty():
			label(line_rows, row[3], true).add_theme_color_override("font_color", editor_color("warning_color", Color("#f3bd73")))
	lines_scroll.set_deferred("scroll_vertical", previous_scroll)

func opening_area() -> Rect2i:
	var host := get_parent().get_window()
	if not host.gui_embed_subwindows:
		var screen := DisplayServer.screen_get_usable_rect(host.current_screen)
		if screen.has_area(): return screen
	return Rect2i(get_parent().get_viewport().get_visible_rect())

func opening_size() -> Vector2i:
	var preferred := Vector2(panel.px(1024), panel.px(576))
	var work := Vector2(opening_area().size)
	# Leave space on both sides and reserve the title bar before choosing the content size.
	var margins := Vector2(panel.px(48), panel.px(84))
	var available := (work * WORK_AREA_FRACTION).min((work - margins).max(Vector2.ONE))
	var scale := minf(1.0, minf(available.x / preferred.x, available.y / preferred.y))
	return Vector2i((preferred * scale).floor())

func update_density(height: int) -> void:
	var needs_compact: bool = height < panel.px(460)
	if compact != needs_compact: set_density(needs_compact)

func set_density(enabled: bool) -> void:
	compact = enabled
	for side in ["left", "right", "top", "bottom"]:
		inset.add_theme_constant_override("margin_" + side, panel.px(8 if compact else 14))
	content.add_theme_constant_override("separation", panel.px(6 if compact else 10))
	lines.add_theme_constant_override("separation", panel.px(3 if compact else 6))
	line_rows.add_theme_constant_override("separation", panel.px(2 if compact else 3))
	for bar in [scene_bar, story_bar, interface_bar]:
		bar.custom_minimum_size.y = panel.px(3 if compact else 4)
		bar.get_parent().add_theme_constant_override("separation", panel.px(2 if compact else 4))
	for caption: Label in frame.find_children("*", "Label", true, false):
		set_label_density(caption)
	for separator: HSeparator in frame.find_children("*", "HSeparator", true, false):
		if compact: separator.add_theme_constant_override("separation", panel.px(1))
		else: separator.remove_theme_constant_override("separation")
	for button in [open_entry, close_button]:
		if compact: button.add_theme_font_size_override("font_size", panel.px(12))
		else: button.remove_theme_font_size_override("font_size")
		for style_name in ["normal", "hover", "pressed", "disabled", "focus"]:
			if compact:
				var style: StyleBox = button.get_theme_stylebox(style_name).duplicate()
				style.set_content_margin(SIDE_TOP, panel.px(3))
				style.set_content_margin(SIDE_BOTTOM, panel.px(3))
				button.add_theme_stylebox_override(style_name, style)
			else: button.remove_theme_stylebox_override(style_name)

func set_label_density(caption: Label) -> void:
	if caption == phase_label:
		caption.add_theme_font_size_override("font_size", panel.px(12 if compact else 14))
	elif compact: caption.add_theme_font_size_override("font_size", panel.px(12))
	else: caption.remove_theme_font_size_override("font_size")
	if compact: caption.add_theme_constant_override("line_spacing", panel.px(1))
	else: caption.remove_theme_constant_override("line_spacing")

func line_columns(parent: Control, speaker := "") -> HBoxContainer:
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", panel.px(12))
	parent.add_child(columns)
	var caption := label(columns, speaker, true)
	caption.custom_minimum_size.x = panel.px(86)
	caption.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	caption.modulate.a = 0.82
	return columns

func line_text(columns: HBoxContainer, text: String) -> Label:
	var caption := label(columns, text, true)
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	caption.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	caption.text_direction = Control.TEXT_DIRECTION_AUTO
	return caption

func event_details(event: Dictionary) -> String:
	var group: Dictionary = panel.data.scenes.get(event.get("scene", ""), {})
	var parts := PackedStringArray()
	if group.has("name"): parts.append(group.name)
	var first: int = event.get("first", 0)
	var last: int = event.get("last", 0)
	var count: int = event.get("count", 0)
	if last > first: parts.append("Rows %d–%d" % [first, last])
	elif last > 0: parts.append("Row %d" % first)
	if count > 0:
		var noun := "row" if event.phase == "drafts_saved" else "note"
		parts.append("%d %s%s" % [count, noun, "" if count == 1 else "s"])
	return " · ".join(parts)

func update_counts(catalog: Translation, state: Dictionary, scene: String, scene_total: int) -> void:
	var totals := Vector2i.ZERO
	var prepared := Vector2i.ZERO
	var scene_prepared := 0
	if not panel.index_dirty:
		for entry: Dictionary in panel.data.entries.values():
			var axis := 1 if entry.kind == "interface" else 0
			totals[axis] += 1
			if catalog == null: continue
			var saved := Catalog.reading(catalog, entry)
			if (Catalog.has_text(saved) and not Catalog.needs_review(catalog, entry)) or not Agent.valid_draft(state, entry, saved).is_empty():
				prepared[axis] += 1
				if entry.scene == scene: scene_prepared += 1
	scene_meter.visible = scene_total > 0
	set_meter(scene_bar, scene_count, scene_prepared, scene_total)
	set_meter(story_bar, story_count, prepared.x, totals.x)
	set_meter(interface_bar, interface_count, prepared.y, totals.y)

func set_meter(bar: ProgressBar, count: Label, prepared: int, total: int) -> void:
	bar.max_value = maxi(total, 1)
	bar.value = prepared
	count.text = "%d / %d" % [prepared, total]
	count.tooltip_text = bar.tooltip_text

func jump() -> void:
	panel.open_agent_entry(jump_id, agent.catalog_key(locale))
	hide()

static func local_time(timestamp: int) -> String:
	var local := Time.get_datetime_dict_from_unix_time(timestamp + int(Time.get_time_zone_from_system().bias) * 60)
	return "%02d:%02d:%02d" % [local.hour, local.minute, local.second]
