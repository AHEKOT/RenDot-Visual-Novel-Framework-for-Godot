@tool
extends Node
## Captured/live bar artwork becomes native StyleBoxes and slider icons.
const Boxes = preload("res://addons/rendot/presentation/native_ui/box_style.gd")
@export var vertical := false
var previous: Dictionary = {}
var configured := false

func configure(values: Dictionary, host) -> void:
	if host.player == null or configured and previous == values: return
	var control := get_parent() as Range
	var background = values.get("base_bar", values.get("top_bar" if vertical else "right_bar"))
	var filled = values.get("bottom_bar" if vertical else "left_bar")
	var boxes := {}
	var icons := {}
	if control is ProgressBar:
		for pair in [["background", background], ["fill", filled]]:
			if pair[1] == null: continue
			var box := Boxes.make_box(pair[1], "normal", host)
			if box == null: return
			boxes[pair[0]] = box
	elif control is ScrollBar:
		boxes = scrollbar_boxes(values, vertical, Boxes.make_box.bind(host))
		if values.has("base_bar"):
			var transparent := GradientTexture2D.new()
			transparent.width = 1; transparent.height = 1
			transparent.gradient = Gradient.new()
			transparent.gradient.colors = PackedColorArray([Color.TRANSPARENT, Color.TRANSPARENT])
			for key in ["increment", "increment_highlight", "increment_pressed", "decrement", "decrement_highlight", "decrement_pressed"]: icons[key] = transparent
	else:
		for state in ["normal", "hover"]:
			var track = values.get("hover_base_bar", background) if state == "hover" else background
			if track != null:
				var box := Boxes.make_box(track, state, host)
				if box == null: return
				thickness(box, values)
				boxes["native_range_hover" if state == "hover" else "native_range_idle"] = box
			var area := Boxes.make_box(filled, state, host)
			if area == null: return
			thickness(area, values)
			boxes["grabber_area_highlight" if state == "hover" else "grabber_area"] = area
		for pair in [["grabber", "idle_thumb", "normal"], ["grabber_highlight", "hover_thumb", "hover"], ["grabber_disabled", "insensitive_thumb", "disabled"]]:
			var spec = values.get(pair[1], values.get("thumb"))
			if spec == null:
				if background == null: continue
				var empty := GradientTexture2D.new()
				empty.width = 1
				empty.height = 1
				empty.gradient = Gradient.new()
				empty.gradient.colors = PackedColorArray([Color.TRANSPARENT, Color.TRANSPARENT])
				icons[pair[0]] = empty
			else:
				var texture := Boxes.texture(spec, pair[2], host)
				if texture == null: return
				icons[pair[0]] = texture
	for key in boxes: control.add_theme_stylebox_override(key, boxes[key])
	for key in icons: control.add_theme_icon_override(key, icons[key])
	previous = values.duplicate(true)
	configured = true
	var binding := control.get_node_or_null("ValueBinding")
	if binding != null and binding.has_method("update_track"): binding.update_track()
	control.update_minimum_size()
	control.queue_redraw()

func thickness(box: StyleBox, values: Dictionary) -> void:
	var pixels := float(values.get("xsize" if vertical else "ysize", 0))
	if pixels <= 0 and box is StyleBoxTexture and box.texture != null: pixels = box.texture.get_width() if vertical else box.texture.get_height()
	if pixels > 0:
		box.set_content_margin(SIDE_LEFT if vertical else SIDE_TOP, pixels * 0.5)
		box.set_content_margin(SIDE_RIGHT if vertical else SIDE_BOTTOM, pixels * 0.5)

static func scrollbar_boxes(values: Dictionary, vertical_axis: bool, make_box: Callable) -> Dictionary:
	var boxes := {}
	var pixels := float(values.get("xsize" if vertical_axis else "ysize", 0))
	for pair in [["scroll", "base_bar", "normal"], ["scroll_focus", "hover_base_bar", "hover"], ["grabber", "idle_thumb", "normal"], ["grabber_highlight", "hover_thumb", "hover"], ["grabber_pressed", "hover_thumb", "hover"]]:
		var spec = values.get(pair[1], values.get("base_bar" if pair[0].begins_with("scroll") else "thumb"))
		if spec == null: continue
		var box: StyleBox = make_box.call(spec, pair[2])
		if box == null: continue
		if pixels > 0:
			box.set_content_margin(SIDE_LEFT if vertical_axis else SIDE_TOP, pixels * 0.5)
			box.set_content_margin(SIDE_RIGHT if vertical_axis else SIDE_BOTTOM, pixels * 0.5)
		boxes[pair[0]] = box
	return boxes
