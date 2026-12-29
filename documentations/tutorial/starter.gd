extends RefCounted
## Render the actual starter Controls in a private copy of each module.
const SAY = preload("res://addons/rendot/templates/screens/dialogue/say.tscn")
const TITLE = preload("res://addons/rendot/templates/screens/menus/main_menu.tscn")
const QUICK = preload("res://addons/rendot/templates/screens/overlays/quick_menu.tscn")
const CONFIRM = preload("res://addons/rendot/templates/screens/overlays/confirm.tscn")
const Preview = preload("res://addons/rendot/editor/gui_preview_host.gd")
const ALIGN := {"Left":HORIZONTAL_ALIGNMENT_LEFT,"Center":HORIZONTAL_ALIGNMENT_CENTER,"Right":HORIZONTAL_ALIGNMENT_RIGHT}

static func place(host: Control, sample: Dictionary) -> void:
	if sample.target == "alongside":
		var values := {"who":"Dot","what":sample.caption,"quick_menu":sample.shortcuts == "true"}
		preview(host,SAY,values)
		preview(host,QUICK,values)
		host.get_node("say/Window/Margins").add_theme_constant_override("margin_bottom",40)
		var actions: HBoxContainer = host.get_node("quick_menu/Actions")
		actions.offset_top = -40
		for button in actions.get_children(): button.add_theme_font_size_override("font_size",20)
		return
	if sample.target == "question":
		preview(host,CONFIRM,{"message":sample.question,"yes_action":null,"no_action":null})
		return
	var view = (TITLE if sample.target == "navigation" else SAY).instantiate()
	view.editor_preview = true
	host.add_child(view)
	if sample.target == "navigation":
		view.get_node("Navigation").add_theme_constant_override("separation",int(sample.gap))
		view.get_node("Title").text = "Firefly Hill"
		return
	var lines: VBoxContainer = view.get_node("Window/Margins/Lines")
	var who: Variant = "Dot"
	match sample.target:
		"speaker":
			lines.get_node("Speaker").horizontal_alignment = ALIGN[sample.alignment]
		"textbox":
			view.get_node("Window").offset_top = float(sample.top)
		"inset":
			view.get_node("Window/Margins").add_theme_constant_override("margin_left", int(sample.inset))
		"line_gap":
			lines.add_theme_constant_override("separation", int(sample.gap))
		"unvoiced":
			who = JSON.parse_string(sample.who)
		"line_face":
			var dialogue: RichTextLabel = lines.get_node("Dialogue")
			dialogue.add_theme_font_size_override("normal_font_size", int(sample.font))
			dialogue.add_theme_color_override("default_color", Color(sample.ink))
	view.refresh({"who":who,"what":sample.line})

static func preview(host: Control, scene: PackedScene, values: Dictionary) -> void:
	var view = scene.instantiate()
	var context: Dictionary = view.editor_preview_inputs.duplicate(true)
	context.merge(values,true)
	view.preview = true
	view.editor_preview = true
	view.player = Preview.new()
	view.player.design_size = host.size
	view.player.vm.variables = context
	view.state = {"preview":true}
	host.add_child(view)
	view.set_process(false)
	view.refresh(context)
	if not view.player.vm.error.is_empty(): host.issue = view.player.vm.error
