@tool
extends RefCounted
const Layout = preload("res://addons/rendot/presentation/native_ui/layout.gd")
const Appearance = preload("res://addons/rendot/presentation/native_ui/appearance.gd")
const Visual = preload("res://addons/rendot/presentation/native_ui/visual.gd")

static func normalized(properties: Dictionary) -> Dictionary:
	# Resolve paired geometry within each precedence layer, before merging it
	# with an inherited style. Absent conditional geometry does not override it.
	var pairs := {"pos": ["xpos", "ypos"], "anchor": ["xanchor", "yanchor"], "offset": ["xoffset", "yoffset"], "xysize": ["xsize", "ysize"]}
	var result := {}
	var appearance := Appearance.normalized(properties)
	for key in appearance:
		var value = appearance[key]
		if value == null and key in Layout.GEOMETRY: continue
		if key in ["xalign", "yalign"]:
			var axis: String = key.left(1)
			result[axis + "pos"] = float(value)
			result[axis + "anchor"] = float(value)
		elif key == "align" and value is Array and value.size() == 2:
			for axis in 2:
				result[("x" if axis == 0 else "y") + "pos"] = float(value[axis])
				result[("x" if axis == 0 else "y") + "anchor"] = float(value[axis])
		elif pairs.has(key) and value is Array and value.size() == 2:
			for axis in 2: result[pairs[key][axis]] = value[axis]
		else: result[key] = value
	return result

static func apply(control: Control, properties: Dictionary, host) -> void:
	var background := control.get_node_or_null("WidgetBackground")
	if background != null: background.visible = properties.has("background")
	if control.has_meta("rendot_widget_style") and control.get_meta("rendot_widget_style") == properties: return
	if control is RichTextLabel:
		var issue := preload("res://addons/rendot/presentation/text_reveal.gd").problem(properties)
		if not issue.is_empty(): host.binding_failure(issue); return
		if not control.has_meta("rendot_authored_instant"): control.set_meta("rendot_authored_instant", control.get_meta("rendot_instant", false))
		control.set_meta("rendot_instant", properties.slow_cps is bool and not properties.slow_cps if properties.has("slow_cps") else control.get_meta("rendot_authored_instant"))
	control.set_meta("rendot_widget_style", properties.duplicate(true))
	var layout := control.get_node_or_null("Layout")
	if layout == null: layout = Layout.new(); layout.name = "Layout"; control.add_child(layout)
	layout.overrides = properties.duplicate()
	layout.invalidate()
	if control.get_parent().has_method("set_character_geometry"):
		control.get_parent().set_character_geometry(properties)
	var appearance := {}
	for key in properties:
		if key in Appearance.KEYS or key in Appearance.TEXT_LAYOUT_KEYS or control is RichTextLabel and key in Appearance.Paragraph.KEYS: appearance[key] = properties[key]
	Appearance.apply(control, appearance, host)
	if control is RichTextLabel or control.has_method("insets"):
		var box_name := "normal" if control is RichTextLabel else "panel"
		var box: StyleBox = control.get_meta("rendot_base_box", control.get_theme_stylebox(box_name))
		control.set_meta("rendot_base_box", box)
		box = box.duplicate()
		var has_padding := properties.keys().any(func(key): return key in ["padding", "xpadding", "ypadding", "left_padding", "right_padding", "top_padding", "bottom_padding"])
		if has_padding:
			var padding: Dictionary = {}
			for side in ["left", "top", "right", "bottom"]: padding[side + "_margin"] = properties.get(side + "_padding", properties.get("xpadding" if side in ["left", "right"] else "ypadding", null))
			padding["margin"] = properties.get("padding", [box.get_margin(SIDE_LEFT), box.get_margin(SIDE_TOP), box.get_margin(SIDE_RIGHT), box.get_margin(SIDE_BOTTOM)])
			for key in padding.keys():
				if padding[key] == null: padding.erase(key)
			var inset := Layout.margins(padding)
			for side in 4: box.set_content_margin(side, inset[side])
		control.add_theme_stylebox_override(box_name, box)
	if properties.has("background"):
		if background == null:
			background = Visual.new(); background.name = "WidgetBackground"; background.background = true
			background.set_meta("rendot_background", true); control.add_child(background); control.move_child(background, 0)
		background.update_value(properties.background, host)
		background.size = control.size
	if background != null:
		# Leave the controller's conditional visibility intact while a speaker supplies artwork.
		for child in control.get_children():
			if child == background or not child is Control or not child.get_meta("rendot_background", false): continue
			if background.visible and not child.has_meta("rendot_authored_alpha"):
				child.set_meta("rendot_authored_alpha", child.modulate.a)
				child.modulate.a = 0
			elif not background.visible and child.has_meta("rendot_authored_alpha"):
				child.modulate.a = child.get_meta("rendot_authored_alpha")
				child.remove_meta("rendot_authored_alpha")
	control.update_minimum_size()
	if control is Container: control.queue_sort()
