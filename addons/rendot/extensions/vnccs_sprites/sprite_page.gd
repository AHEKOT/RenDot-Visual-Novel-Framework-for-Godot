@tool
extends "connector_page.gd"

const Studio = preload("pose_studio/studio.gd")
const EmotionPicker = preload("emotion_picker.gd")
const THUMBNAIL_LIMIT := 256
const THUMBNAIL_WORKERS := 4
const STATUSES := ["All statuses", "Missing", "In progress", "Draft", "In review", "Accepted", "In game", "Needs attention", "Pose ready"]
var side_mode := false
var entries: Dictionary:
	get: return library.side_entries if side_mode else library.entries
var search := LineEdit.new()
var outfit: OptionButton
var state: OptionButton
var select_all := CheckBox.new()
var list := Tree.new()
var pager: OptionButton
var previous: Button
var next: Button
var pause: Button
var cancel_batch_button: Button
var activity: Label
var progress_panel := PanelContainer.new()
var import_progress := {}
var stage_label: Label
var step_label: Label
var meter := ProgressBar.new()
var fill := StyleBoxFlat.new()
var progress_style: StyleBoxFlat
var inspector: VBoxContainer
var details := BoxContainer.new()
var layout: HBoxContainer
var sidebar: VBoxContainer
var viewer := Viewer.new()
enum Preview { AUTO, SPRITE, POSE }
var preview := Preview.AUTO
var preview_switch: HBoxContainer
var preview_gap: Control
var sprite_button: Button
var pose_button: Button
var emotions := EmotionPicker.new()
var emotion_field: TextEdit
var filtered: Array = []
var selected := {}
var sequence: Array = []
var current := ""
var page := 0
var page_size := 1
var row_height := 0
var occurrence := 0
var advanced := false
var anchor := ""
var thumbnails := {}
var thumbnail_items := {}
var thumbnail_queue := []
var thumbnail_tasks := {}
var pose_preview := {}
var stage_mode := false
var overlay := false
var shown_batch := ""
var shown_output := ""
var refresh_pending := false
var selecting := false

func _ready() -> void:
	set_process(false)
	emotions.hide()
	add_child(emotions)
	emotions.allow_rename = not side_mode
	emotions.setup(self)
	emotions.chosen.connect(choose_emotion)
	emotions.name_field.text_submitted.connect(commit_emotion_name.unbind(1))
	emotions.name_field.focus_exited.connect(commit_emotion_name)
	layout = row(self)
	layout.size_flags_vertical = SIZE_EXPAND_FILL
	sidebar = column(layout, false)
	sidebar.custom_minimum_size.x = px(254)
	var heading := row(sidebar)
	text(heading, "Sides" if side_mode else "Sprites", 17, true)
	action(heading, "Scan Story", host.scan_story)
	search.placeholder_text = "Search ID or emotion" if side_mode else "Search ID, pose or emotion"
	search.clear_button_enabled = true
	search.text_changed.connect(reset_filter.unbind(1))
	sidebar.add_child(search)
	var filters := BoxContainer.new()
	sidebar.add_child(filters)
	filters.resized.connect(func(): filters.vertical = filters.size.x < px(265))
	outfit = picker(filters, "Character and costume", ["All costumes"], reset_filter.unbind(1))
	state = picker(filters, "Status", STATUSES, reset_filter.unbind(1))
	if side_mode:
		state.remove_item(8)
		state.remove_item(3)
	select_all.toggled.connect(toggle_all)
	select_all.add_theme_font_size_override("font_size", px(13))
	sidebar.add_child(select_all)
	list.columns = 2
	list.hide_root = true
	list.select_mode = Tree.SELECT_ROW
	list.set_column_expand(0, false)
	list.set_column_custom_minimum_width(0, px(26))
	list.size_flags_vertical = SIZE_EXPAND_FILL
	list.add_theme_font_size_override("font_size", px(12))
	list.add_theme_constant_override("v_separation", px(3))
	list.item_edited.connect(toggle_item)
	list.item_selected.connect(select_item)
	sidebar.add_child(list)
	var pages := row(sidebar)
	previous = action(pages, "‹", func(): set_page(page - 1))
	pager = picker(pages, "Page", [], set_page)
	next = action(pages, "›", func(): set_page(page + 1))
	list.resized.connect(fit_page)

	viewer.custom_minimum_size.x = px(140)
	viewer.tile = px(9)
	layout.add_child(viewer)
	if not side_mode: build_pose_controls()
	layout.resized.connect(fit_columns)
	inspector = scroll_column(layout)
	details.add_theme_constant_override("separation", px(12))
	details.resized.connect(func(): details.vertical = details.size.x < px(820))
	inspector.add_child(details)
	build_progress()
	batch.changed.connect(schedule_refresh)
	batch.progress_changed.connect(update_stage)

func build_pose_controls() -> void:
	viewer.pose_pressed.connect(func():
		if viewer.mannequin and not current.is_empty(): open_studio(current))
	preview_switch = HBoxContainer.new()
	if host.page_actions and host.import_button:
		host.page_actions.add_child(preview_switch)
		host.page_actions.move_child(preview_switch, 0)
		preview_gap = host.page_actions.add_spacer(false)
		host.page_actions.move_child(preview_gap, 1)
		preview_gap.hide()
		host.import_button.minimum_size_changed.connect(place_switch)
	else:
		# A standalone sprite page owns its switch without a Connector header.
		add_child(preview_switch)
		move_child(preview_switch, 0)
		preview_switch.alignment = BoxContainer.ALIGNMENT_CENTER
	sprite_button = action(preview_switch, "Sprite", set_preview.bind(Preview.SPRITE))
	pose_button = action(preview_switch, "Pose", set_preview.bind(Preview.POSE))
	for button in [sprite_button, pose_button]:
		button.toggle_mode = true
		button.custom_minimum_size.x = px(70)
		button.add_theme_stylebox_override("pressed", host.surface(host.surface_color.lerp(host.accent, 0.32), 4, 4))
	visibility_changed.connect(place_switch)
	layout.resized.connect(place_switch)
	viewer.item_rect_changed.connect(place_switch)
	preview_switch.hide()

func build_progress() -> void:
	add_child(progress_panel)
	progress_style = host.surface(host.surface_color.lerp(host.accent, 0.08), 9, 14)
	progress_style.border_color = host.surface_color.lerp(host.accent, 0.4)
	var footer := row(progress_panel)
	footer.add_theme_constant_override("separation", px(16))
	var content := host.column(footer, 8) as VBoxContainer
	content.size_flags_horizontal = SIZE_EXPAND_FILL
	var line := row(content)
	line.add_theme_constant_override("separation", px(14))
	stage_label = host.label(line, "", 16, true)
	activity = text(line, "", 14)
	step_label = host.label(line, "", 15, true)
	for label in [stage_label, step_label]:
		label.autowrap_mode = TextServer.AUTOWRAP_OFF
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	activity.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	meter.custom_minimum_size.y = px(14)
	meter.show_percentage = false
	meter.editor_preview_indeterminate = true
	meter.mouse_filter = MOUSE_FILTER_IGNORE
	var track := StyleBoxFlat.new()
	track.bg_color = host.surface_color.lerp(host.foreground, 0.16)
	track.set_corner_radius_all(px(7))
	fill.set_corner_radius_all(px(7))
	meter.add_theme_stylebox_override("background", track)
	meter.add_theme_stylebox_override("fill", fill)
	content.add_child(meter)
	meter.hide()
	pause = action(footer, "Pause", func():
		if batch.phase == "paused": batch.resume()
		else: batch.pause())
	cancel_batch_button = action(footer, "Cancel", batch.cancel_batch)
	cancel_batch_button.tooltip_text = "Cancel this batch and discard its staged results. Imported sprites and mannequin poses are kept."
	if side_mode: cancel_batch_button.tooltip_text = "Cancel this batch and discard its staged results. Imported portraits are kept."
	update_activity()

func fit_columns() -> void:
	var width := layout.size.x
	var left := clampf(width * 0.27, px(200), px(390))
	sidebar.custom_minimum_size.x = left
	var aspect := viewer.texture.get_size().aspect() if viewer.texture != null else 0.33
	if not side_mode and entries.has(current):
		var pose := library.studio_pose(current)
		if pose.has("output"): aspect = Vector2(pose.output).aspect()
	var available := maxf(px(140), width - left - px(304))
	viewer.custom_minimum_size.x = clampf(layout.size.y * maxf(0.3, aspect) + 8, px(140), available)

func place_switch() -> void:
	if side_mode: return
	preview_switch.visible = is_visible_in_tree() and entries.has(current) \
		and (advanced or not library.studio_pose(current).is_empty())
	if not preview_gap: return
	# Center the switch in compact headers and over the preview in wide ones.
	preview_gap.visible = preview_switch.visible and layout.size.x >= px(682)
	if not preview_gap.visible: return
	var center := viewer.get_rect().get_center().x if layout.size.x >= px(1010) else layout.size.x / 2
	var trailing: float = host.import_button.get_combined_minimum_size().x + 2 * host.page_actions.get_theme_constant("separation")
	preview_gap.custom_minimum_size.x = maxf(0, roundf(layout.size.x - center - preview_switch.get_combined_minimum_size().x / 2 - trailing))

func set_preview(mode: Preview) -> void:
	preview = Preview.AUTO
	if (mode == Preview.POSE) != show_mannequin(batch.result_for(current)): preview = mode
	show_detail()

func fit_page() -> void:
	var spacing := list.get_theme_constant("v_separation") * 2
	var available := list.size.y - list.get_theme_stylebox("panel").get_minimum_size().y - spacing
	var capacity := maxi(1, floori(available / (px(48) + spacing)))
	var height := maxi(px(48), floori(available / capacity) - spacing)
	if page_size == capacity and row_height == height: return
	row_height = height
	var first := page * page_size
	var pos := filtered.find(current)
	if pos >= first and pos < first + page_size: first = pos
	page_size = capacity
	set_page(floori(float(first) / page_size))

func schedule_refresh() -> void:
	if not is_visible_in_tree() or refresh_pending: return
	refresh_pending = true
	refresh.call_deferred()

func sync_library() -> void:
	var last := outfit.text
	outfit.clear()
	outfit.add_item("All costumes")
	var options := {}
	for entry: Dictionary in entries.values():
		var key := costume_label(entry)
		options[key] = true
	for key: String in options:
		outfit.add_item(key)
		if key == last: outfit.select(outfit.item_count - 1)
	thumbnails.clear()
	reset_filter()

func costume_label(entry: Dictionary) -> String:
	return entry.story.tag + " / " + entry.entry.costume

func reset_filter() -> void:
	page = 0
	selected.clear()
	sequence.clear()
	anchor = ""
	if side_mode and not is_visible_in_tree():
		filtered.clear()
		return
	refresh()

func preview_file(id: String) -> String:
	var path: String = entries[id].file
	return path if not path.is_empty() and FileAccess.file_exists(path) else ""

func status(id: String) -> int:
	if not side_mode and library.pose_ready(id): return 8
	var row := batch.result_for(id)
	match row.get("status"):
		"preparing", "queued", "generating": return 2
		"failed", "blocked": return 7
		"ready":
			if not Batch.can_save(row): return 7
			if row.get("accepted", false): return 5
			return 4 if side_mode or row.get("output_advanced", row.get("advanced", false)) else 3
	return 1 if preview_file(id).is_empty() else 6

func refresh() -> void:
	refresh_pending = false
	if not is_node_ready(): return
	var query := search.text.strip_edges().to_lower().split(" ", false)
	filtered.clear()
	for id: String in entries:
		var entry: Dictionary = entries[id]
		if outfit.selected > 0 and costume_label(entry) != outfit.text: continue
		if state.selected > 0 and status(id) != state.get_selected_id(): continue
		if not query.is_empty():
			var fields: Dictionary = library.edits.get(id, {}).get(false, {})
			var value := (id + " " + str(fields.get("pose", "")) + " " + str(fields.get("emotion", ""))).to_lower()
			if not Array(query).all(func(word): return word in value): continue
		filtered.append(id)
	for id in selected.keys():
		if not entries.has(id): selected.erase(id)
	# Several batch changes can share a frame. Show the completed preview once,
	# even when the next sprite has already started by the time we refresh.
	var latest := batch.latest_sprite
	var output: String = batch.rows.get(latest, {}).get("output", "")
	var reveal := not output.is_empty() and output != shown_output and latest in filtered and latest in order()
	shown_output = output
	if reveal:
		preview = Preview.AUTO
		focus_id(latest)
	elif current not in filtered and sequence.is_empty() and selected.is_empty():
		focus_id("" if filtered.is_empty() else filtered[0])
	if shown_batch != batch.batch_id:
		shown_batch = batch.batch_id
		for id in batch.rows:
			library.edits.get(id, {}).erase(batch.rows[id].get("advanced", false))
	update_list()
	update_activity()
	var focus := get_viewport().gui_get_focus_owner()
	var preview_changed := viewer.mannequin != show_mannequin(batch.result_for(current))
	if reveal or preview_changed or focus == null or not (focus is TextEdit or emotions.is_ancestor_of(focus)) or not inspector.is_ancestor_of(focus): show_detail()

func report_import(stage: String, completed: int, total: int, id: String) -> void:
	if not batch.importing: return
	import_progress = {"stage": stage, "completed": completed, "total": total, "current": id}
	update_activity()

func update_activity() -> void:
	var importing := not import_progress.is_empty()
	if not importing and (batch.is_side_batch() != side_mode or side_mode and batch.phase == "idle"):
		progress_panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
		for control in [meter, stage_label, step_label, pause, cancel_batch_button]: control.hide()
		activity.text = "%d matching sprites" % filtered.size()
		return
	var job := import_progress if importing else library.pose_progress
	meter.accessibility_name = "Sprite import progress" if importing else "Sprite generation progress"
	if not job.is_empty():
		progress_panel.add_theme_stylebox_override("panel", progress_style)
		pause.hide()
		cancel_batch_button.hide()
		stage_label.show()
		stage_label.text = job.stage if importing else "Preparing mannequins"
		activity.text = job.get("current", "")
		step_label.visible = job.total > 0
		step_label.text = "%d of %d" % [job.completed, job.total]
		if not importing: step_label.text += " prepared"
		step_label.add_theme_color_override("font_color", host.accent)
		meter.show()
		fill.bg_color = host.accent
		meter.indeterminate = job.completed == 0
		meter.max_value = maxi(1, job.total)
		meter.value = job.completed
		return
	pause.visible = batch.phase in ["preparing", "paused", "running", "pausing"]
	pause.disabled = batch.phase == "pausing" or batch.cancelling
	pause.text = "Continue" if batch.phase == "paused" else "Pause"
	cancel_batch_button.visible = pause.visible
	cancel_batch_button.disabled = batch.cancelling
	var complete := 0
	var problems := 0
	var review_pending := false
	var sprite := ""
	for id: String in batch.rows:
		var item: Dictionary = batch.rows[id]
		if item.status in ["ready", "saved", "blocked", "failed", "discarded"]: complete += 1
		if item.status == "ready": review_pending = true
		if item.status in ["blocked", "failed"] or not item.get("error", "").is_empty(): problems += 1
		if item.status == "generating" or (sprite.is_empty() and item.status == "queued"): sprite = id
	var total := batch.rows.size()
	var done := batch.phase == "finished" and meter.visible and not sequence.any(library.pose_ready) and (review_pending or problems > 0)
	meter.visible = pause.visible or done
	stage_label.visible = meter.visible
	step_label.hide()
	if not meter.visible:
		meter.indeterminate = false
		progress_panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
		activity.text = "%d matching sprites" % filtered.size()
		if not batch.issue.is_empty(): activity.text += " · " + batch.issue
		return
	progress_panel.add_theme_stylebox_override("panel", progress_style)
	var color: Color = host.accent
	var detail := "Sprite %d of %d" % [mini(complete + 1, total), total]
	if not sprite.is_empty(): detail += "  ·  " + sprite
	match batch.phase:
		"preparing":
			stage_label.text = "Waiting for prompts"
			detail = "1 sprite" if total == 1 else "%d sprites" % total
		"pausing": stage_label.text = "Cancelling batch" if batch.cancelling else "Pausing generation"
		"paused":
			stage_label.text = "Paused"
			color = get_theme_color("warning_color", "Editor")
		"finished":
			stage_label.text = "Generation complete" if not problems else "Needs attention"
			color = get_theme_color("success_color" if not problems else "warning_color", "Editor")
			detail = "%d of %d generated" % [complete - problems, total]
			if problems: detail += "  ·  %d with issues" % problems
	if not batch.issue.is_empty(): detail += "  ·  " + batch.issue
	activity.text = detail
	fill.bg_color = color
	step_label.add_theme_color_override("font_color", color)
	if batch.phase == "running":
		update_stage()
		return
	meter.indeterminate = batch.phase in ["preparing", "pausing"]
	meter.max_value = maxi(1, total)
	meter.value = complete - problems if done else complete
	if not meter.indeterminate:
		step_label.text = "%d%%" % roundi(meter.ratio * 100)
		step_label.show()

func update_stage() -> void:
	if batch.phase != "running" or batch.is_side_batch() != side_mode or not import_progress.is_empty(): return
	stage_label.text = batch.progress_stage if not batch.progress_stage.is_empty() else "Preparing generation"
	meter.indeterminate = batch.progress_steps == 0
	step_label.visible = not meter.indeterminate
	if meter.indeterminate: return
	meter.max_value = batch.progress_steps
	meter.value = batch.progress_step
	step_label.text = "Step %d of %d     %d%%" % [batch.progress_step, batch.progress_steps, roundi(meter.ratio * 100)]

func set_page(value: int) -> void:
	page = value
	update_list()

func update_list() -> void:
	selecting = true
	thumbnail_items.clear()
	thumbnail_queue.clear()
	list.clear()
	var root := list.create_item()
	var pages := maxi(1, ceili(float(filtered.size()) / page_size))
	page = clampi(page, 0, pages - 1)
	if pager.item_count != pages:
		pager.clear()
		for i in pages: pager.add_item("Page %d of %d" % [i + 1, pages])
	pager.select(page)
	previous.disabled = page == 0
	next.disabled = page + 1 == pages
	select_all.disabled = filtered.is_empty()
	select_all.text = "All matches (%d)" % filtered.size()
	select_all.set_pressed_no_signal(not filtered.is_empty() and filtered.all(func(id): return selected.has(id)))
	var start := page * page_size
	var visible_ids := filtered.slice(start, start + page_size)
	for id: String in visible_ids:
		var item := list.create_item(root)
		item.set_metadata(0, id)
		item.set_cell_mode(0, TreeItem.CELL_MODE_CHECK)
		item.set_editable(0, true)
		item.set_checked(0, selected.has(id))
		item.set_selectable(0, false)
		var code := status(id)
		item.set_text(1, id + "\n" + STATUSES[code])
		item.set_tooltip_text(1, id)
		item.set_custom_minimum_height(row_height)
		if code == 7: item.set_custom_color(1, get_theme_color("error_color", "Editor"))
		thumbnail_items[id] = item
		request_thumbnail(id)
		if id == current:
			item.select(1)
			for cell in 2: item.set_custom_bg_color(cell, host.surface_color.lerp(host.accent, 0.26))
	selecting = false
	# Warm nearby pages first. A page change replaces all unstarted work.
	var budget := THUMBNAIL_LIMIT - visible_ids.size()
	for distance in range(1, pages):
		if budget <= 0: break
		for neighbor in [page + distance, page - distance]:
			if neighbor < 0 or neighbor >= pages: continue
			var offset: int = neighbor * page_size
			var ids := filtered.slice(offset, offset + mini(page_size, budget))
			thumbnail_queue.append_array(ids)
			budget -= ids.size()
	set_process(not thumbnail_queue.is_empty() or not thumbnail_tasks.is_empty())

func request_thumbnail(id: String) -> void:
	var result := batch.result_for(id)
	var pose := not side_mode and (library.pose_ready(id) or waiting_for_sprite(result))
	var image: Image = result.get("image") if not pose and result.get("status") == "ready" and result.has("output") else null
	var key: String
	if pose: key = References.resolve(library.studio_pose(id).get("image", ""))
	elif image != null: key = result.output
	else: key = preview_file(id)
	var cached: Dictionary = thumbnails.get(id, {})
	if key.is_empty():
		thumbnails.erase(id)
		return
	var modified := FileAccess.get_modified_time(key) if image == null else 0
	if cached.get("key") != key or cached.get("modified") != modified:
		cached = {"key": key, "modified": modified}
	# Move recently used thumbnails to the end of the bounded cache.
	thumbnails.erase(id)
	thumbnails[id] = cached
	if thumbnails.size() > THUMBNAIL_LIMIT: thumbnails.erase(thumbnails.keys()[0])
	if cached.has("texture"):
		if thumbnail_items.has(id): thumbnail_items[id].set_icon(1, cached.texture)
		return
	if cached.has("task"): return
	if thumbnail_tasks.size() >= THUMBNAIL_WORKERS:
		thumbnail_queue.append(id)
		return
	var output := {}
	var task := WorkerThreadPool.add_task(make_thumbnail.bind(key, image, px(42), output, side_mode), false, "Sprite thumbnail")
	cached.task = task
	thumbnail_tasks[task] = {"id": id, "entry": cached, "output": output}

static func make_thumbnail(path: String, image: Image, height: int, output: Dictionary, keep_frame := false) -> void:
	if image == null and FileAccess.file_exists(path): image = Batch.read_source_image(path)
	if image == null: return
	var thumb: Image
	if keep_frame:
		thumb = image.duplicate()
	else:
		var crop := image.get_used_rect()
		if not crop.has_area(): return
		thumb = image.get_region(crop)
	thumb.resize(maxi(1, roundi(height * float(thumb.get_width()) / thumb.get_height())), height)
	output.image = thumb

func _process(_delta: float) -> void:
	for task in thumbnail_tasks.keys():
		if not WorkerThreadPool.is_task_completed(task): continue
		WorkerThreadPool.wait_for_task_completion(task)
		var job: Dictionary = thumbnail_tasks[task]
		thumbnail_tasks.erase(task)
		# A new render, import or story scan may have replaced the source.
		if not is_same(thumbnails.get(job.id), job.entry): continue
		job.entry.erase("task")
		if not job.output.has("image"): continue
		job.entry.texture = ImageTexture.create_from_image(job.output.image)
		if thumbnail_items.has(job.id): thumbnail_items[job.id].set_icon(1, job.entry.texture)
	if not is_visible_in_tree(): thumbnail_queue.clear()
	while not thumbnail_queue.is_empty() and thumbnail_tasks.size() < THUMBNAIL_WORKERS:
		var id: String = thumbnail_queue.pop_front()
		if not thumbnail_items.has(id) and thumbnails.get(id, {}).has("texture"): continue
		if entries.has(id): request_thumbnail(id)
	set_process(not thumbnail_queue.is_empty() or not thumbnail_tasks.is_empty())

func _exit_tree() -> void:
	for task in thumbnail_tasks: WorkerThreadPool.wait_for_task_completion(task)
	thumbnail_tasks.clear()
	thumbnail_queue.clear()
	thumbnails.clear()

func toggle_all(on: bool) -> void:
	selected.clear()
	sequence.clear()
	anchor = ""
	if on:
		for id in filtered: selected[id] = true
		focus_id(filtered[0])
	set_page(0)
	show_detail()

func toggle_item() -> void:
	var item := list.get_edited()
	if item == null: return
	var id: String = item.get_metadata(0)
	var range_ids := [id]
	if Input.is_key_pressed(KEY_SHIFT) and anchor in filtered:
		var a := filtered.find(anchor)
		var b := filtered.find(id)
		range_ids = filtered.slice(mini(a, b), maxi(a, b) + 1)
	for key in range_ids:
		if item.is_checked(0): selected[key] = true
		else: selected.erase(key)
	anchor = id
	sequence.clear()
	focus_id(id if selected.is_empty() or selected.has(id) else order()[0])
	schedule_refresh()

func select_item() -> void:
	if selecting or list.get_selected() == null: return
	var id: String = list.get_selected().get_metadata(0)
	if not selected.has(id): selected.clear()
	if id not in sequence: sequence.clear()
	focus_id(id)
	schedule_refresh()

func focus_id(id: String) -> void:
	if id != current: preview = Preview.AUTO
	current = id
	if not id.is_empty(): page = maxi(0, floori(float(filtered.find(id)) / page_size))
	occurrence = 0
	if inspector != null: inspector.get_parent().scroll_vertical = 0

func review_poses(ids: Array) -> void:
	search.clear()
	outfit.select(0)
	state.select(0)
	selected.clear()
	anchor = ""
	sequence = ids.duplicate()
	advanced = true
	preview = Preview.AUTO
	pose_preview.clear()
	focus_id(sequence[0])
	refresh()
	set_page(maxi(0, floori(float(filtered.find(current)) / page_size)))

func order() -> Array:
	if not selected.is_empty(): return entries.keys().filter(func(id): return selected.has(id))
	return sequence if not sequence.is_empty() else filtered

func navigate(delta: int) -> void:
	var ids := order()
	var pos := ids.find(current) + delta
	if pos < 0 or pos >= ids.size(): return
	focus_id(ids[pos])
	update_list()
	show_detail()

func _shortcut_input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not event is InputEventKey or not event.pressed: return
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit or focus is TextEdit or focus == emotions.grid: return
	if event.keycode not in [KEY_LEFT, KEY_RIGHT]: return
	navigate(1 if event.keycode == KEY_RIGHT else -1)
	get_viewport().set_input_as_handled()

static func waiting_for_sprite(result: Dictionary) -> bool:
	return result.get("advanced", false) and result.get("status") in ["preparing", "queued", "generating", "failed"]

func show_mannequin(result: Dictionary) -> bool:
	if side_mode or not entries.has(current): return false
	if waiting_for_sprite(result): return true
	if preview != Preview.AUTO: return preview == Preview.POSE
	if library.pose_ready(current) or result.get("status") == "discarded": return true
	if result.get("status") == "ready" and result.has("output"): return false
	if result.get("status") == "saved" and not preview_file(current).is_empty(): return false
	return advanced and (preview_file(current).is_empty() or library.studio_pose(current).is_empty())

func review_frame(id: String, pose: bool) -> Dictionary:
	var item: Dictionary = entries[id]
	var result := batch.result_for(id)
	var frame := {}
	var path := ""
	if pose:
		var saved := library.studio_pose(id)
		frame = saved.get("registration",{}).duplicate()
		if not frame.is_empty(): frame.correction = [1.0,0.0,0.0]
		if not Viewer.Placement.valid(frame): return {}
		path = References.resolve(saved.get("image",""))
	elif result.has("output") and result.get("status") == "ready":
		path = result.output
		if stage_mode:
			var image := Batch.read_source_image(path)
			if image == null: return {}
			frame = Batch.import_layout(item.story, result, image, Batch.sprite_path(item.story, item.entry))
	else:
		path = preview_file(id)
	if path.is_empty(): return {}
	return {"frame":frame,"file":path,"tag":item.story.tag}

func show_stage_controls(parent: Control, bar: Control, pose: bool, ids: Array, pos: int, file: String) -> void:
	var review := review_frame(current,pose)
	if review.is_empty() or (not pose and file != review.file): return
	var prior := {}
	for i in range(pos-1,-1,-1):
		if entries[ids[i]].story.tag != review.tag: continue
		prior = review_frame(ids[i],pose)
		if not prior.is_empty(): break
	var stage_button := action(bar,"Stage",func():
		stage_mode = not stage_mode
		if stage_mode: viewer.set_zoom(0)
		show_detail())
	stage_button.toggle_mode = true
	stage_button.button_pressed = stage_mode
	stage_button.tooltip_text = "Preview at the game's default bottom-center position."
	var frame: Dictionary = review.frame
	if frame.has("error"):
		text(parent, frame.error, 12, false, true)
		return
	var result := batch.result_for(current)
	if not pose and result.get("status") == "ready" and result.get("output_frame", {}).get("status") == "review":
		text(parent, "Check alignment against the mannequin before import.", 12)
	if pose and not prior.is_empty() and (frame.canvas != prior.frame.canvas or frame.origin != prior.frame.origin or not is_equal_approx(frame.height,prior.frame.height)):
		text(parent,"Stage size or anchor differs from the preceding sprite.",12)
	if not stage_mode: return
	if not prior.is_empty():
		var ghost := action(bar,"Overlay",func():
			overlay = not overlay
			show_detail())
		ghost.toggle_mode = true
		ghost.button_pressed = overlay
		ghost.tooltip_text = "Overlay the previous frame of this character."
	if not pose: viewer.load_sprite(file,true)
	viewer.stage_review(frame,library.game.design_size,prior.get("frame",{}),prior.get("file","") if overlay else "")

func show_detail() -> void:
	viewer.stage_review({},Vector2.ZERO,{},"")
	place_switch()
	if emotions.get_parent() != self:
		emotions.hide()
		emotions.reparent(self, false)
	clear(details)
	if current.is_empty() or not entries.has(current):
		viewer.load_sprite("")
		text(details, "No matching side portraits." if side_mode else "No matching stage sprites.", 15)
		return
	var item: Dictionary = entries[current]
	var result := batch.result_for(current)
	var ids := order()
	var pos := ids.find(current)
	var info := card(details)
	info.get_parent().size_flags_vertical = SIZE_SHRINK_BEGIN
	text(info, current, 17, true)
	var tools := HFlowContainer.new()
	tools.add_theme_constant_override("h_separation", px(18))
	tools.add_theme_constant_override("v_separation", px(6))
	info.add_child(tools)
	var nav := row(tools)
	var prefix := "Selected" if not selected.is_empty() else ("Queue" if not sequence.is_empty() else "Sprite")
	text(nav, "%s %d of %d" % [prefix, pos + 1, ids.size()]).autowrap_mode = TextServer.AUTOWRAP_OFF
	action(nav, "‹", navigate.bind(-1)).disabled = pos <= 0
	action(nav, "›", navigate.bind(1)).disabled = pos + 1 >= ids.size()
	if not sequence.is_empty(): action(info, "Leave Queue", reset_filter)
	var mannequin := show_mannequin(result)
	var staged: bool = result.get("status") == "ready" and result.has("output")
	if not side_mode:
		sprite_button.disabled = waiting_for_sprite(result) or (not staged and preview_file(current).is_empty())
		sprite_button.set_pressed_no_signal(not mannequin)
		pose_button.set_pressed_no_signal(mannequin)
	if mannequin != viewer.mannequin: viewer.set_zoom(0)
	var scale_bar := row(tools)
	for key in ["Fit", "100%", "200%"]:
		var factor: float = {"Fit": 0.0, "100%": 1.0, "200%": 2.0}[key]
		var button := action(scale_bar, key, func():
			stage_mode = false
			viewer.set_zoom(factor)
			show_detail())
		button.toggle_mode = true
		button.add_theme_stylebox_override("pressed", host.surface(host.surface_color.lerp(host.accent, 0.32), 4, 4))
		button.button_pressed = not stage_mode and viewer.zoom == factor
		button.custom_minimum_size.x = px(55)
	var has_result := not mannequin and staged
	if mannequin:
		show_pose(current, result)
	else:
		var file := preview_file(current)
		var needs_portrait := false
		if has_result:
			file = result.output
		elif file.is_empty() and side_mode:
			var ref := library.side_reference(item.story.tag, item.entry.costume, batch.default_model_name, host.resolution.value)
			needs_portrait = ref.has("portrait_source")
			if not needs_portrait: file = References.resolve(ref.get("path", ""))
		elif file.is_empty():
			file = References.resolve(library.costume(item.story.tag, item.entry.costume).get("base", ""))
			if file.is_empty(): file = References.resolve(result.get("reference", {}).get("snapshot", ""))
		var keep_frame := side_mode or (Batch.has_advanced_result(result) if has_result else advanced and not library.studio_pose(current).is_empty())
		viewer.load_sprite(file, keep_frame)
		if needs_portrait: text(info, "Generate will create a portrait from the costume base first.", 12, false, true)
		elif viewer.texture == null and side_mode: text(info, "Set a portrait or costume base in Characters.", 12, false, true)
		elif viewer.texture == null: text(info, "No preview. Set a costume base in Characters.", 12, false, true)
		elif file != item.file and not has_result: text(info, "Portrait reference" if side_mode else "Costume reference", 12, false, true)
	if not side_mode: show_stage_controls(info,scale_bar,mannequin,ids,pos,viewer.path)
	fit_columns()
	if not result.get("error", "").is_empty(): text(info, result.error, 13)
	var can_accept: bool = has_result and Batch.can_save(result) and not result.get("accepted", false)
	if selected.is_empty():
		edit_sprite(info, result, can_accept)
	else:
		if can_accept: action(info, "Accept Sprite", accept.bind([current]), true)
		bulk_actions(info)
	var story := card(details)
	story.get_parent().size_flags_vertical = SIZE_SHRINK_BEGIN
	show_context(story, item.entry.uses.size())

func edit_modes(parent: Control) -> void:
	var modes := row(parent)
	for title in ["Draft", "Advanced"]:
		var button := action(modes, title, func():
			advanced = title == "Advanced"
			preview = Preview.AUTO
			show_detail())
		button.toggle_mode = true
		button.add_theme_stylebox_override("pressed", host.surface(host.surface_color.lerp(host.accent, 0.32), 4, 4))
		button.button_pressed = advanced == (title == "Advanced")
		button.size_flags_horizontal = SIZE_EXPAND_FILL

func edit_sprite(parent: Control, result: Dictionary, can_accept: bool) -> void:
	if not side_mode: edit_modes(parent)
	var values := library.prompt(current, advanced, result)
	if not advanced and not side_mode:
		prompt_field(parent, "Pose", values, "pose", values.pose)
	var hint: String = entries[current].entry.emotion
	if advanced or side_mode:
		text(parent, "Emotion Studio · " + hint if side_mode else "Emotion Studio · Script ID: " + current.split(" ")[-2], 13, true)
		emotions.reparent(parent, false)
		emotions.show()
		emotions.name_field.text = values.get("retag", {}).get("tag", hint)
		emotions.present(current, library.emotions, values.preset)
	emotion_field = prompt_field(parent, "Expression" if advanced or side_mode else "Emotion · " + hint, values, "emotion", library.describe(current, advanced, result))
	if advanced or side_mode: emotion_field.placeholder_text = "Describe the expression, eyes and mouth…"
	var frame: Dictionary = library.studio_pose(current).get("registration",{}) if advanced else {}
	var mp := float(frame.get("megapixels",0))
	text(parent, "%s · %s MP" % [host.generation_model.text, str(mp if mp > 0 else host.resolution.value)], 12, false, true)
	if not frame.is_empty():
		text(parent,"%d × %d · %s" % [frame.size[0],frame.size[1],frame.get("reason","") if not frame.get("reason","").is_empty() else "Pose camera"],12,false,true)
	var buttons := HFlowContainer.new()
	parent.add_child(buttons)
	var existing := not preview_file(current).is_empty()
	var generate_button := action(buttons, "Regenerate" if existing or can_accept or status(current) == 5 else "Generate", generate.bind([current]), not can_accept)
	generate_button.disabled = host.busy()
	if viewer.mannequin and not pose_preview.has("texture"):
		generate_button.disabled = true
		pose_preview.generate_button = generate_button
	if advanced and sequence.size() > 1:
		var prepared := sequence.filter(library.pose_ready)
		if not prepared.is_empty():
			action(buttons, "Generate Prepared (%d)" % prepared.size(), generate.bind(prepared, true), true).disabled = host.busy()
	if can_accept: action(buttons, "Accept", accept.bind([current]), true)
	if (side_mode and Batch.can_save(result)) or (advanced and not viewer.mannequin and Batch.has_advanced_result(result)):
		action(buttons, "Discard Result", batch.discard_result.bind(current)).disabled = host.busy()

func choose_emotion(preset: String) -> void:
	var row := batch.result_for(current)
	var values := library.prompt(current, advanced, row)
	if preset.is_empty():
		if library.emotions.has(values.preset):
			emotion_field.text = values.get("custom", "")
			values.erase("retag")
			emotions.name_field.text = entries[current].entry.emotion
		values.emotion = emotion_field.text
		values.preset = ""
		library.remember_prompt(current, advanced, values)
		if Engine.is_editor_hint(): library.save_settings()
		emotions.present(current, library.emotions, "")
		emotion_field.grab_focus()
		emotion_field.select_all()
		return
	if side_mode:
		values.preset = preset
		values.emotion = library.emotions[preset]
		library.remember_prompt(current, false, values)
		if Engine.is_editor_hint(): library.save_settings()
	else:
		var result := library.choose_preset(current, occurrence, preset, row)
		if result.has("error"):
			emotions.highlight()
			activity.text = result.error
			return
	emotion_field.text = values.emotion
	emotions.name_field.text = entries[current].entry.emotion
	emotions.present(current, library.emotions, preset)

func commit_emotion_name() -> void:
	if emotions.sprite != current or not emotions.name_row.is_visible_in_tree() or not entries.has(current): return
	var row := batch.result_for(current)
	var values := library.prompt(current, true, row)
	var previous: String = values.get("retag", {}).get("tag", entries[current].entry.emotion)
	var tag := emotions.name_field.text.strip_edges()
	emotions.name_field.text = tag
	if tag == previous: return
	var result := library.rename_emotion(current, occurrence, tag, row)
	if result.has("error"):
		emotions.name_field.text = previous
		activity.text = result.error

func follow_import(renamed: Dictionary) -> void:
	for id: String in renamed:
		var next: String = renamed[id].id
		var pos := sequence.find(id)
		if pos >= 0: sequence[pos] = next
		if selected.erase(id): selected[next] = true
		if current != id or not entries.has(next): continue
		preview = Preview.AUTO
		current = next
		if state.selected > 0 and status(next) != state.selected: state.select(0)
		for term in search.text.to_lower().split(" ", false):
			if term not in next.to_lower():
				search.text = ""
				break
		occurrence = renamed[id].occurrence
	sequence = sequence.filter(func(id): return entries.has(id))
	refresh()
	set_page(maxi(0, floori(float(filtered.find(current)) / page_size)))

func show_pose(id: String, result: Dictionary) -> void:
	var source := library.pose_context(id, result)
	var saved := library.studio_pose(id)
	var key := [id, source.source, saved.get("image", "")]
	if pose_preview.get("key") == key:
		viewer.load_mannequin(pose_preview.get("texture"))
		return
	viewer.load_mannequin(null)
	pose_preview = {"key":key}
	load_pose_preview.call_deferred(key, source, saved)

func load_pose_preview(key: Array, source: Dictionary, saved: Dictionary) -> void:
	if pose_preview.get("key") != key: return
	var image: Image
	if saved.get("source") == source.source:
		var path := References.resolve(saved.get("image", ""))
		if not path.is_empty(): image = Batch.read_source_image(path)
	if image != null and (image.get_size() != saved.get("output", Studio.Stage.CAPTURE_SIZE) or image.detect_alpha() == Image.ALPHA_NONE):
		image = null
	if image == null:
		var stage := Studio.Stage.new()
		add_child(stage)
		if Studio.prepare(stage, Studio.Morph.new(), source, saved):
			# Let the new viewport render the skinned mesh once, as the open editor does.
			stage.preview()
			await RenderingServer.frame_post_draw
			image = await stage.capture()
			if pose_preview.get("key") == key and image != null:
				pose_preview.pending = saved.merged(stage.snapshot(stage.rig.params), true)
				pose_preview.pending.source = source.source
				pose_preview.pending.registration = preload("pose_studio/pose_framing.gd").manual(stage,source,image)
				pose_preview.capture = image
		stage.queue_free()
	if pose_preview.get("key") != key: return
	if image == null:
		pose_preview.clear()
		activity.text = "Could not render the mannequin for " + str(key[0])
		return
	# Transparent margins and intentional cuts are part of the camera composition.
	pose_preview.texture = ImageTexture.create_from_image(image)
	if viewer.mannequin and current == key[0]:
		viewer.load_mannequin(pose_preview.texture)
		fit_columns()
		if is_instance_valid(pose_preview.get("generate_button")):
			pose_preview.generate_button.disabled = host.busy()

static func clipped(image: Image) -> bool:
	var rect := image.get_used_rect()
	return not rect.has_area() or rect.position.x == 0 or rect.position.y == 0 or rect.end.x == image.get_width() or rect.end.y == image.get_height()

func open_studio(id: String) -> void:
	var studio := Studio.new()
	studio.applied.connect(func(pose):
		library.save_pose(id, pose)
		if current == id: preview = Preview.POSE
		show_detail())
	studio.open(self, host, library, id, library.pose_context(id, batch.result_for(id)), library.studio_pose(id))

func prompt_field(parent: Control, title: String, values: Dictionary, key: String, value: String) -> TextEdit:
	text(parent, title, 12, false, true)
	var field := TextEdit.new()
	field.text = value
	field.accessibility_name = title
	field.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	field.custom_minimum_size.y = px(66)
	field.add_theme_font_size_override("font_size", px(13))
	var id := current
	var is_advanced := advanced
	field.text_changed.connect(func():
		values[key] = field.text
		if key == "emotion" and (is_advanced or side_mode):
			values.custom = field.text
			if library.emotions.has(values.preset):
				values.erase("retag")
				emotions.name_field.text = entries[id].entry.emotion
			emotions.selected = ""
			emotions.highlight()
		if key == "emotion": values.preset = ""
		library.remember_prompt(id, is_advanced, values)
		if Engine.is_editor_hint() and not field.focus_exited.is_connected(library.save_settings):
			field.focus_exited.connect(library.save_settings, CONNECT_ONE_SHOT))
	parent.add_child(field)
	return field

func bulk_actions(parent: Control) -> void:
	var heading := row(parent)
	text(heading, "%d selected" % selected.size(), 14, true)
	action(heading, "Clear", reset_filter)
	var ready := []
	var missing := []
	var drafts := []
	var pending := order()
	for id in pending:
		var code := status(id)
		if code == 1 or (code == 7 and preview_file(id).is_empty()): missing.append(id)
		elif code not in [2, 8]: drafts.append(id)
		if code in [3, 4]: ready.append(id)
	var prepared := pending.filter(library.pose_ready)
	if not prepared.is_empty():
		action(parent, "Generate Prepared (%d)" % prepared.size(), generate.bind(prepared, true), true).disabled = host.busy()
	if not missing.is_empty():
		action(parent, "Generate Missing (%d)" % missing.size(), generate.bind(missing), prepared.is_empty()).disabled = host.busy()
	if not drafts.is_empty():
		action(parent, "Regenerate (%d)" % drafts.size(), generate.bind(drafts), missing.is_empty() and prepared.is_empty()).disabled = host.busy()
	if not side_mode and not pending.is_empty():
		action(parent, "Refine in Advanced (%d)" % pending.size(), func():
			sequence = pending
			advanced = true
			selected.clear()
			focus_id(sequence[0])
			refresh())
	action(parent, "Accept All Ready (%d)" % ready.size(), accept.bind(ready)).disabled = ready.is_empty()

func show_context(parent: Control, count: int) -> void:
	var heading := row(parent)
	text(heading, "In Story", 14, true)
	if count == 0: return
	occurrence = clampi(occurrence, 0, count - 1)
	if count > 1:
		action(heading, "‹", change_occurrence.bind(-1))
		var counter := text(heading, "%d / %d" % [occurrence + 1, count])
		counter.autowrap_mode = TextServer.AUTOWRAP_OFF
		counter.size_flags_horizontal = SIZE_SHRINK_CENTER
		action(heading, "›", change_occurrence.bind(1))
	var context := library.dialogue(current, occurrence)
	text(parent, "%s · Line %d" % [context.file, context.line], 12, false, true)
	for event in context.before: dialogue_line(parent, event, false)
	for i in context.after.size(): dialogue_line(parent, context.after[i], i == 0)

func dialogue_line(parent: Control, event: Dictionary, highlight: bool) -> void:
	var line := text(parent, "%s   %s" % [event.speaker, event.text], 13, highlight, not highlight)
	if highlight: line.add_theme_color_override("font_color", host.accent)

func change_occurrence(delta: int) -> void:
	occurrence = wrapi(occurrence + delta, 0, entries[current].entry.uses.size())
	show_detail()

func generate(ids: Array, prepared := false) -> void:
	if host.busy(): return
	var single := advanced and selected.is_empty()
	if single and current in ids and pose_preview.has("pending") and pose_preview.key[0] == current:
		# Browsing sprites only renders in memory. Persist a new fit when it is used.
		var pose: Dictionary = pose_preview.pending
		pose.image = References.store(pose_preview.capture)
		if pose.image.is_empty():
			activity.text = "Could not store the pose for " + current
			return
		library.save_pose(current, pose)
		pose_preview.erase("pending")
		pose_preview.erase("capture")
	var issue := library.generate(batch, ids, single or prepared, host.resolution.value, host.client.address)
	if not issue.is_empty(): activity.text = issue
	else:
		preview = Preview.AUTO
		state.select(0)
		focus_id(ids[0])
		refresh()

func accept(ids: Array) -> void:
	for id in ids:
		var result := batch.result_for(id)
		if Batch.can_save(result): result.accepted = true
	state.select(0)
	batch.update_progress()
