@tool
extends AcceptDialog
## Live preview and review of the current batch.
const Batch = preload("res://addons/rendot/extensions/vnccs_sprites/batch.gd")
const STATUS := {
	"preparing": "Waiting for agent", "queued": "Queued", "generating": "Generating",
	"discarded": "Discarded", "blocked": "Blocked", "failed": "Failed", "ready": "Ready", "saved": "Added to project",
}

var batch: Batch
var scale_factor := 1.0
var summary: Label
var issue: Label
var pause_button: Button
var cancel_batch_button: Button
var save_button: Button
var scroll: ScrollContainer
var gallery: GridContainer
var preview: AcceptDialog
var preview_image: TextureRect
var cards := {}
var shown_batch := ""

func _ready() -> void:
	title = "Sprite Batch"
	get_ok_button().text = "Close"
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", px(10))
	add_child(content)
	var toolbar := HBoxContainer.new()
	content.add_child(toolbar)
	summary = Label.new()
	summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	toolbar.add_child(summary)
	pause_button = button(toolbar, "Pause", func():
		if batch.phase == "paused": batch.resume()
		else: batch.pause())
	cancel_batch_button = button(toolbar, "Cancel", batch.cancel_batch)
	cancel_batch_button.tooltip_text = "Cancel this batch and discard its staged results. Imported sprites and mannequin poses are kept."
	save_button = button(toolbar, "Add Selected to Project", func(): batch.save(selected_results()))
	issue = Label.new()
	issue.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	issue.add_theme_color_override("font_color", get_theme_color("error_color", "Editor"))
	content.add_child(issue)
	scroll = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.follow_focus = true
	content.add_child(scroll)
	gallery = GridContainer.new()
	gallery.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gallery.add_theme_constant_override("h_separation", px(12))
	gallery.add_theme_constant_override("v_separation", px(12))
	scroll.add_child(gallery)
	scroll.resized.connect(func(): gallery.columns = clampi(floori((scroll.size.x - px(20)) / float(px(255))), 1, 5))
	preview = AcceptDialog.new()
	preview.get_ok_button().text = "Close"
	add_child(preview)
	preview_image = TextureRect.new()
	preview_image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	preview_image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	preview.add_child(preview_image)
	batch.changed.connect(refresh)
	refresh()

func open() -> void:
	refresh()
	popup_centered_clamped(Vector2i(px(1100), px(730)), 0.9)

func refresh() -> void:
	if batch.phase == "idle" and visible: hide()
	if shown_batch != batch.batch_id or cards.keys() != batch.rows.keys():
		shown_batch = batch.batch_id
		for child in gallery.get_children():
			gallery.remove_child(child)
			child.queue_free()
		cards.clear()
		for name: String in batch.rows: cards[name] = add_card(name, batch.rows[name])
	var finished := 0
	var total := 0
	var busy := batch.phase in ["preparing", "running", "pausing"]
	for name in cards:
		var row: Dictionary = batch.rows[name]
		var card: Dictionary = cards[name]
		var image: Image = row.get("image")
		if row.status != "blocked": total += 1
		if image != null or row.status == "saved": finished += 1
		card.status.text = STATUS[row.status] if row.status != "queued" or batch.phase != "paused" else "Paused"
		card.error.text = row.error
		card.error.visible = not row.error.is_empty()
		card.preview.visible = image != null
		if image != null and image != card.get("image"):
			card.image = image
			card.preview.texture_normal = ImageTexture.create_from_image(image)
		card.prompt_section.visible = not row.prompt.is_empty()
		if card.prompt.text != row.prompt: card.prompt.text = row.prompt
		card.prompt.editable = not busy and row.status != "saved"
		card.select.visible = Batch.can_save(row)
		card.save.visible = Batch.can_save(row)
		card.retry.visible = row.status in ["ready", "failed"] and not row.prompt.is_empty()
		card.retry.disabled = batch.phase not in ["finished", "paused"] or row.prompt.strip_edges().is_empty()
		if batch.phase == "paused": card.retry.text = "Queue Regeneration" if image != null else "Queue Retry"
		else: card.retry.text = "Regenerate" if image != null else "Retry"
	var detail: String = {
		"idle": "", "preparing": "Waiting for the agent to submit the full prompt list.",
		"running": "Generating sprites…", "pausing": "Stopping the current job…",
		"paused": "Paused", "finished": "Finished",
	}.get(batch.phase, "")
	summary.text = "%d of %d sprites generated\n%s" % [finished, total, detail]
	issue.text = batch.issue
	issue.visible = not batch.issue.is_empty()
	pause_button.visible = batch.phase in ["preparing", "running", "pausing", "paused"]
	pause_button.disabled = batch.phase == "pausing" or batch.cancelling
	pause_button.text = "Continue" if batch.phase == "paused" else "Pause"
	cancel_batch_button.visible = pause_button.visible
	cancel_batch_button.disabled = batch.cancelling
	update_save()

func add_card(name: String, row: Dictionary) -> Dictionary:
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gallery.add_child(card)
	var inset := MarginContainer.new()
	for side in ["left", "top", "right", "bottom"]: inset.add_theme_constant_override("margin_" + side, px(8))
	card.add_child(inset)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", px(5))
	inset.add_child(content)
	var heading := Label.new()
	heading.text = name
	heading.tooltip_text = name
	heading.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	content.add_child(heading)
	var status := Label.new()
	content.add_child(status)
	var thumbnail := TextureButton.new()
	thumbnail.ignore_texture_size = true
	thumbnail.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	thumbnail.custom_minimum_size.y = px(200)
	thumbnail.tooltip_text = "Open sprite preview"
	thumbnail.accessibility_name = "Preview " + name
	thumbnail.pressed.connect(func():
		preview.title = name
		var texture := Batch.saved_texture(row)
		if texture == null and not str(row.get("output", "")).is_empty():
			var image := Batch.read_source_image(row.output)
			if image != null: texture = ImageTexture.create_from_image(image)
		preview_image.texture = texture if texture != null else thumbnail.texture_normal
		preview.popup_centered_clamped(Vector2i(px(650), px(690)), 0.9))
	content.add_child(thumbnail)
	var prompt_section := VBoxContainer.new()
	content.add_child(prompt_section)
	var prompt := TextEdit.new()
	prompt.custom_minimum_size.y = px(104)
	prompt.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	prompt.accessibility_name = "Generation prompt for " + name
	var toggle := CheckButton.new()
	toggle.text = "Prompt"
	toggle.toggled.connect(func(visible_prompt): prompt.visible = visible_prompt)
	prompt_section.add_child(toggle)
	prompt_section.add_child(prompt)
	prompt.hide()
	var error := Label.new()
	error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	error.add_theme_color_override("font_color", get_theme_color("error_color", "Editor"))
	content.add_child(error)
	var select := CheckBox.new()
	select.text = "Include in batch save"
	select.accessibility_name = "Include in batch save: " + name
	select.button_pressed = row.selected
	select.toggled.connect(func(value):
		row.selected = value
		batch.checkpoint()
		update_save())
	content.add_child(select)
	var save := button(content, "Add to Project", func(): batch.save([name]))
	var retry := button(content, "Regenerate", func(): batch.retry(name))
	prompt.text_changed.connect(func():
		if row.prompt == prompt.text: return
		if row.has("output"): row.previous_prompt = Batch.preview_prompt(row)
		row.prompt = prompt.text
		batch.checkpoint()
		retry.disabled = batch.phase not in ["finished", "paused"] or row.prompt.strip_edges().is_empty())
	return {"status": status, "preview": thumbnail, "prompt_section": prompt_section, "prompt": prompt, "error": error,
		"select": select, "save": save, "retry": retry}

func selected_results() -> Array:
	return batch.rows.keys().filter(func(name): return Batch.can_save(batch.rows[name]) and batch.rows[name].selected)

func update_save() -> void:
	var count := selected_results().size()
	save_button.disabled = count == 0
	save_button.text = "Add Selected to Project (%d)" % count

func button(parent: Control, caption: String, action: Callable) -> Button:
	var value := Button.new()
	value.text = caption
	value.pressed.connect(action)
	parent.add_child(value)
	return value

func px(value: int) -> int:
	return roundi(value * scale_factor)
