@tool
extends ScrollContainer
## An editable native scroll view with retained content and input state.
const GRID_FIELDS := ["cols", "rows", "spacing", "xspacing", "yspacing", "transpose"]
@export var separate_bars := false
@export var options: Dictionary = {}
@export var vertical_bar_type := ""
@export var horizontal_bar_type := ""
@export var reserved_bar_size := Vector2.ZERO
var initialized := false
var dragging := false
var last_pointer := Vector2.ZERO
var _applied: Dictionary = {}
var _options_initialized := false
var _skins: Dictionary = {}
var edge_velocity := Vector2.ZERO
var edge_remainder := Vector2.ZERO

static func option_error(key: String, value) -> String:
	match key:
		"child_size":
			if not value is Array or value.size() != 2 or value.any(func(n): return n != null and (not n is int or n < 0)):
				return "child_size requires two nonnegative pixel dimensions or None."
		"edgescroll":
			if value != null and (not value is Array or value.size() != 2 or value.any(func(n): return not (n is int or n is float) or not is_finite(float(n))) or value[0] < 0):
				return "edgescroll requires (nonnegative edge width, speed). Custom Python curves require a native adapter."
		"side_spacing", "spacing", "xspacing", "yspacing":
			if value != null and (not value is int or value < 0): return key + " requires a nonnegative integer pixel distance."
		"cols", "rows":
			if value != null and (not value is int or value < (1 if key == "cols" else 0)): return key + " requires an integer grid dimension."
		"transpose", "allow_underfull":
			if value != null and not value is bool: return key + " requires a Boolean or None."
	return ""

func visible_bar(vertical: bool) -> ScrollBar:
	if separate_bars: return get_node_or_null("../Vertical" if vertical else "../Horizontal") as ScrollBar
	return get_v_scroll_bar() if vertical else get_h_scroll_bar()

func update_scrollbar(axis: int, properties: Dictionary, reserve: bool, host) -> void:
	if host.player == null or _skins.get(axis) == properties: return
	var vertical := axis == 0
	var bar := visible_bar(vertical)
	var pixels = properties.get("xsize" if vertical else "ysize")
	if pixels != null and (not pixels is int or pixels <= 0):
		host.binding_failure("Scrollbar thickness requires a positive integer size."); return
	if properties.get("unscrollable") not in [null, "hide"]:
		host.binding_failure("Native scrollbar unscrollable supports None or hide; insensitive skins require adaptation."); return
	var boxes := {}
	for pair in [["scroll", "base_bar", "normal"], ["scroll_focus", "base_bar", "hover"], ["grabber", "thumb", "normal"], ["grabber_highlight", "thumb", "hover"], ["grabber_pressed", "thumb", "hover"]]:
		if not properties.has(pair[1]): continue
		var box: StyleBox = preload("res://addons/rendot/presentation/native_ui/box_style.gd").make_box(properties[pair[1]], pair[2], host)
		if box == null: return
		if pixels != null:
			box.set_content_margin(SIDE_LEFT if vertical else SIDE_TOP, float(pixels) * 0.5)
			box.set_content_margin(SIDE_RIGHT if vertical else SIDE_BOTTOM, float(pixels) * 0.5)
		boxes[pair[0]] = box
	for key in boxes: bar.add_theme_stylebox_override(key, boxes[key])
	if pixels != null: bar.custom_minimum_size[axis] = pixels
	if reserve and not separate_bars: reserved_bar_size[axis] = pixels if pixels != null else bar.get_combined_minimum_size()[axis]
	if properties.has("base_bar"):
		var empty := GradientTexture2D.new()
		empty.width = 1; empty.height = 1
		empty.gradient = Gradient.new()
		empty.gradient.colors = PackedColorArray([Color.TRANSPARENT, Color.TRANSPARENT])
		for icon in ["increment", "increment_highlight", "increment_pressed", "decrement", "decrement_highlight", "decrement_pressed"]: bar.add_theme_icon_override(icon, empty)
	_skins[axis] = properties.duplicate(true)
	if properties.has("unscrollable"):
		options[("vscrollbar" if vertical else "scrollbar") + "_unscrollable"] = properties.unscrollable
	sync_scrollbars()
	update_minimum_size()
	var parent := get_parent() as Container
	if parent != null: parent.queue_sort()

func _ready() -> void:
	set_process(false)
	mouse_exited.connect(stop_edges)
	for vertical in [false, true]:
		var bar := visible_bar(vertical)
		if bar == null: continue
		var variation := vertical_bar_type if vertical else horizontal_bar_type
		if not variation.is_empty(): bar.theme_type_variation = variation
		var internal := get_v_scroll_bar() if vertical else get_h_scroll_bar()
		if separate_bars: internal.share(bar)
		bar.set_meta("rendot_scroll_focus", bar.focus_mode)
		internal.changed.connect(sync_scrollbars)
	gui_input.connect(route_input)
	apply_options()
	resized.connect(update_content)
	update_content()
	call_deferred("initial_scroll")

func source_extent(value: float, axis: int) -> float:
	return value + reserved_bar_size[axis]

static func configure_cells(content, settings: Dictionary) -> String:
	var cols = settings.get("cols")
	var rows = settings.get("rows")
	if cols == null and not rows: return "Viewport grid requires positive cols or rows."
	var gap = settings.get("spacing", 0)
	if gap == null: gap = 0
	content.columns = cols if cols != null else 1
	content.rows = rows if rows != null else 0
	content.set_meta("rendot_auto_columns", cols == null)
	content.transpose = settings.transpose if settings.get("transpose") != null else cols == null
	content.spacing = Vector2(settings.xspacing if settings.get("xspacing") != null else gap, settings.yspacing if settings.get("yspacing") != null else gap)
	return ""

func update_options(values: Dictionary, host = null) -> void:
	for key in values:
		var issue := option_error(key, values[key])
		if not issue.is_empty():
			if host != null: host.binding_failure(issue)
			else: push_error(issue)
			return
	if values.keys().any(func(key): return key in GRID_FIELDS):
		var issue := configure_cells(get_node("Content"), options.merged(values, true))
		if not issue.is_empty():
			if host != null: host.binding_failure(issue)
			else: push_error(issue)
			return
	options.merge(values, true)
	if is_inside_tree(): apply_options()

func validate_cells(host) -> void:
	var content = get_node("Content")
	var count: int = content.controls().size()
	var shape := preload("res://addons/rendot/presentation/native_ui/layout_engine.gd").grid_shape(content, count)
	if count > shape.x * shape.y: host.binding_failure("Viewport grid has more cells than rows × columns.")
	elif count > 0 and options.get("allow_underfull") == false and count < shape.x * shape.y:
		host.binding_failure("Viewport grid with allow_underfull False requires every cell.")

func apply_options() -> void:
	if _options_initialized and _applied == options: return
	_options_initialized = true
	_applied = options.duplicate(true)
	if separate_bars:
		var side := get_parent()
		side.spacing = Vector2.ONE * options.side_spacing if options.get("side_spacing") != null else Vector2.ZERO
		side.update_minimum_size()
		side.queue_sort()
	stop_edges()
	var bars = null if separate_bars else options.get("scrollbars")
	horizontal_scroll_mode = SCROLL_MODE_SHOW_ALWAYS if bars in ["both", "horizontal"] else SCROLL_MODE_SHOW_NEVER
	vertical_scroll_mode = SCROLL_MODE_SHOW_ALWAYS if bars in ["both", "vertical"] else SCROLL_MODE_SHOW_NEVER
	focus_mode = FOCUS_ALL if options.get("arrowkeys", false) or options.get("pagekeys", false) else FOCUS_NONE
	update_content()
	sync_scrollbars()

func sync_scrollbars() -> void:
	for pair in [[visible_bar(false), "scrollbar"], [visible_bar(true), "vscrollbar"]]:
		var bar: ScrollBar = pair[0]
		if bar == null: continue
		var scrollable := bar.max_value - bar.page > bar.min_value
		# A hidden source bar retains its allocation in the enclosing side.
		bar.modulate.a = 0.0 if not scrollable and options.get(pair[1] + "_unscrollable") == "hide" else 1.0
		bar.mouse_filter = Control.MOUSE_FILTER_STOP if scrollable else Control.MOUSE_FILTER_IGNORE
		bar.focus_mode = bar.get_meta("rendot_scroll_focus", Control.FOCUS_NONE) if scrollable else Control.FOCUS_NONE

func update_content() -> void:
	var content := get_node_or_null("Content") as Control
	if content == null: return
	# The content is a native layout root; ScrollContainer owns its offset.
	var grid: bool = content.arrangement == content.Mode.GRID
	content.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN if grid else Control.SIZE_EXPAND_FILL
	content.size_flags_vertical = Control.SIZE_SHRINK_BEGIN if grid else Control.SIZE_EXPAND_FILL
	content.update_minimum_size()
	content.queue_sort()

func offered_size(fallback: Vector2) -> Vector2:
	var dims = options.get("child_size")
	if dims != null:
		for axis in 2:
			if dims[axis]: fallback[axis] = dims[axis]
	return fallback

func initial_scroll() -> void:
	if initialized or not is_inside_tree(): return
	get_tree().process_frame.connect(apply_initial_scroll, CONNECT_ONE_SHOT)

func apply_initial_scroll() -> void:
	if initialized or not is_inside_tree(): return
	initialized = true
	for axis in 2:
		var binding := get_node_or_null("AdjustmentX" if axis == 0 else "AdjustmentY")
		if binding != null: binding.sync_geometry()
		var key := "xinitial" if axis == 0 else "yinitial"
		if binding != null and not options.has(key): continue
		var pair := [get_h_scroll_bar() if axis == 0 else get_v_scroll_bar(), options.get(key, 0)]
		var maximum: float = maxf(0, pair[0].max_value - pair[0].page)
		pair[0].value = float(pair[1]) * maximum if pair[1] is float else float(pair[1])

func stop_edges() -> void:
	edge_velocity = Vector2.ZERO
	edge_remainder = Vector2.ZERO
	set_process(false)

func track_edges(point: Vector2) -> void:
	var edge = options.get("edgescroll")
	if edge == null or edge[0] <= 0 or dragging or Engine.is_editor_hint(): return
	var page := Vector2(get_h_scroll_bar().page, get_v_scroll_bar().page)
	if not Rect2(Vector2.ZERO, page).has_point(point): stop_edges(); return
	# Subtract the two ramps even when the edge bands overlap.
	var span := float(edge[0])
	edge_velocity = ((Vector2.ONE - (page - point) / span).max(Vector2.ZERO) - (Vector2.ONE - point / span).max(Vector2.ZERO)) * float(edge[1])
	set_process(not edge_velocity.is_zero_approx())

func _process(delta: float) -> void:
	var moving := false
	for axis in 2:
		var bar := get_h_scroll_bar() if axis == 0 else get_v_scroll_bar()
		var speed := edge_velocity[axis]
		if speed < 0 and bar.value > bar.min_value or speed > 0 and bar.value < bar.max_value - bar.page:
			# A shared adjustment stores integer pixels. Accumulate subpixel motion
			# before updating the Range so a small per-frame delta is not lost.
			var unit := maxf(1.0, bar.step)
			edge_remainder[axis] += speed * delta
			var distance := int(edge_remainder[axis] / unit) * unit
			if distance != 0:
				edge_remainder[axis] -= distance
				bar.value += distance
			moving = true
		else: edge_remainder[axis] = 0
	if not moving: stop_edges()

func route_input(event: InputEvent) -> void:
	if event is InputEventMouseButton or event is InputEventMouseMotion:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed and options.get("draggable", false): stop_edges()
		else: track_edges(event.position)
	if event is InputEventMouseButton:
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT] and not options.get("mousewheel", false): accept_event()
		elif event.button_index == MOUSE_BUTTON_LEFT and options.get("draggable", false):
			dragging = event.pressed
			last_pointer = event.position
			accept_event()
	elif event is InputEventMouseMotion and dragging:
		scroll_horizontal += roundi(last_pointer.x - event.position.x)
		scroll_vertical += roundi(last_pointer.y - event.position.y)
		last_pointer = event.position
		accept_event()
	elif event is InputEventScreenTouch and options.get("draggable", false):
		dragging = event.pressed
		accept_event()
	elif event is InputEventScreenDrag and dragging:
		scroll_horizontal -= roundi(event.relative.x)
		scroll_vertical -= roundi(event.relative.y)
		accept_event()
	elif event is InputEventKey and event.pressed:
		if options.get("pagekeys", false) and event.keycode in [KEY_HOME, KEY_END, KEY_PAGEUP, KEY_PAGEDOWN]:
			if event.keycode == KEY_HOME: scroll_vertical = 0
			elif event.keycode == KEY_END: scroll_vertical = roundi(get_v_scroll_bar().max_value)
			else: scroll_vertical += roundi(size.y) * (-1 if event.keycode == KEY_PAGEUP else 1)
			accept_event()
		elif options.get("arrowkeys", false) and event.keycode in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN]:
			var direction: Vector2 = {KEY_LEFT: Vector2.LEFT, KEY_RIGHT: Vector2.RIGHT, KEY_UP: Vector2.UP, KEY_DOWN: Vector2.DOWN}[event.keycode]
			scroll_horizontal += roundi(direction.x * 40)
			scroll_vertical += roundi(direction.y * 40)
			accept_event()

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT or what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree():
		dragging = false
		stop_edges()
