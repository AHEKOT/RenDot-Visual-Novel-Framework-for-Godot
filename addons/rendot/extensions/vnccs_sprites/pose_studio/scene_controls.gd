@tool
extends "controls.gd"
## Pose Studio camera and viewport tools.
const View = preload("view.gd")
const Stage = View.Stage
const Radar = preload("radar.gd")
const AXES := ["X", "Y", "Z"]
const TOOLS := ["Pose", "Move", "Rotate"]
var view: View
var stage: Stage
var rig: View.Rig
var tool_buttons := []
var space_button: Button
var rotation_fields := []
var translation_fields := []
var radar: Radar
var lens_fields := {}
var maintain: CheckBox
var zoom_bar: Slider
var dimensions: Array[SpinBox] = []
signal edit_started
signal edit_finished

func _init(editor: View = null) -> void:
	view = editor if editor else View.new()
	stage = view.stage
	rig = view.rig

func tracked(bar: Slider) -> Slider:
	bar.drag_started.connect(edit_started.emit)
	bar.drag_ended.connect(edit_finished.emit.unbind(1))
	return bar

func build_tools() -> void:
	var holder := CenterContainer.new()
	view.add_child(holder)
	holder.set_anchors_and_offsets_preset(PRESET_TOP_WIDE)
	holder.offset_top = px(10)
	holder.mouse_filter = MOUSE_FILTER_IGNORE
	var strip := line(surface_box(holder, 4))
	tool_buttons = segments(strip, TOOLS, 0, choose_tool)
	for button in tool_buttons: button.custom_minimum_size.x = px(52)
	space_button = btn(strip, "World", func():
		view.local_space = not view.local_space
		space_button.text = "Local" if view.local_space else "World"
		view.queue_redraw(), false, 22)
	space_button.hide()

func choose_tool(index: int) -> void:
	view.hand_activated.emit("")
	view.set_tool(TOOLS[index])
	for i in TOOLS.size(): tool_buttons[i].set_pressed_no_signal(i == index)
	space_button.visible = index != 0

func build_camera(parent: Control, rotation_only := false) -> void:
	var model := section(parent, "Model Rotation", false)
	for axis in AXES:
		rotation_fields.append(tracked(make_slider(model, axis, axis, Vector2(-180,180), 1, 0, change_rotation)))
	if rotation_only: return
	var camera := section(parent, "Camera", true)
	var fields := line(camera, 8)
	for i in 2:
		var column := stack(fields, 2)
		column.size_flags_horizontal = SIZE_EXPAND_FILL
		var title := "Width" if i == 0 else "Height"
		caption(column, title)
		var field := number_field(column, 64, 4096, 8, stage.output[i], false)
		field.accessibility_name = title
		field.value_changed.connect(func(value):
			edit_started.emit()
			stage.output[i] = roundi(value)
			update_camera()
			edit_finished.emit())
		dimensions.append(field)
	zoom_bar = tracked(make_slider(camera, "Zoom", "zoom", Vector2(0.1,7.0), 0.01, 1.0, set_lens))
	var position_box := stack(surface_box(camera, 5))
	var area := line(position_box, 2)
	radar = Radar.new()
	radar.unit = host.scale_factor
	radar.tint = host.accent
	radar.size_flags_horizontal = SIZE_EXPAND_FILL
	radar.custom_minimum_size = Vector2.ONE * px(130)
	area.add_child(radar)
	radar.changed.connect(point_radar)
	radar.gui_input.connect(func(e):
		if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
			if e.pressed: edit_started.emit()
			else: edit_finished.emit())
	var vertical := stack(area, 1)
	var horizontal := line(position_box, 3)
	for i in 2:
		var axis: Control = horizontal if i == 0 else vertical
		var label := caption(axis, AXES[i])
		label.size_flags_horizontal = SIZE_SHRINK_CENTER
		var bar := tracked(track(axis, Vector2(-50,50), 0.01, 0.0, i == 1))
		if i == 1: bar.size_flags_horizontal = SIZE_SHRINK_CENTER
		bar.share(number_field(axis, -50, 50, 0.01, 0))
		bar.value_changed.connect(change_position.bind(i))
		translation_fields.append(bar)
	btn(position_box, "⌖  Re-center", func(): point_radar(Vector2.ZERO))
	var angle := section(parent, "Camera Angle", false)
	var ranges := {"yaw":Vector2(-180,180), "pitch":Vector2(-89,89), "fov":Vector2(15,75), "distance":Vector2(10,250)}
	for key: String in ranges:
		lens_fields[key] = tracked(make_slider(angle, key, key, ranges[key], 1, Stage.DEFAULT_LENS[key], set_lens))
	maintain = check(angle, "Maintain Subject Size", stage.lens.maintain, func(on): stage.lens.maintain = on)
	btn(angle, "Align Camera to View", align_camera)
	btn(angle, "Reset Camera", func():
		stage.lens = Stage.DEFAULT_LENS.duplicate()
		stage.center = rig.bounds.get_center()
		update_camera())

func set_lens(value: float, key: String) -> void:
	edit_started.emit()
	if key == "zoom": stage.zoom = value
	else:
		var height := stage.half_frame().y
		stage.lens[key] = value
		if stage.lens.maintain and key in ["fov", "distance"]:
			stage.zoom = clampf(stage.zoom * stage.half_frame().y / height, 0.1, 7)
	update_camera()
	edit_finished.emit()

func align_camera() -> void:
	edit_started.emit()
	stage.lens.yaw = wrapf(rad_to_deg(stage.angles.x), -180, 180)
	stage.lens.pitch = clampf(rad_to_deg(stage.angles.y), -89, 89)
	stage.lens.distance = clampf(stage.distance, 10, 250)
	stage.zoom = clampf(tan(deg_to_rad(stage.lens.fov * 0.5)) / tan(deg_to_rad(stage.camera.fov * 0.5)), 0.1, 7)
	stage.center = stage.target
	update_camera()
	edit_finished.emit()

func update_camera() -> void:
	for i in dimensions.size(): sync_range(dimensions[i], stage.output[i])
	for key in lens_fields: sync_range(lens_fields[key], stage.lens[key])
	if zoom_bar:
		sync_range(zoom_bar, stage.zoom)
		maintain.set_pressed_no_signal(stage.lens.maintain)
	view.fit()
	sync_transform()

func point_radar(point: Vector2) -> void:
	var extent := stage.half_frame()
	var bias := point * 2 * maxf(extent.x, extent.y)
	var basis := stage.output_basis()
	var current := basis.transposed() * (rig.transform * rig.bounds.get_center() - stage.center)
	var delta := basis * Vector3(bias.x - current.x, -bias.y - current.y, 0)
	move_to(rig.position + delta)

func move_to(value: Vector3) -> void:
	if rig.position.is_equal_approx(value): return
	edit_started.emit()
	rig.position = value.clamp(Vector3(-50,-50,-40),Vector3(50,50,40))
	sync_transform()
	view.redraw_pose()
	edit_finished.emit()

func change_position(value: float, i: int) -> void:
	var pos := rig.position
	pos[i] = value
	move_to(pos)

func change_rotation(value: float, axis: String) -> void:
	var degrees := rig.rotation_degrees
	degrees[AXES.find(axis)] = value
	rotate_to(degrees)

func rotate_to(degrees: Vector3) -> void:
	edit_started.emit()
	var pivot := view.world("pelvis")
	rig.rotation_degrees = degrees
	rig.position += pivot - view.world("pelvis")
	sync_transform()
	view.redraw_pose()
	edit_finished.emit()

func sync_transform() -> void:
	for i in 3:
		sync_range(rotation_fields[i], rig.rotation_degrees[i])
		if i < translation_fields.size(): sync_range(translation_fields[i], rig.position[i])
	if not radar: return
	var point := stage.output_basis().transposed() * (rig.transform * rig.bounds.get_center() - stage.center)
	var extent := stage.half_frame()
	radar.aspect = Vector2(stage.output).aspect()
	radar.dot = Vector2(point.x, -point.y) / (2 * maxf(extent.x, extent.y))
	radar.queue_redraw()
