@tool
extends MarginContainer
## Isolated actor instance. Sliders only pin channels in the current preview.
const Tools = preload("res://addons/rendot/extensions/vnccs_flow/editor/tools.gd")
const Actor = preload("res://addons/rendot/extensions/vnccs_flow/actor.gd")
var scale_factor := 1.0
var game: Resource
var actor: Actor
var models := OptionButton.new()
var expression := OptionButton.new()
var pose := OptionButton.new()
var animation := OptionButton.new()
var canvas := ColorRect.new()
var controls := VBoxContainer.new()
var inspector := PanelContainer.new()
var rows := GridContainer.new()
var sliders := {}
var pins := {}
var refresh_time := 0.0

func _ready() -> void:
	var layout := VBoxContainer.new()
	add_child(layout)
	var split := HSplitContainer.new()
	split.size_flags_vertical = SIZE_EXPAND_FILL
	layout.add_child(split)
	var install := Button.new()
	install.text = "Install RenDot Flow Character Create"
	install.tooltip_text = "Copy the bundled skill into .agents/skills in this project."
	install.size_flags_horizontal = SIZE_SHRINK_END
	install.pressed.connect(func():
		var message := preload("res://addons/rendot/extensions/vnccs_flow/editor/skill.gd").install()
		EditorInterface.get_editor_toaster().push_toast(message))
	layout.add_child(install)
	canvas.color = Color("343943")
	canvas.clip_contents = true
	canvas.size_flags_horizontal = SIZE_EXPAND_FILL
	canvas.resized.connect(_fit)
	split.add_child(canvas)
	var style := StyleBoxFlat.new()
	style.bg_color = get_theme_color("base_color", "Editor").lerp(get_theme_color("font_color", "Label"), 0.04)
	style.set_corner_radius_all(roundi(7 * scale_factor))
	style.set_content_margin_all(roundi(14 * scale_factor))
	inspector.add_theme_stylebox_override("panel", style)
	inspector.custom_minimum_size.x = 310 * scale_factor
	split.add_child(inspector)
	controls.add_theme_constant_override("separation", roundi(10 * scale_factor))
	inspector.add_child(controls)
	var choices := GridContainer.new()
	choices.columns = 1
	choices.add_theme_constant_override("v_separation", roundi(6 * scale_factor))
	controls.add_child(choices)
	for pair in [["Model", models], ["Emotion", expression], ["Pose", pose], ["Animation", animation]]:
		var label := Label.new()
		label.text = pair[0]
		choices.add_child(label)
		var choice: OptionButton = pair[1]
		choice.size_flags_horizontal = SIZE_EXPAND_FILL
		choice.fit_to_longest_item = false
		choice.clip_text = true
		choice.custom_minimum_size.y = 34 * scale_factor
		choices.add_child(choice)
	models.item_selected.connect(_show_model)
	expression.item_selected.connect(_apply.unbind(1))
	pose.item_selected.connect(_apply.unbind(1))
	animation.item_selected.connect(_play.unbind(1))
	var bar := HBoxContainer.new()
	controls.add_child(bar)
	var title := Label.new()
	title.text = "Parameters"
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	bar.add_child(title)
	var reset := Button.new()
	reset.text = "Reset sliders"
	reset.pressed.connect(_reset)
	bar.add_child(reset)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	controls.add_child(scroll)
	rows.columns = 3
	rows.size_flags_horizontal = SIZE_EXPAND_FILL
	rows.add_theme_constant_override("h_separation", roundi(12 * scale_factor))
	rows.add_theme_constant_override("v_separation", roundi(7 * scale_factor))
	scroll.add_child(rows)
	visibility_changed.connect(_refresh)
	_refresh()

func set_game(config: Resource) -> void:
	if game and game.changed.is_connected(_refresh): game.changed.disconnect(_refresh)
	game = config
	if game: game.changed.connect(_refresh)
	if is_node_ready(): _refresh()

func _refresh() -> void:
	for child in canvas.get_children(): child.free()
	sliders.clear()
	if not is_visible_in_tree(): return
	var previous := models.text
	models.clear()
	var actors := Tools.actors(game)
	for tag in actors:
		var data := Tools.Properties.root_properties(actors[tag].get_state())
		for costume in data.appearance.exclusive_groups.costume:
			models.add_item(str(actors[tag].get_state().get_node_name(0)) + "  /  " + costume)
			var i := models.item_count - 1
			models.set_item_metadata(i, [tag, costume])
			if models.get_item_text(i) == previous: models.select(i)
	controls.visible = models.item_count > 0
	inspector.visible = controls.visible
	if controls.visible: _show_model(models.selected)
	else:
		var notice := Label.new()
		notice.text = "Create a character with rendot_flow_create to preview it here."
		notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		notice.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		canvas.add_child(notice)
		notice.set_anchors_and_offsets_preset(PRESET_FULL_RECT)

func _show_model(index: int) -> void:
	for child in canvas.get_children(): child.free()
	for row in rows.get_children(): row.free()
	sliders.clear()
	pins = {}
	var selection: Array = models.get_item_metadata(index)
	actor = game.stage_scenes[selection[0]].instantiate()
	var variant: Dictionary = actor.variants[selection[1]]
	var model: Actor.Model = variant.model
	_fill(expression, model.expressions.merged(actor.emotions).merged(variant.get("emotions", {})).keys(), "Default")
	_fill(pose, actor.poses.merged(variant.get("poses", {})).keys(), "Default")
	_fill(animation, model.motions.keys(), "Off")
	if model.motions.has("Idle"): animation.select(1 + model.motions.keys().find("Idle"))
	_apply()
	_play()
	canvas.add_child(actor)
	_fit()
	for id in model.parameters:
		var p: Dictionary = model.parameters[id]
		var label := Label.new()
		label.text = str(id).trim_prefix("Param").capitalize()
		label.tooltip_text = id
		label.custom_minimum_size.x = roundi(106 * scale_factor)
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		rows.add_child(label)
		var slider := HSlider.new()
		slider.size_flags_horizontal = SIZE_EXPAND_FILL
		slider.size_flags_vertical = SIZE_SHRINK_CENTER
		slider.min_value = p.min
		slider.max_value = p.max
		slider.step = 0.01
		slider.scrollable = false
		slider.tooltip_text = "%s  [%s, %s]" % [id, p.min, p.max]
		rows.add_child(slider)
		var amount := Label.new()
		amount.custom_minimum_size.x = 64 * scale_factor
		amount.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		rows.add_child(amount)
		sliders[id] = [slider, amount]
		slider.value_changed.connect(_pin.bind(id))
	_sync()

func _fill(choice: OptionButton, items: Array, empty: String) -> void:
	choice.clear()
	choice.add_item(empty)
	for id in items: choice.add_item(id)
	choice.disabled = items.is_empty()

func _fit() -> void:
	if is_instance_valid(actor): actor.size = canvas.size

func _apply() -> void:
	var attrs := PackedStringArray([models.get_item_metadata(models.selected)[1]])
	for option in [expression, pose]:
		if option.selected > 0: attrs.append(option.text)
	if Engine.is_editor_hint(): actor.set_actor_preview_attributes(attrs)
	else: actor.apply_actor_attributes(Array(attrs))

func _play() -> void:
	actor.elapsed = 0.0
	actor.bind_flow({"parameters": pins, "clip": animation.text if animation.selected > 0 else null}, {}, "", true)

func _pin(value: float, id: String) -> void:
	pins[id] = value
	actor.bind_flow(actor.controls, {}, "")
	_sync()

func _reset() -> void:
	pins.clear()
	actor.bind_flow(actor.controls, {}, "")
	_sync()

func _process(delta: float) -> void:
	if not is_instance_valid(actor): return
	if actor.renderer is Actor.Hybrid: actor.renderer.fit_preview(canvas.size)
	refresh_time += delta
	if refresh_time >= 0.1:
		refresh_time = 0.0
		_sync()

func _sync() -> void:
	for id in sliders:
		var value: float = actor.values[id]
		sliders[id][0].set_value_no_signal(value)
		sliders[id][1].text = "%.2f" % value
