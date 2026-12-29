extends TextureRect
## Run the same movie decoder, transition shader and texture cache as a game.
## Each playing sample owns its viewport. Only the finished pixels are shared.
const Player = preload("res://addons/rendot/runtime/program_player.gd")
const Movie = preload("res://addons/rendot/presentation/movie_view.gd")
const ATL = preload("res://addons/rendot/presentation/atl.gd")
const Placement = preload("res://addons/rendot/presentation/stage_placement.gd")
const Atlas = preload("res://atlas.gd")
const SIZE := Vector2(1024, 614)
var player := Player.new()
const EnvironmentView = preload("res://addons/rendot/presentation/scene_view.gd")
var scenery := preload("res://environment.gd").new()
var shade := ColorRect.new()
var live := {}
var schedule: Array[String] = []
var assets: Dictionary
var portraits: Dictionary

func setup(art: Dictionary, pictures: Dictionary, faces: Dictionary) -> void:
	scenery.setup()
	portraits = faces
	assets = pictures
	player.design_size = SIZE
	player.prefs = {"language":""}
	for name in art.backgrounds:
		player.assets[name + ".png"] = "res://" + name + ".png"
	for file in art.movies + art.sounds: player.assets[file] = "res://" + file
	player.asset_root = "res:/"
	for path in player.assets.values(): player.assets[path] = path
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.size = SIZE
	add_child(shade)
	hide()

func _exit_tree() -> void:
	player.free()

func auto_delay(vm, text: String, seconds: float) -> float:
	var old_vm = player.vm
	var old_prefs := player.prefs
	player.vm = vm
	player.prefs = {"auto_time":seconds}
	player.reading.configure([{"end":text.length(),"cps":0.0,"wait":0.0}], false)
	var delay := player.auto_delay()
	player.vm = old_vm
	player.prefs = old_prefs
	return delay

# Measurements use an isolated stage. A query immediately after show can
# precede the next draw, including when another example is still playing.
func measure(vm, name: String, args: Array, options: Dictionary) -> Dictionary:
	var measuring := Player.new()
	measuring.stage_view = Player.StageView.new()
	measuring.add_child(measuring.stage_view)
	measuring.design_size = SIZE
	measuring.vm = vm
	measuring.compiled = vm.program
	measuring.prefs = {"language":""}
	measuring.assets = player.assets.duplicate()
	for file in ["pip.png","lou.png"]: measuring.assets[file] = "res://" + file
	var result := measuring.presentation_call(name,args,options)
	measuring.free()
	return result

func placement_of(vm, tag: String) -> Dictionary:
	var previous_vm = player.vm
	var previous_program := player.compiled
	player.compiled = vm.program
	player.vm = vm
	var props := player.transform_properties(vm.stage.transforms.get(tag,{}))
	player.vm = previous_vm
	player.compiled = previous_program
	return Placement.normalize_properties(props)

func soft_picture(vm, source: Texture2D, props: Dictionary) -> Control:
	var root := Control.new()
	root.size = SIZE
	var drawing := TextureRect.new()
	drawing.texture = source
	drawing.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	drawing.size = source.get_size()
	drawing.set_meta("source_texture", source)
	root.add_child(drawing)
	var previous_vm = player.vm
	player.vm = vm
	player.place(drawing, props, SIZE)
	player.sync_stage_blur(drawing)
	player.vm = previous_vm
	return root

func report(mode: String, vm) -> String:
	if mode == "predict":
		var requests: Array = vm.variables.get("_predict_set", [])
		return "Explicit requests · " + (", ".join(requests) if not requests.is_empty() else "none")
	return ""

func remove(id: String) -> void:
	schedule.erase(id)
	var sample: Dictionary = live.get(id, {})
	if sample.has("video"): sample.video.story_wait_unmounted()
	for view in sample.get("views", []): view.queue_free()
	live.erase(id)

func viewport(sample: Dictionary, child: Control, area: Vector2) -> SubViewport:
	var view := SubViewport.new()
	view.size = Vector2i(area)
	view.transparent_bg = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	view.add_child(child)
	add_child(view)
	sample.views.append(view)
	return view

func picture(sample: Dictionary, image: Texture2D) -> Texture2D:
	var layer := TextureRect.new()
	layer.size = SIZE
	layer.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	layer.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	layer.texture = image
	var view := viewport(sample,layer,SIZE)
	view.render_target_update_mode = SubViewport.UPDATE_ONCE
	return view.get_texture()

# Sample short, finite transforms with the player used by the book. Each
# replay keeps its own track so one control cannot alter a neighboring scene.
const FPS := 30
func sample_poses(vm, tag: String) -> Array:
	var poses := []
	var program: Dictionary = vm.program
	var transforms := player.applied_transforms(vm.stage.transforms.get(tag, {}))
	if transforms.size() != 1 or not program.transforms.has(transforms[0].get("transform")):
		vm.abort("Use a named transform for " + tag)
		return poses
	var previous_vm = player.vm
	var previous_program := player.compiled
	player.compiled = program
	player.vm = vm
	for tick in 3 * FPS + 1:
		var state := player.sample_transform(transforms[0], float(tick) / FPS, {})
		poses.append(state.properties)
		if state.complete or not vm.error.is_empty(): break
	player.vm = previous_vm
	player.compiled = previous_program
	return poses

func pose(sample: Dictionary) -> void:
	var start: int = sample.get_or_add("began", Time.get_ticks_msec())
	var poses: Array = sample.poses
	var index := mini(int((Time.get_ticks_msec() - start) * FPS / 1000.0), poses.size() - 1)
	sample.frame.placement = poses[index]
	if index == poses.size() - 1: remove(sample.id)

func attach(sample: Dictionary) -> String:
	var frame: Dictionary = sample.frame
	var previous: Dictionary = live.get(sample.id, {})
	sample.views = []
	if frame.has("change"):
		sample.change = frame.change
		if frame.turn.blocking: sample.turn = frame.turn
		frame.erase("change")
		sample.picture = viewport(sample, sample.change, SIZE).get_texture()
		sample.origin = Vector2.ZERO
		sample.extent = SIZE
		sample.settle = 3
		if not sample.change.vm.error.is_empty():
			for view in sample.views: view.queue_free()
			return sample.change.vm.error
	elif frame.has("filters"):
		var print_view := preload("res://filter_preview.gd").new()
		print_view.prepare(frame,assets,portraits,SIZE)
		frame.erase("filters")
		sample.print_view = print_view
		sample.picture = viewport(sample,print_view,SIZE).get_texture()
		sample.origin = Vector2.ZERO
		sample.extent = SIZE
		sample.settle = 6
		print_view.refresh()
	elif frame.has("environment"):
		if sample.get("step",false) and previous.has("environment") and previous.frame.environment.scene == frame.environment.scene:
			sample.environment = previous.environment
			sample.views = previous.views
			previous.views = []
			sample.picture = previous.picture
		else:
			sample.environment = scenery.mount(frame.environment,assets)
			sample.picture = viewport(sample,sample.environment,SIZE).get_texture()
		sample.origin = Vector2.ZERO
		sample.extent = SIZE
		sample.settle = 4
	elif frame.has("world"):
		var scene := preload("res://world.gd").new()
		var issue := scene.prepare(frame.world,SIZE)
		if not issue.is_empty():
			scene.free()
			return issue
		sample.world = scene
		sample.picture = viewport(sample,scene,SIZE).get_texture()
		sample.origin = Vector2.ZERO
		sample.extent = SIZE
		sample.settle = 4
		issue = scene.start(frame.world)
		if not issue.is_empty():
			for view in sample.views: view.queue_free()
			return issue
	elif frame.has("portrait") or frame.has("drawing"):
		var key := "portrait" if frame.has("portrait") else "drawing"
		sample.picture = viewport(sample,frame[key],SIZE).get_texture()
		frame.erase(key)
		sample.origin = Vector2.ZERO
		sample.extent = SIZE
		sample.settle = 3 if key == "portrait" else 6
		sample.card = true
	elif frame.has("track"):
		var track := preload("res://drawings_track.gd").new()
		var issue := track.prepare(frame.track, portraits, SIZE)
		if not issue.is_empty():
			track.free()
			return issue
		sample.track = track
		sample.picture = viewport(sample, track, SIZE).get_texture()
		sample.origin = Vector2.ZERO
		sample.extent = SIZE
	elif frame.has("panel") and frame.panel.target in ["enter_menu","leave_menu"]:
		var menu := preload("res://menu_preview.gd").new()
		menu.prepare(frame.panel,assets[frame.bg],portraits[frame.face],SIZE)
		if not menu.issue.is_empty():
			var issue := menu.issue
			menu.free()
			return issue
		sample.menu = menu
		sample.picture = viewport(sample, menu, SIZE).get_texture()
		sample.origin = Vector2.ZERO
		sample.extent = SIZE
		sample.settle = 4
	elif frame.has("panel"):
		var panel := preload("res://panel.gd").new()
		panel.prepare(frame.panel,assets)
		panel.set_targets(frame)
		if not panel.issue.is_empty():
			var issue := panel.issue
			panel.free()
			return issue
		var view := viewport(sample, panel, SIZE)
		if panel.interaction != null:
			sample.interaction = panel.interaction
			sample.controls = preload("res://control_input.gd").new(view)
		sample.picture = view.get_texture()
		sample.origin = Vector2.ZERO
		sample.extent = SIZE
		sample.settle = 4
	elif frame.has("atlas"):
		sample.map = Atlas.new()
		sample.map.prepare(assets["bg town"], frame.atlas)
		sample.picture = viewport(sample, sample.map, SIZE).get_texture()
		sample.origin = Vector2.ZERO
		sample.extent = SIZE
		sample.settle = 3
	elif frame.has("video"):
		var stream := load(player.assets[frame.video]) as VideoStream
		if stream == null: return "Missing cutscene " + frame.video
		var scene := Player.CutsceneScene.instantiate()
		# The game supplies design_size when mounting the interaction.
		scene.size = SIZE
		sample.video = scene
		sample.picture = viewport(sample,scene,SIZE).get_texture()
		sample.origin = Vector2.ZERO
		sample.extent = SIZE
		scene.completed.connect(finish_video.bind(sample.id,scene), CONNECT_ONE_SHOT)
		scene.begin({"stream":stream, "bus":"Master", "volume":0.0}, {})
	elif not frame.movie.is_empty():
		var clip := player.displayable(frame.movie) as Movie
		if clip == null: return "Could not play this clip. " + player.vm.error
		clip.position = Vector2.ZERO
		clip.volume = 0
		clip.menu_pause = Callable()
		clip.frames = Movie.Frames.new()
		if previous.has("clip") and sample.get("step",false):
			clip.frames.remember(previous.clip.playback_group, previous.clip)
		clip.bind_clock({})
		sample.clip = clip
		sample.picture = viewport(sample,clip,clip.size).get_texture()
		sample.extent = clip.size
		sample.origin = Vector2(SIZE.x * frame.movie_x - clip.size.x / 2.0, SIZE.y - clip.size.y)
	elif frame.turn.has("spec") and assets.has(frame.turn.get("old")):
		var spec: Dictionary = frame.turn.spec
		var kind: String = spec.args[0] if spec.constructor == "BuiltinTransition" else spec.constructor
		if kind in ["Fade","fade"]:
			var times: Array = spec.args if kind == "Fade" else [0.5, 0.0, 0.5]
			sample.turn = {"times":times, "duration":times[0]+times[1]+times[2],
				"color":Color(spec.kwargs.get("color","#000000"))}
			sample.after = picture(sample,assets[frame.bg])
		else:
			sample.turn = player.transition_material(spec)
			if sample.turn.is_empty(): return "Could not start the transition. " + player.vm.error
			sample.turn.material.set_shader_parameter("next_frame", picture(sample,assets[frame.bg]))
		sample.picture = picture(sample, assets[frame.turn.old])
		sample.origin = Vector2.ZERO
		sample.extent = SIZE
	remove(sample.id)
	if frame.has("poses"):
		sample.poses = frame.poses
		frame.erase("poses")
	if sample.has("picture") or sample.has("poses"):
		live[sample.id] = sample
		if sample.get("parked",false) and sample.has("track"): sample.settle = 3
		if not sample.get("parked",false) or sample.has("track") or sample.has("print_view"): schedule.append(sample.id)
	return ""

func start_motion(request: Dictionary) -> void:
	var sample: Dictionary = live.get(request.id,{})
	if sample.is_empty() or sample.ticket != request.ticket: return
	if not request.startMotion:
		if sample.has("print_view"): sample.parked = true
		return
	if not sample.get("parked",false): return
	sample.parked = false
	if sample.has("print_view"):
		sample.views[0].render_target_update_mode = SubViewport.UPDATE_ALWAYS
		sample.settle = 6
	if request.id not in schedule: schedule.append(request.id)

func finish_video(_value, id: String, view: Control) -> void:
	if live.get(id,{}).get("video") == view: live[id].finished = true

func next() -> Dictionary:
	if schedule.is_empty(): return {}
	var id: String = schedule.pop_front()
	schedule.append(id)
	return live[id]

func environment_press(request: Dictionary) -> bool:
	var sample: Dictionary = live.get(request.id,{})
	if not sample.has("environment") or sample.ticket != request.ticket or not sample.frame.environment.interactive: return false
	if not scenery.press(sample.environment,Vector2(request.x,request.y)): return false
	sample.settle = 4
	if request.id not in schedule: schedule.append(request.id)
	return true

func edit_control(request: Dictionary) -> Dictionary:
	var sample: Dictionary = live.get(request.id,{})
	if not sample.has("controls") or sample.ticket != request.ticket or not sample.frame.has("entry"): return {}
	if not request.editControl is String: return {}
	var result: Dictionary = sample.interaction.edit(sample.controls,request.editControl.left(128),request.get("submit",false))
	sample.settle = 4
	if request.id not in schedule: schedule.append(request.id)
	return result

func pan(request: Dictionary) -> void:
	var sample = live.get(request.id)
	if sample == null or sample.ticket != request.ticket: return
	if sample.has("world") and request.pan == "look":
		if sample.world.rig.look_degrees == Vector2.ZERO: return
		var point := Vector2(request.x,request.y).clamp(-Vector2.ONE,Vector2.ONE)
		if point == sample.world.pointer: return
		sample.world.pointer = point
		sample.world.world_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		sample.views[0].render_target_update_mode = SubViewport.UPDATE_ALWAYS
		sample.settle = 4
		if request.id not in schedule: schedule.append(request.id)
		return
	if sample.has("controls") and sample.frame.panel.has("gesture"):
		var point := Vector2(request.get("x",0),request.get("y",0))
		sample.status = sample.interaction.send(sample.controls,request.pan,point)
		sample.settle = 4
		if request.id not in schedule: schedule.append(request.id)
		return
	if not sample.has("map"): return
	var map: Atlas = sample.map
	match request.pan:
		"step": map.press(player)
		"down", "move", "up": map.move_handle(request.pan,Vector2(request.x,request.y))
		"ArrowLeft": map.across.value -= Atlas.Scroll.step(map.across)
		"ArrowRight": map.across.value += Atlas.Scroll.step(map.across)
		"ArrowUp": map.down.value -= Atlas.Scroll.step(map.down)
		"ArrowDown": map.down.value += Atlas.Scroll.step(map.down)
	sample.settle = 3
	if request.id not in schedule: schedule.append(request.id)

func project(sample: Dictionary) -> void:
	z_index = -1 if sample.frame.get("underlay",false) else 0
	shade.hide()
	visible = sample.has("picture")
	if not visible: return
	texture = sample.picture
	position = sample.origin
	size = sample.extent
	material = null
	if sample.has("change"):
		sample.status = sample.change.readout()
		if not sample.change.playing:
			sample.settle -= 1
			if sample.settle <= 0:
				schedule.erase(sample.id)
				sample.erase("turn")
	elif sample.has("print_view"):
		if not sample.get("parked",false) and sample.print_view.playing(): return
		sample.settle -= 1
		if sample.settle <= 0:
			schedule.erase(sample.id)
			sample.views[0].render_target_update_mode = SubViewport.UPDATE_DISABLED
	elif sample.has("environment"):
		if sample.environment is EnvironmentView:
			sample.settle -= 1
			if sample.settle <= 0: schedule.erase(sample.id)
	elif sample.has("world"):
		if sample.world.playing(): return
		sample.settle -= 1
		if sample.settle <= 0:
			schedule.erase(sample.id)
			sample.world.world_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
			sample.views[0].render_target_update_mode = SubViewport.UPDATE_DISABLED
	elif sample.has("track"):
		if sample.get("parked",false):
			sample.track.sample(sample.track.animation.length)
			sample.settle -= 1
			if sample.settle <= 0: schedule.erase(sample.id)
			return
		var start: int = sample.get_or_add("began", Time.get_ticks_msec())
		var elapsed := (Time.get_ticks_msec() - start) / 1000.0
		sample.track.sample(elapsed)
		if elapsed >= sample.track.animation.length: schedule.erase(sample.id)
	elif sample.has("menu"):
		if sample.menu.change.active: return
		sample.settle -= 1
		if sample.settle <= 0:
			if sample.menu.requested:
				# Capture the old view after the text and containers have settled.
				sample.menu.start()
				sample.settle = 3
			else:
				schedule.erase(sample.id)
				sample.views[0].render_target_update_mode = SubViewport.UPDATE_DISABLED
	elif sample.frame.has("panel") or sample.has("card"):
		sample.settle -= 1
		if sample.settle <= 0: schedule.erase(sample.id)
	elif sample.has("map"):
		var map: Atlas = sample.map
		sample.status = map.status()
		for bar in [map.across, map.down, map.sheet.get_h_scroll_bar(), map.sheet.get_v_scroll_bar()]:
			var tween = bar.get_meta("rendot_scroll_animation",null) if bar.has_meta("rendot_scroll_animation") else null
			if is_instance_valid(tween) and tween.is_running(): return
		sample.settle -= 1
		if sample.settle <= 0: schedule.erase(sample.id)
	elif sample.has("turn"):
		var start: int = sample.get_or_add("began", Time.get_ticks_msec())
		var elapsed := (Time.get_ticks_msec() - start) / 1000.0
		if elapsed >= sample.turn.duration:
			hide()
			remove(sample.id)
		elif sample.turn.has("times"):
			var times: Array = sample.turn.times
			shade.show()
			shade.color = sample.turn.color
			if elapsed < times[0]:
				shade.modulate.a = elapsed / times[0]
			else:
				texture = sample.after
				shade.modulate.a = minf(1, (sample.turn.duration - elapsed) / maxf(times[2],0.001))
		else:
			material = sample.turn.material
			material.set_shader_parameter("progress", ATL.warp(elapsed / sample.turn.duration, sample.turn.curve))
	elif sample.has("video"):
		if sample.get("finished",false): schedule.erase(sample.id)
	elif sample.clip.clock.completed:
		# Draw the last decoded frame once more before parking this canvas.
		if sample.get("ending",false): schedule.erase(sample.id)
		sample.ending = true

