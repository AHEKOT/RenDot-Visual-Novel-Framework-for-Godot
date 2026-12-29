@tool
extends "connector_page.gd"
const Worlds = preload("../../runtime/world_catalog.gd")
const Edit = preload("../../editor/world_alias_edit.gd")
const Preview = preload("background_world.gd")

var game: Resource
var worlds := {}
var current := ""
var selected := ""
var scene: PackedScene
var scene_stamp := []
var stream := Preview.Stage.Stream.new()
var loading := false
var world_menu: OptionButton
var camera_menu: OptionButton
var toolbar := BoxContainer.new()
var camera_row: HBoxContainer
var create: Button
var draft_bar := BoxContainer.new()
var actions := BoxContainer.new()
var title_field := LineEdit.new()
var save: Button
var frame := PanelContainer.new()
var preview: Preview
var lens_row: HBoxContainer
var fov := HSlider.new()
var fov_value: Label
var status: Label

func _ready() -> void:
	preview = Preview.new()
	set_process(false)
	var content := scroll_column(self)
	var scroll := content.get_parent() as ScrollContainer
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	var page := card(content)
	build_selectors(page)
	create = action(toolbar, "New View", start_view)
	page.add_child(draft_bar)
	draft_bar.add_theme_constant_override("separation", px(8))
	title_field.placeholder_text = "View name"
	title_field.accessibility_name = "View name"
	title_field.size_flags_horizontal = SIZE_EXPAND_FILL
	title_field.text_changed.connect(func(value): save.disabled = value.strip_edges().is_empty())
	title_field.text_submitted.connect(func(_value): save_view())
	draft_bar.add_child(title_field)
	draft_bar.add_child(actions)
	actions.add_theme_constant_override("separation", px(8))
	var axes := build_lens(actions)
	var confirm := row(actions)
	action(confirm, "Cancel", cancel_view)
	save = action(confirm, "Save View", save_view, true)
	for group in [axes, confirm]:
		group.size_flags_horizontal = SIZE_EXPAND_FILL
		for button in group.get_children():
			if button is Button: button.size_flags_horizontal = SIZE_EXPAND_FILL
	draft_bar.hide()
	status = text(page, "")
	status.hide()
	frame.add_theme_stylebox_override("panel", host.surface(host.surface_color.darkened(0.32), 5, 3))
	page.add_child(frame)
	frame.add_child(preview)
	preview.canceled.connect(cancel_view)
	resized.connect(fit)
	frame.resized.connect(fit)
	visibility_changed.connect(suspend)
	fit()

func build_selectors(page: Control) -> void:
	page.add_child(toolbar)
	toolbar.add_theme_constant_override("separation", px(10))
	var world_row := selector_row(toolbar, "Background")
	world_menu = picker(world_row, "3D background", [], choose_world)
	camera_row = selector_row(toolbar, "Camera")
	camera_menu = picker(camera_row, "Camera", [], choose_camera)

func build_lens(parent: Control) -> BoxContainer:
	var axes := BoxContainer.new()
	parent.add_child(axes)
	axes.add_theme_constant_override("separation",px(8))
	lens_row = selector_row(axes, "FOV")
	fov_value = slider(lens_row,fov,"Field of view",1,179,0.1,"%.1f°")
	fov.value_changed.connect(preview.set_field_of_view)
	var align := row(axes)
	action(align, "Align Vertical", preview.align_axis.bind(true)).tooltip_text = "Reset pitch and roll"
	action(align, "Align Horizontal", preview.align_axis.bind(false)).tooltip_text = "Snap heading to the nearest 90°"
	for button in align.get_children(): button.size_flags_horizontal = SIZE_EXPAND_FILL
	axes.resized.connect(func():
		axes.vertical = axes.size.x < align.get_combined_minimum_size().x + px(260)
		align.size_flags_horizontal = SIZE_EXPAND_FILL if axes.vertical else SIZE_SHRINK_END)
	return axes

func slider(parent: Control, bar: HSlider, title: String, low: float, high: float, step: float, format: String) -> Label:
	bar.accessibility_name = title
	bar.min_value = low
	bar.max_value = high
	bar.step = step
	bar.scrollable = false
	bar.size_flags_horizontal = SIZE_EXPAND_FILL
	bar.size_flags_vertical = SIZE_SHRINK_CENTER
	bar.custom_minimum_size.y = px(28)
	parent.add_child(bar)
	var readout := text(parent,format % bar.value,13,false,true)
	readout.size_flags_horizontal = SIZE_SHRINK_END
	readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	readout.custom_minimum_size.x = px(60)
	bar.value_changed.connect(func(value): readout.text = format % value)
	return readout

func sync_lens() -> void:
	lens_row.visible = preview.draft.projection != Camera3D.PROJECTION_ORTHOGONAL
	fov.set_value_no_signal(preview.field_of_view())
	fov_value.text = "%.1f°" % fov.value

func selector_row(parent: Control, title: String) -> HBoxContainer:
	var line := row(parent)
	line.size_flags_horizontal = SIZE_EXPAND_FILL
	var caption := text(line, title, 14, true)
	caption.autowrap_mode = TextServer.AUTOWRAP_OFF
	caption.size_flags_horizontal = SIZE_SHRINK_BEGIN
	return line

func fit() -> void:
	toolbar.vertical = size.x < px(680)
	draft_bar.vertical = size.x < px(890)
	actions.vertical = size.x < px(640)
	var aspect: float = game.design_size.aspect() if game else 16.0 / 9.0
	var available := size.y - px(48) - toolbar.get_combined_minimum_size().y
	if draft_bar.visible: available -= draft_bar.get_combined_minimum_size().y + px(8)
	frame.custom_minimum_size.y = maxf(px(165), minf(frame.size.x / aspect, available))

func suspend() -> void:
	if is_visible_in_tree(): return
	preview.stop_motion()

func _exit_tree() -> void:
	stream.clear()

func message(value: String) -> void:
	status.text = value
	status.visible = not value.is_empty()

func refresh() -> void:
	if game != library.game:
		game = library.game
		scene_stamp.clear()
		current = ""
		selected = ""
		preview.clear_world()
		draft_bar.hide()
	elif preview.draft: return
	refresh_worlds()

func refresh_worlds() -> void:
	var issues := []
	worlds = Worlds.registrations(game, issues)
	world_menu.clear()
	for id: String in worlds: world_menu.add_item(id)
	if worlds.is_empty():
		scene_stamp.clear()
		scene = null
		loading = false
		stream.prefetch([])
		preview.clear_world()
		camera_menu.clear()
		message(issues[0] if not issues.is_empty() else "No registered 3D backgrounds.")
		update_controls()
		return
	var index := worlds.keys().find(current)
	world_menu.select(maxi(0, index))
	choose_world(world_menu.selected)
	if not issues.is_empty(): message(issues[0])

func choose_world(index: int) -> void:
	var id := world_menu.get_item_text(index)
	var item: Dictionary = worlds[id]
	var stamp := [id, item.path, item.scene, game.design_size, item.get("placed_views", {}).hash()]
	if not item.path.is_empty(): stamp.append(FileAccess.get_modified_time(item.path))
	if item.entry is Worlds.World: stamp.append([item.entry.cameras.hash(), item.entry.variants.hash()])
	# The hidden viewport does not render. Reuse its room and camera on return.
	if stamp == scene_stamp and (loading or preview.rig):
		if loading: set_process(true)
		return
	scene_stamp = stamp
	preview.clear_world()
	loading = false
	if current != id: selected = ""
	current = id
	scene = item.scene if item.path.is_empty() else load(item.path)
	var issues := []
	var info := Worlds.inspect(item, issues)
	camera_menu.clear()
	if info.is_empty():
		scene_stamp.clear()
		message(issues[0] if not issues.is_empty() else "Cannot load " + current)
		update_controls()
		return
	stream.worlds = {id: info}
	# A plain alias and the original camera share one entry. Overrides are distinct shots.
	var names: Dictionary = info.views
	var aliases := {}
	for key: String in names:
		var path: String = names[key].camera
		if key != path and names.has(path) and names[key] == names[path]:
			aliases[path] = key
	for name: String in names:
		var key: String = aliases.get(name, name)
		var path: String = names[key].camera
		if name != path and aliases.get(path) == name: continue
		var label := key if key == path or names[key].has("placement") else key + "  ·  " + path
		camera_menu.add_item(label)
		var i := camera_menu.item_count - 1
		camera_menu.set_item_metadata(i, key)
		if key == selected: camera_menu.select(i)
	selected = camera_menu.get_selected_metadata() if camera_menu.item_count else ""
	message(issues[0] if not issues.is_empty() else "")
	load_view()

func choose_camera(index: int) -> void:
	selected = camera_menu.get_item_metadata(index)
	message("")
	load_view()

func load_view() -> void:
	loading = true
	var paths := stream.paths(current, selected)
	paths.erase(scene.resource_path)
	stream.prefetch(paths)
	update_controls()
	set_process(true)

func _process(_delta: float) -> void:
	stream.poll()
	if not stream.pending.is_empty(): return
	set_process(false)
	if not loading or not is_visible_in_tree(): return
	loading = false
	var issue := preview.select(selected) if preview.rig else preview.open(
		scene, stream.worlds[current].views, selected, game.design_size, stream)
	if not issue.is_empty(): message(issue)
	update_controls()

func update_controls() -> void:
	var editing := preview.draft != null
	draft_bar.visible = editing
	world_menu.disabled = editing or worlds.is_empty()
	camera_menu.disabled = editing or camera_menu.item_count < 2
	camera_row.visible = camera_menu.item_count > 0
	create.visible = not editing
	create.disabled = loading or preview.rig == null
	frame.visible = loading or preview.rig != null
	preview.visible = not loading
	fit.call_deferred()

func start_view() -> void:
	message("")
	title_field.clear()
	save.disabled = true
	preview.start_view()
	if preview.draft: sync_lens()
	update_controls()

func cancel_view() -> void:
	preview.finish_view()
	message("")
	update_controls()

func save_view() -> void:
	var id := title_field.text.strip_edges()
	if not preview.draft or id.is_empty() or game != library.game: return
	var problem := Edit.save_view(game, current, id, preview.placement(id))
	if not problem.is_empty():
		message(problem)
		return
	selected = id
	preview.finish_view()
	refresh()
