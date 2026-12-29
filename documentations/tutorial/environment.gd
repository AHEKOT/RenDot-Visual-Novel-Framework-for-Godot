extends RefCounted
## Pass the sample PackedScenes through the same Control and world paths as a game.
const Scenes = preload("res://addons/rendot/presentation/stage_scenes.gd")
const WorldView = preload("res://addons/rendot/presentation/scene_view.gd")
const Config = preload("res://addons/rendot/runtime/game_config.gd")
const SIZE := Vector2(1024,614)
var config := Config.new()

class Weather extends Control:
	var background: Texture2D
	var winter := false
	var clock := 0.0
	func _process(delta: float) -> void:
		clock += delta
		queue_redraw()
	func _draw() -> void:
		draw_texture_rect(background,Rect2(Vector2.ZERO,size),false)
		for n in 62:
			var y := fposmod(n * 51.3 + clock * (72 + n%5 * 13),size.y+36)-18
			var x := fposmod(n * 127.2 + sin(clock+n) * 27 + y * 0.28,size.x+40)-20
			if winter:
				draw_circle(Vector2(x,y),2.7 + n%5,Color(1,1,1,0.9),true,-1,true)
			else:
				draw_set_transform(Vector2(x,y),clock*1.4+n,Vector2(1.0,0.3+absf(cos(clock*2+n))*0.27))
				draw_circle(Vector2.ZERO,8+n%6,Color("ef9b47") if n%2 else Color("ce5636"),true,-1,true)
		draw_set_transform(Vector2.ZERO)

class EveningSky extends Node2D:
	const CENTER := Vector2(704,218)
	var background: Texture2D
	var star: Texture2D
	var lit := false
	func _input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			if event.position.distance_to(CENTER) <= 108:
				lit = not lit
				queue_redraw()
				get_viewport().set_input_as_handled()
	func _draw() -> void:
		draw_texture_rect(background,Rect2(0,0,1024,614),false)
		draw_rect(Rect2(0,0,1024,614),Color("38306672" if lit else "171c40ba"))
		for i in 35:
			var spot := Vector2(fposmod(i*157.53,1024),fposmod(i*73.8,356))
			draw_circle(spot,1+i%4,Color("ffedab") if lit else Color("b3c4e2"))
		if lit:
			for i in range(32,0,-1):
				draw_circle(CENTER,i*7.0,Color(1,0.87,0.38,0.052))
			for i in 12:
				var dir := Vector2.from_angle(i*PI/6.0)
				draw_line(CENTER+dir*116,CENTER+dir*(144+18*(i%2)),Color("ffeaa0"),6,true)
		draw_texture_rect(star,Rect2(CENTER-Vector2(112,112),Vector2(224,224)),false, Color.WHITE if lit else Color("ccd7f0"))

func setup() -> void:
	for id in ["snowfall","leaves","sky"]:
		var root := EveningSky.new() as Node if id == "sky" else Weather.new() as Node
		var packed := PackedScene.new()
		packed.pack(root)
		config.environment_scenes[id] = packed
		root.free()

func mount(record: Dictionary, art: Dictionary) -> Control:
	var view := Scenes.instantiate(config.environment_scenes[record.scene],SIZE,true)
	var content = view.get_meta("rendot_actor_root")
	view.size = SIZE
	if content is Weather:
		content.size = SIZE
		content.winter = record.scene == "snowfall"
		content.background = art["bg snow" if content.winter else "bg orchard"]
	else:
		content.background = art["bg sunset"]
		content.star = art.spark
	return view

static func press(view: Control, point: Vector2) -> bool:
	if not view is WorldView: return false
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = point
	event.pressed = true
	event.button_mask = MOUSE_BUTTON_MASK_LEFT
	var handled: bool = view.route_input(event)
	event.pressed = false
	event.button_mask = 0
	view.route_input(event)
	return handled
