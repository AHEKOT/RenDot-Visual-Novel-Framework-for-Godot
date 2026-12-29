@tool
extends "res://addons/rendot/presentation/layered_actor.gd"
## A native scene instance shares authored appearance while owning its own state.
const ActorBase = preload("res://addons/rendot/presentation/layered_actor.gd")
@export var source_actor := NodePath("Source"):
	set(value):
		source_actor = value
		if is_inside_tree(): refresh_appearance()

func source() -> Control:
	var node := get_node_or_null(source_actor)
	return node if node is ActorBase and is_ancestor_of(node) else null

func apply_actor_attributes(attributes: Array) -> String:
	var actor := source()
	if actor == null: return "Assign a native Layered Actor instance at the proxy's Source Actor path."
	if _story_bound: actor.bind_story(_story_context)
	condition_error = actor.apply_actor_attributes(attributes)
	return condition_error

func refresh_appearance() -> void:
	var actor := source()
	if actor == null: return
	if Engine.is_editor_hint():
		actor.set_actor_preview_attributes(_preview_attribute_override if _preview_attribute_override != null else preview_attributes)
		if not preview_variables.is_empty(): actor.preview_variables = preview_variables
	if _story_bound: actor.bind_story(_story_context)
	actor.refresh_appearance()
	condition_error = actor.condition_error
	update_configuration_warnings()

func capture_actor_state() -> Dictionary:
	var actor := source()
	return actor.capture_actor_state() if actor else {}

func restore_actor_state(state: Dictionary) -> bool:
	var actor := source()
	if actor == null: return false
	if _story_bound: actor.bind_story(_story_context)
	var accepted: bool = actor.restore_actor_state(state)
	condition_error = actor.condition_error
	return accepted

func _get_configuration_warnings() -> PackedStringArray:
	var actor := source()
	return actor._get_configuration_warnings() if actor else ["Assign a native Layered Actor instance at the Source Actor path."]

func _validate_property(property: Dictionary) -> void:
	if property.name == "appearance": property.usage &= ~PROPERTY_USAGE_EDITOR
