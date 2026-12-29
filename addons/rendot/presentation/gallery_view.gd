extends Control
## Full-screen viewer shared by native CG catalogs and imported galleries.
var player
var entries: Array = []
var index := 0
var content: Control
var previous: Button
var next: Button
var counter: Label
var closed: Callable
var gallery: Dictionary = {}
var pages: Array = []
var slideshow := false
var timer: Timer
var toggle: Button
var navigation: Control
var image_view: Control
var motion := {}
var animated: Array[Control] = []
var focus_before: Control

func _ready() -> void:
	focus_before = get_viewport().gui_get_focus_owner()
	mouse_filter = Control.MOUSE_FILTER_STOP
	var backdrop := ColorRect.new()
	backdrop.color = Color.BLACK
	backdrop.size = size
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(backdrop)
	content = Control.new()
	content.size = size
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(content)
	gui_input.connect(_on_input)
	timer = Timer.new()
	timer.one_shot = true
	timer.timeout.connect(func(): navigate("Next"))
	add_child(timer)
	transition("enter_transition")
	render_entry()
	var controls := bool(gallery.get("navigation", true)) and image_view == null
	if controls and not gallery.is_empty() and has_screen("gallery_navigation"):
		navigation = add_screen("gallery_navigation", self, {"gallery": gallery})
		controls = false
	build_bar(controls)
	if not controls and is_instance_valid(focus_before) and focus_before.has_focus(): focus_before.release_focus()

func build_bar(enabled: bool) -> void:
	var bar := HBoxContainer.new()
	bar.visible = enabled
	bar.add_theme_constant_override("separation", 24)
	bar.position = Vector2(30, size.y - 85)
	add_child(bar)
	previous = Button.new()
	previous.text = player.translated("Previous")
	previous.pressed.connect(navigate.bind("Previous"))
	bar.add_child(previous)
	counter = Label.new()
	bar.add_child(counter)
	next = Button.new()
	next.text = player.translated("Next")
	next.pressed.connect(navigate.bind("Next"))
	bar.add_child(next)
	if enabled and not gallery.is_empty():
		toggle = Button.new()
		toggle.text = player.translated("slideshow")
		toggle.toggle_mode = true
		toggle.pressed.connect(navigate.bind("ToggleSlideshow"))
		bar.add_child(toggle)
	var close := Button.new()
	close.text = player.translated("Close")
	close.pressed.connect(closed)
	bar.add_child(close)
	if enabled: close.grab_focus()
	for control in bar.get_children(): control.add_theme_font_size_override("font_size", maxi(22, int(size.y / 28)))
	update_bar()

func _on_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		accept_event()
		navigate("Return" if event.button_index == MOUSE_BUTTON_RIGHT else "Next")

func handle_key(event: InputEvent) -> bool:
	for view in [image_view, navigation]:
		if is_instance_valid(view) and view.handle_key(event): return true
	if not gallery.is_empty() and event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE: closed.call(); return true
		if event.keycode in [KEY_SPACE, KEY_ENTER] and get_viewport().gui_get_focus_owner() == null:
			navigate("Next")
			return true
	return false

func transition(key: String) -> void:
	if gallery.is_empty(): return
	var effect = gallery.get(key, gallery.get("transition"))
	if effect != null: player.play_menu_transition(effect, "gallery." + key)

func stop_movies() -> void:
	if pages.is_empty() or not pages[index].movie: return
	for movie in content.find_children("*", "VideoStreamPlayer", true, false): movie.stop()

func stop() -> void:
	stop_movies()
	timer.stop()
	set_process(false)
	if is_instance_valid(focus_before) and focus_before.is_visible_in_tree(): focus_before.grab_focus()

func navigate(method: String, unlocked_only := false) -> void:
	if is_queued_for_deletion() or not visible: return
	match method:
		"Return": closed.call()
		"ToggleSlideshow":
			if gallery.is_empty(): return
			slideshow = not slideshow
			gallery.slideshow = slideshow
			for view in [image_view, navigation]:
				if is_instance_valid(view): view.refresh_context()
			update_bar()
		"Next", "Previous":
			var step := 1 if method == "Next" else -1
			var target := index + step
			while unlocked_only and target >= 0 and target < pages.size() and pages[target].locked: target += step
			if target < 0 or target >= entries.size(): closed.call(); return
			transition("intra_transition")
			stop_movies()
			index = target
			render_entry()
			update_bar()

func return_action(value) -> void:
	if value is bool and value: navigate("Next")
	elif value in ["next", "next_unlocked"]: navigate("Next", value == "next_unlocked")
	elif value in ["previous", "previous_unlocked"]: navigate("Previous", value == "previous_unlocked")
	else: closed.call()

func update_bar() -> void:
	previous.disabled = index == 0
	next.disabled = index + 1 == entries.size()
	var page: Dictionary = pages[index] if not pages.is_empty() else {}
	counter.text = "%d / %d" % [page.get("index", index + 1), page.get("count", entries.size())]
	if toggle != null: toggle.set_pressed_no_signal(slideshow)
	timer.stop()
	if slideshow and image_view == null: timer.start(float(gallery.get("slideshow_delay", 5.0)))

func has_screen(name: String) -> bool:
	return player.game_config != null and not player.game_config.screen_source(name).is_empty()

func add_screen(name: String, parent: Control, fields: Dictionary) -> Control:
	var view: Control = player.create_screen_view(name)
	if view == null: return null
	parent.add_child(view)
	view.setup(player, name, {"locals": fields})
	return view

func owns_screen(name: String) -> bool:
	return is_instance_valid(image_view) and image_view.screen_name == name or is_instance_valid(navigation) and navigation.screen_name == name

func render_entry() -> void:
	for child in content.get_children():
		content.remove_child(child)
		child.queue_free()
	image_view = null
	motion = {"animation_clocks": {}}
	animated.clear()
	set_process(false)
	var page: Dictionary = pages[index] if not pages.is_empty() else {}
	var screen: String = gallery.get("image_screen", "_gallery")
	if not gallery.is_empty() and (screen != "_gallery" or has_screen(screen)):
		var fields: Dictionary = page.properties.duplicate()
		var images: Array = entries[index].duplicate()
		for i in images.size():
			if not page.transforms.is_empty() and page.transforms[i] != null:
				images[i] = {"constructor": "Transform", "args": [images[i]], "kwargs": player.transform_properties({"at": [page.transforms[i]]})}
		fields.merge({"locked": page.locked, "index": page.index, "count": page.count, "displayables": images, "gallery": gallery})
		image_view = add_screen(screen, content, fields)
		return
	if page.get("locked", false):
		var label := Label.new()
		label.text = player.translated("Image [index] of [count] locked.").replace("[index]", str(page.index)).replace("[count]", str(page.count))
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.size = size
		content.add_child(label)
		return
	for i in entries[index].size():
		var visual: Control = player.displayable(entries[index][i], 0, &"backdrop")
		if visual == null: continue
		visual.mouse_filter = Control.MOUSE_FILTER_IGNORE
		content.add_child(visual)
		if not page.get("transforms", []).is_empty() and page.transforms[i] != null:
			visual.set_meta("stage_transform", {"at": [page.transforms[i]]})
			visual.set_meta("base_position", visual.position)
			animated.append(visual)
			player.animate_node(visual, str(i), 0.0, motion)
		elif visual is TextureRect:
			visual.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			visual.size = size
			visual.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		else:
			var extent := visual.size.max(Vector2.ONE)
			var zoom := minf(1.0, minf(size.x / extent.x, size.y / extent.y))
			visual.scale *= Vector2(zoom, zoom)
			visual.position = (size - extent * zoom) / 2.0
		if not gallery.is_empty(): player.bind_movies(visual, {}, str(i))
	set_process(not animated.is_empty())

func _process(delta: float) -> void:
	for visual in animated:
		player.animate_node(visual, str(visual.get_index()), delta, motion)
