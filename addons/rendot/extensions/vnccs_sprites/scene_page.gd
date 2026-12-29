@tool
extends "background_3d_page.gd"
## Frame a CG in a private instance of a registered world.
const Shot = preload("scene_view.gd")
const Studio = preload("scene_studio.gd")
const Generator = preload("scene_generation.gd")
const Store = preload("background_library.gd")
var store := Store.new()
var shot := Shot.new()
var studio := Studio.new(shot.handles)
var edit_bar := preload("scene_edit_bar.gd").new()
var layout_camera := {}
var slider_start := {}
var casts := {}
var prop_edits := {}
var active_layouts := {}
var paused_drafts := {}
var output_size := Vector2i.ZERO
var layout_menu: OptionButton
var save_layout_button: Button
var save_as_button: Button
var bound_world := ""
var split := BoxContainer.new()
var tools: VBoxContainer
var lens: BoxContainer
var add := MenuButton.new()
var people := HFlowContainer.new()
var properties: VBoxContainer
var actor_menu: OptionButton
var costume_menu: OptionButton
var sprite_menu: OptionButton
var thumbnail := Viewer.new()
var colors: OptionButton
var remove: Button
var turn := HSlider.new()
var stature := HSlider.new()
var turn_value: Label
var height_value: Label
var scene_refs := preload("scene_references.gd").new()
var description := TextEdit.new()
var run: Button
var progress_panel: VBoxContainer
var stage_label: Label
var step_label: Label
var meter := ProgressBar.new()
var result := TextureRect.new()
var review: HBoxContainer
var accept: Button
var discarding_by_click := false
var activity := ""
var working: bool:
	get: return not activity.is_empty()

func _ready() -> void:
	set_process(false)
	store.folder = "cg"
	preview = shot
	var content := scroll_column(self)
	var scroll := content.get_parent() as ScrollContainer
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	content.add_child(split)
	split.add_theme_constant_override("separation",px(12))
	var stage := card(split)
	stage.get_parent().size_flags_vertical = SIZE_SHRINK_BEGIN
	stage.get_parent().size_flags_stretch_ratio = 2.1
	build_selectors(stage)
	var layouts := selector_row(stage,"Layout")
	layout_menu = picker(layouts,"Scene layout",[],choose_layout)
	save_layout_button = action(layouts,"Save",save_current)
	save_as_button = action(layouts,"Save As…",new_layout)
	frame.add_theme_stylebox_override("panel",host.surface(host.surface_color.darkened(0.32),5,3))
	stage.add_child(frame)
	frame.add_child(shot)
	frame.add_child(result)
	result.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	result.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	result.hide()
	stage.add_child(draft_bar)
	draft_bar.vertical = true
	draft_bar.add_theme_constant_override("separation",px(8))
	draft_bar.add_child(actions)
	actions.size_flags_horizontal = SIZE_EXPAND_FILL
	lens = build_lens(actions)
	lens.size_flags_horizontal = SIZE_EXPAND_FILL
	action(actions,"Reset Camera",reset_camera)
	draft_bar.add_child(edit_bar)
	edit_bar.setup(self)
	shot.picked.connect(select_actor)
	shot.handles.objects_edited.connect(remember_objects)
	shot.handles.tool_requested.connect(studio.choose_tool)
	studio.pose_edited.connect(remember_pose)

	var side := column(split)
	tools = card(side)
	build_cast()
	var scene_form := card(side)
	scene_form.get_parent().size_flags_vertical = SIZE_EXPAND_FILL
	description.size_flags_vertical = SIZE_EXPAND_FILL
	var title := selector_row(scene_form,"CG")
	title_field.placeholder_text = "Scene name"
	title_field.accessibility_name = "CG name"
	title_field.size_flags_horizontal = SIZE_EXPAND_FILL
	title_field.text_changed.connect(func(_value): update_actions())
	title.add_child(title_field)
	scene_form.add_child(scene_refs)
	scene_refs.setup(self)
	description.placeholder_text = "Full CG prompt · image1 staged shot, image2 onward cast and references"
	description.accessibility_name = "CG prompt"
	description.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	description.custom_minimum_size.y = px(148)
	description.add_theme_font_size_override("font_size",px(13))
	scene_form.add_child(description)
	status = text(scene_form,"",13,false,true)
	status.hide()
	run = action(scene_form,"Generate",generate,true)
	progress_panel = column(scene_form)
	var line := row(progress_panel)
	stage_label = text(line, "", 14, true)
	step_label = host.label(line, "", 14, true)
	step_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	step_label.add_theme_color_override("font_color", host.accent)
	meter.accessibility_name = "CG generation progress"
	meter.custom_minimum_size.y = px(14)
	meter.show_percentage = false
	meter.editor_preview_indeterminate = true
	meter.mouse_filter = MOUSE_FILTER_IGNORE
	meter.add_theme_stylebox_override("background", host.surface(host.surface_color.lerp(host.foreground, 0.16), 7, 0))
	meter.add_theme_stylebox_override("fill", host.surface(host.accent, 7, 0))
	progress_panel.add_child(meter)
	progress_panel.hide()
	review = row(scene_form)
	accept = action(review,"Accept",toggle_accept,true)
	var discard := action(review,"Discard",discard_from_button)
	for button in [accept,discard]: button.size_flags_horizontal = SIZE_EXPAND_FILL
	review.hide()
	resized.connect(fit)
	frame.resized.connect(fit)
	visibility_changed.connect(suspend)
	tools.resized.connect(fit)
	fit()

func build_cast() -> void:
	var header := row(tools)
	text(header,"Characters",16,true)
	add.text = "Add Character"
	add.custom_minimum_size.y = px(31)
	add.get_popup().id_pressed.connect(add_character)
	header.add_child(add)
	remove = action(header,"Remove",remove_character)
	remove.tooltip_text = "Remove the selected character"
	remove.hide()
	tools.add_child(people)
	properties = column(tools)
	host.divider(properties)
	var reference := row(properties)
	thumbnail.custom_minimum_size.x = px(50)
	thumbnail.mouse_filter = MOUSE_FILTER_IGNORE
	reference.add_child(thumbnail)
	var selectors := column(reference)
	var identity := row(selectors)
	actor_menu = picker(identity,"Character",[],change_actor)
	colors = picker(identity,"Mannequin color",[],change_color)
	for key: String in Shot.COLORS: colors.add_icon_item(swatch(key),key)
	var source := row(selectors)
	costume_menu = picker(source,"Costume",[],change_costume)
	sprite_menu = picker(source,"Sprite",[],choose_sprite)
	sprite_menu.size_flags_stretch_ratio = 1.5
	var turning := row(properties)
	var sizing := row(properties)
	for bar in [turning,sizing]:
		var label := text(bar,"Turn" if bar == turning else "Height",13)
		label.custom_minimum_size.x = px(54)
		label.size_flags_horizontal = SIZE_SHRINK_BEGIN
	turn_value = slider(turning,turn,"Turn",-180,180,1,"%.0f°")
	height_value = slider(sizing,stature,"Height",0.1,5,0.01,"%.2f m")
	turn.value_changed.connect(set_size_or_turn.bind("yaw"))
	stature.value_changed.connect(set_size_or_turn.bind("height"))
	for bar in [turn,stature]:
		bar.drag_started.connect(func(): slider_start = cast_state())
		bar.drag_ended.connect(func(_changed):
			if not slider_start.is_empty(): remember_cast(slider_start)
			slider_start = {})
	studio.setup(host,library)
	properties.add_child(studio)
	studio.mount(shot)
	properties.hide()

func swatch(key: String) -> Texture2D:
	var image := Image.create_empty(px(13),px(13),false,Image.FORMAT_RGBA8)
	image.fill(Color(Shot.COLORS[key]))
	return ImageTexture.create_from_image(image)

func fit() -> void:
	if not is_instance_valid(lens): return
	split.vertical = size.x < px(1020)
	var camera_width := frame.size.x
	toolbar.vertical = camera_width < px(560)
	actions.vertical = camera_width < px(555)
	var aspect := output_size.aspect() if output_size.y > 0 else 16.0 / 9.0
	var remaining: float = size.y - toolbar.get_combined_minimum_size().y - layout_menu.get_parent().get_combined_minimum_size().y - draft_bar.get_combined_minimum_size().y - px(58)
	frame.custom_minimum_size.y = maxf(px(165),minf(camera_width / aspect,remaining))

func refresh() -> void:
	if working: return
	if game != library.game:
		layout_camera = {}
		edit_bar.history.clear_history()
		casts.clear()
		prop_edits.clear()
		active_layouts.clear()
		paused_drafts.clear()
		shot.props.changes = {}
		bound_world = ""
		shot.set_cast([])
		result.texture = null
		result.hide()
		title_field.clear()
		description.clear()
		scene_refs.restore([])
	store.scan(library.game,true)
	var popup := add.get_popup()
	popup.clear()
	actor_menu.clear()
	for tag: String in library.actors:
		popup.add_item(tag)
		actor_menu.add_item(tag)
	if game == library.game: refresh_worlds()
	else: super()
	if shot.selected >= 0: select_actor(shot.selected)
	update_controls()

func choose_world(index: int) -> void:
	shot.stop_motion()
	if shot.draft and current != world_menu.get_item_text(index):
		paused_drafts[current] = {"camera":selected, "view":shot.placement("draft"),
			"layout_camera":layout_camera,
			"description":description.text, "cg":title_field.text, "output_size":output_size,
			"references":scene_refs.items.duplicate(true)}
		shot.handles.clear_object()
		edit_bar.history.clear_history()
	super(index)
	if not shot.rig: update_controls()

func choose_camera(index: int) -> void:
	shot.stop_motion()
	shot.finish_view()
	super(index)

func reset_camera() -> void:
	if working or not shot.draft: return
	shot.finish_view()
	update_controls()

func current_camera() -> Dictionary:
	return {"camera":selected,"view":shot.placement("draft")}

func set_camera() -> void:
	if not shot.draft or working or loading or result.visible: return
	shot.stop_motion()
	var previous := layout_camera
	layout_camera = current_camera()
	edit_bar.remember("Set Camera",restore_camera,previous,layout_camera)
	update_actions()

func restore_camera(state: Dictionary) -> void:
	layout_camera = state
	preview_camera()

func preview_camera() -> void:
	if not shot.draft or layout_camera.is_empty() or working or loading or result.visible: return
	shot.stop_motion()
	if selected != layout_camera.camera:
		shot.finish_view()
		var issue := start_layout_view(layout_camera.merged({"output_size":output_size}))
		if not issue.is_empty():
			message(issue)
			return
	else:
		shot.restore_view(layout_camera.view)
	sync_lens()
	shot.props.sync(shot.rig,true)
	shot.handles.sync()
	shot.grab_focus()

func update_controls() -> void:
	if not run: return
	var ready := not loading and shot.rig != null
	if ready and not shot.draft:
		if bound_world != current or paused_drafts.has(current):
			var data: Dictionary = paused_drafts.get(current,{})
			paused_drafts.erase(current)
			layout_camera = data.get("layout_camera",{})
			description.text = data.get("description","")
			title_field.text = data.get("cg","")
			scene_refs.restore(data.get("references",[]))
			var issue := start_layout_view(data)
			if not issue.is_empty():
				active_layouts.erase(current)
				message(issue)
		if not shot.draft: shot.start_view()
		sync_lens()
		if bound_world != current:
			bound_world = current
			shot.props.changes = prop_edits.get_or_add(current,{})
			shot.set_cast(casts.get_or_add(current,[]))
			select_actor(shot.selected)
		fill_layouts()
		shot.props.sync(shot.rig,true)
	shot.visible = ready and not result.visible
	frame.visible = ready or loading or result.visible
	draft_bar.visible = ready and not result.visible
	camera_row.visible = camera_menu.item_count > 0
	update_actions()
	fit.call_deferred()

func update_actions() -> void:
	if not run: return
	var reviewing := result.visible
	var locked := working or reviewing
	edit_bar.update_buttons(locked or loading or not shot.draft or discarding_by_click)
	layout_menu.disabled = locked or loading or not shot.draft or layout_menu.item_count < 2
	save_layout_button.disabled = locked or loading or not shot.draft
	save_as_button.disabled = save_layout_button.disabled
	world_menu.disabled = locked or worlds.is_empty()
	camera_menu.disabled = locked or loading or camera_menu.item_count < 2
	add.disabled = locked or not shot.draft or shot.cast.size() + scene_refs.items.size() >= scene_refs.MAX_SUBJECTS or library.actors.is_empty()
	scene_refs.visible = not reviewing
	scene_refs.mouse_behavior_recursive = MOUSE_BEHAVIOR_DISABLED if locked or discarding_by_click else MOUSE_BEHAVIOR_INHERITED
	tools.visible = not reviewing
	tools.get_parent().visible = not reviewing
	tools.mouse_behavior_recursive = MOUSE_BEHAVIOR_DISABLED if locked or discarding_by_click else MOUSE_BEHAVIOR_INHERITED
	draft_bar.mouse_behavior_recursive = MOUSE_BEHAVIOR_DISABLED if locked else MOUSE_BEHAVIOR_INHERITED
	shot.mouse_filter = MOUSE_FILTER_IGNORE if locked else MOUSE_FILTER_STOP
	shot.mouse_behavior_recursive = MOUSE_BEHAVIOR_DISABLED if locked else MOUSE_BEHAVIOR_INHERITED
	title_field.editable = not locked
	description.editable = not locked
	run.visible = not reviewing and not progress_panel.visible
	review.visible = reviewing
	if reviewing:
		accept.text = "Accepted" if store.pending.get(scene_id(),{}).get("accepted",false) else "Accept"
		for child in review.get_children(): child.disabled = working
	run.disabled = host.busy() or working or loading or not shot.draft or shot.cast.is_empty() or scene_id().is_empty()
	run.text = activity if working else "Generate"
	host.update_import_button()

func actor_data(tag: String, costume := "") -> Dictionary:
	if costume.is_empty(): costume = library.costumes[tag][0]
	return {"tag":tag,"costume":costume,"age":library.character_age(tag,costume),
		"sex":library.character_sex(tag,costume),"sprite":""}

func cast_state(include_objects := false) -> Dictionary:
	var state := {"cast":shot.cast.duplicate(true),"index":shot.selected}
	if include_objects: state.objects = shot.props.changes.duplicate(true)
	return state

func remember_pose(index: int, previous: Dictionary) -> void:
	var old := cast_state()
	old.cast[index] = previous
	remember_cast(old)

func remember_cast(previous: Dictionary) -> void:
	edit_bar.remember("Edit characters",restore_cast,previous,cast_state(previous.has("objects")))

func restore_cast(state: Dictionary) -> void:
	if state.has("objects"): restore_objects(state.objects)
	casts[current] = state.cast.duplicate(true)
	shot.set_cast(casts[current])
	select_actor(state.index)

func remember_objects(previous: Dictionary) -> void:
	edit_bar.remember("Transform objects",restore_objects,previous,shot.props.changes.duplicate(true))

func restore_objects(state: Dictionary) -> void:
	var selection := shot.handles.parts.keys()
	shot.handles.clear_object()
	shot.props.restore_changes(shot.rig,state)
	if not selection.is_empty(): shot.handles.select_object(selection[0])

func add_character(index: int) -> void:
	if add.disabled: return
	var old := cast_state()
	var item := actor_data(actor_menu.get_item_text(index))
	if not shot.add_figure(item):
		message("Could not load the mannequin.")
		return
	select_actor(shot.selected)
	remember_cast(old)
	message("")

func change_actor(index: int) -> void:
	var old := cast_state()
	assign(actor_data(actor_menu.get_item_text(index)))
	remember_cast(old)

func change_costume(index: int) -> void:
	var old := cast_state()
	assign(actor_data(shot.cast[shot.selected].tag,costume_menu.get_item_text(index)))
	remember_cast(old)

func assign(identity: Dictionary) -> void:
	var item: Dictionary = shot.cast[shot.selected]
	if item.age != identity.age or item.sex != identity.sex:
		item.erase("height")
		item.pose = {}
	item.merge(identity,true)
	shot.rebuild()
	select_actor(shot.selected)

func change_color(index: int) -> void:
	var old := cast_state()
	var item: Dictionary = shot.cast[shot.selected]
	var next := colors.get_item_text(index)
	for other in shot.cast:
		if other.color == next: other.color = item.color
	item.color = next
	for i in shot.cast.size(): shot.place(shot.figures.get_child(i),shot.cast[i])
	select_actor(shot.selected)
	remember_cast(old)

func select_actor(index: int) -> void:
	scene_refs.renumber()
	shot.stop_motion()
	shot.handles.clear_object()
	shot.selected = index
	clear(people)
	for i in shot.cast.size():
		var actor: Dictionary = shot.cast[i]
		var button := action(people,"%s · image%d" % [actor.tag,i + 2],select_actor.bind(i),index == i)
		button.icon = swatch(actor.color)
		button.toggle_mode = true
		button.set_pressed_no_signal(index == i)
		button.tooltip_text = actor.color + " · " + actor.tag
		button.custom_minimum_size.x = px(100)
	properties.visible = index >= 0
	remove.visible = index >= 0
	studio.select(index)
	people.visible = index >= 0
	if index >= 0:
		var item: Dictionary = shot.cast[index]
		actor_menu.select(library.actors.keys().find(item.tag))
		colors.select(Shot.COLORS.keys().find(item.color))
		costume_menu.clear()
		for outfit: String in library.costumes.get(item.tag,[]): costume_menu.add_item(outfit)
		costume_menu.select(library.costumes.get(item.tag,[]).find(item.costume))
		fill_sprites(item)
		turn.set_value_no_signal(item.yaw)
		stature.set_value_no_signal(item.height)
		turn_value.text = "%.0f°" % turn.value
		height_value.text = "%.2f m" % stature.value
	update_actions()

func fill_sprites(item: Dictionary) -> void:
	sprite_menu.clear()
	var base := library.costume_reference(item.tag,item.costume)
	if not base.is_empty():
		sprite_menu.add_item("Costume base")
		sprite_menu.set_item_metadata(0,"")
	for id: String in library.entries:
		var candidate: Dictionary = library.entries[id]
		if candidate.story.tag != item.tag or candidate.entry.costume.to_lower() != item.costume.to_lower() or candidate.file.is_empty(): continue
		sprite_menu.add_item(id)
		sprite_menu.set_item_metadata(sprite_menu.item_count - 1,id)
		if id == item.sprite: sprite_menu.select(sprite_menu.item_count - 1)
	sprite_menu.disabled = sprite_menu.item_count == 0
	if sprite_menu.disabled:
		sprite_menu.add_item("No sprite")
		item.sprite = ""
		thumbnail.load_sprite("")
	else: set_sprite(sprite_menu.selected)

func choose_sprite(index: int) -> void:
	var old := cast_state()
	set_sprite(index)
	remember_cast(old)

func set_sprite(index: int) -> void:
	shot.cast[shot.selected].sprite = sprite_menu.get_item_metadata(index)
	thumbnail.load_sprite(sprite_path(shot.cast[shot.selected]))

func sprite_path(actor: Dictionary) -> String:
	if actor.sprite.is_empty():
		return References.resolve(library.costume_reference(actor.tag,actor.costume).get("path",""))
	return library.entries.get(actor.sprite,{}).get("file","")

func remove_character() -> void:
	var old := cast_state()
	shot.remove_figure()
	select_actor(shot.selected)
	remember_cast(old)

func set_size_or_turn(value: float, key: String) -> void:
	if shot.selected < 0: return
	var old := cast_state() if slider_start.is_empty() else {}
	shot.cast[shot.selected][key] = value
	shot.update_figure()
	if not old.is_empty(): remember_cast(old)

func scene_id() -> String:
	return title_field.text.strip_edges().to_lower()

func references() -> Array:
	var items := []
	for actor in shot.cast:
		var file := sprite_path(actor)
		if file.is_empty() or not FileAccess.file_exists(file):
			message("Choose a sprite or costume base for " + actor.tag + ".")
			return []
		items.append({"file":file,"tag":actor.tag})
	return items

func set_activity(value: String) -> void:
	activity = value
	stage_label.text = value
	host.update_actions()
	update_actions()

func poll_generation(client: Generator.Client) -> void:
	if client.progress_socket == null: return
	var progress := client.poll_progress(client.progress_job)
	if progress.is_empty(): return
	stage_label.text = "Finishing image" if progress.get("finishing", false) else "Generating CG"
	meter.indeterminate = not progress.has("steps")
	step_label.visible = not meter.indeterminate
	if meter.indeterminate: return
	meter.max_value = progress.steps
	meter.value = progress.step
	step_label.text = "Step %d of %d     %d%%" % [progress.step, progress.steps, roundi(meter.ratio * 100)]

func generation_client() -> Generator.Client:
	return Generator.Client.new()

func generate() -> void:
	if run.disabled or game != library.game or working: return
	var id := scene_id()
	if not id.is_valid_ascii_identifier():
		message("Use a CG name with letters, digits and underscores.")
		return
	var plan := store.plan(id,[""],false)
	if plan.has("error"):
		message("Choose an unused CG name.")
		return
	var items := references()
	if items.is_empty(): return
	var extra := []
	for item in scene_refs.items:
		var file := scene_refs.path_for(item)
		if file.is_empty():
			message("Open References and check " + scene_refs.slot(extra.size()) + ".")
			return
		extra.append({"file":file})
	var config := game
	preview_camera()
	var model := batch.default_model_name
	var mp: float = host.resolution.value
	var prompt := description.text
	var client := generation_client()
	client.address = host.client.address
	add_child(client)
	message("")
	meter.indeterminate = true
	step_label.hide()
	progress_panel.show()
	set_activity("Capturing…")
	var reply := await shot.capture(false)
	if not reply.has("error") and config == library.game:
		set_activity("Generating CG")
		client.watch_progress("cg-" + Crypto.new().generate_random_bytes(12).hex_encode())
		var poll := poll_generation.bind(client)
		get_tree().process_frame.connect(poll)
		reply = await Generator.generate(client,model,mp,reply.staged,items,prompt,extra)
		get_tree().process_frame.disconnect(poll)
		client.watch_progress("")
	client.queue_free()
	progress_panel.hide()
	set_activity("")
	if config != library.game:
		refresh()
		return
	if reply.has("error"):
		message(reply.error)
		return
	var problem := store.stage(plan.entries,{"":reply.image},output_size)
	if not problem.is_empty():
		message(problem)
		return
	result.texture = ImageTexture.create_from_image(Batch.read_source_image(store.preview_path(id)))
	result.show()
	update_controls()

func toggle_accept() -> void:
	var entry: Dictionary = store.pending[scene_id()]
	entry.accepted = not entry.accepted
	update_actions()

func discard_from_button() -> void:
	# The character sliders appear under Discard. Absorb a second click while the panel changes.
	discarding_by_click = true
	discard_result()
	await get_tree().create_timer(0.4).timeout
	discarding_by_click = false
	update_actions()

func discard_result() -> void:
	store.pending.erase(scene_id())
	result.hide()
	result.texture = null
	update_controls()

func import_accepted() -> void:
	if host.busy() or store.accepted_ids().is_empty() or store.game != library.game: return
	set_activity("Importing…")
	var reply := store.import_accepted()
	if not reply.has("error") and Engine.is_editor_hint():
		var filesystem := EditorInterface.get_resource_filesystem()
		while filesystem.is_scanning() or filesystem.is_importing(): await get_tree().process_frame
		filesystem.scan()
		while filesystem.is_scanning() or filesystem.is_importing(): await get_tree().process_frame
	if reply.has("error"): message(reply.error)
	else:
		message("Imported " + scene_id() + ".")
		result.hide()
		result.texture = null
		title_field.clear()
	set_activity("")
	update_controls()

func fill_layouts() -> void:
	layout_menu.clear()
	layout_menu.add_item("New Draft")
	layout_menu.set_item_metadata(0,"")
	for key in worlds.get(current,{}).get("layouts",{}):
		layout_menu.add_item(key)
		layout_menu.set_item_metadata(layout_menu.item_count-1,key)
		if active_layouts.get(current,"") == key: layout_menu.select(layout_menu.item_count-1)

func new_layout() -> void:
	var layout_dialog := ConfirmationDialog.new()
	var layout_name := LineEdit.new()
	layout_dialog.title = "Save Scene As"
	layout_dialog.ok_button_text = "Save"
	layout_name.placeholder_text = "Layout name"
	layout_dialog.add_child(layout_name)
	layout_dialog.confirmed.connect(func(): message(save_layout(layout_name.text.strip_edges(),false)))
	add_child(layout_dialog)
	layout_dialog.visibility_changed.connect(func():
		if not layout_dialog.visible: layout_dialog.queue_free())
	layout_dialog.popup_centered(Vector2i(px(350),px(110)))
	layout_name.grab_focus()

func save_current() -> void:
	if active_layouts.get(current,"").is_empty(): new_layout()
	else: message(save_layout(active_layouts[current],true))

func save_layout(id: String, replace: bool) -> String:
	if not shot.draft or game != library.game or working or loading or result.visible: return "Open a scene draft first."
	if not id.is_valid_ascii_identifier(): return "Enter an identifier with letters, digits and underscores."
	var catalog := Edit.catalog_for(game)
	if not catalog: return "Cannot open the world catalog."
	var existing: Dictionary = catalog.layouts.get(current,{})
	if replace and (not existing.has(id) or id != active_layouts.get(current,"")): return "Load this layout before updating it."
	if not replace and existing.has(id): return "Choose an unused layout name."
	shot.stop_motion()
	var camera := current_camera() if layout_camera.is_empty() else layout_camera
	var data := {"objects":shot.props.changes.duplicate(true),"camera":camera.camera,
		"view":camera.view.duplicate(true),"cast":shot.cast.duplicate(true),"description":description.text,"cg":title_field.text}
	data.view.camera = "__view_" + id
	if not scene_refs.items.is_empty(): data.references = scene_refs.items.duplicate(true)
	if output_size != Vector2i(game.design_size): data.output_size = output_size
	var previous := catalog.layouts
	catalog.layouts = previous.duplicate()
	catalog.layouts[current] = existing.merged({id:data},true)
	var issue := Edit.save(game,catalog)
	if not issue.is_empty():
		catalog.layouts = previous
		return issue
	worlds[current].layouts = catalog.layouts[current]
	layout_camera = camera
	active_layouts[current] = id
	fill_layouts()
	update_actions()
	return ""

func choose_layout(index: int) -> void:
	var issue := load_layout(layout_menu.get_item_metadata(index))
	if not issue.is_empty(): fill_layouts()
	message(issue)

func load_layout(id: String) -> String:
	if not shot.draft or working or loading or result.visible: return "Open a scene draft first."
	var data: Dictionary = worlds[current].get("layouts",{}).get(id,{})
	if not id.is_empty() and data.is_empty(): return "Unknown layout."
	for actor in data.get("cast",[]):
		if not library.actors.has(actor.tag) or actor.costume not in library.costumes.get(actor.tag,[]):
			return "Missing character or costume: " + actor.tag
		if not actor.sprite.is_empty() and not library.entries.has(actor.sprite):
			return "Missing sprite: " + actor.sprite
	var camera: String = data.get("camera",selected)
	if not camera.is_empty() and not shot.rig.views.has(camera): return "The saved camera is unavailable."
	shot.stop_motion()
	shot.handles.clear_object()
	shot.props.clear(shot.rig)
	shot.finish_view()
	var issue := start_layout_view(data)
	if not issue.is_empty(): return issue
	layout_camera = current_camera() if data.has("view") else {}
	edit_bar.history.clear_history()
	shot.props.changes.merge(data.get("objects",{}).duplicate(true))
	shot.props.sync(shot.rig,true)
	casts[current] = data.get("cast",[]).duplicate(true)
	shot.set_cast(casts[current])
	select_actor(shot.selected)
	title_field.text = data.get("cg","")
	scene_refs.restore(data.get("references",[]))
	description.text = load_prompt(data.get("description",""))
	active_layouts[current] = id
	fill_layouts()
	sync_lens()
	update_controls()
	return ""

func load_prompt(text_value: String) -> String:
	# Unpack old split layouts into the editor once. Only the visible text is sent.
	if not shot.cast.any(func(actor): return actor.has("prompt")) and not scene_refs.items.any(func(item): return item.has("prompt")):
		return text_value
	var lines := PackedStringArray()
	for i in shot.cast.size():
		lines.append("Draw the character from image%d in the pose and position of the %s mannequin in image1." % [i + 2,shot.cast[i].color])
	if not text_value.is_empty(): lines.append(text_value)
	for actor in shot.cast:
		if not actor.get("prompt","").is_empty(): lines.append("%s dummy: %s" % [actor.color,actor.prompt])
		actor.erase("prompt")
	for i in scene_refs.items.size():
		var item: Dictionary = scene_refs.items[i]
		if not item.get("prompt","").is_empty(): lines.append("Use %s as a reference: %s" % [scene_refs.slot(i),item.prompt])
		item.erase("prompt")
	return "\n".join(lines)

func set_output_size(pixels: Vector2i) -> void:
	output_size = pixels
	shot.resize_view(Vector2(pixels))
	fit()

func start_layout_view(data: Dictionary) -> String:
	set_output_size(data.get("output_size",Vector2i(game.design_size)))
	var camera: String = data.get("camera",selected)
	if not camera.is_empty():
		var issue := shot.select(camera)
		if not issue.is_empty(): return issue
		selected = camera
		for i in camera_menu.item_count:
			if camera_menu.get_item_metadata(i) == camera: camera_menu.select(i)
	shot.start_view()
	if data.has("view"):
		shot.restore_view(data.view)
	return ""
