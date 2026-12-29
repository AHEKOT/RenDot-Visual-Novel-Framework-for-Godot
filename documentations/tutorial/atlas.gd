extends "res://addons/rendot/presentation/native_ui/screen.gd"
## A small native screen shared by the viewport lessons.
const Binding = preload("res://addons/rendot/presentation/native_ui/range_binding.gd")
const Scroll = preload("res://addons/rendot/presentation/native_ui/scroll.gd")
const EXTENT := Vector2(984, 574)
const PAPER := Vector2(1968, 1968)
var sheet := ScrollContainer.new()
var across := HScrollBar.new()
var down := VScrollBar.new()
var step_action: Dictionary
var start_point: Vector2
var drag_start: Vector2
var grip: Range

func prepare(map: Texture2D, fields: Dictionary) -> void:
	screen_name = "atlas"
	size = EXTENT + Vector2(40,40)
	var paper := ColorRect.new()
	paper.size = size
	paper.color = Color("#fbf5dd")
	add_child(paper)
	sheet.size = EXTENT
	sheet.name = "Sheet"
	sheet.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	sheet.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	sheet.set_meta("rendot_id","sheet")
	add_child(sheet)
	var drawing := TextureRect.new()
	drawing.texture = map
	drawing.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	drawing.custom_minimum_size = PAPER
	sheet.add_child(drawing)
	bind_bar(across, "Across", "XScrollValue", Vector2(0, EXTENT.y), Vector2(EXTENT.x, 40))
	bind_bar(down, "Down", "YScrollValue", Vector2(EXTENT.x, 0), Vector2(40, EXTENT.y))
	start_point = Vector2(float(fields.get("x","492")), float(fields.get("y","697")))
	if fields.has("direction"):
		var amount: String = fields.amount
		step_action = service("Scroll", [fields.get("target","sheet"), fields.direction,
			int(amount) if amount.is_valid_int() else amount.trim_prefix('"').trim_suffix('"'), float(fields.delay)])
		if fields.direction.begins_with("vertical"):
			start_point.y = PAPER.y - EXTENT.y if fields.direction.ends_with("decrease") else 0.0
		else:
			start_point.x = PAPER.x - EXTENT.x if fields.direction.ends_with("decrease") else 0.0

func bind_bar(bar: ScrollBar, id: String, kind: String, origin: Vector2, area: Vector2) -> void:
	bar.name = id
	bar.set_meta("rendot_id",id.to_lower())
	bar.position = origin
	bar.size = area
	add_child(bar)
	var link := Binding.new()
	link.name = "ValueBinding"
	link.value_kind = kind
	bar.add_child(link)
	for slot in ["scroll","scroll_focus","grabber","grabber_highlight","grabber_pressed"]:
		var face := StyleBoxFlat.new()
		var handle: bool = slot.begins_with("grabber")
		face.bg_color = Color("#29684d") if handle else Color("#fbf5dd")
		if handle:
			face.set_corner_radius_all(14)
			for edge in [SIDE_TOP,SIDE_BOTTOM,SIDE_LEFT,SIDE_RIGHT]: face.set_expand_margin(edge,-6)
		bar.add_theme_stylebox_override(slot,face)

func _ready() -> void:
	# The ScrollContainer computes its page size during its first sort.
	await sheet.sort_children
	for bar in [across, down]:
		var link := bar.get_node("ValueBinding") as Binding
		link.configure(service(link.value_kind, ["sheet"]), self)
	across.value = start_point.x
	down.value = start_point.y

func press(host) -> void:
	if step_action.is_empty() or not Scroll.sensitive(step_action,self): return
	var previous = host.screen_services.action_source
	host.screen_services.action_source = self
	host.perform_screen_action(step_action, screen_name)
	host.screen_services.action_source = previous

func move_handle(event: String, point: Vector2) -> void:
	if event == "down":
		grip = down if point.x >= EXTENT.x else across
		drag_start = point
		var start := point.y if grip == down else point.x
		var length := EXTENT.y if grip == down else EXTENT.x
		var coordinate := start * grip.max_value / length
		if coordinate < grip.value or coordinate > grip.value + grip.page:
			grip.value = coordinate - grip.page * 0.5
		drag_start -= Vector2(across.value, down.value) * EXTENT / PAPER
	elif grip != null:
		var target := (point - drag_start) * PAPER / EXTENT
		grip.value = target.x if grip == across else target.y
		if event == "up": grip = null

func status() -> String:
	var label := "x = %d   ·   y = %d" % [sheet.scroll_horizontal, sheet.scroll_vertical]
	if not step_action.is_empty() and not Scroll.sensitive(step_action,self): label += "   ·   End reached"
	return label

