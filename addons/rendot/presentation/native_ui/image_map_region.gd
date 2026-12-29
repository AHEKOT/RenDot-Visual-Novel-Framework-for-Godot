@tool
extends Node
## A source rectangle shared by the state textures of one button or range.
@export var region: Rect2
var states := {}
var previous := {}
var language := ""
var progress: TextureProgressBar
var hovered := false

func configure(values: Dictionary, host) -> void:
	if host.player == null or host.editor_preview: return
	var control := get_parent() as Control
	if states.is_empty():
		control.mouse_entered.connect(set_hovered.bind(true))
		control.mouse_exited.connect(set_hovered.bind(false))
		control.focus_entered.connect(refresh)
		control.focus_exited.connect(refresh)
		if control is Range: setup_bar(control)
	if values != previous or language != host.player.prefs.language:
		previous = values.duplicate(true)
		language = host.player.prefs.language
		states.clear()
		for key in values:
			if key == "alpha" or values[key] == null: continue
			var texture := crop(values[key], host)
			if texture == null: return
			states[key] = texture
		if not states.has("ground"): host.binding_failure("Image map requires ground artwork."); return
		states.get_or_add("idle", states.ground)
		states.get_or_add("hover", states.ground)
		states.get_or_add("selected_idle", states.idle)
		states.get_or_add("selected_hover", states.hover)
		if control is TextureButton:
			control.texture_click_mask = null
			if values.get("alpha", true):
				var pixels: Image = states.hover.get_image()
				if pixels != null and not pixels.is_empty():
					if pixels.get_size() != Vector2i(region.size): pixels.resize(int(region.size.x), int(region.size.y), Image.INTERPOLATE_NEAREST)
					var mask := BitMap.new()
					mask.create_from_image_alpha(pixels, 0.0)
					control.texture_click_mask = mask
	refresh()

func crop(spec, host) -> Texture2D:
	var visual: Control = host.player.displayable(spec)
	if visual == null: return null
	var texture: Texture2D
	if visual is ColorRect:
		texture = solid(visual.color)
	elif visual is TextureRect and visual.texture != null:
		var tile := AtlasTexture.new()
		tile.atlas = visual.texture
		var ratio := tile.atlas.get_size() / Vector2(tile.atlas.get_meta("rendot_logical_size", tile.atlas.get_size()))
		tile.region = Rect2(region.position * ratio, region.size * ratio)
		tile.filter_clip = true
		texture = tile
	else: host.binding_failure("Image map artwork requires a texture or Solid.")
	visual.free()
	return texture

static func solid(color: Color) -> GradientTexture2D:
	var result := GradientTexture2D.new()
	result.width = 1
	result.height = 1
	result.gradient = Gradient.new()
	result.gradient.colors = PackedColorArray([color, color])
	return result

func setup_bar(control: Range) -> void:
	for key in ["background", "fill", "slider", "grabber_area", "grabber_area_highlight", "native_range_idle", "native_range_hover"]:
		control.add_theme_stylebox_override(key, StyleBoxEmpty.new())
	var empty := solid(Color.TRANSPARENT)
	for key in ["grabber", "grabber_highlight", "grabber_disabled"]: control.add_theme_icon_override(key, empty)
	progress = TextureProgressBar.new()
	progress.mouse_filter = Control.MOUSE_FILTER_IGNORE
	progress.nine_patch_stretch = true
	progress.fill_mode = TextureProgressBar.FILL_BOTTOM_TO_TOP if region.size.y > region.size.x else TextureProgressBar.FILL_LEFT_TO_RIGHT
	progress.set_meta("rendot_decoration", true)
	control.add_child(progress)
	progress.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	control.share(progress)

func set_hovered(inside: bool) -> void:
	hovered = inside
	refresh()

func refresh() -> void:
	if not states.has("idle") or not states.has("hover"): return
	var control := get_parent() as Control
	var active := hovered or control.has_focus()
	if control is TextureButton:
		var selected: bool = control.button_pressed
		control.texture_normal = states.idle
		control.texture_hover = states.hover
		control.texture_pressed = states.selected_hover if active else states.selected_idle
		control.texture_disabled = states.get("selected_insensitive", states.hover) if selected else states.get("insensitive", states.ground)
	elif progress != null:
		progress.texture_under = states.hover if active else states.idle
		progress.texture_progress = states.selected_hover if active else states.selected_idle
