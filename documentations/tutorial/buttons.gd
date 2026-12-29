extends Control
## One child controller per panel. Rebuild the picture from its initial state
## and the presses in this example, including keyboard activation.
const Demo = preload("res://control_samples.gd")
const Pictures = preload("res://button_examples.gd")

const TARGETS := ["parcel","folder","tickets","carousel","collection"]

var button: Button
var wrap: Control
var contents: Control
var opened := false
var folder := {}
var count := 0
var current := 0
var finds: Array = []

static func accepts(sample: Dictionary, events: Array) -> bool:
	if sample.target == "parcel" and events.size() > 1: return false
	if sample.target == "tickets" and events.size() > 5 - int(sample.count): return false
	return events.all(func(index): return (index is int or index is float) and index == 0)

func block(parent: Control, rect: Rect2, color: Color, radius := 16) -> Panel:
	var face := Panel.new()
	face.add_theme_stylebox_override("panel",Demo.paper(color,radius,0))
	face.position = rect.position
	face.size = rect.size
	parent.add_child(face)
	return face

func place(host, sample: Dictionary, art: Dictionary) -> void:
	host.add_child(self)
	size = host.size
	var x := 256.0 if sample.at == "right" else 768.0
	button = host.make_button(self,"")
	button.size = Vector2(404,96)
	button.position = Vector2(x-202,432)
	host.example_buttons.append(button)
	match sample.target:
		"parcel":
			button.name = "Parcel"
			contents = Pictures.picture(self,art.plant,Rect2(x-192,77,384,338))
			contents.name = "Seedling"
			wrap = block(self,Rect2(x-145,159,290,228),Color("#ce813d"))
			wrap.name = "Paper"
			block(wrap,Rect2(-10,-4,310,52),Color("#ffcb74"),10)
			block(wrap,Rect2(123,-4,44,232),Color("#963947"),3)
			block(wrap,Rect2(68,-39,75,40),Color("#bc4241"),22)
			block(wrap,Rect2(147,-39,75,40),Color("#bc4241"),22)
			button.pressed.connect(_open)
			_show_parcel()
		"folder":
			button.name = "Folder"
			folder = {"open":sample.initial == "true"}
			button.toggle_mode = true
			button.button_pressed = folder.open
			contents = Pictures.picture(self,art.chart,Rect2(x-215,80,430,329))
			contents.name = "Map"
			wrap = block(self,Rect2(x-188,140,376,245),Color("#c87926"),15)
			wrap.name = "Cover"
			block(wrap,Rect2(0,-27,172,66),Color("#c87926"))
			block(wrap,Rect2(0,19,376,226),Color("#ffcf81"))
			var tab := Demo.label(wrap,"Field notes",40,Demo.INK)
			tab.size = Vector2(376,80)
			tab.position.y = 95
			button.toggled.connect(_mark)
			_mark(button.button_pressed)
		"tickets":
			button.name = "Add"
			count = int(sample.count)
			contents = Control.new()
			contents.name = "Tickets"
			add_child(contents)
			for i in 5:
				Pictures.picture(contents,art.railpass,Rect2(x-169+i*19,78+i*32,262,233))
			button.pressed.connect(_add_ticket)
			_show_tickets()
		"carousel":
			button.name = "Next"
			button.text = "Next treasure"
			current = int(sample.start)
			contents = Control.new()
			contents.name = "Treasures"
			add_child(contents)
			for texture in [art.handbell,art.postcard,art.spark]:
				Pictures.picture(contents,texture,Rect2(x-156,89,312,310))
			button.pressed.connect(_next)
			_choose()
		"collection":
			button.name = "Keep"
			finds = JSON.parse_string(sample.finds)
			Pictures.picture(self,art.scallop,Rect2(x-147,148,294,264))
			contents = Pictures.picture(self,art.garland,Rect2(x-205,45,410,207))
			contents.name = "Ribbon"
			button.pressed.connect(_collect)
			_show_ribbon()
	for index in sample.get("events",[]): button.press()

func _open() -> void:
	opened = true
	_show_parcel()

func _show_parcel() -> void:
	wrap.visible = not opened
	contents.visible = opened
	button.text = "Parcel · Open" if opened else "Parcel · Closed"
	button.disabled = opened

func _mark(value: bool) -> void:
	folder.open = value
	contents.visible = value
	wrap.visible = not value
	button.text = "Folder · Open" if value else "Folder · Closed"

func _add_ticket() -> void:
	count = mini(count + 1,5)
	_show_tickets()

func _show_tickets() -> void:
	for ticket in contents.get_children(): ticket.visible = ticket.get_index() < count
	button.text = "Add ticket   %d / 5" % count if count < 5 else "All five tickets"
	button.disabled = count == 5

func _next() -> void:
	current = (current + 1) % contents.get_child_count()
	_choose()

func _choose() -> void:
	for item in contents.get_children(): item.visible = item.get_index() == current

func _collect() -> void:
	if "shell" in finds: finds.erase("shell")
	else: finds.append("shell")
	_show_ribbon()

func _show_ribbon() -> void:
	contents.visible = "shell" in finds
	button.text = "Remove ribbon" if contents.visible else "Keep this shell"
