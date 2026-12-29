@tool
extends "scene_controls.gd"
## Native image-mode Pose Studio hosted by the Advanced sprite editor.
const Morph = View.Rig.Morph
const Hands = View.Hands
signal applied(state: Dictionary)
var solver := Morph.new()
var context: Dictionary
var settings: Dictionary
var inputs := {}
var gender := []
var hand_inputs := {}
var hand_values := {}
var hand_box: PanelContainer
var hand_side := ""
var gender_section: FoldableContainer
var female: VBoxContainer
var male: VBoxContainer
var detail: CheckBox
var undo_button: Button
var redo_button: Button
var history: Array[Dictionary] = []
var future: Array[Dictionary] = []
var before := {}
var edits := 0
var worker := Thread.new()
var solving: Dictionary
var closing := false
var ready_to_capture := false

func open(parent: Control, panel: Control, data: Library, id: String, source: Dictionary, saved: Dictionary) -> void:
	setup(panel, data)
	context = source
	var window := Window.new()
	window.title = "Pose Studio · " + id
	window.transient = true
	window.exclusive = true
	window.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	window.min_size = Vector2i(px(660), px(440))
	parent.add_child(window)
	var background := surface_box(window)
	background.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	background.add_child(self)
	window.close_requested.connect(apply_pose)
	window.popup_centered_clamped(Vector2i(px(1040), px(900)), 0.94)
	initialize.call_deferred(saved.duplicate(true))

# Both the closed sprite preview and the editor use the same rig and camera.
static func prepare(target: Stage, morph: Morph, source: Dictionary, saved: Dictionary) -> bool:
	var same: bool = saved.get("source") == source.source
	var body: Dictionary = saved.get("body", {}).duplicate() if same else {}
	if body.is_empty(): body = Morph.defaults(source.age, source.sex)
	var shape := morph.solve(body)
	if shape.is_empty(): return false
	target.studio = true
	target.rig.rotation_order = EULER_ORDER_XYZ
	target.rig.build(shape, body)
	target.restore_pose(saved)
	if not same: target.auto_frame()
	return true

func initialize(saved: Dictionary) -> void:
	if not prepare(stage, solver, context, saved):
		notice("Could not load the bundled MakeHuman asset.")
		return
	settings = rig.params.duplicate()
	stage.backdrop.background_color = host.surface_color.darkened(0.35)
	view.unit = host.scale_factor
	view.hand_controls = saved.get("hand_controls", true)
	var layout := line(self, 0)
	layout.size_flags_vertical = SIZE_EXPAND_FILL
	var left := side_panel(layout)
	build_body(left)
	build_camera(left, context.get("scene_figure",false))
	var center := stack(layout, 0)
	center.size_flags_horizontal = SIZE_EXPAND_FILL
	build_center(center)
	view.hand_activated.connect(show_hand)
	view.editing.connect(begin_edit)
	view.moved.connect(sync_transform)
	view.finished.connect(end_edit)
	edit_started.connect(begin_edit)
	edit_finished.connect(end_edit)
	sync_body()
	update_camera()
	update_history()
	view.fit.call_deferred()
	ready_to_capture = true

func build_body(parent: Control, expanded := true) -> void:
	var body := section(parent, "Mesh Parameters", expanded)
	caption(body, "Gender")
	gender = segments(body, ["Male", "Female"], 0, func(index): set_body(1.0-index, "gender"))
	for key: String in ["age","weight","muscle","height"]: add_body(body, key, key.capitalize())
	var proportions := section(parent, "Mesh Proportions", false)
	for key: String in Morph.SIZES.values(): add_body(proportions, key, key.capitalize())
	var titles := {"shoulder":"Clavicle Length", "hip":"Hip Offset", "upper_arm":"Upper Arm Length",
		"forearm":"Forearm Length", "thigh":"Thigh Length", "shin":"Shin Length"}
	for group in titles:
		for side in ["l","r"]:
			add_body(proportions, group + "_" + side + "_length", ("Left " if side == "l" else "Right ") + titles[group])
	add_body(proportions, "spine_length", "Spine Length")
	var anatomy := section(parent, "Gender Settings", false)
	gender_section = anatomy.get_parent()
	female = stack(anatomy)
	add_body(female, "breast_size", "Breast Size")
	add_body(female, "firmness", "Firmness")
	male = stack(anatomy)
	detail = check(male, "Show Genitals", false, set_body.bind("show_genitals"))
	add_body(male, "penis_len", "Length")
	add_body(male, "penis_circ", "Girth")
	add_body(male, "penis_test", "Testicles")

func add_body(parent: Control, key: String, title: String) -> void:
	var limits := Vector2(0, 1)
	if key in Morph.SIZES.values(): limits = Vector2(0.5, 2)
	if key in ["height", "breast_size"]: limits.y = 2
	if key == "age": limits = Vector2(1, 90)
	var initial: float = Morph.defaults(25, "male")[key]
	inputs[key] = tracked(make_slider(parent, title, key, limits, 1 if key == "age" else 0.01, initial, set_body))

func build_center(parent: Control) -> void:
	parent.add_child(view)
	build_tools()
	build_history(parent)

func build_history(parent: Control) -> void:
	var buttons := line(surface_box(parent, 7))
	undo_button = btn(buttons, "↩  Undo", step_history.bind(history, future))
	redo_button = btn(buttons, "↪  Redo", step_history.bind(future, history))
	btn(buttons, "↺  Reset", reset_pose)
	if stage and context.get("scene_figure",false):
		btn(buttons, "Apply Pose", apply_pose, true)
	elif stage:
		btn(buttons, "👁  Preview", view.fit, true).tooltip_text = "Snap viewport camera to output camera"
	small_button(buttons, "⚙", show_settings).tooltip_text = "Settings"

func sync_body() -> void:
	for key in inputs: sync_range(inputs[key], settings[key])
	gender[0].set_pressed_no_signal(settings.gender >= 0.5)
	gender[1].set_pressed_no_signal(settings.gender < 0.5)
	detail.set_pressed_no_signal(settings.show_genitals)
	female.visible = settings.gender < 0.5 and settings.age >= 18
	male.visible = settings.gender >= 0.5 and settings.age >= 18
	gender_section.visible = female.visible or male.visible
	detail.disabled = settings.gender < 0.99
	for key in ["penis_len", "penis_circ", "penis_test"]:
		inputs[key].get_parent().get_parent().visible = Morph.include_detail(settings)

func set_body(value: Variant, key: String) -> void:
	begin_edit()
	settings[key] = value
	if key in ["gender", "age", "show_genitals"]: sync_body()
	refresh_shape()
	end_edit()

static func needs_mesh(a: Dictionary, b: Dictionary) -> bool:
	for key in Morph.BASE:
		if a[key] != b[key]: return true
	return false

func refresh_shape() -> void:
	if worker.is_started(): return
	if not needs_mesh(settings, rig.params):
		rig.proportions(settings)
		view.redraw_pose()
		return
	solving = settings.duplicate()
	if worker.start(solver.solve.bind(solving)) != OK:
		apply_shape(solver.solve(solving))
	else:
		set_process(true)

func _process(_delta: float) -> void:
	if worker.is_alive(): return
	set_process(false)
	if worker.is_started(): apply_shape(worker.wait_to_finish())

func apply_shape(shape: Dictionary) -> void:
	if shape.is_empty():
		notice("Could not update the MakeHuman mesh.")
		return
	rig.build(shape, solving)
	refresh_shape()
	sync_transform()

func finish_shape() -> void:
	while worker.is_started(): apply_shape(worker.wait_to_finish())

func _exit_tree() -> void:
	if worker.is_started(): worker.wait_to_finish()

func show_hand(side: String) -> void:
	if is_instance_valid(hand_box): hand_box.queue_free()
	hand_inputs.clear()
	hand_side = side
	if side.is_empty(): return
	hand_values = Hands.sample(rig, side)
	hand_box = surface_box(view, 10)
	hand_box.custom_minimum_size.x = px(270)
	var panel := hand_panel()
	var title := line(panel)
	caption(title, "LEFT HAND" if side == "l" else "RIGHT HAND", true, 13)
	small_button(title, "✕", show_hand.bind(""))
	for key: String in ["spread", "grasp"] + Hands.DIGITS:
		var fields := line(panel, 6)
		var label := caption(fields, key.capitalize())
		label.size_flags_horizontal = SIZE_SHRINK_BEGIN
		label.custom_minimum_size.x = px(44)
		var bar := tracked(track(fields, Vector2(0,1), 0.01, hand_values[key]))
		bar.share(number_field(fields, 0, 1, 0.01, hand_values[key]))
		bar.value_changed.connect(set_hand.bind(key))
		hand_inputs[key] = bar
	btn(panel, "Reset Hand Sliders", func():
		for key in hand_values: hand_values[key] = 0.0
		set_hand(0.0, "spread"))
	# Label wrapping settles after the container receives its final width.
	hand_box.minimum_size_changed.connect(place_hand, CONNECT_DEFERRED)
	place_hand()

func hand_panel() -> VBoxContainer:
	return stack(hand_box)

func place_hand() -> void:
	if hand_side.is_empty() or not is_instance_valid(hand_box): return
	hand_box.reset_size()
	var pos := view.joint_screen("hand_" + hand_side)
	pos.x += px(25) if pos.x + hand_box.size.x + px(25) < view.size.x else -hand_box.size.x - px(25)
	pos.y -= hand_box.size.y / 2
	hand_box.position = pos.clamp(Vector2.ZERO, (view.size - hand_box.size).max(Vector2.ZERO))

func set_hand(value: float, key: String) -> void:
	begin_edit()
	Hands.apply(rig, hand_side, hand_values, key, value)
	for name in hand_inputs: sync_range(hand_inputs[name], hand_values[name])
	view.redraw_pose()
	end_edit()

func snapshot() -> Dictionary:
	return stage.snapshot(settings)

func begin_edit() -> void:
	if edits == 0: before = snapshot()
	edits += 1

func end_edit() -> void:
	edits = maxi(0, edits - 1)
	if edits > 0: return
	if not before.is_empty() and before != snapshot():
		history.append(before)
		if history.size() > 80: history.pop_front()
		future.clear()
		update_history()
	before = {}

func update_history() -> void:
	undo_button.disabled = history.is_empty()
	redo_button.disabled = future.is_empty()

func step_history(source: Array[Dictionary], destination: Array[Dictionary]) -> void:
	if source.is_empty(): return
	destination.append(snapshot())
	var state: Dictionary = source.pop_back()
	settings.merge(state.body, true)
	refresh_shape()
	sync_body()
	load_pose(state)
	update_history()

func load_pose(data: Dictionary) -> void:
	show_hand("")
	view.joint = ""
	stage.restore_pose(data)
	update_camera()

func reset_pose() -> void:
	begin_edit()
	for key: String in settings:
		if key not in Morph.BASE: settings[key] = 1.0 if key in Morph.SIZES.values() else 0.5
	sync_body()
	refresh_shape()
	load_pose({"output":stage.output})
	stage.auto_frame()
	update_camera()
	end_edit()

func modal(title: String, width: int, height: int) -> VBoxContainer:
	var window := Window.new()
	window.title = title
	window.exclusive = true
	window.transient = true
	add_child(window)
	window.close_requested.connect(window.queue_free)
	var base := surface_box(window, 14)
	base.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	window.popup_centered_clamped(Vector2i(px(width), px(height)), 0.85)
	return stack(base, 10)

func notice(message: String) -> void:
	var dialog := AcceptDialog.new()
	add_child(dialog)
	dialog.dialog_text = message
	dialog.confirmed.connect(dialog.queue_free)
	dialog.close_requested.connect(dialog.queue_free)
	dialog.popup_centered()

func show_settings() -> void:
	var box := modal("Settings", 400, 148)
	caption(box, "PoseStudio", true, 13)
	check(box, "New Hand Controls", view.hand_controls, func(on):
		show_hand("")
		view.hand_controls = on
		view.joint = ""
		view.queue_redraw())
	var hint := caption(box, "When enabled, clicking a hand opens the floating hand editor. Disable to show and edit every finger joint directly.", false, 12)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

func apply_pose() -> void:
	if closing: return
	if not ready_to_capture:
		get_window().queue_free()
		return
	closing = true
	if context.get("scene_figure",false):
		finish_shape()
		var pose := snapshot()
		pose.source = context.source
		pose.hand_controls = view.hand_controls
		applied.emit(pose)
		get_window().queue_free()
		return
	# A hidden window cannot render its subviewports. Keep the output camera
	# active outside the window while capturing at a different aspect ratio.
	var window := get_window()
	stage.reparent(window.get_parent())
	window.hide()
	finish_shape()
	var state := snapshot()
	state.source = context.source
	state.hand_controls = view.hand_controls
	await RenderingServer.frame_post_draw
	var image := await stage.capture()
	stage.reparent(view)
	if image != null:
		state.registration = preload("pose_framing.gd").manual(stage,context,image)
		state.manual_frame = true
	state.image = References.store(image)
	if state.image.is_empty():
		window.show()
		closing = false
		notice("Could not render or store the mannequin. Check the graphics driver and project cache.")
		return
	applied.emit(state)
	window.queue_free()
