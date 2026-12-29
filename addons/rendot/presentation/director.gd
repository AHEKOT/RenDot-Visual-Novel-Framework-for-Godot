extends PanelContainer
## Native stage authoring for a configured editable source directory.
const Settings = preload("res://addons/rendot/runtime/director_settings.gd")
const Catalog = preload("res://addons/rendot/runtime/asset_catalog.gd")
const StageState = preload("res://addons/rendot/runtime/stage_state.gd")
const StageCalls = preload("res://addons/rendot/runtime/stage_calls.gd")
const Document = preload("res://addons/rendot/language/source_document.gd")
var player
var mode_buttons := {}
var commands_by_tag := {}
var image_list: OptionButton
var position_list: OptionButton
var music_list: OptionButton
var commands: TextEdit
var status: Label
var preview_source: Array[String] = []

func setup(owner_player) -> void:
	player = owner_player
	position = Vector2(15, 15)
	size = Vector2(480, 485)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var box := VBoxContainer.new()
	add_child(box)
	var heading := Label.new()
	heading.text = "RenDot Director"
	box.add_child(heading)
	image_list = OptionButton.new()
	box.add_child(image_list)
	image_list.item_selected.connect(update_buttons)
	position_list = OptionButton.new()
	box.add_child(position_list)
	var row := HBoxContainer.new()
	box.add_child(row)
	for mode in ["Scene", "Show", "Hide"]:
		var button := Button.new()
		button.text = mode
		mode_buttons[mode.to_lower()] = button
		button.pressed.connect(preview.bind(mode.to_lower()))
		row.add_child(button)
	var audio_row := HBoxContainer.new()
	box.add_child(audio_row)
	music_list = OptionButton.new()
	music_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for name in player.assets:
		if player.assets[name].get_extension() in ["ogg", "wav", "mp3"]: music_list.add_item(name)
	audio_row.add_child(music_list)
	for mode in ["Play Music", "Stop Music"]:
		var button := Button.new()
		button.text = mode
		button.pressed.connect(preview_music.bind(mode == "Play Music"))
		audio_row.add_child(button)
	commands = TextEdit.new()
	commands.editable = false
	commands.custom_minimum_size = Vector2(460, 230)
	box.add_child(commands)
	var save := Button.new()
	save.text = "Insert Commands into Script"
	save.disabled = not OS.has_feature("editor") or player.editable_source_root.is_empty()
	save.pressed.connect(save_source)
	box.add_child(save)
	var close := Button.new()
	close.text = "Close (D)"
	close.pressed.connect(toggle)
	box.add_child(close)
	status = Label.new()
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.text = "Insertion point: current dialogue."
	box.add_child(status)
	hide()

func toggle() -> void:
	visible = not visible
	if visible: refresh_options()
	player.vm.variables.director.state.show_director = visible

func refresh_options() -> void:
	var previous := image_list.text
	var placement := position_list.text
	image_list.clear()
	position_list.clear()
	var vm = player.vm
	var settings: Dictionary = vm.variables.director
	var problem := Settings.error(settings)
	if not problem.is_empty():
		status.text = problem
		update_buttons(-1)
		return
	var names := {}
	var tags := {}
	for image in vm.image_catalog.keys() + Array(Catalog.image_names(player.assets)):
		if image.contains("/") or image.contains(".") or image.contains("\n"): continue
		names[image] = true
		tags[image.get_slice(" ", 0)] = true
	var showing := {}
	for tag in tags:
		if not vm.stage_image(StageState.key(tag, vm.default_stage_layer(tag))).is_empty():
			showing[tag] = true
	commands_by_tag = Settings.commands(settings, tags, showing)
	var sorted := names.keys()
	sorted.sort()
	for image: String in sorted:
		if not commands_by_tag.has(image.get_slice(" ", 0)): continue
		image_list.add_item(image)
		if image == previous: image_list.select(image_list.item_count - 1)
	for name in settings.get("transforms", ["center", "left", "right", "truecenter"]):
		if not vm.stage_transform_error({"transform":name}).is_empty(): continue
		position_list.add_item(name)
		if name == placement: position_list.select(position_list.item_count - 1)
	update_buttons(image_list.selected)

func update_buttons(index: int) -> void:
	var tag := image_list.get_item_text(index).get_slice(" ", 0) if index >= 0 else ""
	for mode in mode_buttons:
		mode_buttons[mode].disabled = mode not in commands_by_tag.get(tag, [])
	position_list.disabled = mode_buttons.show.disabled or position_list.item_count == 0

func preview(mode: String) -> void:
	if image_list.selected < 0 or not mode_buttons.has(mode) or mode_buttons[mode].disabled: return
	var image_name := image_list.get_item_text(image_list.selected)
	if mode == "hide": image_name = image_name.get_slice(" ", 0)
	var use_position := mode == "show" and position_list.selected >= 0
	var placement := position_list.get_item_text(position_list.selected) if use_position else ""
	var op := StageCalls.operation("stage.show", [image_name], {}, "director/" + str(preview_source.size()))
	op.op = mode
	if use_position: op.at = [{"type": "Name", "id": placement}]
	player.sync_clock()
	player.vm.update_stage(op)
	if not player.vm.error.is_empty(): return
	player.draw_stage(player.vm.stage)
	refresh_options()
	preview_source.append(mode + " " + image_name + (" at " + placement if use_position else ""))
	commands.text = "\n".join(preview_source)

func preview_music(play: bool) -> void:
	var name := music_list.get_item_text(music_list.selected)
	player.vm.audio_revision += 1
	if play:
		player.vm.audio.music = {"asset": name, "serial": player.vm.audio_revision, "position": 0.0, "loop": true, "queue": [], "fadein": 0.0, "volume": 1.0}
	else: player.vm.audio.erase("music")
	player.sync_audio()
	preview_source.append("play music " + JSON.stringify(name) if play else "stop music")
	commands.text = "\n".join(preview_source)

func save_source() -> void:
	if preview_source.is_empty():
		status.text = "Preview at least one command first."
		return
	var wait: Dictionary = player.vm.waiting
	var file := str(wait.get("file", ""))
	var relative := not file.is_absolute_path() and file.simplify_path() == file and not file.begins_with("../")
	if not relative or file.get_extension() != "rds" or not player.compiled.get("source_hashes", {}).has(file) \
			or not OS.has_feature("editor") or player.editable_source_root.is_empty():
		status.text = "The current interaction has no editable source location."
		return
	var path: String = player.editable_source_root.path_join(file)
	var decoded := Document.decode_source(FileAccess.get_file_as_bytes(path))
	if decoded.is_empty() or decoded.text.sha256_text() != player.compiled.source_hashes[file]:
		status.text = "This script has changed. Rebuild the program before inserting more commands."
		return
	var source: String = decoded.text
	var prefix := "\ufeff" if decoded.has_bom else ""
	var newline := "\r\n" if "\r\n" in source else "\n"
	var lines := source.split("\n")
	var line := int(wait.get("line", 0)) - 1
	if line < 0 or line >= lines.size(): return
	var indentation := lines[line].substr(0, lines[line].length() - lines[line].strip_edges(true, false).length())
	var insertion := ""
	for command in preview_source: insertion += indentation + command + newline
	lines[line] = insertion + lines[line]
	# The editor service is excluded from exported games.
	var service = load("res://addons/rendot/editor/project_service.gd").new()
	service.publish_story_edits({path: prefix + "\n".join(lines)}, {path: (prefix + source).sha256_text()})
	status.text = "Commands inserted into " + file + ". Build required." if service.failures.is_empty() else service.failures[0]
