extends Node2D
## The same native compiler and story runner as the interactive handbook.
## Only button indices and pointer positions cross from the page into Godot.
const Compiler = preload("res://addons/rendot/language/native_compiler.gd")
const Catalog = preload("res://addons/rendot/editor/story_catalog_import.gd")
const Runner = preload("res://addons/rendot/runtime/program_runner.gd")
const Filters = preload("res://addons/rendot/runtime/visual_filter_calls.gd")
const Screen = preload("res://addons/rendot/presentation/visual_filters/screen_layer.gd")
const View = preload("res://addons/rendot/presentation/scene_view.gd")
const Rig = preload("res://addons/rendot/presentation/world_stage.gd")
const Lake = preload("res://lake.gd")
const SIZE := Vector2(1024, 614)

var vm: Runner
var program: Dictionary
var callback
var art := {}
var cast := ""
var scenery := TextureRect.new()
var dot := Sprite2D.new()
var screen := Screen.new()
var world := View.new()
var rig: Rig
var lake: Lake
var sparkle := preload("res://sparkle.gd").new()
var pointer := Vector2.ZERO
var quiet := false

func sheet(name: String, grid: Vector2i, names: Array, prefix := "") -> void:
	var texture: Texture2D = load("res://" + name + ".webp")
	var extent := texture.get_size() / Vector2(grid)
	for i in names.size():
		if names[i].is_empty(): continue
		var key: String = prefix + names[i]
		var tile := AtlasTexture.new()
		tile.atlas = texture
		tile.region = Rect2(Vector2(i % grid.x, floori(float(i)/grid.x))*extent, extent).grow(-6)
		tile.filter_clip = true
		art[key] = tile
		cast += 'image %s = "%s.webp"\n' % [key,name]

func _ready() -> void:
	sheet("evening", Vector2i(2,2), ["moonlake","","observatory"])
	sheet("indoors", Vector2i(2,2), ["studio"])
	sheet("journal", Vector2i(3,2), ["wave","read","think","letter","sketch","star"], "dot ")
	sheet("trip", Vector2i(3,2), ["","map","","books"], "dot ")
	sheet("studio", Vector2i(3,2), ["palette","hat","","","","plane"], "dot ")
	cast += 'image spark = "evening.webp"\nimage spark runaway = "evening.webp"\nimage spark caught = "evening.webp"\nimage spark target = "evening.webp"\n'
	var characters := Catalog.Characters.new()
	var speaker := Catalog.Characters.Character.new()
	speaker.alias = "dot"
	speaker.display_name = "Dot"
	characters.characters.append(speaker)
	var state := Catalog.State.new()
	state.new_game.assign({"flew":false, "film":false})
	var issues := []
	var records := Catalog.records(characters, state, issues)
	var source := cast + FileAccess.get_file_as_string("res://intro.rds")
	var build := Compiler.new().compile({"intro.rds":source}, [], {}, "rendot-v1", [], {}, records)
	for issue in issues + build.issues:
		if issue.severity == "error":
			fail(issue.message)
			return
	program = build.program
	scenery.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	scenery.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	scenery.size = SIZE
	add_child(scenery)
	add_child(world)
	add_child(dot)
	add_child(sparkle)
	screen.configure(scenery,scenery,[],false)
	if OS.has_feature("web"):
		callback = JavaScriptBridge.create_callback(receive)
		var browser := JavaScriptBridge.get_interface("window")
		quiet = browser.matchMedia("(prefers-reduced-motion: reduce)").matches
		browser.registerStory(callback)
	restart()

func restart() -> void:
	vm = Runner.new()
	vm.player_preferences = {"music_volume":0.0, "sound_volume":0.0, "voice_volume":0.0}
	vm.world_views = {"lake":["overlook","sky","tower"]}
	vm.start(program)
	present()

func receive(args: Array) -> void:
	match args[0]:
		"look":
			pointer = Vector2(args[1], args[2]).limit_length()
			return
		"restart":
			restart()
			return
		"back": vm.rollback()
		"next": vm.advance()
		"choose": vm.choose(int(args[1]))
		_: return
	if not vm.running and vm.error.is_empty():
		sparkle.show_pose("", quiet)
		JavaScriptBridge.get_interface("window").endStory()
	else:
		present()

func present() -> void:
	if not vm.error.is_empty():
		fail(vm.error)
		return
	var stage := vm.stage
	world.visible = stage.has("world3d")
	if world.visible:
		if not world.world_viewport:
			rig = Rig.new()
			lake = Lake.new()
			lake.build()
			rig.content = lake
			rig.add_child(lake)
			rig.configure_views(lake.cameras)
			world.configure(rig, SIZE)
		var shot: Dictionary = stage.world3d
		if rig.view_id != shot.view:
			var issue := rig.select_view(shot.view)
			if not issue.is_empty():
				fail(issue)
				return
		rig.set_look(shot.look)
	if world.world_viewport:
		world.world_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if world.visible else SubViewport.UPDATE_DISABLED
		lake.set_process(world.visible and not quiet)
	var bg: String = "moonlake" if world.visible else stage.background
	scenery.texture = art[bg]
	scenery.modulate = Color("a9b9dc") if world.visible else Color.WHITE
	var pose: String = stage.sprites.get("dot","")
	dot.visible = art.has(pose)
	if dot.visible:
		var placement: Dictionary = stage.transforms.get("dot",{})
		var at: Array = placement.get("at",[])
		var direction = at[0] if not at.is_empty() else placement.get("call_atl",{})
		var left: bool = (direction.get("transform","") if direction is Dictionary else direction) == "left"
		dot.texture = art[pose]
		dot.flip_h = not left
		dot.scale = Vector2.ONE * (573.0 / dot.texture.get_height())
		dot.position = Vector2(333 if left else 673,310)
	sparkle.show_pose("" if world.visible else stage.sprites.get("spark",""),quiet)
	var chains := Filters.chains([], Filters.render_state(stage.get("visual_filters",{})))
	var effects: Array = chains.get("screen",[])
	screen.update_filters(effects)
	var options := []
	for option in vm.active_menu().get("choices",[]): options.append(option.text)
	var frame := {"text":vm.waiting.get("text",""),"choices":options,"back":vm.can_rollback(),
		"world":world.visible,"theme":effects[0].id if not effects.is_empty() else "", "bg":bg,
		"view":rig.view_id if world.visible else ""}
	if world.visible and stage.sprites.get("spark") == "spark target":
		var location := rig.shot.unproject_position(lake.prize.global_position)
		frame.target = [location.x / SIZE.x, location.y / SIZE.x]
	if OS.has_feature("web"):
		JavaScriptBridge.get_interface("window").showStory(JSON.stringify(frame))

func _process(delta: float) -> void:
	if world.visible and rig and rig.shot:
		rig.look(pointer, minf(delta,0.05))

func fail(message: String) -> void:
	push_error(message)
	if OS.has_feature("web"):
		JavaScriptBridge.get_interface("window").storyError(message)
	else:
		get_tree().quit(1)
