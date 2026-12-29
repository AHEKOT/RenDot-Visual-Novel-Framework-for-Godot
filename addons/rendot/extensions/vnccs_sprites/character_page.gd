@tool
extends "connector_page.gd"
## Costume references and the connected VNCCS Character Creator.
const Client = preload("comfy_client.gd")
const Simple = preload("simple_prompt.gd")
const Replacement = preload("sprite_replacement.gd")
# Keep the saved family indices stable.
const MODES := ["qi2", "anima", "illustrious", "ideogram4.6"]
var tag := ""
var costume := ""
var creator := false
var working := false
var catalog := {}
var catalog_address := ""
var candidate := ""
var editing := {}
var info := {}
var profile := {}
var feedback: Label
var connection := Client.new()
var mode := 0
var styles := {}
var style_issue := ""
var loading := false
const MODEL_DEFAULTS := [
	{"diffusion_model_name": "qwen_image_2.1_int8_convrot.safetensors", "clip_name": "qwen3vl_8b_int8_convrot.safetensors",
		"vae_name": "qwen_image_2.1_vae_bf16.safetensors"},
	{"clip_name": "qwen_3_06b_base.safetensors", "vae_name": "qwen_image_vae.safetensors"},
	{},
	{"diffusion_model_name": "ideogram_4.6_int8_convrot.safetensors", "clip_name": "qwen3vl_8b_int8_convrot.safetensors",
		"vae_name": "flux2-klein-rgba-vae.safetensors"},
]

func _ready() -> void:
	add_child(connection)

func refresh() -> void:
	for child in get_children():
		if child is Control:
			remove_child(child)
			child.queue_free()
	if library.actors.is_empty():
		text(self, "No stage characters found.")
		return
	if not library.actors.has(tag): tag = library.actors.keys()[0]
	var outfits: Array = library.costumes[tag]
	if costume not in outfits: costume = outfits[0]
	if creator: build_creator()
	else: build_references()
	feedback = text(self, "", 13)

func build_references() -> void:
	var selectors := row(self)
	var actors := library.actors.keys()
	var actor_label := text(selectors, "Character", 14, true)
	actor_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	actor_label.size_flags_horizontal = SIZE_SHRINK_BEGIN
	var actor_menu := picker(selectors, "Character", actors, func(i):
		tag = actors[i]
		refresh())
	actor_menu.select(actors.find(tag))
	var outfit_label := text(selectors, "Costume", 14, true)
	outfit_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	outfit_label.size_flags_horizontal = SIZE_SHRINK_BEGIN
	var outfits: Array = library.costumes[tag]
	var outfit_menu := picker(selectors, "Costume", outfits, func(i):
		costume = outfits[i]
		refresh())
	outfit_menu.select(outfits.find(costume))
	var layout := row(self)
	layout.size_flags_vertical = SIZE_EXPAND_FILL
	var data := library.costume(tag, costume)
	for key in ["base", "extra"]:
		var content := card(layout)
		text(content, "Costume base" if key == "base" else "Portrait or other reference", 16, true)
		var view := Viewer.new()
		view.size_flags_vertical = SIZE_EXPAND_FILL
		content.add_child(view)
		view.load_sprite(References.resolve(data.get(key, "")))
		if view.texture == null:
			text(content, "Choose a base for this costume." if key == "base" else "Optional", 13, false, true)
		var bar := HFlowContainer.new()
		content.add_child(bar)
		action(bar, "Load Image…", choose_file.bind(data, key))
		if key == "base":
			action(bar, "Character Creator…", start_creator, true)
			var age := SpinBox.new()
			age.prefix = "Age"
			age.accessibility_name = "Character age"
			age.min_value = 1
			age.max_value = 100
			age.value = library.character_age(tag, costume)
			age.value_changed.connect(func(value):
				data.age = int(value)
				library.save_settings())
			bar.add_child(age)
			var gender := row(bar)
			text(gender, "Gender", 13).autowrap_mode = TextServer.AUTOWRAP_OFF
			var options := ["female", "male"]
			var menu := picker(gender, "Gender", ["Female", "Male"], func(i):
				data.sex = options[i]
				library.save_settings())
			menu.custom_minimum_size.x = px(105)
			menu.select(options.find(library.character_sex(tag, costume)))
		elif data.has(key):
			action(bar, "Remove", func():
				data.erase(key)
				library.save_settings()
				refresh())

func choose_file(data: Dictionary, key: String) -> void:
	var dialog := FileDialog.new()
	dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.filters = PackedStringArray(["*.png,*.jpg,*.jpeg,*.webp ; Images"])
	add_child(dialog)
	dialog.file_selected.connect(func(path):
		var image := Batch.read_source_image(path)
		var saved := References.store(image)
		if saved.is_empty():
			feedback.text = "Could not read or cache " + path.get_file()
			return
		data[key] = saved
		library.save_settings()
		refresh())
	dialog.visibility_changed.connect(func():
		if not dialog.visible: dialog.queue_free())
	dialog.popup_centered_ratio(0.7)

func start_creator() -> void:
	var data := library.costume(tag, costume)
	editing = data.get("creator", {}).duplicate(true)
	mode = clampi(int(editing.get("mode", 0)), 0, MODES.size() - 1)
	info = editing.get_or_add("info", {})
	info.age = library.character_age(tag, costume)
	info.sex = library.character_sex(tag, costume)
	candidate = ""
	creator = true
	connection.address = host.client.address
	catalog_address = connection.address
	catalog.clear()
	styles.clear()
	style_issue = ""
	loading = true
	refresh()
	var server := catalog_address
	var reply := await connection.context_lists()
	if not creator or server != catalog_address: return
	loading = false
	if reply.get("value") is Dictionary:
		catalog = reply.value
		refresh()
	else:
		refresh()
		feedback.text = reply.get("error", "Could not read the ComfyUI model catalog.")

func build_creator() -> void:
	var heading := row(self)
	text(heading, "Character Creator · %s / %s" % [tag, costume], 17, true)
	action(heading, "Cancel", func():
		creator = false
		refresh()).disabled = working
	action(heading, "Use as Base", use_base, true).disabled = candidate.is_empty() or working
	if loading:
		text(self, "Loading installed models…")
		return
	var layout := row(self)
	layout.size_flags_vertical = SIZE_EXPAND_FILL
	var traits := scroll_column(layout)
	text(traits, "Attributes", 16, true)
	choice(traits, info, "Gender", "sex", ["female", "male"])
	choice(traits, info, "Framing", "framing", ["Full_body", "cowboy_shot"])
	number(traits, info, "Age", "age", 25, 1, 100)
	for pair in [["Race", "race"], ["Skin", "skin_color"], ["Body", "body"], ["Breast size", "breast_size"],
			["Hair", "hair"], ["Eyes", "eyes"], ["Face", "face"], ["Details", "additional_details"]]:
		input(traits, info, pair[0], pair[1])
	var supports_alpha := mode in [0, 3]
	if not supports_alpha and info.get("background_color") == "Transparent": info.background_color = "Green"
	choice(traits, info, "Background", "background_color", ["Transparent", "Green", "Blue"] if supports_alpha else ["Green", "Blue"])
	var center := column(layout)
	var image := Viewer.new()
	image.size_flags_vertical = SIZE_EXPAND_FILL
	center.add_child(image)
	image.load_sprite(References.resolve(candidate))
	text(center, "Generates a separate VNCCS character for this costume on the connected server.", 12, false, true)
	action(center, "Generating…" if working else "Generate Base", generate_base, true).disabled = working or host.busy()
	var controls := scroll_column(layout)
	text(controls, "Generation", 16, true)
	var modes := picker(controls, "Model family", ["Qwen Image 2.1", "ANIMA", "Illustrious", "Ideogram 4.6"], func(i):
		mode = i
		style_issue = ""
		candidate = ""
		refresh())
	modes.select(mode)
	modes.disabled = working
	profile = editing.get_or_add(MODES[mode], {})
	if mode == 2:
		model_field(controls, "Checkpoint", "ckpt_name", "checkpoints")
		model_field(controls, "Age LoRA", "age_lora_name", "loras", true)
	else:
		model_field(controls, "Diffusion model", "diffusion_model_name", "diffusion_models")
		model_field(controls, "Text encoder", "clip_name", "text_encoders")
		model_field(controls, "VAE", "vae_name", "vae_models")
	if supports_alpha:
		toggle(controls, "Magic Prompt" if mode == 3 else "Prompt enhancement", "qi2_prompt_enhancement", true)
	if mode == 0:
		number(controls, profile, "Character Overhaul", "qi2_overhaul_strength", 0.5, 0, 1, 0.25)
		var cache: Dictionary = profile.get_or_add("qi2_cache", {})
		choice(controls, cache, "Cache device", "device", ["gpu", "auto", "cpu", "off"])
		choice(controls, cache, "Cache precision", "dtype", ["int8", "default", "int4"])
	number(controls, profile, "Resolution (MP)", "mp", host.resolution.value, 1, 4, 0.1)
	number(controls, profile, "Seed", "seed", 0, 0, 4294967295)
	choice(controls, profile, "Seed mode", "seed_mode", ["fixed", "randomize"])
	var style_menu := choice(controls, info, "Style", "style", ["none", "custom"])
	input(controls, info, "Custom style", "custom_style")
	var secondary: Dictionary = info.get_or_add("secondary_style", {})
	var secondary_menu := choice(controls, secondary, "Secondary style", "style", ["none", "custom"])
	input(controls, secondary, "Custom secondary style", "custom_style")
	if not catalog.is_empty(): load_styles([style_menu, secondary_menu], MODES[mode])
	for pair in [["Aesthetics", "aesthetics"], ["Negative prompt", "negative_prompt"], ["LoRA prompt", "lora_prompt"]]:
		input(controls, info, pair[0], pair[1])
	choice(controls, profile, "Sampler", "sampler", catalog.get("samplers", ["euler", "er_sde"]), "er_sde" if mode == 1 else "euler")
	number(controls, profile, "Steps", "steps", [25, 30, 20, 12][mode], 1, 150)
	if mode == 3:
		profile.merge({"scheduler": "ideogram4", "cfg": 1.0, "clip_type": "ideogram4", "turbo_enabled": false}, true)
	else:
		choice(controls, profile, "Scheduler", "scheduler", catalog.get("schedulers", ["simple", "normal"]), "normal" if mode == 2 else "simple")
		number(controls, profile, "CFG", "cfg", [1, 4, 8][mode], 0, 30, 0.1)
		if mode != 2: toggle(controls, "Turbo", "turbo_enabled", false)
		model_field(controls, "DMD LoRA", "dmd_lora_name", "loras", true)
		number(controls, profile, "DMD strength", "dmd_lora_strength", 1, 0, 2, 0.05)
	var stack: Array = profile.get_or_add("lora_stack", [])
	for slot in 5:
		if stack.size() <= slot: stack.append({})
		var item: Dictionary = stack[slot]
		choice(controls, item, "LoRA %d" % [slot + 1], "name", [""] + catalog.get("loras", []))
		number(controls, item, "Strength", "strength", 1, -2, 2, 0.05)

func load_styles(menus: Array, family: String) -> void:
	if not styles.has(family):
		var server := connection.address
		var reply := await connection.json("/vnccs/character_styles?mode=" + family)
		if server != connection.address or family != MODES[mode] or not is_instance_valid(menus[0]): return
		if not reply.get("value") is Dictionary or not reply.value.get("groups") is Array:
			var issue: String = reply.get("error", "VNCCS returned an invalid style catalog.")
			if family == "ideogram4.6" and reply.get("status") == 400:
				style_issue = "Ideogram 4.6 requires VNCCS 3.4.6 or later."
				issue = style_issue
			if is_instance_valid(feedback): feedback.text = issue
			return
		style_issue = ""
		styles[family] = []
		for section in reply.value.get("groups", []):
			for style in section.get("styles", []):
				if style.has("id") and style.id not in ["none", "custom"]: styles[family].append(style.id)
	for menu: OptionButton in menus:
		if not is_instance_valid(menu): return
		for id in styles[family]:
			if id != menu.text: menu.add_item(id)

func choice(parent: Control, data: Dictionary, title: String, key: String, values: Array, fallback := "") -> OptionButton:
	text(parent, title, 12, false, true)
	var selected: String = data.get(key, fallback if fallback in values else (values.front() if not values.is_empty() else ""))
	if selected not in values: values = [selected] + values
	data[key] = selected
	var menu := picker(parent, title, values, Callable())
	menu.item_selected.connect(func(i): data[key] = menu.get_item_text(i))
	menu.select(values.find(selected))
	menu.disabled = working
	return menu

func model_field(parent: Control, title: String, key: String, list: String, optional := false) -> void:
	var assets: Array = catalog.get(list, [])
	var desired: String = MODEL_DEFAULTS[mode].get(key, "")
	if assets.is_empty():
		if not desired.is_empty() and not catalog.is_empty(): profile.get_or_add(key, desired)
		input(parent, profile, title, key)
		return
	var preferred := ""
	for file: String in assets:
		if file.replace("\\", "/").get_file() == desired:
			preferred = file
			break
	if mode == 3 and not desired.is_empty() and preferred.is_empty():
		preferred = desired
		assets = [desired] + assets
	if not optional and preferred.is_empty():
		var match_text: String = ["qwen", "anima", "illustrious", "ideogram"][mode]
		for file: String in assets:
			if match_text in file.to_lower():
				preferred = file
				break
	choice(parent, profile, title, key, [""] + assets if optional else assets, preferred)

func number(parent: Control, data: Dictionary, title: String, key: String, initial: float, low: float, high: float, step := 1.0) -> void:
	var line := row(parent)
	text(line, title)
	var spin := SpinBox.new()
	spin.min_value = low
	spin.max_value = high
	spin.step = step
	spin.value = data.get_or_add(key, initial)
	spin.editable = not working
	spin.value_changed.connect(func(value): data[key] = value)
	line.add_child(spin)

func input(parent: Control, data: Dictionary, title: String, key: String) -> void:
	text(parent, title, 12, false, true)
	var line := LineEdit.new()
	line.text = data.get(key, "")
	line.editable = not working
	line.text_changed.connect(func(value): data[key] = value)
	parent.add_child(line)

func toggle(parent: Control, title: String, key: String, initial: bool) -> void:
	var box := CheckBox.new()
	box.text = title
	box.button_pressed = profile.get_or_add(key, initial)
	box.disabled = working
	box.toggled.connect(func(on): profile[key] = on)
	parent.add_child(box)

func generate_base() -> void:
	if host.busy() or working: return
	if catalog_address != host.client.address:
		feedback.text = "The ComfyUI address changed. Reopen Character Creator to load its models."
		return
	if loading: return
	if not style_issue.is_empty():
		feedback.text = style_issue
		return
	working = true
	refresh()
	host.update_actions()
	var settings := profile.duplicate(true)
	settings.generation_mode = MODES[mode]
	settings.target_size = roundi(settings.mp * 1024)
	settings.erase("mp")
	settings.seed = int(settings.seed)
	settings.steps = int(settings.steps)
	settings.lora_stack = settings.lora_stack.filter(func(item): return not item.name.is_empty())
	if mode == 0:
		settings.qi2_overhaul_strength = snappedf(settings.qi2_overhaul_strength, 0.25)
	var remote := "RenDot_" + (ProjectSettings.globalize_path(library.game.resource_path) + "/" + tag + "/" + costume).sha256_text().left(20)
	var payload := {"character": remote, "character_info": info, "gen_settings": settings}
	var graph := {"creator": Simple.node("CharacterCreatorV2", {"widget_data": JSON.stringify(payload)}),
		"preview": Simple.node("PreviewImage", {"images": ["creator", 0]})}
	var reply := await Replacement.wait_for_outputs(connection, graph)
	if not reply.has("error"): reply = await Replacement.download_preview(connection, reply.outputs, "preview")
	working = false
	if reply.has("image"): candidate = References.store(reply.image)
	host.update_actions()
	refresh()
	feedback.text = reply.get("error", "Choose Use as Base to confirm." if not candidate.is_empty() else "Could not cache the generated base.")

func use_base() -> void:
	var data := library.costume(tag, costume)
	data.base = candidate
	data.erase("age")
	data.erase("sex")
	editing.mode = mode
	data.creator = editing
	library.save_settings()
	creator = false
	refresh()
