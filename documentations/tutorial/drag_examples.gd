extends RefCounted
## Run the same source and receiver scripts shown in the lesson.
const Demo = preload("res://control_samples.gd")
const Pointer = preload("res://control_input.gd")
const Piece = preload("res://drag_piece.gd")
const Slot = preload("res://drop_slot.gd")
const Board = preload("res://plant_board.gd")
var pieces: Array[TextureRect] = []
var slot: Slot
var board: Board

func piece(parent: Control, id: String, art: Texture2D, area: Rect2) -> TextureRect:
	var icon := Piece.new()
	icon.name = id
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_PASS
	icon.texture = art
	icon.position = area.position
	icon.size = area.size
	parent.add_child(icon)
	pieces.append(icon)
	return icon

func place(host: Control, sample: Dictionary, art: Dictionary) -> void:
	if sample.target == "pocket":
		var pocket := Panel.new()
		pocket.add_theme_stylebox_override("panel",Demo.paper(Color("#fff7df"),24))
		pocket.size = Vector2(452,454)
		pocket.position = Vector2(542,106)
		host.add_child(pocket)
		var ticket := piece(pocket,"Ticket",art.railpass,Rect2(18,2,198,162))
		var card := piece(pocket,"Card",art.postcard,Rect2(236,2,198,162))
		for item in [ticket,card]:
			var caption := Demo.label(pocket,item.name,32,Demo.INK)
			caption.position = Vector2(item.position.x,146)
			caption.size.x = item.size.x
			caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var inset := Panel.new()
		inset.add_theme_stylebox_override("panel",Demo.paper(Color("#d9e4d4"),18))
		inset.position = Vector2(20,210)
		inset.size = Vector2(412,224)
		pocket.add_child(inset)
		var guide := TextureRect.new()
		guide.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		guide.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		guide.texture = ticket.texture if sample.accepts == "Ticket" else card.texture
		guide.self_modulate = Color(0.4,0.55,0.6,0.36)
		guide.mouse_filter = Control.MOUSE_FILTER_IGNORE
		guide.size = inset.size
		inset.add_child(guide)
		slot = Slot.new()
		slot.name = "Pocket"
		slot.accepts = sample.accepts
		slot.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		slot.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		slot.size = inset.size
		slot.mouse_filter = Control.MOUSE_FILTER_STOP
		inset.add_child(slot)
	else:
		board = Board.new()
		board.cells = int(sample.cells)
		board.position = Vector2(40,114)
		board.size = Vector2(432,432)
		board.add_theme_stylebox_override("panel",Demo.paper(Color("#654630"),14))
		host.add_child(board)
		var cell := board.size / board.cells
		for row in board.cells:
			for col in board.cells:
				var tile := Panel.new()
				tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
				tile.position = Vector2(col,row) * cell + Vector2(4,4)
				tile.size = cell - Vector2(8,8)
				tile.add_theme_stylebox_override("panel",Demo.paper(Demo.PAPER,12,0))
				board.add_child(tile)
		piece(board,"Plant",art.plant,Rect2(Vector2.ZERO,cell))

func send(input: Pointer, action: String, point: Vector2) -> String:
	if action in ["down","move","up","cancel"]:
		input.pointer(action,point)
		if action == "cancel": return "Drag cancelled. Nothing moved."
		if action != "up": return ""
	elif slot != null and action in ["1","2"]:
		input.transfer(pieces[int(action)-1].get_global_rect().get_center(),slot.get_global_rect().get_center())
	elif board != null and action.begins_with("Arrow"):
		var delta: Vector2 = {"ArrowLeft":Vector2.LEFT,"ArrowRight":Vector2.RIGHT,"ArrowUp":Vector2.UP,"ArrowDown":Vector2.DOWN}[action]
		var origin := pieces[0].get_global_rect().get_center()
		var destination := origin + delta * pieces[0].size
		if board.get_global_rect().has_point(destination): input.transfer(origin,destination)
	if slot != null:
		if slot.texture != null: return slot.accepts + " copied. The pocket is full. Replay to empty it."
		return "The pocket is still empty. Drop the " + slot.accepts.to_lower() + " on its outline."
	var square := Vector2i(pieces[0].position / pieces[0].size) + Vector2i.ONE
	return "Plant in column %d, row %d. Drag again or use an arrow key." % [square.x,square.y]
