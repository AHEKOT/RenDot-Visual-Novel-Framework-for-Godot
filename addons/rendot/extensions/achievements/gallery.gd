extends ScrollContainer

const Achievements = preload("res://addons/rendot/extensions/achievements/achievements.gd")
const Entry = Achievements.Entry

var list: VBoxContainer

func _init() -> void:
	name = "Scroll"
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	list = VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 16)
	add_child(list)

func refresh(achievements: Achievements, profile: Dictionary, translate: Callable) -> void:
	for child in list.get_children():
		list.remove_child(child)
		child.queue_free()
	var records: Dictionary = profile.get(Achievements.PROFILE, {})
	var earned := 0
	for entry: Entry in achievements.settings.entries:
		if records.get(entry.id, {}).get("unlocked", false): earned += 1
	add_label(list, translate.call("%d / %d unlocked") % [earned, achievements.settings.entries.size()])
	for entry: Entry in achievements.settings.entries:
		add_achievement(entry, achievements.state_for(records, entry), translate)

func add_achievement(entry: Entry, state: Dictionary, translate: Callable) -> void:
	var card := PanelContainer.new()
	list.add_child(card)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	card.add_child(row)
	var image := TextureRect.new()
	image.custom_minimum_size = Vector2(64, 64)
	image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.texture = entry.icon if state.unlocked else entry.locked_icon
	row.add_child(image)
	var detail := VBoxContainer.new()
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(detail)
	var masked: bool = entry.hidden and not state.unlocked
	add_label(detail, translate.call(entry.locked_title if masked else entry.title))
	var description := entry.locked_description if masked else entry.description
	if not description.is_empty(): add_label(detail, translate.call(description))
	if masked: return
	if state.unlocked:
		var date: int = state.get("unlocked_at", 0)
		if date > 0:
			add_label(detail, translate.call("Unlocked on %s") % Time.get_date_string_from_unix_time(date))
		else: add_label(detail, translate.call("Unlocked"))
	elif entry.target > 1:
		var progress := ProgressBar.new()
		progress.max_value = entry.target
		progress.value = state.progress
		progress.show_percentage = false
		detail.add_child(progress)
		add_label(detail, "%d / %d" % [state.progress, entry.target])
	else:
		add_label(detail, translate.call("Locked"))

func add_label(parent: Node, caption: String) -> void:
	var label := Label.new()
	label.text = caption
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(label)
