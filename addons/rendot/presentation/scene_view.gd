extends Control
## A native world owns its camera and input; transition copies own only its pixels.
const FilterSurface = preload("res://addons/rendot/presentation/visual_filters/stage_surface.gd")
var world_root: Node
var world_viewport: SubViewport
var picture: TextureRect
var picture_filter: FilterSurface
var preview := false
var pointer_inside := false
var pressed_buttons: Dictionary = {}
var pointer_position := Vector2.ZERO

func configure(node: Node, extent: Vector2, transparent := true) -> void:
	world_root = node
	size = extent
	mouse_filter = MOUSE_FILTER_IGNORE
	world_viewport = SubViewport.new()
	world_viewport.name = "World"
	world_viewport.size = Vector2i(extent)
	world_viewport.world_2d = World2D.new()
	world_viewport.own_world_3d = true
	world_viewport.transparent_bg = transparent
	world_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	# Internal children are omitted by Node.duplicate: no second gameplay instance.
	add_child(world_viewport, false, INTERNAL_MODE_BACK)
	world_viewport.add_child(node)
	set_meta("rendot_actor_root", node)
	make_picture(world_viewport.get_texture())

func make_picture(texture: Texture2D) -> void:
	picture = TextureRect.new()
	picture.texture = texture
	var material := ShaderMaterial.new()
	material.shader = preload("res://addons/rendot/presentation/viewport_frame.gdshader")
	picture.material = material
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(picture, false, INTERNAL_MODE_BACK)
	picture.set_anchors_and_offsets_preset(PRESET_FULL_RECT)

# Filter the camera's pixels without reparenting the live world or its input surface.
func set_picture_filters(chain: Array) -> void:
	if picture_filter:
		if not chain.is_empty():
			picture_filter.update_filters(chain)
			return
		picture.get_parent().remove_child(picture)
		remove_child(picture_filter)
		picture_filter.queue_free()
		picture_filter = null
		add_child(picture, false, INTERNAL_MODE_BACK)
	elif not chain.is_empty():
		remove_child(picture)
		picture_filter = FilterSurface.new()
		picture_filter.configure(picture, chain, size)
		add_child(picture_filter, false, INTERNAL_MODE_BACK)

func capture_texture() -> Texture2D:
	if not is_instance_valid(world_viewport) or DisplayServer.get_name() == "headless": return null
	var frame := world_viewport.get_texture().get_image()
	return ImageTexture.create_from_image(frame) if frame and not frame.is_empty() else null

func make_preview(texture: Texture2D) -> void:
	preview = true
	remove_meta("rendot_actor_root")
	mouse_filter = MOUSE_FILTER_IGNORE
	make_picture(texture)

func route_input(event: InputEvent) -> bool:
	if preview or not is_instance_valid(world_viewport): return false
	if event is InputEventMouseMotion and pressed_buttons.keys().any(func(button): return event.button_mask & (1 << (button - 1)) == 0): cancel_input()
	var local := event
	if event is InputEventMouse or event is InputEventScreenTouch or event is InputEventScreenDrag:
		local = event.xformed_by(get_global_transform_with_canvas().affine_inverse())
		var inside := Rect2(Vector2.ZERO, size).has_point(local.position)
		if inside != pointer_inside:
			if inside: world_viewport.notify_mouse_entered()
			else: world_viewport.notify_mouse_exited()
			pointer_inside = inside
		if not inside and not (event is InputEventMouse and not pressed_buttons.is_empty()): return false
		pointer_position = local.position
	world_viewport.push_input(local, true)
	var handled := world_viewport.is_input_handled()
	if event is InputEventMouseButton and (event.button_index < MOUSE_BUTTON_WHEEL_UP or event.button_index > MOUSE_BUTTON_WHEEL_RIGHT):
		if event.pressed and handled: pressed_buttons[event.button_index] = true
		elif not event.pressed: pressed_buttons.erase(event.button_index)
	return handled

func cancel_input() -> void:
	if not is_instance_valid(world_viewport): return
	for button in pressed_buttons:
		var release := InputEventMouseButton.new()
		release.button_index = button
		release.position = pointer_position
		release.canceled = true
		world_viewport.push_input(release, true)
	pressed_buttons.clear()
