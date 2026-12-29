@tool
extends Control
## Native placement of a retained scene instance inside a composition.
const Placement = preload("res://addons/rendot/presentation/stage_placement.gd")
const Actor = preload("res://addons/rendot/presentation/layered_actor.gd")
@export var content := NodePath("Visual"):
	set(value):
		content = value
		if is_inside_tree(): bind_content()
@export var allocation_size := Vector2(1280, 720):
	set(value):
		allocation_size = value
		if is_inside_tree(): refresh_content()
@export var content_properties: Dictionary = {}:
	set(value):
		content_properties = value.duplicate(true)
		if is_inside_tree(): refresh_content()
@export var content_attributes: PackedStringArray = []:
	set(value):
		content_attributes = value.duplicate()
		if is_inside_tree(): apply_attributes()
@export var render_only := false:
	set(value):
		render_only = value
		if is_inside_tree(): refresh_content()
var refreshing := false
var watched: Control
var attribute_error := ""

func _ready() -> void:
	bind_content()

func bind_content() -> void:
	if is_instance_valid(watched):
		var previous: Signal = watched.native_bounds_changed if watched.has_signal("native_bounds_changed") else watched.resized
		if previous.is_connected(refresh_content): previous.disconnect(refresh_content)
		if Engine.is_editor_hint() and watched.has_method("set_actor_preview_attributes"): watched.set_actor_preview_attributes(null)
	watched = null
	var visual := get_node_or_null(content)
	if not visual is Control or not is_ancestor_of(visual):
		update_configuration_warnings(); return
	watched = visual
	apply_attributes()
	refresh_content()
	if visual.has_signal("native_bounds_changed"): visual.native_bounds_changed.connect(refresh_content)
	else: visual.resized.connect(refresh_content)

func apply_attributes() -> void:
	attribute_error = ""
	var visual := get_node_or_null(content)
	if not visual is Control or not is_ancestor_of(visual): return
	if Engine.is_editor_hint() and visual.has_method("set_actor_preview_attributes"): visual.set_actor_preview_attributes(content_attributes)
	elif not Engine.is_editor_hint() and visual.has_method("apply_actor_attributes"):
		var problem = visual.apply_actor_attributes(Array(content_attributes))
		if problem is String: attribute_error = problem
	elif not content_attributes.is_empty(): attribute_error = "Content must provide native actor attributes."
	update_configuration_warnings()

func composition_error() -> String:
	var visual := get_node_or_null(content)
	return "Content must reference a descendant Control." if not visual is Control or not is_ancestor_of(visual) else attribute_error

func _get_configuration_warnings() -> PackedStringArray:
	var problem := composition_error()
	if not problem.is_empty(): return [problem]
	var visual := get_node_or_null(content)
	if Engine.is_editor_hint() and visual is Actor: return visual._get_configuration_warnings()
	return []

func refresh_content() -> void:
	if refreshing: return
	var visual := get_node_or_null(content)
	if not visual is Control or not is_ancestor_of(visual): return
	refreshing = true
	Placement.place(visual, content_properties, allocation_size, true, render_only)
	refreshing = false
