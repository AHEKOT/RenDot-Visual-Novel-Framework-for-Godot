@tool
extends "res://addons/rendot/presentation/native_ui/focus_button.gd"
## Button-owned hit area with native child layout and state-dependent artwork.
const Layout = preload("res://addons/rendot/presentation/native_ui/layout.gd")
const Visual = preload("res://addons/rendot/presentation/native_ui/visual.gd")
@export var image_states: Dictionary = {}
var host
var artwork: Control
var current_image

func _ready() -> void:
	resized.connect(arrange)
	mouse_entered.connect(update_artwork)
	mouse_exited.connect(update_artwork)
	focus_entered.connect(update_artwork)
	focus_exited.connect(update_artwork)
	update_artwork()

func update_images(values: Dictionary, owner_screen) -> void:
	host = owner_screen
	image_states.merge(values, true)
	update_artwork()

func _process(_delta: float) -> void:
	update_artwork()
	arrange()

func update_artwork() -> void:
	if image_states.is_empty(): return
	var hovered := is_hovered() or has_focus()
	var key := "insensitive" if disabled else "selected_hover" if button_pressed and hovered else "selected_idle" if button_pressed else "hover" if hovered else "idle"
	var image = image_states.get(key, image_states.get("hover" if hovered else "idle", image_states.get("idle")))
	if image == current_image and is_instance_valid(artwork): return
	current_image = image
	if is_instance_valid(artwork): remove_child(artwork); artwork.queue_free()
	artwork = null
	if image is Texture2D:
		var texture := TextureRect.new()
		texture.texture = image
		texture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		artwork = texture
	elif host != null and host.player != null: artwork = host.player.displayable(image)
	if artwork == null: return
	artwork.set_meta("rendot_button_artwork", true)
	artwork.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(artwork)
	move_child(artwork, 0)
	arrange()

func arrange() -> void:
	var box := get_theme_stylebox("normal")
	var padding := box.get_minimum_size()
	var origin := box.get_offset()
	var extent := Vector2.ZERO
	for child in get_children():
		if child is Control and child.visible and not child.get_meta("rendot_decoration", false): extent = extent.max(Layout.natural(child))
	var minimum := extent + padding
	var props := Layout.values(self)
	for axis in 2:
		var dimension = Layout.dimension(props, axis)
		if dimension != null: minimum[axis] = dimension if dimension is int else 0
	if custom_minimum_size != minimum: custom_minimum_size = minimum
	var rect := Rect2(origin, (size - padding).max(Vector2.ZERO))
	for child in get_children():
		if not child is Control or not child.visible or child.get_meta("rendot_decoration", false): continue
		if child == artwork:
			child.position = rect.position
			child.size = rect.size
			if child is TextureRect: child.stretch_mode = TextureRect.STRETCH_SCALE
		else: Layout.place(child, rect)
