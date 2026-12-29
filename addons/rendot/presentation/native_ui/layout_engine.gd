@tool
extends RefCounted
## Shared layout calculations for native containers and generated screen roots.
const Layout = preload("res://addons/rendot/presentation/native_ui/layout.gd")
enum Mode { FIXED, OVERLAY, HORIZONTAL, VERTICAL, GRID, VIEWPORT, SIDE }

static func controls(control: Control) -> Array:
	var result := []
	for child in preload("res://addons/rendot/presentation/native_ui/child_order.gd").children(control):
		if not child is Control or not child.visible or child.is_set_as_top_level() or child.get_meta("rendot_background", false) or child.get_meta("rendot_decoration", false) or child.get_meta("rendot_repeat_anchor", false): continue
		if child.has_method("controls") and child.get("layout_transparent") == true: result.append_array(controls(child))
		else: result.append(child)
	if control.box_reverse and control.arrangement in [Mode.HORIZONTAL, Mode.VERTICAL]: result.reverse()
	return result

static func transparent_bounds(control: Control) -> void:
	for child in control.get_children():
		if child is Control and child.has_method("controls") and child.get("layout_transparent") == true:
			child.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			transparent_bounds(child)

static func fills_axis(control: Control, axis: int) -> bool:
	if control.fill_available: return true
	if control.arrangement == Mode.FIXED: return control.fit_content[axis] == 0
	for child in control.controls():
		# Text fills its allocated line; it does not make an enclosing
		# content-sized window request the entire screen width.
		if child is RichTextLabel: continue
		if child_fills_axis(child, axis): return true
	return false

static func child_fills_axis(child: Control, axis: int) -> bool:
	var props := Layout.values(child)
	if Layout.dimension(props, axis) != null: return false
	if props.has("xfill" if axis == 0 else "yfill"): return bool(props["xfill" if axis == 0 else "yfill"])
	return child.has_method("fills_axis") and child.fills_axis(axis)

static func separation(control: Control) -> Vector2:
	if control.has_meta("rendot_grid_spacing"): return control.get_meta("rendot_grid_spacing")
	if control.spacing.x >= 0 and control.spacing.y >= 0: return control.spacing
	if control.arrangement != Mode.GRID: return Vector2.ONE * control.get_theme_constant("separation")
	return Vector2(control.get_theme_constant("h_separation") if control.has_theme_constant("h_separation") else control.get_theme_constant("separation"), control.get_theme_constant("v_separation") if control.has_theme_constant("v_separation") else control.get_theme_constant("separation"))

static func first_gap(control: Control, axis: int) -> float:
	return control.get_meta("rendot_first_spacing", control.separation()[axis])

static func insets(control: Control) -> Vector4:
	if not control.draw_panel: return Vector4.ZERO
	var panel := control.get_theme_stylebox("panel")
	return Vector4(panel.get_margin(SIDE_LEFT), panel.get_margin(SIDE_TOP), panel.get_margin(SIDE_RIGHT), panel.get_margin(SIDE_BOTTOM))

static func grid_shape(control: Control, count: int) -> Vector2i:
	if control.get_meta("rendot_auto_columns", false):
		return Vector2i(maxi(1, ceili(float(count) / control.rows)), control.rows)
	return Vector2i(control.columns, control.rows if control.rows > 0 else maxi(1, ceili(float(count) / control.columns)))

static func _get_minimum_size(control: Control) -> Vector2:
	if control.layout_transparent: return Vector2.ZERO
	var children: Array = control.controls()
	var extent := Vector2.ZERO
	var cell := Vector2.ZERO
	var axis: int = 0 if control.arrangement == Mode.HORIZONTAL else 1
	for child in children:
		var natural := Layout.natural(child)
		if control.draw_panel and Layout.dimension(Layout.values(control), 0) != null and child is RichTextLabel and not (child.has_meta("rendot_paragraph_flow") and child.get_meta("rendot_paragraph_flow").vertical):
			# A bounded window can wrap paragraphs but still has to fit one
			# unbreakable word. Character names must not split by glyph.
			var font: Font = child.get_theme_font("normal_font")
			natural.x = font.get_multiline_string_size(child.get_parsed_text(), HORIZONTAL_ALIGNMENT_LEFT, 1, child.get_theme_font_size("normal_font_size"), -1, TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND).x + child.get_theme_stylebox("normal").get_minimum_size().x
		cell = cell.max(natural)
		if control.arrangement in [Mode.HORIZONTAL, Mode.VERTICAL]: extent[axis] += natural[axis]; extent[1 - axis] = maxf(extent[1 - axis], natural[1 - axis])
		else: extent = extent.max(natural)
	if control.arrangement in [Mode.HORIZONTAL, Mode.VERTICAL] and children.size() > 1:
		extent[axis] += first_gap(control, axis) + (children.size() - 2) * control.separation()[axis]
	var viewport := control.get_parent() as ScrollContainer
	var scroll_root := viewport != null and viewport.has_method("offered_size")
	if scroll_root and not children.is_empty() and (viewport.options.has("child_size") or control.arrangement == Mode.GRID):
		var offered: Vector2 = viewport.offered_size(viewport.size)
		var first: Control = children[0]
		var dimensions := Layout.values(first)
		var measured := Layout.natural(first)
		for index in 2:
			var bound = Layout.dimension(dimensions, index)
			if bound is float: measured[index] = Layout.coordinate(bound, offered[index])
			elif child_fills_axis(first, index): measured[index] = offered[index]
			elif first is RichTextLabel and index == 0: measured.x = minf(measured.x, offered.x)
		if control.arrangement == Mode.GRID: cell = measured
		elif children.size() == 1: extent = measured
	if control.arrangement == Mode.GRID:
		if scroll_root and children.is_empty(): return Vector2.ZERO
		var shape := Vector2(grid_shape(control, children.size()))
		extent = cell * shape + control.separation() * (shape - Vector2.ONE)
		if scroll_root:
			var grid_style := Layout.values(viewport.get_parent() if viewport.separate_bars else viewport)
			var available: Vector2 = viewport.offered_size(viewport.size)
			if grid_style.get("xfill", false): extent.x = available.x
			if grid_style.get("yfill", false): extent.y = available.y
	if control.arrangement == Mode.SIDE: extent = side_layout(control, children).size
	if wraps(control): extent = wrap_layout(control, children, wrap_limit(control)).size
	if control.arrangement == Mode.FIXED:
		for index in 2:
			if control.fit_content[index] == 0: extent[index] = 0
	var padding: Vector4 = control.insets()
	extent += Vector2(padding.x + padding.z, padding.y + padding.w)
	var props := Layout.values(control)
	var width_limit: float = control.get_meta("rendot_layout_width", -1.0)
	if viewport != null and viewport.get("options") is Dictionary and viewport.options.get("scrollbars") == "vertical" and not viewport.options.has("child_size"):
		width_limit = viewport.size.x - (viewport.get_v_scroll_bar().size.x if viewport.get_v_scroll_bar().visible else 0.0)
	if width_limit >= 0: extent.x = minf(extent.x, width_limit)
	for index in 2:
		var bound = Layout.dimension(props, index)
		if bound != null and not (control.draw_panel and index == 0):
			if bound is int: extent[index] = minf(extent[index], float(bound))
			elif control.arrangement not in [Mode.HORIZONTAL, Mode.VERTICAL]: extent[index] = 0
		var maximum = props.get("xmaximum" if index == 0 else "ymaximum")
		if maximum != null: extent[index] = minf(extent[index], float(maximum)) if maximum is int else 0
	return extent

static func notify_layout(control: Control, what: int) -> void:
	if what == Control.NOTIFICATION_DRAW and control.draw_panel: control.draw_style_box(control.get_theme_stylebox("panel"), Rect2(Vector2.ZERO, control.size))
	if what in [Control.NOTIFICATION_RESIZED, Control.NOTIFICATION_THEME_CHANGED]: control.queue_redraw()
	if what != Container.NOTIFICATION_SORT_CHILDREN: return
	if control.layout_transparent:
		# Ownership wrappers have no layout of their own. Changes inside them
		# still invalidate the ancestor that places the visible descendants.
		var parent := control.get_parent() as Container
		if parent != null: parent.update_minimum_size(); parent.queue_sort()
		return
	transparent_bounds(control)
	for child in control.get_children():
		if child is Control and not child is TextureRect and child.get_meta("rendot_background", false):
			child.position = Vector2.ZERO
			child.size = control.size
	var children: Array = control.controls()
	var padding: Vector4 = control.insets()
	var origin := Vector2(padding.x, padding.y)
	var extent: Vector2 = (control.size - origin - Vector2(padding.z, padding.w)).max(Vector2.ZERO)
	if control.arrangement == Mode.SIDE:
		var side := side_layout(control, children, extent)
		for index in side.rects.size():
			var rect: Rect2 = side.rects[index]; rect.position += origin
			Layout.place(children[index], rect)
		return
	if wraps(control):
		var wrapped := wrap_layout(control, children, extent[0 if control.arrangement == Mode.HORIZONTAL else 1])
		for index in children.size():
			var rect: Rect2 = wrapped.rects[index]
			rect.position += origin
			Layout.place(children[index], rect)
		return
	var axis: int = 0 if control.arrangement == Mode.HORIZONTAL else 1
	var offset := 0.0
	var extra := 0.0
	var expandable := 0
	if control.arrangement in [Mode.HORIZONTAL, Mode.VERTICAL]:
		for child in children:
			if child_fills_axis(child, axis): expandable += 1
		extra = maxf(0, control.size[axis] - control.get_minimum_size()[axis]) / maxf(1, expandable)
	var viewport := control.get_parent() as ScrollContainer
	if control.arrangement == Mode.VIEWPORT and viewport != null and viewport.has_method("offered_size"):
		extent = viewport.offered_size(extent)
	var shape := grid_shape(control, children.size())
	var cell: Vector2 = (extent - control.separation() * (Vector2(shape) - Vector2.ONE)) / Vector2(shape)
	if viewport != null and control.arrangement == Mode.GRID: cell = cell.floor()
	for index in children.size():
		var child: Control = children[index]
		var rect := Rect2(origin, extent)
		if control.arrangement in [Mode.HORIZONTAL, Mode.VERTICAL]:
			rect.position[axis] += offset
			rect.size[axis] = Layout.natural(child)[axis]
			if child_fills_axis(child, axis): rect.size[axis] += extra
		elif control.arrangement == Mode.GRID:
			var column: int = index / shape.y if control.transpose else index % shape.x
			var row: int = index % shape.y if control.transpose else index / shape.x
			rect = Rect2(origin + Vector2(column, row) * (cell + control.separation()), cell)
		# A viewport renders its content at the scroll origin, without
		# applying that child's outer placement/alignment a second time.
		if child.has_method("set_character_geometry"):
			child.position = rect.position
			child.size = rect.size
		else: Layout.place(child, rect, control.arrangement != Mode.VIEWPORT)
		if control.arrangement in [Mode.HORIZONTAL, Mode.VERTICAL]: offset += child.size[axis] * absf(child.scale[axis]) + Layout.margin_size(child)[axis] + (first_gap(control, axis) if index == 0 else control.separation()[axis])

static func wraps(control: Control) -> bool:
	return control.arrangement in [Mode.HORIZONTAL, Mode.VERTICAL] and control.get("box_wrap") == true

static func side_positions(value) -> Dictionary:
	var positions: PackedStringArray
	if value is String: positions = value.replace("\t", " ").replace("\r", " ").replace("\n", " ").split(" ", false)
	elif value is PackedStringArray: positions = value.duplicate()
	elif value is Array and value.all(func(item): return item is String): positions = PackedStringArray(value)
	else: return {"error": "Side positions require a string or a list of strings."}
	var seen := {}
	for position in positions:
		if position not in ["c", "t", "r", "b", "l", "tl", "tr", "br", "bl"]: return {"error": "Unknown Side position: " + position}
		if seen.has(position): return {"error": "Duplicate Side position: " + position}
		seen[position] = true
	return {"positions": positions}

static func side_layout(control: Control, children: Array, offered := Vector2(-1, -1)) -> Dictionary:
	var result := {"size": Vector2.ZERO, "rects": []}
	var positions = control.get("side_positions")
	if not positions is PackedStringArray or positions.size() != children.size() or side_positions(positions).has("error"): return result
	var widths := Vector3.ZERO; var heights := Vector3.ZERO
	var cells := {"c": Vector2i(1, 1), "t": Vector2i(1, 0), "r": Vector2i(2, 1), "b": Vector2i(1, 2), "l": Vector2i(0, 1), "tl": Vector2i(0, 0), "tr": Vector2i(2, 0), "br": Vector2i(2, 2), "bl": Vector2i(0, 2)}
	var occupied := [false, false, false, false]
	for index in positions.size():
		var cell: Vector2i = cells[positions[index]]; var extent := Layout.natural(children[index])
		widths[cell.x] = maxf(widths[cell.x], extent.x); heights[cell.y] = maxf(heights[cell.y], extent.y)
		if cell.x != 1: occupied[0 if cell.x == 0 else 1] = true
		if cell.y != 1: occupied[2 if cell.y == 0 else 3] = true
	var gap: Vector2 = control.separation()
	var spacing := Vector4(gap.x if occupied[0] else 0.0, gap.x if occupied[1] else 0.0, gap.y if occupied[2] else 0.0, gap.y if occupied[3] else 0.0)
	if offered.x >= 0: widths.y = maxf(0, offered.x - widths.x - widths.z - spacing.x - spacing.y)
	if offered.y >= 0: heights.y = maxf(0, offered.y - heights.x - heights.z - spacing.z - spacing.w)
	var x := [0.0, widths.x + spacing.x, widths.x + spacing.x + widths.y + spacing.y]
	var y := [0.0, heights.x + spacing.z, heights.x + spacing.z + heights.y + spacing.w]
	result.size = Vector2(widths.x + widths.y + widths.z + spacing.x + spacing.y, heights.x + heights.y + heights.z + spacing.z + spacing.w)
	for position in positions:
		var cell: Vector2i = cells[position]
		result.rects.append(Rect2(Vector2(x[cell.x], y[cell.y]), Vector2(widths[cell.x], heights[cell.y])))
	return result

static func wrap_limit(control: Control) -> float:
	var axis := 0 if control.arrangement == Mode.HORIZONTAL else 1
	var offered: Vector2 = control.get_meta("rendot_wrap_available", Vector2(-1, -1))
	var limit: float = offered[axis]
	var props := Layout.values(control)
	var dimension = Layout.dimension(props, axis)
	if dimension is int: limit = float(dimension)
	elif dimension is float and limit >= 0: limit *= dimension
	var maximum = props.get("xmaximum" if axis == 0 else "ymaximum")
	if maximum is int: limit = float(maximum) if limit < 0 else minf(limit, maximum)
	elif maximum is float and offered[axis] >= 0: limit = minf(limit, offered[axis] * maximum)
	return INF if limit < 0 else maxf(0, limit)

static func wrap_layout(control: Control, children: Array, limit: float) -> Dictionary:
	var axis := 0 if control.arrangement == Mode.HORIZONTAL else 1
	var cross := 1 - axis
	var rects: Array[Rect2] = []
	var rows: Array = []
	var row := {"start": 0, "length": 0.0, "cross": 0.0}
	var gap: float = control.separation()[axis]
	for child in children:
		var natural := Layout.natural(child)
		var bound = Layout.dimension(Layout.values(child), axis)
		if bound is float and is_finite(limit): natural[axis] = maxf(0, limit * bound)
		if child_fills_axis(child, axis) and is_finite(limit): natural[axis] = limit
		var before := (first_gap(control, axis) if rects.size() == 1 else gap) if rects.size() > row.start else 0.0
		if row.length + before + natural[axis] > limit and rects.size() > row.start:
			rows.append(row)
			row = {"start": rects.size(), "length": 0.0, "cross": 0.0}
			before = 0.0
		var rect := Rect2(Vector2.ZERO, natural)
		rect.position[axis] = row.length + before
		rects.append(rect)
		row.length += before + natural[axis]
		row.cross = maxf(row.cross, natural[cross])
	if not children.is_empty(): rows.append(row)
	var extent := Vector2.ZERO
	var position := 0.0
	for index in rows.size():
		row = rows[index]
		var end: int = rows[index + 1].start if index + 1 < rows.size() else rects.size()
		for item in range(row.start, end):
			rects[item].position[cross] = position
			rects[item].size[cross] = row.cross
		extent[axis] = maxf(extent[axis], row.length)
		extent[cross] = maxf(extent[cross], position + row.cross)
		position += row.cross + control.box_wrap_spacing
	return {"size": extent, "rects": rects}
