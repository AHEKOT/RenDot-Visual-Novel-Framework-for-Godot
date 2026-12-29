@tool
extends Node
## Editable resolved geometry. Generated controllers update only computed values.
@export var properties: Dictionary = {}:
	set(value):
		properties = value
		if is_inside_tree(): invalidate()
## Size relative to the complete game canvas. Negative values use ordinary layout.
@export_range(-1, 10000, 1, "or_greater", "suffix:px") var canvas_width_inset := -1.0:
	set(value):
		canvas_width_inset = value
		if is_inside_tree(): invalidate()
@export_range(-1, 10000, 1, "or_greater", "suffix:px") var canvas_height_inset := -1.0:
	set(value):
		canvas_height_inset = value
		if is_inside_tree(): invalidate()
const Geometry = preload("res://addons/rendot/presentation/stage_placement.gd")
const GEOMETRY := ["xsize", "ysize", "xysize", "width", "height", "min_width", "xminimum", "yminimum", "xmaximum", "ymaximum", "xpos", "ypos", "pos", "xanchor", "yanchor", "anchor", "xalign", "yalign", "align", "xcenter", "ycenter", "xycenter", "xoffset", "yoffset", "offset", "xfill", "yfill", "alpha", "zoom", "xzoom", "yzoom", "rotate"]
const MARGINS := ["margin", "xmargin", "ymargin", "left_margin", "top_margin", "right_margin", "bottom_margin"]
var group_minimum := 0.0
var group_registered := false
static var measuring_groups := false
var overrides: Dictionary = {}
var motion: Dictionary = {}
const POSITIONS := ["xpos", "ypos", "xanchor", "yanchor"]
const POSITION_ALIASES := ["pos", "anchor", "align", "xalign", "yalign", "xcenter", "ycenter", "xycenter"]

static func margins(props: Dictionary) -> Vector4:
	var all = props.get("margin", [0, 0, 0, 0])
	var values: Array = [all, all, all, all] if not all is Array else [all[0], all[1], all[0], all[1]] if all.size() == 2 else all
	return Vector4(float(props.get("left_margin", props.get("xmargin", values[0]))), float(props.get("top_margin", props.get("ymargin", values[1]))), float(props.get("right_margin", props.get("xmargin", values[2]))), float(props.get("bottom_margin", props.get("ymargin", values[3]))))

static func margin_size(control: Control) -> Vector2:
	var space := margins(values(control))
	return Vector2(space.x + space.z, space.y + space.w)

func _ready() -> void:
	invalidate()

func _enter_tree() -> void:
	call_deferred("invalidate")

func _exit_tree() -> void:
	group_registered = false
	group_minimum = 0.0

func update_values(values: Dictionary) -> void:
	var changed := false
	for key in values:
		if values[key] == null:
			if properties.erase(key): changed = true
			continue
		if not properties.has(key) or properties[key] != values[key]: properties[key] = values[key]; changed = true
	if changed and is_inside_tree(): invalidate()

func invalidate() -> void:
	if not is_inside_tree(): return
	var control := get_parent() as Control
	if control == null: return
	if not group_registered and properties.get("size_group") is String and not properties.size_group.is_empty():
		group_registered = true
		preload("res://addons/rendot/presentation/native_ui/size_groups.gd").attach(self)
	control.update_minimum_size()
	if control is Container: control.queue_sort()
	var parent := control.get_parent()
	if parent is Container: parent.queue_sort(); parent.update_minimum_size()

static func base_values(control: Control) -> Dictionary:
	var layout := control.get_node_or_null("Layout")
	var result := {}
	if layout != null and layout.get_script() == load("res://addons/rendot/presentation/native_ui/layout.gd"):
		result = layout.properties.duplicate()
		if layout.canvas_width_inset >= 0 or layout.canvas_height_inset >= 0:
			var canvas := control.get_viewport_rect().size if control.is_inside_tree() else Vector2.ZERO
			var ancestor := control.get_parent()
			while ancestor is Control:
				if ancestor.has_method("refresh_shared") and ancestor.size != Vector2.ZERO: canvas = ancestor.size
				ancestor = ancestor.get_parent()
			if layout.canvas_width_inset >= 0: result.xsize = maxi(0, roundi(canvas.x - layout.canvas_width_inset))
			if layout.canvas_height_inset >= 0: result.ysize = maxi(0, roundi(canvas.y - layout.canvas_height_inset))
		result.merge(layout.overrides, true)
	for key in result.keys():
		if result[key] == null: result.erase(key)
	if control.has_method("native_placement"):
		var inherited: Dictionary = control.native_placement()
		if not inherited.is_empty():
			var own := placement_channels(result, false)
			for alias in POSITION_ALIASES: result.erase(alias)
			inherited.merge(own, true)
			for name in ["xoffset", "yoffset"]:
				if inherited.has(name) and result.has(name): inherited[name] += result[name]
			result.merge(inherited, true)
	return result

static func placement_channels(props: Dictionary, include_defaults := true) -> Dictionary:
	var result := {}
	for axis in 2:
		var pos := "xpos" if axis == 0 else "ypos"
		var anchor := "xanchor" if axis == 0 else "yanchor"
		result[pos] = props.get(pos, props.get("pos", [0, 0])[axis])
		result[anchor] = props.get(anchor, props.get("anchor", [0, 0])[axis])
		var align = props.get("xalign" if axis == 0 else "yalign", props.get("align", [null, null])[axis])
		if align != null: result[pos] = float(align); result[anchor] = float(align)
		var center = props.get("xcenter" if axis == 0 else "ycenter", props.get("xycenter", [null, null])[axis])
		if center != null: result[pos] = center; result[anchor] = 0.5
		if not include_defaults:
			if not props.has(pos) and not props.has("pos") and align == null and center == null: result.erase(pos)
			if not props.has(anchor) and not props.has("anchor") and align == null and center == null: result.erase(anchor)
	return result

static func values(control: Control) -> Dictionary:
	var base := base_values(control)
	var layout := control.get_node_or_null("Layout")
	if layout == null or layout.get_script() != load("res://addons/rendot/presentation/native_ui/layout.gd"): return base
	var result := base.duplicate()
	if layout.motion.keys().any(func(name): return name in POSITIONS):
		result.merge(placement_channels(base), true)
		for alias in POSITION_ALIASES: result.erase(alias)
	result.merge(layout.motion, true)
	# An attached animation wraps the displayable's own transform.
	for property in ["alpha", "zoom", "xzoom", "yzoom"]:
		if base.has(property) and layout.motion.has(property): result[property] = float(base[property]) * float(layout.motion[property])
	for property in ["xoffset", "yoffset", "rotate"]:
		if base.has(property) and layout.motion.has(property): result[property] = float(base[property]) + float(layout.motion[property])
	for key in result.keys():
		if result[key] == null: result.erase(key)
	return result

static func coordinate(value, extent: float) -> float:
	if value is Dictionary: return float(value.get("absolute", 0)) + float(value.get("relative", 0)) * extent
	return float(value) * extent if value is float else float(value)

static func placement(props: Dictionary, axis: int, available: float, extent: float) -> Vector2:
	var pos = props.get("xpos" if axis == 0 else "ypos", props.get("pos", [0, 0])[axis])
	var anchor = props.get("xanchor" if axis == 0 else "yanchor", props.get("anchor", [0, 0])[axis])
	var result := Vector2(coordinate(pos, available), coordinate(anchor, extent))
	var align = props.get("xalign" if axis == 0 else "yalign", props.get("align", [null, null])[axis])
	if align != null: result = Vector2(float(align) * available, float(align) * extent)
	var center = props.get("xcenter" if axis == 0 else "ycenter", props.get("xycenter", [null, null])[axis])
	if center != null: result = Vector2(coordinate(center, available), extent / 2)
	return result

static func dimension(props: Dictionary, axis: int):
	var key := "xsize" if axis == 0 else "ysize"
	if props.has(key): return props[key]
	if props.has("xysize") and props.xysize is Array and props.xysize.size() == 2: return props.xysize[axis]
	return props.get("width" if axis == 0 else "height")

static func content_bound(control: Control, props: Dictionary, axis: int) -> bool:
	if control is RichTextLabel and axis == 0 and not control.get_meta("rendot_label", false): return true
	# Source grids retain their largest child's cell size unless fill is explicit.
	return control.has_method("controls") and control.arrangement == 4 and not props.get("xfill" if axis == 0 else "yfill", false)

static func natural(control: Control) -> Vector2:
	var extent := unscaled_natural(control)
	var margin := margin_size(control)
	return visual_size(extent - margin, values(control)) + margin

static func visual_size(size: Vector2, props: Dictionary) -> Vector2:
	# Older native controls rotate in place without reserving additional space.
	if props.has("rotate_pad"): return Geometry.transformed_size(size, props)
	return size * zoom(props).abs()

static func zoom(props: Dictionary) -> Vector2:
	return Vector2(float(props.get("zoom", 1)) * float(props.get("xzoom", 1)), float(props.get("zoom", 1)) * float(props.get("yzoom", 1)))

static func unscaled_natural(control: Control, grouped := true) -> Vector2:
	var previous_measurement := measuring_groups
	if not grouped: measuring_groups = true
	var extent := control.get_combined_minimum_size()
	if measuring_groups and control.has_method("controls"):
		extent = control._get_minimum_size().max(control.custom_minimum_size)
	elif measuring_groups and control is Button and control.has_method("arrange"):
		var children := Vector2.ZERO
		for child in control.get_children():
			if child is Control and child.visible: children = children.max(natural(child))
		extent = control.get_minimum_size().max(children + control.get_theme_stylebox("normal").get_minimum_size())
	if control is TextureRect and control.texture != null: extent = extent.max(control.texture.get_size())
	if control.has_meta("rendot_paragraph_flow"):
		extent = control.get_meta("rendot_paragraph_flow").natural_size().max(control.custom_minimum_size)
	elif control is RichTextLabel:
		var font := control.get_theme_font("normal_font")
		var font_size := control.get_theme_font_size("normal_font_size")
		extent = extent.max(font.get_multiline_string_size(control.get_parsed_text(), HORIZONTAL_ALIGNMENT_LEFT, -1, font_size) + control.get_theme_stylebox("normal").get_minimum_size())
		if control.get_parsed_text().is_empty(): extent.y = maxf(extent.y, font.get_height(font_size))
	var props := values(control)
	if control is RichTextLabel: extent.x = maxf(extent.x, float(props.get("min_width", 0)))
	if control is Button: extent.x = maxf(extent.x, float(props.get("text_min_width", 0)) + control.get_theme_stylebox("normal").get_minimum_size().x)
	for axis in 2:
		var size_value = dimension(props, axis)
		if size_value is int: extent[axis] = minf(extent[axis], size_value) if content_bound(control, props, axis) else size_value
		if size_value is int and control.has_method("source_extent"): extent[axis] = control.source_extent(extent[axis], axis)
		var minimum = props.get("xminimum" if axis == 0 else "yminimum")
		if minimum is int: extent[axis] = maxf(extent[axis], minimum)
		var maximum = props.get("xmaximum" if axis == 0 else "ymaximum")
		if maximum is int: extent[axis] = minf(extent[axis], maximum)
	extent = extent.max(Vector2.ZERO) + margin_size(control)
	if grouped: extent.x = maxf(extent.x, group_width(control))
	measuring_groups = previous_measurement
	return extent

static func group_width(control: Control) -> float:
	if measuring_groups: return 0.0
	var layout := control.get_node_or_null("Layout")
	return layout.group_minimum if layout != null and layout.get_script() == load("res://addons/rendot/presentation/native_ui/layout.gd") else 0.0

static func place(control: Control, rect: Rect2, apply_placement := true) -> void:
	if control.has_method("prepare_native_render"): control.prepare_native_render(rect.size)
	var props := values(control)
	if control.get("box_wrap") == true:
		var offered := (rect.size - margin_size(control)).max(Vector2.ZERO)
		if control.get_meta("rendot_wrap_available", Vector2(-1, -1)) != offered:
			control.set_meta("rendot_wrap_available", offered)
			control.update_minimum_size()
	var space := margins(props)
	var parent := control.get_parent()
	var intrinsic_button_child := parent is Button and dimension(values(parent), 0) == null
	if control.has_method("controls") and dimension(props, 0) == null and not intrinsic_button_child:
		var limit := maxf(0, rect.size.x - margin_size(control).x)
		if control.get_meta("rendot_layout_width", -1.0) != limit:
			control.set_meta("rendot_layout_width", limit)
			control.update_minimum_size()
	var extent := unscaled_natural(control) - margin_size(control)
	rect.position += Vector2(space.x, space.y)
	rect.size = (rect.size - margin_size(control)).max(Vector2.ZERO)
	for axis in 2:
		if props.get("xfill" if axis == 0 else "yfill", false): extent[axis] = rect.size[axis]
		elif control.has_method("fills_axis") and dimension(props, axis) == null and control.fills_axis(axis): extent[axis] = rect.size[axis]
		var size_value = dimension(props, axis)
		if size_value != null:
			var resolved := coordinate(size_value, rect.size[axis])
			if control.has_method("source_extent"): resolved = control.source_extent(resolved, axis)
			# Source flow boxes use fractional bounds while retaining their
			# content extent unless fill is requested. Windows use a fixed size.
			extent[axis] = minf(extent[axis], resolved) if content_bound(control, props, axis) or size_value is float and control.has_method("controls") and control.arrangement in [2, 3] else resolved
		var maximum = props.get("xmaximum" if axis == 0 else "ymaximum")
		if maximum != null: extent[axis] = minf(extent[axis], coordinate(maximum, rect.size[axis]))
		var minimum = props.get("xminimum" if axis == 0 else "yminimum")
		if minimum != null: extent[axis] = maxf(extent[axis], coordinate(minimum, rect.size[axis]))
	extent.x = maxf(extent.x, group_width(control) - margin_size(control).x)
	if control is Button and (control.has_meta("rendot_text_layout") or control.has_meta("rendot_wrapped_caption")):
		preload("res://addons/rendot/presentation/native_ui/text_breaks.gd").wrap_button(control, extent.x)
		if dimension(props, 1) == null:
			extent.y = maxf(extent.y, control.get_combined_minimum_size().y)
	if control.has_meta("rendot_paragraph_flow"):
		var flow = control.get_meta("rendot_paragraph_flow")
		var axis := int(flow.vertical)
		extent[axis] = minf(extent[axis], maxf(1, rect.size[axis]))
		var content: Vector2 = flow.measure(extent[axis])
		if dimension(props, 1 - axis) == null:
			extent[1 - axis] = maxf(content[1 - axis], coordinate(props.get("xminimum" if axis == 1 else "yminimum", 0), rect.size[1 - axis]))
	elif control is RichTextLabel:
		var remaining := rect.size.x
		if apply_placement:
			var horizontal := placement(props, 0, rect.size.x, extent.x)
			remaining -= maxf(0, horizontal.x - horizontal.y)
		extent.x = minf(extent.x, maxf(1, remaining))
		# A text minimum affects natural allocation, not the available line
		# width. An inherited minimum must not undo a narrower widget bound.
		control.autowrap_mode = TextServer.AUTOWRAP_OFF if control.get_meta("rendot_text_layout", "greedy") == "nobreak" else TextServer.AUTOWRAP_ARBITRARY if control.get_meta("rendot_break_anywhere", false) else TextServer.AUTOWRAP_WORD
		control.custom_minimum_size.x = 0
		control.size.x = maxf(1, extent.x)
		if dimension(props, 1) == null:
			var height := float(control.get_content_height())
			if control.get_parsed_text().is_empty(): height = control.get_theme_font("normal_font").get_height(control.get_theme_font_size("normal_font_size"))
			extent.y = maxf(height, coordinate(props.get("yminimum", 0), rect.size.y))
	control.size = extent.max(Vector2.ZERO)
	var scale_value := zoom(props)
	var drawn := visual_size(control.size, props)
	var position := Vector2.ZERO
	var anchor := Vector2.ZERO
	for axis in 2:
		var resolved := placement(props, axis, rect.size[axis], drawn[axis])
		position[axis] = resolved.x
		anchor[axis] = resolved.y
		position[axis] += float(props.get("xoffset" if axis == 0 else "yoffset", 0)) + float(props.get("offset", [0, 0])[axis])
	var origin := rect.position + (position - anchor if apply_placement else Vector2.ZERO) + (drawn - control.size) / 2
	control.position = control.resolve_drag_position(origin) if control.has_method("resolve_drag_position") else origin
	control.scale = scale_value
	control.pivot_offset = control.size / 2
	control.rotation_degrees = float(props.get("rotate", 0))
	control.modulate.a = float(props.get("alpha", 1))
