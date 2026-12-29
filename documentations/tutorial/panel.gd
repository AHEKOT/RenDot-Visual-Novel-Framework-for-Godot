extends "res://addons/rendot/presentation/native_ui/screen.gd"
## A small 2D module for trying Inspector properties and Control Bindings.
const StateButtons = preload("res://buttons.gd")
const Buttons = preload("res://button_examples.gd")
const FACE = preload("res://Lora.ttf")
const INK := Color("#183e30")
const PAPER := Color("#fffdf0")

var issue := ""
var interaction

var example_buttons: Array[BaseButton] = []

func set_targets(frame: Dictionary) -> void:
	if interaction != null and interaction.has_method("entry"): frame.entry = interaction.entry()
	if example_buttons.is_empty(): return
	frame.targets = []
	frame.roles = []
	frame.checked = []
	for button in example_buttons:
		var rect := button.get_global_rect()
		frame.targets.append([rect.position.x / size.x,rect.position.y / size.y,
			rect.size.x / size.x,rect.size.y / size.y])
		frame.choices.append(button.text if button is Button else button.tooltip_text)
		frame.roles.append("disabled" if button.disabled else "button")
		frame.checked.append(button.button_pressed if button.toggle_mode else null)

func prepare(sample: Dictionary, art: Dictionary = {}) -> void:
	screen_name = "journal"
	editor_preview = true
	size = Vector2(1024, 614)
	if sample.target in ["speaker","navigation","textbox","inset","line_gap","unvoiced","line_face","alongside","question"]:
		preload("res://starter.gd").place(self,sample)
		return
	if sample.target in ["poster","headings","badge","counter"]:
		preload("res://theme_examples.gd").place(self,sample)
		return
	if sample.target in ["text","visible","enabled","selected","items","level","shells"]:
		preload("res://binding_examples.gd").place(self,sample)
		return
	if sample.target in ["boxes","grid","margins","wrap"]:
		preload("res://layout_examples.gd").place(self,sample)
		return
	if sample.target in ["wrap_note","ellipsis","accent_word","verse"]:
		preload("res://label_examples.gd").place(self,sample)
		return
	if sample.target in ["fair_pass","tiles"]:
		interaction = preload("res://input_examples.gd").new()
		interaction.place(self,sample)
		return
	if sample.target in ["directions","pinpoint","bounds"]:
		interaction = preload("res://focus_examples.gd").new()
		interaction.place(self,sample)
		return
	if sample.target in ["pocket","planter"]:
		interaction = preload("res://drag_examples.gd").new()
		interaction.place(self,sample,art)
		return
	if sample.target in StateButtons.TARGETS:
		StateButtons.new().place(self,sample,art)
		return
	if sample.target in Buttons.TARGETS:
		Buttons.place(self,sample,art)
		for index in sample.get("events",[]): example_buttons[int(index)].press()
		return
	if sample.target in ["night_lights","curtain"]:
		interaction = preload("res://range_examples.gd").new()
		interaction.place(self,sample,art)
		return
	issue = "Unknown Control example: " + str(sample.target)

func make_button(parent: Control, caption: String) -> Button:
	var option := Button.new()
	option.text = caption
	option.custom_minimum_size = Vector2(154, 68)
	option.add_theme_font_override("font", FACE)
	option.add_theme_font_size_override("font_size", 34)
	for key in ["normal", "pressed", "disabled"]:
		var style := StyleBoxFlat.new()
		style.set_corner_radius_all(12)
		style.bg_color = {"normal":INK, "disabled":Color("#cad1cd"), "pressed":Color("#a45116")}[key]
		option.add_theme_stylebox_override(key, style)
		option.add_theme_color_override("font_color" if key == "normal" else "font_" + key + "_color", Color("#414947") if key == "disabled" else PAPER)
	parent.add_child(option)
	return option
