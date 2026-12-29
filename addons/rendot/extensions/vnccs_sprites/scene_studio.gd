@tool
extends "pose_studio/studio.gd"
## Pose Studio controls bound to a live Scenes skeleton. Commit at the end
## of each gesture so the layout and MCP see the same pose as the author.
var shot
var hand_scroll: ScrollContainer
signal pose_edited(index: int, previous: Dictionary)

func mount(target: Control) -> void:
	shot = target
	view.unit = host.scale_factor
	build_tools()
	for button in tool_buttons + [space_button]:
		button.pressed.connect(shot.grab_focus)
	var buttons := line(surface_box(self,7))
	btn(buttons,"↺  Reset Pose",reset_pose)
	small_button(buttons,"⚙",show_settings).tooltip_text = "Settings"
	build_body(self,false)
	view.hand_activated.connect(show_hand)
	view.editing.connect(begin_edit)
	view.finished.connect(end_edit)
	edit_started.connect(begin_edit)
	edit_finished.connect(end_edit)
	view.resized.connect(place_hand)
	set_process(false)

func hand_panel() -> VBoxContainer:
	hand_scroll = ScrollContainer.new()
	hand_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	hand_box.add_child(hand_scroll)
	var panel := stack(hand_scroll)
	panel.size_flags_horizontal = SIZE_EXPAND_FILL
	panel.minimum_size_changed.connect(place_hand,CONNECT_DEFERRED)
	return panel

func place_hand() -> void:
	if hand_side.is_empty() or not is_instance_valid(hand_scroll) or not is_instance_valid(rig): return
	var content := hand_scroll.get_child(0) as Control
	hand_scroll.custom_minimum_size.y = minf(content.get_combined_minimum_size().y, maxf(0,view.size.y-px(20)))
	super()

func select(index: int) -> void:
	var next: View.Rig = shot.figures.get_child(index).get_child(0) if index >= 0 else null
	shot.handles.bind(next)
	rig = next
	edits = 0
	before = {}
	tool_buttons[0].disabled = not rig
	if not rig: return
	settings = rig.params.duplicate()
	view.hand_controls = shot.cast[index].pose.get("hand_controls",true)
	sync_body()

func snapshot() -> Dictionary:
	return {"body":settings.duplicate(),"pose":rig.snapshot(),"transform":rig.transform,
		"actor":shot.cast[shot.selected].duplicate(true)}

func end_edit() -> void:
	edits = maxi(0,edits-1)
	if edits > 0: return
	if not before.is_empty() and before != snapshot():
		save_changes()
		pose_edited.emit(shot.selected,before.actor)
	before = {}

func save_changes() -> void:
	shot.store_pose(shot.selected)
	shot.cast[shot.selected].pose.hand_controls = view.hand_controls
	view.redraw_pose()

func refresh_shape() -> void:
	# Finish the native morph on the selected body before selection can change.
	if needs_mesh(settings,rig.params):
		var shape: Dictionary = shot.morph.solve(settings)
		if shape.is_empty(): return
		rig.build(shape,settings)
	else: rig.proportions(settings)
	shot.update_figure()
	var bounds := rig.posed_bounds(rig.basis)
	var feet := rig.basis*(rig.point("foot_l")+rig.point("foot_r"))*0.5
	rig.position = -Vector3(feet.x,bounds.position.y,feet.z)
	view.redraw_pose()

func load_pose(data: Dictionary) -> void:
	show_hand("")
	view.joint = ""
	rig.restore(data.get("pose",{}))
	rig.transform = data.get("transform",Transform3D.IDENTITY)
	shot.cast[shot.selected].position = data.get("position",shot.cast[shot.selected].position)
	shot.update_figure()
	save_changes()

func reset_pose() -> void:
	begin_edit()
	show_hand("")
	view.joint = ""
	rig.restore({})
	rig.basis = Basis.IDENTITY
	for key: String in settings:
		if key not in Morph.BASE: settings[key] = 1.0 if key in Morph.SIZES.values() else 0.5
	sync_body()
	refresh_shape()
	end_edit()
