@tool
extends RefCounted
## Converts bar artwork to editable native Range theme resources once at import.
const SKIN := ["base_bar", "left_bar", "right_bar", "top_bar", "bottom_bar", "thumb", "idle_thumb", "hover_thumb", "insensitive_thumb", "hover_base_bar"]

static func apply(control: Range, theme: Theme, properties: Dictionary, vertical: bool, writer) -> Array[String]:
	var handled: Array[String] = []
	var background = properties.get("base_bar", properties.get("top_bar" if vertical else "right_bar"))
	var filled = properties.get("bottom_bar" if vertical else "left_bar")
	for key in SKIN:
		if properties.has(key): handled.append(key)
	if control is ScrollBar:
		var values := properties.duplicate()
		for key in ["xsize", "ysize"]:
			values[key] = float(properties.get(key, {}).get("value", 0))
		var boxes: Dictionary = preload("res://addons/rendot/presentation/native_ui/range_style.gd").scrollbar_boxes(values, vertical, writer.box)
		for key in boxes: theme.set_stylebox(key, control.theme_type_variation, boxes[key])
		if properties.has("base_bar"):
			var transparent := GradientTexture2D.new()
			transparent.width = 1; transparent.height = 1
			transparent.gradient = Gradient.new()
			transparent.gradient.colors = PackedColorArray([Color.TRANSPARENT, Color.TRANSPARENT])
			for key in ["increment", "increment_highlight", "increment_pressed", "decrement", "decrement_highlight", "decrement_pressed"]: theme.set_icon(key, control.theme_type_variation, transparent)
		return handled
	if control is ProgressBar:
		for pair in [["background", background], ["fill", filled]]:
			if pair[1] == null: continue
			var box: StyleBox = writer.box(pair[1])
			if box != null: theme.set_stylebox(pair[0], control.theme_type_variation, box)
		if properties.has("thumb"): writer.errors.append("A static bar thumb requires a custom native control.")
		return handled
	for state in ["normal", "hover"]:
		var track = properties.get("hover_base_bar", background) if state == "hover" else background
		if track != null:
			var box: StyleBox = writer.box(track, state)
			if box != null:
				thickness(box, properties, vertical)
				theme.set_stylebox("native_range_hover" if state == "hover" else "native_range_idle", control.theme_type_variation, box)
		var area: StyleBox = writer.box(filled, state) if filled != null else StyleBoxEmpty.new()
		if area != null:
			thickness(area, properties, vertical)
			theme.set_stylebox("grabber_area_highlight" if state == "hover" else "grabber_area", control.theme_type_variation, area)
	if theme.has_stylebox("native_range_idle", control.theme_type_variation): theme.set_stylebox("slider", control.theme_type_variation, theme.get_stylebox("native_range_idle", control.theme_type_variation))
	for pair in [["grabber", "idle_thumb", "normal"], ["grabber_highlight", "hover_thumb", "hover"], ["grabber_disabled", "insensitive_thumb", "disabled"]]:
		var spec = properties.get(pair[1], properties.get("thumb"))
		var texture: Texture2D
		if spec == null or spec.get("type") == "Constant" and spec.get("value") == null:
			if background == null: continue
			var empty := GradientTexture2D.new()
			empty.width = 1; empty.height = 1
			empty.gradient = Gradient.new()
			empty.gradient.colors = PackedColorArray([Color.TRANSPARENT, Color.TRANSPARENT])
			texture = empty
		else: texture = writer.resource(writer.frame_image(spec, pair[2]), "texture")
		if texture != null: theme.set_icon(pair[0], control.theme_type_variation, texture)
	return handled

static func thickness(box: StyleBox, properties: Dictionary, vertical: bool) -> void:
	var value: Dictionary = properties.get("xsize" if vertical else "ysize", {})
	var pixels: float = float(value.get("value", 0)) if value.get("type") == "Constant" else 0
	if pixels <= 0 and box is StyleBoxTexture and box.texture != null: pixels = box.texture.get_width() if vertical else box.texture.get_height()
	if pixels > 0:
		box.set_content_margin(SIDE_LEFT if vertical else SIDE_TOP, pixels * 0.5)
		box.set_content_margin(SIDE_RIGHT if vertical else SIDE_BOTTOM, pixels * 0.5)
