@tool
extends Range
## A Range with independently clipped tracks and a movable native thumb.
const Boxes = preload("res://addons/rendot/presentation/native_ui/box_style.gd")
const TRACKS := ["left_bar", "right_bar", "top_bar", "bottom_bar", "fore_bar", "aft_bar", "base_bar", "thumb", "thumb_shadow"]
const GUTTERS := ["left_gutter", "right_gutter", "top_gutter", "bottom_gutter", "fore_gutter", "aft_gutter"]
const ALIASES := {"top_bar":"fore_bar", "left_bar":"fore_bar", "bottom_bar":"aft_bar", "right_bar":"aft_bar", "left_gutter":"fore_gutter", "top_gutter":"fore_gutter", "right_gutter":"aft_gutter", "bottom_gutter":"aft_gutter"}
const FLAGS := ["bar_invert", "bar_resizing", "bar_vertical"]
const STATES := ["idle_", "hover_", "insensitive_", ""]
@export var artwork: Dictionary[String, StyleBox] = {}
@export var default_vertical := false
signal drag_started
signal drag_ended(value_changed: bool)
var drag_origin := 0.0
@export var adjustable := true
var vertical := false
var editable := true:
	set(value):
		editable = value
		if is_node_ready(): update_state()
var inverted := false
var resizing := false
var gutters := Vector2.ZERO
var overlap := Vector2.ZERO
var alignment := 0.0
var previous := {}
var skins := {}
var hovered := false
var pointer := -1
var start_clip: Control
var end_clip: Control
var fore: Panel
var aft: Panel
var thumb: Panel
var shadow: Panel
var travel := 0.0
var handle := 0.0

static func field(key: String) -> String:
	for prefix in STATES:
		if not key.begins_with(prefix): continue
		var name := key.trim_prefix(prefix)
		if name in TRACKS or name in GUTTERS or name in FLAGS or name in ["thumb_align", "thumb_offset"]: return name
	return ""

static func option_error(name: String, value) -> String:
	if value == null: return ""
	if name in FLAGS and not value is bool: return name + " requires a Boolean."
	if name in GUTTERS and (not value is int or value < 0): return name + " requires a nonnegative pixel distance."
	if name == "thumb_align" and (not (value is int or value is float) or not is_finite(float(value))): return "thumb_align requires a finite number."
	if name == "thumb_offset" and not (value is int or value is Array and value.size() == 2 and value[0] is int and value[1] is int): return "thumb_offset requires one or two integer pixel distances."
	return ""

func _ready() -> void:
	shadow = part(Panel.new(), self, "ThumbShadow")
	start_clip = part(Control.new(), self, "StartClip")
	end_clip = part(Control.new(), self, "EndClip")
	start_clip.clip_contents = true
	end_clip.clip_contents = true
	fore = part(Panel.new(), start_clip, "Start")
	aft = part(Panel.new(), end_clip, "End")
	thumb = part(Panel.new(), self, "Thumb")
	value_changed.connect(func(_value): arrange())
	changed.connect(arrange)
	resized.connect(arrange)
	mouse_entered.connect(mouse_state.bind(true))
	mouse_exited.connect(mouse_state.bind(false))
	focus_entered.connect(update_state)
	focus_exited.connect(update_state)
	visibility_changed.connect(cancel_drag)
	update_state()

func part(control: Control, parent: Control, id: String) -> Control:
	control.name = id
	control.mouse_filter = MOUSE_FILTER_IGNORE
	control.set_meta("rendot_decoration", true)
	parent.add_child(control)
	return control

func configure(values: Dictionary, host) -> void:
	if previous == values and not skins.is_empty(): return
	var next := {}
	for key in values:
		var error := option_error(field(key), values[key])
		if not error.is_empty(): host.binding_failure(error); return
	for state in ["normal", "hover", "disabled"]:
		var skin := {}
		for prefix in Boxes.PREFIXES[state]:
			for key in values:
				var name := field(key)
				if key != prefix + name or values[key] == null: continue
				name = ALIASES.get(name, name)
				if skin.has(name): continue
				var spec = values[key]
				if name in TRACKS and not spec is StyleBox:
					if host.player == null: continue
					spec = Boxes.make_box(spec, state, host)
					if spec == null: return
				if name == "base_bar":
					skin.get_or_add("fore_bar", spec)
					skin.get_or_add("aft_bar", spec)
				else: skin[name] = spec
		next[state] = skin
	previous = values.duplicate(true)
	skins = next
	update_state()

func mouse_state(inside: bool) -> void:
	hovered = inside
	update_state()

func cancel_drag() -> void:
	if not is_visible_in_tree(): pointer = -1
	update_state()

func update_state() -> void:
	if not is_instance_valid(thumb): return
	if not editable: pointer = -1
	focus_mode = FOCUS_ALL if adjustable and editable else FOCUS_NONE
	var state := "disabled" if not adjustable or not editable else "hover" if hovered or has_focus() or pointer >= 0 else "normal"
	var skin: Dictionary = skins.get(state, {})
	vertical = skin.get("bar_vertical", default_vertical)
	inverted = skin.get("bar_invert", false)
	resizing = skin.get("bar_resizing", false)
	alignment = skin.get("thumb_align", 0.0)
	gutters = Vector2(skin.get("fore_gutter", 0), skin.get("aft_gutter", 0))
	var offset = skin.get("thumb_offset", 0)
	overlap = Vector2(absf(offset[0]), absf(offset[1])) if offset is Array else Vector2.ONE * absf(offset)
	var first = skin.get("fore_bar")
	var last = skin.get("aft_bar")
	if first == null and last == null:
		first = get_theme_stylebox("background" if reversed_axis() else "fill", "ProgressBar")
		last = get_theme_stylebox("fill" if reversed_axis() else "background", "ProgressBar")
	set_box(fore, first)
	set_box(aft, last)
	set_box(thumb, skin.get("thumb"))
	set_box(shadow, skin.get("thumb_shadow"))
	arrange()

static func set_box(panel: Panel, box: StyleBox) -> void:
	panel.visible = box != null and not box is StyleBoxEmpty
	if panel.visible and panel.get_theme_stylebox("panel") != box: panel.add_theme_stylebox_override("panel", box)

func artwork_size(panel: Panel) -> Vector2:
	if not panel.visible: return Vector2.ZERO
	var box := panel.get_theme_stylebox("panel")
	if box is StyleBoxFlat or box is StyleBoxTexture:
		var extent := size
		var active := maxf(0.0, size[int(vertical)] - gutters.x - gutters.y)
		extent[int(vertical)] = floorf(active * page / (max_value - min_value)) if page > 0 and max_value > min_value else floorf(active / 11.0)
		return extent
	var texture = box.get("texture")
	var extent: Vector2 = texture.get_size() if texture is Texture2D else box.get_minimum_size()
	return Vector2(extent.y, extent.x) if box.get_meta("rendot_quarter_turns", 0) % 2 else extent

static func place_panel(panel: Panel, origin: Vector2, extent: Vector2) -> void:
	var turns: int = panel.get_theme_stylebox("panel").get_meta("rendot_quarter_turns", 0) if panel.visible else 0
	panel.rotation = turns * PI * 0.5
	if turns in [1, 2]: origin.x += extent.x
	if turns in [2, 3]: origin.y += extent.y
	panel.position = origin
	panel.size = Vector2(extent.y, extent.x) if turns % 2 else extent

func reversed_axis() -> bool:
	return vertical != inverted

func arrange() -> void:
	if not is_instance_valid(thumb): return
	var axis := int(vertical)
	var dim := size[axis]
	var grip := artwork_size(thumb)
	handle = grip[axis] - overlap.x - overlap.y
	travel = maxf(0, dim - gutters.x - gutters.y - handle)
	# Godot's ratio includes the page. Ren'Py's range excludes it.
	var limit := max_value - min_value - page
	var fraction := (value - min_value) / limit if limit > 0 else 0.0
	var cut := gutters.x + floorf(travel * (1.0 - fraction if reversed_axis() else fraction))
	var thumb_origin := Vector2.ZERO
	thumb_origin[axis] = cut - overlap.x
	place_panel(thumb, thumb_origin, grip)
	place_panel(shadow, thumb_origin, artwork_size(shadow))
	for first in [true, false]:
		var clip := start_clip if first else end_clip
		var panel := fore if first else aft
		var origin := Vector2.ZERO
		var extent := size
		if not first: origin[axis] = cut + handle
		extent[axis] = maxf(0, cut if first else dim - origin[axis])
		if thumb.visible: origin[1 - axis] = (grip[1 - axis] - extent[1 - axis]) * alignment
		clip.position = origin
		clip.size = extent
		clip.visible = extent[axis] > 0
		var shift := Vector2.ZERO
		if not resizing: shift[axis] = -origin[axis]
		place_panel(panel, shift, extent if resizing else size)

func seek(point: Vector2) -> void:
	var amount := clampf((point[int(vertical)] - gutters.x - handle * 0.5) / travel, 0, 1) if travel > 0 else 0.0
	value = min_value + (1.0 - amount if reversed_axis() else amount) * (max_value - min_value - page)

func _gui_input(event: InputEvent) -> void:
	if not adjustable or not editable or Engine.is_editor_hint(): return
	if event is InputEventMouseButton or event is InputEventScreenTouch:
		if event is InputEventMouseButton and event.button_index != MOUSE_BUTTON_LEFT: return
		var id: int = 0 if event is InputEventMouseButton else event.index + 1
		if event.pressed:
			if pointer >= 0: return
			pointer = id
			drag_origin = value
			drag_started.emit()
			grab_focus()
			update_state()
		if pointer != id: return
		seek(event.position)
		if not event.pressed:
			pointer = -1
			update_state()
			drag_ended.emit(value != drag_origin)
	elif event is InputEventMouseMotion and pointer == 0 or event is InputEventScreenDrag and pointer == event.index + 1:
		seek(event.position)
	elif has_focus() and (event.is_action_pressed("ui_up" if vertical else "ui_left", true) or event.is_action_pressed("ui_down" if vertical else "ui_right", true)):
		var positive := event.is_action_pressed("ui_down" if vertical else "ui_right", true)
		var binding := get_node_or_null("ValueBinding")
		var increment: float = binding.key_step if binding != null else step
		value += increment * (1.0 if positive != reversed_axis() else -1.0)
	else: return
	accept_event()
