extends Control
## Keep shader history, animated handles and the game's UI inside this example.
const Surface = preload("res://addons/rendot/presentation/visual_filters/stage_surface.gd")
const Screen = preload("res://addons/rendot/presentation/visual_filters/screen_layer.gd")
const Calls = preload("res://addons/rendot/runtime/visual_filter_calls.gd")
const Placement = preload("res://addons/rendot/presentation/stage_placement.gd")

var targets := {}
var screen: Screen
var blocks: Array
var state: Dictionary
var live := false
var last_tick := -1
var applied := {}
var poses: Array = []
var fps := 0
var elapsed := 0

func prepare(frame: Dictionary, pictures: Dictionary, faces: Dictionary, area: Vector2) -> void:
	size = area
	blocks = frame.filters.blocks
	state = frame.filters.state
	if frame.filters.framing == "matte":
		var paper := ColorRect.new()
		paper.color = Color("102d29")
		paper.size = size
		add_child(paper)
	var stage := Control.new()
	stage.size = size
	add_child(stage)
	var backdrop := TextureRect.new()
	backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	backdrop.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	backdrop.texture = pictures[frame.bg]
	backdrop.size = size
	stage.add_child(backdrop)
	targets.backgrounds = backdrop
	if faces.has(frame.face):
		var portrait := TextureRect.new()
		portrait.texture = faces[frame.face]
		portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		# Leave room above the hat for a halo or a cast shadow.
		var top := 0.12 if frame.filters.framing == "rim" else 0.025
		var inset := 0.31 if frame.filters.framing == "rim" else 0.26
		portrait.size = portrait.texture.get_size() * (size.y * (1.045-top) / portrait.texture.get_height())
		var x: float = {"left":inset,"right":1.0-inset}.get(frame.at,0.5)
		portrait.position = Vector2(size.x*x-portrait.size.x/2.0,size.y*top)
		portrait.flip_h = (frame.at=="right") != (frame.face=="secret")
		stage.add_child(portrait)
		targets.characters = portrait
		if frame.filters.framing == "blue":
			# The keying example starts with a portrait against unevenly lit blue cloth.
			var cloth := TextureRect.new()
			var ramp := GradientTexture2D.new()
			ramp.gradient = Gradient.new()
			ramp.gradient.colors = PackedColorArray([Color("1041da"), Color("65caff")])
			ramp.fill_from = Vector2(0,0)
			ramp.fill_to = Vector2(1,0.6)
			cloth.texture = ramp
			cloth.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			cloth.size = portrait.size
			cloth.position = portrait.position
			stage.add_child(cloth)
			portrait.reparent(cloth,false)
			portrait.position = Vector2.ZERO
			targets.characters = cloth
		if frame.filters.has("poses"):
			poses = frame.filters.poses
			fps = frame.filters.fps
			Placement.place(portrait,poses.front(),size,false)
	targets.stage = stage
	if frame.filters.hud:
		var clock := Label.new()
		clock.text = "  DAY 3  "
		clock.position = Vector2(720,420)
		clock.add_theme_font_size_override("font_size",36)
		clock.add_theme_color_override("font_color",Color("fff5ce"))
		var paper := StyleBoxFlat.new()
		paper.bg_color = Color("ae4333")
		paper.set_corner_radius_all(12)
		paper.content_margin_top = 9
		paper.content_margin_bottom = 9
		clock.add_theme_stylebox_override("normal",paper)
		add_child(clock)

func uses_time(entry: Dictionary) -> bool:
	match entry.id:
		"film_grain", "film_wear", "wave", "offset_stripes": return entry.parameters.p2 != 0
		"block_glitch": return entry.parameters.p1 > 0
		_: return entry.id in ["exposure_flicker","gate_weave","vhs","composite_video","interlacing","display_persistence"]

func refresh() -> void:
	var chains := Calls.chains(blocks,Calls.render_state(state))
	live = false
	for chain in chains.values():
		if chain.any(uses_time): live = true
	for key in targets:
		var chain: Array = chains.get(key,[])
		if chain != applied.get(key,[]): Surface.sync_displayable(targets[key],chain,size)
	if chains.has("screen"):
		if is_instance_valid(screen):
			screen.update_filters(chains.screen)
		else:
			screen = Screen.new()
			screen.configure(self,self,chains.screen,false)
	elif is_instance_valid(screen):
		screen.queue_free()
		screen = null
	applied = chains

func playing() -> bool:
	var now := Time.get_ticks_msec()
	if last_tick >= 0 and Calls.tick(state,(now-last_tick)*0.001): refresh()
	if not poses.is_empty():
		if last_tick >= 0: elapsed += now - last_tick
		var index := int(elapsed * 0.001 * fps) % poses.size()
		Placement.place(targets.characters,poses[index],size,false)
	last_tick = now
	return live or state.has("animations") or not poses.is_empty()
