@tool
extends "res://addons/rendot/presentation/composition.gd"
## Render one native child while retaining its appearance and saved media clocks.
## Negative allocation components retain authored pixels; others are ratios.
@export var allocation_ratio := Vector2.ONE
@export var source := NodePath("Viewport/Source/Visual"):
	set(value):
		source = value
		if is_inside_tree(): bind_source()
var authored_size := Vector2.ZERO
var watched: Control
var surface_error := ""
var refreshing := false
var resolved_properties := {}

func _ready() -> void:
	authored_size = size
	var viewport := get_node_or_null("Viewport") as SubViewport
	if viewport:
		if viewport.world_2d == null: viewport.world_2d = World2D.new()
		if get_meta("rendot_runtime_surface", false):
			var picture := get_node_or_null("Repeat") if has_node("Repeat") else get_node_or_null("Patch")
			if picture: picture.set("texture", viewport.get_texture())
	bind_source()

func surface_name() -> String:
	return "Native surface"

func native_image_properties() -> Dictionary:
	var intrinsic := authored_size if authored_size != Vector2.ZERO else size
	return {"xsize": {"absolute": intrinsic.x if allocation_ratio.x < 0 else 0.0, "relative": maxf(allocation_ratio.x, 0.0)}, "ysize": {"absolute": intrinsic.y if allocation_ratio.y < 0 else 0.0, "relative": maxf(allocation_ratio.y, 0.0)}}

func bind_native_layout(_properties: Dictionary, _area: Vector2) -> void:
	pass

func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and is_inside_tree(): refresh_viewport()

func bind_source() -> void:
	if is_instance_valid(watched):
		var signal_to_watch: Signal = watched.native_bounds_changed if watched.has_signal("native_bounds_changed") else watched.resized
		if signal_to_watch.is_connected(refresh_viewport): signal_to_watch.disconnect(refresh_viewport)
	watched = get_node_or_null(source) as Control
	if watched:
		var signal_to_watch: Signal = watched.native_bounds_changed if watched.has_signal("native_bounds_changed") else watched.resized
		signal_to_watch.connect(refresh_viewport)
	refresh_viewport()

func prepare_allocation() -> void:
	pass

func minimum_source_extent() -> float:
	return 1.0

func refresh_viewport() -> void:
	if refreshing: return
	refreshing = true
	surface_error = ""
	prepare_allocation()
	var viewport := get_node_or_null("Viewport") as SubViewport
	var slot := get_node_or_null("Viewport/Source")
	if slot and slot.get_script() == preload("res://addons/rendot/presentation/composition_part.gd"): slot.allocation_size = size
	var extent: Vector2 = watched.native_image_extent() if is_instance_valid(watched) and watched.has_method("native_image_extent") else watched.size if is_instance_valid(watched) else Vector2.ZERO
	if viewport == null or not is_instance_valid(watched): surface_error = surface_name() + " requires a native source Control and SubViewport."
	elif not extent.is_finite() or extent.x < minimum_source_extent() or extent.y < minimum_source_extent(): surface_error = surface_name() + " source requires finite dimensions of at least " + str(minimum_source_extent()) + " pixels."
	else: viewport.size = Vector2i(maxf(floorf(extent.x), 2), maxf(floorf(extent.y), 2))
	refresh_surface(extent.floor())
	refreshing = false
	update_configuration_warnings()

func refresh_surface(_extent: Vector2) -> void:
	pass

func refresh_story(context: Dictionary) -> String:
	if not is_instance_valid(watched): bind_source()
	refresh_viewport()
	return surface_error if not surface_error.is_empty() else super.refresh_story(context)

func _get_configuration_warnings() -> PackedStringArray:
	return [] if surface_error.is_empty() else [surface_error]
