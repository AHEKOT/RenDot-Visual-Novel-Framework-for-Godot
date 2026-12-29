extends RefCounted
## Direct the browser's pointer and navigation keys to a native Slider.
const Demo := preload("res://control_samples.gd")
const Pictures := preload("res://button_examples.gd")
const Pointer := preload("res://control_input.gd")
const KEYS := {"ArrowUp":KEY_UP,"ArrowDown":KEY_DOWN,"ArrowLeft":KEY_LEFT,"ArrowRight":KEY_RIGHT}
var slider: Slider
var caption: Label
var lights: Control
var curtain: ColorRect
var message: String

func place(host: Control, sample: Dictionary, art: Dictionary) -> void:
	var stars: bool = sample.target == "night_lights"
	var base := Panel.new()
	host.add_child(base)
	base.position = Vector2(542,141) if stars else Vector2(30,101)
	base.size = Vector2(452,364 if stars else 460)
	base.add_theme_stylebox_override("panel",Demo.paper(Color("#192f49") if stars else Demo.PAPER,23,0))
	caption = Demo.label(base,"",38,Demo.PAPER if stars else Demo.INK)
	caption.name = "Count" if stars else "Height"
	caption.position = Vector2(0,20)
	caption.size = Vector2(452,58)
	caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	if stars:
		lights = Control.new()
		lights.name = "Stars"
		base.add_child(lights)
		for i in 8:
			Pictures.picture(lights,art.spark,Rect2(37+(i%4)*98,91+floorf(i/4.0)*76,79,79))
		slider = HSlider.new()
		slider.name = "Lights"
		slider.position = Vector2(30,245)
		slider.size = Vector2(392,96)
		slider.max_value = 8
		slider.step = float(sample.stride)
		slider.value = 5
		slider.value_changed.connect(_light)
		_light(slider.value)
	else:
		var stage := Panel.new()
		stage.position = Vector2(26,99)
		stage.size = Vector2(292,320)
		stage.add_theme_stylebox_override("panel",Demo.paper(Color("#1e3d41"),5,0))
		base.add_child(stage)
		Pictures.picture(stage,art.garland,Rect2(1,12,290,186))
		var text := Demo.label(stage,"Bravo!",60,Demo.PAPER)
		text.position = Vector2(0,164)
		text.size = Vector2(292,97)
		curtain = ColorRect.new()
		curtain.name = "Curtain"
		curtain.position = stage.position
		curtain.size = stage.size
		curtain.color = Color("#ac3e39")
		base.add_child(curtain)
		slider = VSlider.new()
		slider.name = "Lift"
		slider.position = Vector2(332,81)
		slider.size = Vector2(101,362)
		slider.max_value = 100
		slider.step = 1
		slider.value = float(sample.height)
		slider.value_changed.connect(_lift)
		_lift(slider.value)
	slider.scrollable = false
	base.add_child(slider)
	var track := Demo.paper(Color("#748999") if stars else Color("#ccae84"),10,10)
	var fill := Demo.paper(Color("#ffc85a") if stars else Color("#24664e"),10,10)
	slider.add_theme_stylebox_override("slider",track)
	for part in ["grabber_area","grabber_area_highlight"]:
		slider.add_theme_stylebox_override(part,fill)
	var thumb := GradientTexture2D.new()
	thumb.width = 57
	thumb.height = 57
	thumb.fill = GradientTexture2D.FILL_RADIAL
	thumb.fill_from = Vector2(0.5,0.5)
	thumb.fill_to = Vector2(1,0.5)
	thumb.gradient = Gradient.new()
	thumb.gradient.offsets = PackedFloat32Array([0,0.68,0.72,0.91,0.98])
	var ring := Color("#b75922") if stars else Demo.INK
	thumb.gradient.colors = PackedColorArray([Demo.PAPER,Demo.PAPER,ring,ring,Color.TRANSPARENT])
	for part in ["grabber","grabber_highlight"]:
		slider.add_theme_icon_override(part,thumb)

func _light(value: float) -> void:
	for star in lights.get_children():
		star.visible = star.get_index() < int(value)
	caption.text = "Sky lights   %d / 8" % int(value)
	message = caption.text

func _lift(value: float) -> void:
	curtain.size.y = 320.0 * (1.0 - slider.ratio)
	caption.text = "Curtain   %d%%" % int(value)
	message = caption.text

func send(input: Pointer, action: String, point: Vector2) -> String:
	if action in KEYS:
		if not slider.has_focus(): slider.grab_focus()
		input.key(KEYS[action])
	else:
		# A press beyond the handle's travel must start at its nearest
		# endpoint. Slider measures the rest of the drag from that press.
		var track := slider.get_global_rect()
		if action == "down" and track.has_point(point):
			var axis := Vector2.AXIS_X if slider is HSlider else Vector2.AXIS_Y
			var radius := slider.get_theme_icon("grabber").get_size()[axis] * 0.5
			point[axis] = clampf(point[axis],track.position[axis]+radius,track.end[axis]-radius)
		input.pointer(action,point)
	return message
