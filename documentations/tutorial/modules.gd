extends RefCounted
## Compile the lesson against an actual GUI document. Each story owns its
## arguments and waits. Only immutable scene resources are shared.
const Player = preload("res://addons/rendot/runtime/program_player.gd")
const Registry = preload("res://addons/rendot/editor/native_screen_registry.gd")
const Config = preload("res://addons/rendot/runtime/game_config.gd")
const Preview = preload("res://addons/rendot/editor/gui_preview_host.gd")
const SIZE := Vector2(1024,614)
var config := Config.new()

func _init() -> void:
	config.gui_scenes["game_ui"] = preload("res://crossroads.tscn")
	config.gui_menu_scenes = PackedStringArray()
	config.native_screens["stamps"] = preload("res://stamps.tscn")

func register(build: Dictionary) -> void:
	Registry.bind(config,build)

func query(vm, name: String, args: Array, kwargs: Dictionary) -> Dictionary:
	# ScreenServices reads the running story’s registrations and active views.
	var player := Player.new()
	player.vm = vm
	player.compiled = vm.program
	var result: Dictionary = player.screen_services.invoke(name,args,kwargs)
	player.free()
	return result

func press(vm, step) -> void:
	var view = config.instantiate_screen(vm.waiting.screen)
	var buttons := view.find_children("*","Button",true,false)
	if not (step is int or step is float) or int(step) < 0 or int(step) >= buttons.size():
		vm.abort("Choose an available answer.")
	else:
		# The same connection as in the game receives the browser press.
		view.player = {"vm":vm}
		buttons[int(step)].pressed.emit()
	view.free()

func draw(vm, frame: Dictionary) -> void:
	if vm.screens.is_empty(): return
	var root := Control.new()
	root.size = SIZE
	for name in vm.screens:
		var view = config.instantiate_screen(name)
		var host := Preview.new()
		host.design_size = SIZE
		host.vm.variables = vm.variables
		var state: Dictionary = vm.screens[name].duplicate(true)
		state.preview = true
		view.editor_preview = true
		root.add_child(view)
		view.setup(host,name,state)
		if not host.vm.error.is_empty():
			root.free()
			frame.error = host.vm.error
			return
		if vm.waiting.get("screen") != name: continue
		frame.prop = false
		frame.pause = true
		frame.window = "none"
		frame.targets = []
		for button in view.find_children("*","Button",true,false):
			var pos: Vector2 = button.position / SIZE
			var extent: Vector2 = button.size / SIZE
			frame.targets.append([pos.x,pos.y,extent.x,extent.y])
			frame.choices.append(button.text)
			frame.roles.append("disabled" if button.disabled else "button")
	frame.drawing = root
