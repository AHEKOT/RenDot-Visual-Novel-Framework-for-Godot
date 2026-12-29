@tool
extends VBoxContainer
## Select a SeedVR2 model and upscale existing sprites.

const BatchSource = preload("../../language/source_document.gd")
const Client = preload("res://addons/rendot/extensions/vnccs_sprites/comfy_client.gd")
const Story = preload("res://addons/rendot/extensions/vnccs_sprites/story_index.gd")
const Upscale = preload("res://addons/rendot/extensions/vnccs_sprites/upscale_batch.gd")
const Replacement = preload("res://addons/rendot/extensions/vnccs_sprites/sprite_replacement.gd")
const UpscaleProgress = preload("res://addons/rendot/extensions/vnccs_sprites/upscale_progress.gd")
const ROUTE := "/vnccs/character_generator"
const DEFAULT_MODEL := "seedvr2_3b_fp8_e4m3fn.safetensors"
const SETTINGS_KEY := "vnccs_sprite_upscale"

signal working_changed

var game: Resource
var scale_factor := 1.0
var working := false
var blocked := false
var client: Client
var model: OptionButton
var character: OptionButton
var short_edge: SpinBox
var maximum_edge: SpinBox
var download: Button
var start: Button
var sprite_count: Label
var feedback: Label
var progress: ProgressBar
var run_view: UpscaleProgress
var paths: Array[String] = []
var models: Array[Dictionary] = []
var vae := ""
var loading := false
var recovery_error := ""
var recovered_root := ""
var last_run: Dictionary

func _ready() -> void:
	last_run = EditorInterface.get_editor_settings().get_project_metadata("rendot", SETTINGS_KEY, {})
	client = Client.new()
	add_child(client)
	var form := VBoxContainer.new()
	form.add_theme_constant_override("separation", px(12))
	form.size_flags_vertical = SIZE_EXPAND_FILL
	add_child(form)

	var model_row := row(form, "Model")
	model = picker(model_row, "SeedVR2 model")
	model.item_selected.connect(func(_index): update_actions())
	download = Button.new()
	download.text = "Download"
	download.pressed.connect(download_model)
	model_row.add_child(download)

	var character_row := row(form, "Character")
	character = picker(character_row, "Character")
	character.item_selected.connect(func(_index): update_sprite_count())
	sprite_count = Label.new()
	character_row.add_child(sprite_count)

	short_edge = edge_field(form, "Target Short Edge", 16, int(last_run.get("short_edge", 2048)))
	maximum_edge = edge_field(form, "Maximum Edge", 0, int(last_run.get("maximum_edge", 3840)))
	maximum_edge.tooltip_text = "0 leaves the longest edge uncapped."
	progress = ProgressBar.new()
	progress.accessibility_name = "Upscale progress"
	form.add_child(progress)
	progress.hide()
	feedback = Label.new()
	feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	form.add_child(feedback)
	run_view = UpscaleProgress.new()
	run_view.scale_factor = scale_factor
	run_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	form.add_child(run_view)
	run_view.hide()
	start = Button.new()
	start.text = "Start Upscale"
	start.theme_type_variation = &"AccentButton"
	start.pressed.connect(run_batch)
	form.add_child(start)
	update_actions()

func open(server: String) -> void:
	if working or (loading and client.address == server): return
	client.address = server
	load_characters()
	if not recovery_error.is_empty():
		show_feedback(recovery_error, true)
		return
	progress.hide()
	load_models()

func set_game(value: Resource) -> void:
	game = value
	if value == null or working: return
	var root := Story.sprites_root(value)
	if root == recovered_root: return
	recovered_root = root
	var result := Replacement.recover(root, Replacement.UPSCALE)
	recovery_error = result.get("error", "")
	if result.has("paths") and not result.paths.is_empty():
		EditorInterface.get_resource_filesystem().reimport_files.call_deferred(result.paths)

func load_characters() -> void:
	var previous: Variant = character.get_selected_metadata()
	var alias: String = previous.alias if previous != null else last_run.get("character", "")
	character.clear()
	character.add_item("All characters")
	if game != null and game.characters != null:
		for actor: Resource in game.characters.characters:
			if actor == null or actor.alias.is_empty(): continue
			character.add_item(actor.stage_tag())
			var index := character.item_count - 1
			character.set_item_metadata(index, actor)
			if actor.alias == alias: character.select(index)
	if character.selected < 0 and character.item_count > 0: character.select(0)
	update_sprite_count()

func update_sprite_count() -> void:
	paths.clear()
	if game != null and character.selected >= 0:
		if character.selected == 0 and game.characters != null:
			var root := Story.sprites_root(game)
			var files := BatchSource.files(root)
			var sources: Dictionary = game.characters.sprite_sources(root, files, true)
			var unique := {}
			for groups: Dictionary in sources.values():
				for group: Array in groups.values():
					for path in group: unique[path] = true
			paths.assign(unique.keys())
			paths.sort()
		elif character.selected > 0:
			paths = Replacement.files(game, character.get_selected_metadata())
	sprite_count.text = "%d sprite%s" % [paths.size(), "" if paths.size() == 1 else "s"]
	update_actions()

func load_models() -> void:
	var previous: String = selected_model().get("name", last_run.get("model", DEFAULT_MODEL))
	loading = true
	update_actions()
	show_feedback("Checking SeedVR2 models…")
	var server := client.address
	var catalog := await client.json(ROUTE + "/seedvr_models")
	if server != client.address: return
	loading = false
	model.clear()
	models.clear()
	vae = ""
	if catalog.has("error"):
		show_feedback(catalog.error, true)
	elif not catalog.value is Dictionary or not catalog.value.get("models") is Array or not catalog.value.get("vae") is Array:
		show_feedback("VNCCS returned an invalid SeedVR2 catalog.", true)
	else:
		for entry in catalog.value.vae:
			if valid_entry(entry) and entry.get("status") == "installed":
				vae = str(entry.name)
				break
		for entry in catalog.value.models:
			if not valid_entry(entry): continue
			models.append(entry)
			var installed: bool = entry.get("status") == "installed" and not vae.is_empty()
			var label := str(entry.name).get_basename()
			model.add_item(label if installed else "%s · Download required" % label)
			if entry.name == previous: model.select(model.item_count - 1)
		if model.selected < 0 and not models.is_empty(): model.select(0)
		if models.is_empty(): show_feedback("VNCCS returned no SeedVR2 models.", true)
		elif game == null: show_feedback("Register a RenDot game to select a character.")
		else: show_feedback("")
	update_actions()

static func valid_entry(entry: Variant) -> bool:
	if not entry is Dictionary or not entry.get("name") is String: return false
	var file: String = entry.name
	return file == file.get_file() and not file.contains("\\") and file.get_extension() == "safetensors"

func selected_model() -> Dictionary:
	return models[model.selected] if model.selected >= 0 and model.selected < models.size() else {}

func download_model() -> void:
	if download.disabled: return
	var file: String = selected_model().name
	set_working(true)
	show_progress(0, 0, "Queuing the SeedVR2 download…")
	var result := await client.json(ROUTE + "/seedvr_download", {"category": "models", "name": file},
		PackedStringArray(["X-VNCCS-CSRF: 1"]))
	var issue: String = result.get("error", "")
	if issue.is_empty(): issue = await watch_download(file)
	progress.hide()
	if issue.is_empty(): await load_models()
	else: show_feedback(issue, true)
	set_working(false)

func watch_download(file: String) -> String:
	var key := "models:" + file
	var missing := 0
	while true:
		var result := await client.json(ROUTE + "/seedvr_download_status")
		if result.has("error"): return str(result.error)
		if not result.value is Dictionary: return "VNCCS returned invalid download status."
		var states: Dictionary = result.value
		var current: Variant = states.get(key)
		if current is Dictionary:
			missing = 0
			match current.get("status"):
				"error": return str(current.get("message", "SeedVR2 download failed."))
				"installed": return ""
			var label := "Downloading SeedVR2 model"
			for status_key: String in states:
				if not status_key.begins_with("vae:"): continue
				var dependency: Variant = states[status_key]
				if dependency is Dictionary and dependency.get("status") == "downloading":
					current = dependency
					label = "Downloading SeedVR2 VAE"
					break
			var done: float = float(current.get("downloaded_bytes", 0))
			var total: float = float(current.get("total_bytes", 0))
			if current.get("status") == "queued": label = "SeedVR2 download queued"
			elif done > 0: label += " · %.1f MiB" % (done / 1048576.0)
			show_progress(done, total, label)
		else:
			missing += 1
			if missing >= 4: return "The download status was lost. Reopen Upscale to check installed models."
		await get_tree().create_timer(2.0).timeout
	return ""

func run_batch() -> void:
	if start.disabled or paths.is_empty() or game == null: return
	update_sprite_count()
	if paths.is_empty():
		show_feedback("The selected character has no sprites.", true)
		return
	var model_file: String = selected_model().name
	var root := Story.sprites_root(game)
	last_run = {"character": character.get_selected_metadata().alias if character.selected > 0 else "", "model": model_file,
		"short_edge": int(short_edge.value), "maximum_edge": int(maximum_edge.value)}
	EditorInterface.get_editor_settings().set_project_metadata("rendot", SETTINGS_KEY, last_run)
	set_working(true)
	progress.hide()
	show_feedback("")
	run_view.begin(paths)
	await get_tree().process_frame
	var result := await Upscale.run(client, root, paths.duplicate(), model_file, vae,
		last_run.short_edge, last_run.maximum_edge, on_sprite_update)
	if result.has("error"):
		run_view.set_activity("Upscale stopped")
		show_feedback(result.error, true)
	elif result.saved == 0:
		run_view.show_all_skipped()
	else:
		run_view.set_activity("Upscale complete")
	set_working(false)

func on_sprite_update(path: String, state: String, image: Image) -> void:
	run_view.update_sprite(path, state, image)
	if state == "saved":
		await get_tree().process_frame
		var filesystem := EditorInterface.get_resource_filesystem()
		while filesystem.is_importing() or filesystem.is_scanning():
			await get_tree().process_frame
		filesystem.reimport_files(PackedStringArray([path]))

func set_working(value: bool) -> void:
	working = value
	update_actions()
	working_changed.emit()

func show_progress(done: float, total: float, message: String) -> void:
	progress.indeterminate = total <= 0
	progress.show_percentage = total > 0
	progress.max_value = total if total > 0 else 100
	progress.value = done
	progress.show()
	show_feedback(message)

func show_feedback(message: String, failed := false) -> void:
	feedback.text = message
	feedback.visible = not message.is_empty()
	feedback.remove_theme_color_override("font_color")
	if failed: feedback.add_theme_color_override("font_color", get_theme_color("error_color", "Editor"))

func update_actions() -> void:
	if not is_instance_valid(start): return
	var locked := working or loading or blocked
	var selected := selected_model()
	var model_ready: bool = selected.get("status") == "installed" and not vae.is_empty()
	model.disabled = locked or models.is_empty()
	model.tooltip_text = str(selected.get("description", ""))
	character.disabled = locked or character.item_count == 0
	short_edge.editable = not locked
	maximum_edge.editable = not locked
	download.visible = not model_ready and not selected.is_empty()
	download.disabled = locked or not recovery_error.is_empty()
	start.disabled = locked or not model_ready or paths.is_empty() or not recovery_error.is_empty()

func row(parent: Control, caption: String) -> HBoxContainer:
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", px(8))
	parent.add_child(line)
	var label := Label.new()
	label.text = caption
	label.custom_minimum_size.x = px(140)
	line.add_child(label)
	return line

func picker(parent: Control, caption: String) -> OptionButton:
	var options := OptionButton.new()
	options.accessibility_name = caption
	options.fit_to_longest_item = false
	options.clip_text = true
	options.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(options)
	return options

func edge_field(parent: Control, caption: String, minimum: int, value: int) -> SpinBox:
	var line := row(parent, caption)
	var field := SpinBox.new()
	field.min_value = minimum
	field.max_value = Upscale.MAX_EDGE
	field.step = 2
	field.value = value
	field.suffix = "px"
	field.get_line_edit().accessibility_name = caption
	line.add_child(field)
	return field

func px(value: int) -> int:
	return roundi(value * scale_factor)
