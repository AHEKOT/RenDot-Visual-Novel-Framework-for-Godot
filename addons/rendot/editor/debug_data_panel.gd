@tool
extends VBoxContainer
## Inspect the running game's values and the saved local debug profile.
signal command(session: int, player: String, action: String, data: Dictionary)

const Data = preload("res://addons/rendot/runtime/debug_data.gd")
const ValueControl = preload("res://addons/rendot/editor/debug_data_value.gd")
const Storage = preload("res://addons/rendot/runtime/storage.gd")
const StoryProgram = preload("res://addons/rendot/runtime/story_program.gd")
const Model = preload("res://addons/rendot/editor/project_model.gd")
const TITLES := {"Story": "Story variables", "Persistent": "Persistent variables", "Preferences": "Playback", "Progress": "Progress"}
const EMPTY := {"Persistent": "No persistent variables yet.", "Story": "Run the game to see its story variables.", "Preferences": "Run the game to adjust playback.", "Progress": "Register a game to see its progress."}

var scroll: ScrollContainer
var page: MarginContainer
var content: VBoxContainer
var status_dot: Panel
var status: Label
var source: Label
var feedback: Label
var persistent_disclosure: Button
var persistent_count: Label
var reset_all: Button
var sections := {}
var players := {}
var sessions := {}
var active_id := ""
var snapshots := {}
var unavailable := {}
var offline_error := ""
var connecting := false
var request_id := 0
var pending := {}
var force_refresh := true

func _ready() -> void:
	scroll = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE
	scroll.follow_focus = true
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(scroll)
	page = MarginContainer.new()
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.add_theme_constant_override("margin_top", px(14))
	page.add_theme_constant_override("margin_bottom", px(20))
	scroll.add_child(page)
	content = VBoxContainer.new()
	content.add_theme_constant_override("separation", px(14))
	page.add_child(content)
	scroll.resized.connect(resize_page)
	var status_card := PanelContainer.new()
	status_card.add_theme_stylebox_override("panel", surface(9, 6))
	content.add_child(status_card)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", px(8))
	status_card.add_child(header)
	status_dot = Panel.new()
	status_dot.custom_minimum_size = Vector2(px(6), px(6))
	status_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var dot_style := StyleBoxFlat.new()
	dot_style.bg_color = get_theme_color("success_color", "Editor")
	dot_style.set_corner_radius_all(px(3))
	status_dot.add_theme_stylebox_override("panel", dot_style)
	header.add_child(status_dot)
	status = plain_label(13)
	status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	header.add_child(status)
	source = plain_label(12)
	source.add_theme_font_override("font", get_theme_font("source", "EditorFonts"))
	source.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	source.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	source.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	source.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(source)
	feedback = Label.new()
	feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(feedback)
	feedback.hide()
	for scope in TITLES:
		var section := VBoxContainer.new()
		section.add_theme_constant_override("separation", px(6))
		content.add_child(section)
		var heading := HBoxContainer.new()
		heading.add_theme_constant_override("separation", px(7))
		heading.custom_minimum_size.y = px(24)
		section.add_child(heading)
		if scope == "Persistent":
			var title_group := HBoxContainer.new()
			title_group.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			title_group.add_theme_constant_override("separation", px(7))
			heading.add_child(title_group)
			persistent_disclosure = Button.new()
			persistent_disclosure.flat = true
			persistent_disclosure.alignment = HORIZONTAL_ALIGNMENT_LEFT
			persistent_disclosure.toggle_mode = true
			persistent_disclosure.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
			persistent_disclosure.add_theme_font_override("font", get_theme_font("bold", "EditorFonts"))
			persistent_disclosure.add_theme_font_size_override("font_size", px(14))
			persistent_disclosure.toggled.connect(func(_open): render_section("Persistent"))
			title_group.add_child(persistent_disclosure)
			persistent_count = plain_label(12)
			persistent_count.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			title_group.add_child(persistent_count)
			heading.resized.connect(func(): persistent_count.visible = scroll.size.x >= px(340))
			reset_all = Button.new()
			reset_all.text = "Reset all…"
			reset_all.add_theme_font_size_override("font_size", px(12))
			reset_all.pressed.connect(confirm_reset_all)
			heading.add_child(reset_all)
		else:
			var title := plain_label(14)
			title.text = TITLES[scope]
			title.add_theme_font_override("font", get_theme_font("bold", "EditorFonts"))
			title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			heading.add_child(title)
		var empty := plain_label(13)
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		section.add_child(empty)
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", surface(1, 1))
		section.add_child(card)
		sections[scope] = make_group(card)
		sections[scope].card = card
		sections[scope].empty = empty
	visibility_changed.connect(func():
		if not is_visible_in_tree(): return
		if active_id.is_empty(): read_profile()
		force_refresh = true
		poll())
	var timer := Timer.new()
	timer.wait_time = 0.2
	timer.timeout.connect(poll)
	add_child(timer)
	timer.start()
	resize_page()
	reload()

func px(amount: int) -> int:
	return roundi(amount * EditorInterface.get_editor_scale())

func resize_page() -> void:
	var scrollbar := scroll.get_v_scroll_bar().get_combined_minimum_size().x
	var margin := maxi(px(12), roundi((scroll.size.x - scrollbar - px(620)) / 2.0))
	page.add_theme_constant_override("margin_left", margin)
	page.add_theme_constant_override("margin_right", margin)

func make_group(parent: Node) -> Dictionary:
	var layout := VBoxContainer.new()
	layout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	layout.add_theme_constant_override("separation", 0)
	parent.add_child(layout)
	return {"layout": layout, "items": {}}

func surface(horizontal_padding: int, vertical_padding: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	var foreground := get_theme_color("font_color", "Label")
	style.bg_color = get_theme_color("base_color", "Editor").lerp(foreground, 0.025)
	style.border_color = style.bg_color.lerp(foreground, 0.16)
	style.set_border_width_all(px(1))
	style.set_corner_radius_all(px(6))
	for side in [SIDE_LEFT, SIDE_RIGHT]: style.set_content_margin(side, px(horizontal_padding))
	for side in [SIDE_TOP, SIDE_BOTTOM]: style.set_content_margin(side, px(vertical_padding))
	return style

func plain_label(font_size: int) -> Label:
	var value := Label.new()
	value.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	value.add_theme_font_size_override("font_size", px(font_size))
	return value

func active_player() -> Dictionary:
	return players.get(active_id, {})

func session_started(session: int) -> void:
	sessions[session] = true
	render()

func session_stopped(session: int) -> void:
	sessions.erase(session)
	for id in players.keys():
		if players[id].session == session: players.erase(id)
	select_player()
	render()

func register_player(session: int, info: Dictionary) -> void:
	var id := "%d:%s" % [session, info.player]
	players[id] = {"session": session, "player": info.player, "root": info.root}
	select_player()

func registered_game() -> Model.Config:
	var path := Model.registration()
	return load(path) as Model.Config if ResourceLoader.exists(path) else null

func select_player() -> void:
	var game := registered_game()
	var next := str(players.keys()[0]) if not players.is_empty() else ""
	if game:
		for id in players:
			if players[id].root == game.source_root:
				next = id
				break
	if next == active_id: return
	active_id = next
	reload()

func update_state(session: int, packet: Dictionary) -> void:
	var id := "%d:%s" % [session, packet.player]
	if not players.has(id): return
	players[id].state = packet
	if id == active_id: update_status()

func reload() -> void:
	pending.clear()
	snapshots = {}
	unavailable = {}
	offline_error = ""
	force_refresh = true
	set_feedback(feedback, "")
	if active_id.is_empty() and is_visible_in_tree(): read_profile()
	else: render()
	poll()

func poll() -> void:
	if not is_visible_in_tree(): return
	for id in pending.keys():
		if Time.get_ticks_msec() - int(pending[id].time) >= 3000:
			finish_edit(id, "The game did not reply. Check its debugger state.")
	var player := active_player()
	if not player.is_empty():
		for scope in TITLES:
			command.emit(player.session, player.player, "data", {"scope": scope, "force": force_refresh})
		force_refresh = false
		return
	var busy := EditorInterface.is_playing_scene() or not sessions.is_empty()
	if connecting != busy:
		connecting = busy
		read_profile()

func receive_data(session: int, message: String, packet: Dictionary) -> void:
	if "%d:%s" % [session, packet.player] != active_id: return
	if message == "rendot:data" and TITLES.has(packet.get("scope")) and packet.get("values") is Dictionary:
		snapshots[packet.scope] = packet.values
		render_section(packet.scope)
	elif message == "rendot:data_result" and pending.has(packet.get("request")):
		finish_edit(packet.request, str(packet.get("error", "")))

func finish_edit(id: int, problem: String) -> void:
	var edit: Dictionary = pending[id]
	pending.erase(id)
	render_section(edit.scope)
	show_result(edit.control, problem)

func profile_context(write := false) -> Dictionary:
	var game := registered_game()
	if game == null: return {}
	var storage := Storage.new(game.storage_id, true)
	if write:
		var lock_error := storage.lock_profile()
		if not lock_error.is_empty(): return {"error": lock_error}
	var profile := storage.read("persistent", Data.Profile.decode)
	var persistent_error := storage.last_error if profile.is_empty() else ""
	var progress := storage.read("profile")
	var progress_error := storage.last_error if progress.is_empty() else ""
	return {"storage": storage, "values": profile.get("values", {}), "progress": progress, "persistent_error": persistent_error, "progress_error": progress_error, "program": game.compiled_program}

func read_profile() -> void:
	var context := profile_context()
	offline_error = context.get("persistent_error", "")
	if offline_error.is_empty(): offline_error = context.get("progress_error", "")
	snapshots = {}
	unavailable = {}
	if not context.is_empty():
		var values := Data.persistent_values(context.values)
		snapshots["Persistent"] = values
		var compiled := StoryProgram.read(context.program)
		if not compiled.is_empty():
			var keys := []
			for record in compiled.get("native_defaults", []):
				if record.name.begins_with("persistent."): keys.append(record.name.substr(11))
			unavailable = Data.defaults(compiled, {"persistent": values}, {}, keys, true)
		var seen = context.progress.get("seen", {})
		snapshots["Progress"] = Data.progress(context.values, seen if seen is Dictionary else {})
	render()

func render() -> void:
	update_status()
	for scope in TITLES: render_section(scope)

func render_section(scope: String) -> void:
	var group: Dictionary = sections[scope]
	var values: Dictionary = snapshots.get(scope, {})
	var missing := unavailable if scope == "Persistent" else {}
	var empty: bool = values.is_empty() and missing.is_empty()
	var open := scope != "Persistent" or persistent_disclosure.button_pressed
	sync_group(group, values, missing, scope, [])
	group.card.visible = open and not empty
	group.empty.visible = open and empty
	if empty:
		group.empty.text = ("No story variables yet." if scope == "Story" else "Waiting for the game…") if not active_id.is_empty() and scope in ["Story", "Preferences"] else EMPTY[scope]
	if scope == "Persistent":
		persistent_disclosure.icon = get_theme_icon("GuiTreeArrowDown" if open else "GuiTreeArrowRight", "EditorIcons")
		persistent_disclosure.text = TITLES[scope]
		var count: int = group.items.size()
		persistent_count.text = "%d %s" % [count, "entry" if count == 1 else "entries"]
		persistent_disclosure.tooltip_text = "%s · %s" % [TITLES[scope], persistent_count.text]
		reset_all.disabled = empty or not can_edit(scope, "")

func sync_group(group: Dictionary, data: Dictionary, missing: Dictionary, scope: String, prefix: Array) -> void:
	var items: Dictionary = group.items
	var keys: Array = data.keys()
	for key in missing:
		if not data.has(key): keys.append(key)
	keys.sort_custom(func(a, b): return a < b if a is int and b is int else str(a).naturalnocasecmp_to(str(b)) < 0)
	for key in items.keys():
		if key not in keys: remove_control(items, key)
	for index in keys.size():
		var key: Variant = keys[index]
		var value = data.get(key)
		var available := data.has(key)
		var tile: ValueControl = items.get(key)
		if tile and (tile.kind != typeof(value) or tile.available != available):
			remove_control(items, key)
			tile = null
		if not tile:
			tile = ValueControl.new()
			tile.scope = scope
			tile.path = prefix + [key]
			tile.kind = typeof(value)
			tile.available = available
			tile.value = value
			tile.edited.connect(func(new_value): change_value("edit_data", scope, tile.path, new_value, tile))
			tile.reset_requested.connect(func(): change_value("reset_data", scope, tile.path, null, tile))
			tile.expanded.connect(open_collection.bind(tile))
			items[key] = tile
			group.layout.add_child(tile)
		if tile.get_index() != index: group.layout.move_child(tile, index)
		tile.divider.visible = index > 0
		tile.sync(value, can_edit(scope, str(tile.path[0])))
		if not tile.children_group.is_empty() and tile.disclosure.button_pressed: sync_collection(tile)

func remove_control(items: Dictionary, key: Variant) -> void:
	var tile: ValueControl = items[key]
	items.erase(key)
	tile.get_parent().remove_child(tile)
	tile.queue_free()

func open_collection(tile: ValueControl) -> void:
	var inset := MarginContainer.new()
	inset.add_theme_constant_override("margin_left", px(16) if tile.path.size() <= 3 else px(4))
	tile.add_child(inset)
	tile.move_child(inset, tile.feedback.get_index())
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", px(7))
	inset.add_child(row)
	var guide := ColorRect.new()
	guide.custom_minimum_size.x = px(1)
	guide.color = surface(1, 1).border_color
	guide.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(guide)
	tile.children_group = make_group(row)
	tile.children_group.host = inset
	sync_collection(tile)

func sync_collection(tile: ValueControl) -> void:
	var members := {}
	if tile.value is Array:
		for index in tile.value.size(): members[index] = tile.value[index]
	else: members = tile.value
	sync_group(tile.children_group, members, {}, tile.scope, tile.path)

func update_status() -> void:
	var player := active_player()
	var detail := ""
	var active := not player.is_empty()
	if active:
		var state: Dictionary = player.get("state", {})
		var game_status: String = state.get("status", "")
		status.text = game_status if game_status in ["Paused", "Finished", "Failed"] else "Live"
		if not state.get("file", "").is_empty(): detail = "%s:%d" % [state.file, state.line]
		var error: String = state.get("error", "")
		if not error.is_empty(): detail = error
	elif EditorInterface.is_playing_scene() or not sessions.is_empty(): status.text = "Connecting to game…"
	elif Model.registration().is_empty(): status.text = "Register a RenDot game to inspect its debug data."
	else:
		status.text = "Saved debug profile"
		detail = offline_error
	status.add_theme_color_override("font_color", get_theme_color("success_color", "Editor") if active and status.text == "Live" else get_theme_color("font_color", "Label"))
	status_dot.visible = active and status.text == "Live"
	source.text = detail
	source.tooltip_text = detail
	source.visible = not detail.is_empty()

func can_edit(scope: String, key: String) -> bool:
	for edit in pending.values():
		if edit.scope == scope and (edit.key.is_empty() or key.is_empty() or edit.key == key): return false
	if not active_id.is_empty(): return true
	return offline_error.is_empty() and scope in ["Persistent", "Progress"] and not EditorInterface.is_playing_scene() and sessions.is_empty()

func confirm_reset_all() -> void:
	var dialog := ConfirmationDialog.new()
	dialog.title = "Reset Persistent Variables"
	dialog.dialog_text = "Restore declared defaults and remove values with no default in the debug profile?"
	dialog.ok_button_text = "Reset All"
	dialog.confirmed.connect(func(): change_value("reset_data", "Persistent", []))
	dialog.confirmed.connect(dialog.queue_free)
	dialog.canceled.connect(dialog.queue_free)
	add_child(dialog)
	dialog.popup_centered()

func change_value(action: String, scope: String, path: Array, value = null, tile: ValueControl = null) -> void:
	var key := "" if path.is_empty() else str(path[0])
	if not can_edit(scope, key): return
	var members := path.slice(1)
	var player := active_player()
	if not player.is_empty():
		request_id += 1
		pending[request_id] = {"scope": scope, "key": key, "time": Time.get_ticks_msec(), "control": tile}
		if tile: tile.set_writable(false)
		else: reset_all.disabled = true
		command.emit(player.session, player.player, action, {"scope": scope, "key": key, "members": members, "value": value, "request": request_id})
	else:
		var problem := write_profile(action, scope, key, members, value)
		read_profile()
		show_result(tile, problem)

func write_profile(action: String, scope: String, key: String, members: Array, value) -> String:
	var context := profile_context(true)
	if context.is_empty(): return "Register a RenDot game first."
	if context.has("error"): return context.error
	var storage: Storage = context.storage
	var problem: String = context.progress_error if scope == "Progress" and key == "Read dialogue" else context.persistent_error
	if problem.is_empty(): problem = store_profile_value(context, action, scope, key, members, value)
	storage.unlock_profile()
	return problem

func store_profile_value(context: Dictionary, action: String, scope: String, key: String, members: Array, value) -> String:
	var result: Error
	if scope == "Progress" and key == "Read dialogue":
		context.progress.seen = {}
		result = context.storage.write("profile", context.progress)
	else:
		var persistent: Dictionary = context.values
		if scope == "Progress": persistent.erase(Data.PROGRESS[key])
		elif action == "edit_data":
			var updated := Data.replace_member(persistent.get(key, snapshots.get("Persistent", {}).get(key)), members, value)
			if updated.has("error"): return updated.error
			persistent[key] = updated.value
		else:
			for name in Data.profile_keys(persistent, key): persistent.erase(name)
		var problem := Data.Profile.values_error(persistent)
		if not problem.is_empty(): return problem
		result = context.storage.write("persistent", Data.Profile.encode(persistent), Data.Profile.decode)
	return "" if result == OK else context.storage.last_error

func show_result(tile, problem: String) -> void:
	if is_instance_valid(tile): tile.show_feedback(problem, not problem.is_empty())
	else: set_feedback(feedback, problem if not problem.is_empty() else "Persistent variables reset.", not problem.is_empty())

func set_feedback(label: Label, message: String, failed := false) -> void:
	label.text = message
	label.visible = not message.is_empty()
	if failed: label.add_theme_color_override("font_color", get_theme_color("error_color", "Editor"))
	else: label.remove_theme_color_override("font_color")
