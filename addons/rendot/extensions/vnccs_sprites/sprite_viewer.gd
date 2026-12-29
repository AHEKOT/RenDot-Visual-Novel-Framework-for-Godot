@tool
extends Control
## Fit the camera frame in Advanced and the visible silhouette for other sprites.
signal pose_pressed
var mannequin := false
var camera_frame := false
var press_position := Vector2.ZERO
var texture: ImageTexture
var path := ""
var zoom := 0.0
var pan := Vector2.ZERO
var drag := false
var tile := 10
var base: Color
const Placement = preload("res://addons/rendot/presentation/sprite_frame.gd")
var registration := {}
var previous_frame := {}
var previous_texture: Texture2D
var stage_size := Vector2.ZERO

func stage_review(frame: Dictionary, viewport_size: Vector2, prior: Dictionary, file: String) -> void:
	registration = frame
	stage_size = viewport_size
	previous_frame = prior
	previous_texture = null
	if not file.is_empty():
		var source := preload("batch.gd").read_source_image(file)
		if source != null: previous_texture = ImageTexture.create_from_image(source)
	queue_redraw()

func stage_rect(data: Dictionary, pixels: Vector2, origin: Vector2, scale_factor: float) -> Rect2:
	var local := Rect2(Vector2.ZERO, pixels)
	var canvas := pixels
	if data.has("rect"):
		local = Rect2(data.rect)
		local.position += Vector2(data.get("shift", Vector2i.ZERO)) * local.size / pixels
		canvas = Vector2(data.canvas)
	elif Placement.valid(data):
		local = Placement.rectangle(data, pixels)
		canvas = Placement.canvas(data)
	var at := (stage_size-canvas)*Vector2(0.5,1)
	return Rect2(origin+(at+local.position)*scale_factor,local.size*scale_factor)

func draw_stage() -> void:
	var scale_factor := minf(size.x/stage_size.x,size.y/stage_size.y)
	var start := (size-stage_size*scale_factor)*0.5
	var frame := Rect2(start,stage_size*scale_factor)
	draw_rect(frame,base.lightened(0.09))
	draw_texture_rect(texture,stage_rect(registration,texture.get_size(),start,scale_factor),false)
	if previous_texture != null:
		draw_texture_rect(previous_texture,stage_rect(previous_frame,previous_texture.get_size(),start,scale_factor),false,Color(0.6,0.82,1.0,0.42))
	var anchor := stage_size * Vector2(0.5, 1.0)
	if Placement.valid(registration):
		anchor += Placement.origin(registration) - Placement.canvas(registration) * Vector2(0.5, 1.0)
	var point := start+anchor*scale_factor
	draw_line(Vector2(start.x,point.y),Vector2(frame.end.x,point.y),Color("87dac4"),1.0)
	draw_line(Vector2(point.x,start.y),Vector2(point.x,frame.end.y),Color(0.53,0.85,0.77,0.45),1.0)
	draw_circle(point,3,Color("87dac4"))
	# Mask overscan at the actual game viewport, including an intentionally cropped actor.
	for empty in [Rect2(0,0,size.x,start.y),Rect2(0,frame.end.y,size.x,start.y),Rect2(0,0,start.x,size.y),Rect2(frame.end.x,0,start.x,size.y)]:
		draw_rect(empty,base)
	draw_rect(frame,base.lightened(0.35),false,1.0)

func _ready() -> void:
	clip_contents = true
	base = get_theme_color("base_color", "Editor").darkened(0.15)
	resized.connect(queue_redraw)

func load_mannequin(image: ImageTexture) -> void:
	if not mannequin or texture != image: set_zoom(0)
	mannequin = true
	camera_frame = true
	tooltip_text = "Pose Studio"
	mouse_default_cursor_shape = CURSOR_POINTING_HAND if zoom == 0 else CURSOR_DRAG
	path = ""
	texture = image
	queue_redraw()

func load_sprite(file: String, keep_frame := false) -> void:
	if mannequin:
		mannequin = false
		tooltip_text = ""
		set_zoom(0)
		texture = null
	if file == path and camera_frame == keep_frame and texture != null: return
	camera_frame = keep_frame
	path = file
	texture = null
	if not path.is_empty() and FileAccess.file_exists(path):
		var image := preload("batch.gd").read_source_image(path)
		if image != null and not image.is_empty():
			if keep_frame:
				texture = ImageTexture.create_from_image(image)
			else:
				var rect := image.get_used_rect()
				if rect.has_area(): texture = ImageTexture.create_from_image(image.get_region(rect))
	queue_redraw()

func set_zoom(value: float) -> void:
	zoom = value
	pan = Vector2.ZERO
	mouse_default_cursor_shape = CURSOR_DRAG if zoom > 0 else CURSOR_ARROW
	queue_redraw()

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			press_position = event.position
		elif drag and mannequin and press_position.distance_to(event.position) < 5:
			pose_pressed.emit()
		drag = event.pressed
	elif event is InputEventMouseMotion and drag and zoom > 0:
		pan += event.relative
		queue_redraw()

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), base)
	if texture == null: return
	if stage_size.x > 0 and stage_size.y > 0:
		draw_stage()
		return
	var source := texture.get_size()
	var ratio := (size - Vector2.ONE * 8) / source
	var extent := source * (zoom if zoom > 0 else maxf(0, minf(ratio.x, ratio.y)))
	var limit := (extent - size).max(Vector2.ZERO) / 2
	pan = pan.clamp(-limit, limit)
	var frame := Rect2((size - extent) / 2 + pan, extent)
	var area := Rect2(Vector2.ZERO, size)
	if camera_frame: area = area.intersection(frame)
	var ink := base.lightened(0.045)
	for y in range(0, ceili(area.size.y), tile):
		for x in range((floori(float(y) / tile) % 2) * tile, ceili(area.size.x), tile * 2):
			draw_rect(Rect2(area.position + Vector2(x, y), Vector2.ONE * tile).intersection(area), ink)
	draw_texture_rect(texture, frame, false)
