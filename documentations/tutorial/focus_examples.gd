extends Control
## Host the live screen services in the lesson's SubViewport. Each scene
## remembers its own focus owner when another preview takes keyboard focus.
const Demo = preload("res://control_samples.gd")
const Pointer = preload("res://control_input.gd")
const NearRect = preload("res://addons/rendot/presentation/native_ui/near_rect.gd")
const Services = preload("res://addons/rendot/presentation/screen_services.gd")
var screen_focus = preload("res://addons/rendot/presentation/native_ui/default_focus.gd").new()
var services := Services.new()
var ui: Control = self
var current: Button
var outline: Panel
var anchor: NearRect
var cursor: Panel
var card: PanelContainer
var text: Label
var status := ""

func invalidate_ui(_changes: Array = []) -> void:
	queue_redraw()

func place(host, sample: Dictionary) -> void:
	size = host.size
	services.player = self
	if sample.target == "directions":
		var names := ["Rose","Sky","Moss"]
		var colors := [Color("#933042"),Color("#285b85"),Color("#245c3a")]
		for i in names.size():
			var swatch := button(host,names[i],Rect2(612,124+144*i,312,94),colors[i])
			swatch.focus_neighbor_bottom = NodePath("../" + names[posmod(i-1,3)])
			swatch.focus_neighbor_top = NodePath("../" + names[(i+1)%3])
			if names[i] == sample.first: current = swatch
	elif sample.target == "bounds":
		current = button(host,"Borrow",Rect2(82,116,int(sample.width),94),Color("#66363d"))
		var other := button(host,"Return",Rect2(82,451,326,94),Color("#234945"))
		current.focus_neighbor_bottom = ^"../Return"
		other.focus_neighbor_top = ^"../Borrow"
		anchor = NearRect.new()
		anchor.size = size
		add_child(anchor)
		card = Demo.pane(anchor,Demo.paper(Demo.PAPER,14,16),304)
		card.mouse_filter = Control.MOUSE_FILTER_IGNORE
		text = Demo.label(card,"",35,Demo.INK)
		text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	else:
		cursor = Panel.new()
		cursor.size = Vector2(38,38)
		cursor.add_theme_stylebox_override("panel",ring(Color("#19354b"),19,6,Color("#ffdb56")))
		cursor.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(cursor)
		card = Demo.pane(self,Demo.paper(Color("#162c40"),14,12),254)
		card.mouse_filter = Control.MOUSE_FILTER_IGNORE
		text = Demo.label(card,"",35,Demo.PAPER)
		text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if current:
		outline = Panel.new()
		outline.add_theme_stylebox_override("panel",ring(Color("#ffbc46"),18,8))
		outline.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(outline)
	host.add_child(self)

func ring(color: Color, radius: int, stroke: int, fill := Color.TRANSPARENT) -> StyleBoxFlat:
	var style := Demo.paper(fill,radius,0)
	style.border_color = color
	style.set_border_width_all(stroke)
	return style

func button(host, caption: String, bounds: Rect2, color: Color) -> Button:
	var control: Button = host.make_button(self,caption)
	control.name = caption
	control.size = bounds.size
	control.position = bounds.position
	for mode in ["normal","pressed","hover","hover_pressed"]:
		control.add_theme_stylebox_override(mode,Demo.paper(color,12,0))
	# The outline carries focus. Keep the swatch caption consistent when
	# the window hands keyboard focus to a neighboring preview.
	for state in ["font_color","font_focus_color","font_hover_color","font_pressed_color","font_hover_pressed_color"]:
		control.add_theme_color_override(state,Demo.PAPER)
	control.add_theme_stylebox_override("focus",StyleBoxEmpty.new())
	control.focus_entered.connect(mark.bind(control))
	return control

func _ready() -> void:
	if current:
		current.grab_focus.call_deferred()
	else:
		var pointer := Pointer.new(get_viewport())
		send(pointer,"hover",Vector2(288,306))

func mark(control: Button) -> void:
	current = control
	var values: Array = services.invoke("ui.focus_coordinates",[],{}).value
	if values[0] == null: return
	var rect := Rect2(values[0],values[1],values[2],values[3])
	outline.position = rect.position - Vector2(10,10)
	outline.size = rect.size + Vector2(20,20)
	if anchor:
		text.text = "(%d, %d)\n%d × %d px" % values
		anchor.target = rect.grow(15)
		status = control.text + " has focus. The label shows x, y, width and height."
	else:
		status = control.text + " has focus. Use Up and Down to follow the explicit neighbors."

func locate() -> void:
	var pos: Array = services.invoke("ui.pointer_position",[],{}).value
	var at := Vector2(pos[0],pos[1])
	text.text = "(%d, %d)" % pos
	cursor.position = at - cursor.size * 0.5
	var y := at.y + 31 if at.y < 206 else at.y - 110
	card.position = Vector2(clampf(at.x - 127,6,size.x-260),y)
	status = "Design position %d, %d. Move the pointer or use the arrow keys." % pos

func send(input: Pointer, action: String, point: Vector2) -> String:
	if action.begins_with("Arrow"):
		if current:
			if not current.has_focus(): current.grab_focus()
			input.key(KEY_UP if action == "ArrowUp" else KEY_DOWN)
		else:
			var delta: Vector2 = {"ArrowLeft":Vector2.LEFT,"ArrowRight":Vector2.RIGHT,"ArrowUp":Vector2.UP,"ArrowDown":Vector2.DOWN}[action]
			point = (input.view.get_mouse_position() + delta*20).clamp(Vector2.ZERO,size-Vector2.ONE)
			action = "hover"
	if action == "hover":
		input.view.notify_mouse_entered()
		input.motion(point)
		input.view.notify_mouse_exited()
	elif action in ["down","move","up","cancel"]:
		input.pointer(action,point)
	if cursor: locate()
	return status
