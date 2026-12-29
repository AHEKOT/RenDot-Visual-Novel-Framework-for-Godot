@tool
extends Control
## A retained native displayable slot. Its controller supplies resolved values.
const Placement = preload("res://addons/rendot/presentation/stage_placement.gd")
const Layout = preload("res://addons/rendot/presentation/native_ui/layout.gd")
@export var background := false
@export var compose_placement := false:
	set(value):
		compose_placement = value
		if is_inside_tree(): content_resized(); arrange()
@export var source_texture: Texture2D
@export var image_layout: Dictionary = {}
@export_node_path("Control") var content_path: NodePath
var _specification
var _content: Control
var _host
var render_area := Vector2.ZERO

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(arrange)
	if not content_path.is_empty(): set_content(get_node_or_null(content_path) as Control)
	if source_texture != null and _content == null:
		var image := TextureRect.new()
		image.texture = source_texture
		image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		image.size = source_texture.get_size()
		set_content(image)

func _get_minimum_size() -> Vector2:
	if background: return Vector2.ZERO
	if compose_placement and is_instance_valid(_content): return Placement.transformed_size(_content.size, Placement.image_properties(_content, image_layout))
	if is_instance_valid(_content) and _content.has_method("native_image_extent"): return _content.native_image_extent()
	return source_texture.get_size() if source_texture != null else _content.size if is_instance_valid(_content) else Vector2.ZERO

func set_content(control: Control) -> void:
	if is_instance_valid(_content): remove_child(_content); _content.queue_free()
	_content = control
	if _content != null:
		_content.mouse_filter = Control.MOUSE_FILTER_STOP if _content is BaseButton or _content.get_meta("rendot_input", false) else Control.MOUSE_FILTER_IGNORE
		if _content.get_parent() != self: add_child(_content)
		_content.resized.connect(content_resized)
		if _content.has_signal("native_bounds_changed"): _content.connect("native_bounds_changed", content_resized)
		if _content.has_signal("native_placement_changed"): _content.connect("native_placement_changed", placement_changed)
	placement_changed()
	update_minimum_size()
	arrange()

func content_resized() -> void:
	update_minimum_size()
	call_deferred("arrange")

func placement_changed() -> void:
	var layout := get_node_or_null("Layout")
	if not compose_placement: return
	if layout: layout.invalidate()
	elif get_parent() is Container: get_parent().queue_sort()

func native_placement() -> Dictionary:
	if not compose_placement or not is_instance_valid(_content): return {}
	var props := preload("res://addons/rendot/presentation/atl.gd").new().normalize(Placement.image_properties(_content, image_layout))
	var result := {}
	for name in Layout.POSITIONS + ["xoffset", "yoffset"]:
		if props.get(name) != null: result[name] = props[name]
	return result

func prepare_native_render(area: Vector2) -> void:
	if not compose_placement: return
	render_area = area
	arrange()

func update_portrait(specification, host) -> void:
	var transition = preload("res://addons/rendot/presentation/portrait_transition.gd")
	if host.preview or not transition.available(host.player):
		update_value(specification, host)
		return
	_host = host
	if not is_instance_valid(_content) or _content.get_script() != transition:
		set_content(transition.new())
	_content.select_portrait(specification, host.player)
	content_resized()
	arrange()

func update_value(specification, host) -> void:
	_host = host
	if specification is String and is_instance_valid(_content) and _content.has_meta("rendot_flow_portrait") and host.player != null and host.player.refresh_flow_portrait(_content, specification):
		_specification = specification
		return
	if typeof(_specification) == typeof(specification) and _specification == specification and is_instance_valid(_content): return
	_specification = specification.duplicate(true) if specification is Dictionary or specification is Array else specification
	if host.player == null: return
	image_layout = specification.get("kwargs", {}).duplicate(true) if specification is Dictionary else {}
	var visual: Control = host.player.displayable(specification)
	set_content(visual)

func arrange() -> void:
	if not is_instance_valid(_content): return
	_content.position = Vector2.ZERO
	var props := image_layout.duplicate()
	# Frames and solids cover the allocation; ordinary images keep their size.
	if _content is NinePatchRect or _content is ColorRect: _content.size = size
	if compose_placement:
		Placement.place(_content, props, render_area if render_area != Vector2.ZERO else size, true, true)
	elif _host != null and _host.player != null: _host.player.place(_content, props, size)
	elif _content.has_method("native_image_properties"):
		preload("res://addons/rendot/presentation/stage_placement.gd").place(_content, props, size)
	else:
		var layout := _content.get_node_or_null("Layout")
		if layout == null: layout = Layout.new(); layout.name = "Layout"; _content.add_child(layout)
		layout.properties = props
		Layout.place(_content, Rect2(Vector2.ZERO, size))
