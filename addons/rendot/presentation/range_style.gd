extends RefCounted
## Translate source bar skins to native Godot Range theme resources.
static func empty_texture() -> Texture2D:
	var pixels := Image.create(1, 1, false, Image.FORMAT_RGBA8)
	pixels.fill(Color.TRANSPARENT)
	return ImageTexture.create_from_image(pixels)

static func state_spec(value, state: String, player):
	if value is String and value.contains("[prefix_]"):
		for prefix in [state + "_", "idle_", ""]:
			var candidate: String = value.replace("[prefix_]", prefix)
			if not player.resolve_asset(candidate).is_empty(): return candidate
		return value.replace("[prefix_]", state + "_")
	if value is Dictionary:
		var result: Dictionary = value.duplicate(true)
		for key in result: result[key] = state_spec(result[key], state, player)
		return result
	if value is Array: return value.map(func(item): return state_spec(item, state, player))
	return value

static func apply(control: Range, properties: Dictionary, vertical: bool, player) -> void:
	var background = properties.get("base_bar", properties.get("top_bar" if vertical else "right_bar"))
	var filled = properties.get("bottom_bar" if vertical else "left_bar")
	if control is ProgressBar:
		if background != null: control.add_theme_stylebox_override("background", player.native_style(state_spec(background, "idle", player), {}))
		if filled != null: control.add_theme_stylebox_override("fill", player.native_style(state_spec(filled, "idle", player), {}))
	elif control is Slider:
		if background != null:
			control.add_theme_stylebox_override("slider", track_style(state_spec(background, "idle", player), properties, vertical, player))
			control.mouse_entered.connect(func(): control.add_theme_stylebox_override("slider", track_style(state_spec(properties.get("hover_base_bar", background), "hover", player), properties, vertical, player)))
			control.mouse_exited.connect(func(): control.add_theme_stylebox_override("slider", track_style(state_spec(background, "idle", player), properties, vertical, player)))
		if background != null or filled != null:
			for key in ["grabber_area", "grabber_area_highlight"]: control.add_theme_stylebox_override(key, track_style(state_spec(filled, "hover" if key.ends_with("highlight") else "idle", player), properties, vertical, player))
		if properties.has("thumb") or background != null:
			for pair in [["grabber", "idle"], ["grabber_highlight", "hover"], ["grabber_disabled", "insensitive"]]:
				var visual = player.displayable(state_spec(properties.get(pair[1] + "_thumb", properties.get("thumb")), pair[1], player))
				control.add_theme_icon_override(pair[0], visual.texture if visual is TextureRect or visual is NinePatchRect else empty_texture())
				if visual: visual.free()
	elif control is ScrollBar:
		if background != null:
			control.add_theme_stylebox_override("scroll", player.native_style(state_spec(background, "idle", player), {}))
			control.add_theme_stylebox_override("scroll_focus", player.native_style(state_spec(background, "hover", player), {}))
		if properties.has("thumb"):
			for pair in [["grabber", "idle"], ["grabber_highlight", "hover"], ["grabber_pressed", "hover"]]:
				control.add_theme_stylebox_override(pair[0], player.native_style(state_spec(properties.thumb, pair[1], player), {}))
		if background != null or properties.has("thumb"):
			for key in ["decrement", "decrement_highlight", "decrement_pressed", "increment", "increment_highlight", "increment_pressed"]: control.add_theme_icon_override(key, empty_texture())
		var thickness := float(properties.get("xsize" if vertical else "ysize", 0))
		control.custom_minimum_size = Vector2(thickness, 0) if vertical else Vector2(0, thickness)

static func track_style(spec, properties: Dictionary, vertical: bool, player) -> StyleBox:
	var style: StyleBox = player.native_style(spec, {})
	# Godot Slider draws its track at the style's minimum thickness, which is
	# independent of the Control height. Zero content margins made it invisible.
	var thickness := float(properties.get("xsize" if vertical else "ysize", 0))
	if thickness <= 0 and style is StyleBoxTexture and style.texture:
		thickness = style.texture.get_width() if vertical else style.texture.get_height()
	if thickness > 0:
		style.set_content_margin(SIDE_LEFT if vertical else SIDE_TOP, thickness * 0.5)
		style.set_content_margin(SIDE_RIGHT if vertical else SIDE_BOTTOM, thickness * 0.5)
	return style
