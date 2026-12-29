@tool
class_name RenDotLayeredActor
extends Control
## Ordinary native children remain editable; the profile owns only their visibility.
const Profile = preload("res://addons/rendot/presentation/appearance_profile.gd")
const Part = preload("res://addons/rendot/presentation/appearance_part.gd")
const Operations = preload("res://addons/rendot/language/value_operations.gd")
@export var appearance: Profile:
	set(value):
		if appearance and appearance.changed.is_connected(refresh_appearance): appearance.changed.disconnect(refresh_appearance)
		appearance = value
		if appearance: appearance.changed.connect(refresh_appearance)
		if is_inside_tree(): refresh_appearance()
@export var preview_attributes: PackedStringArray = []:
	set(value):
		preview_attributes = value
		if Engine.is_editor_hint() and is_inside_tree(): refresh_appearance()
var _selected: Array = []
var _preview_attribute_override = null
@export var preview_variables: Dictionary = {}:
	set(value):
		preview_variables = value
		if Engine.is_editor_hint() and is_inside_tree(): refresh_appearance()
var _story_context: Dictionary = {}
var _story_bound := false
var condition_error := ""

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func _ready() -> void:
	refresh_appearance()

func apply_actor_attributes(attributes: Array) -> String:
	if appearance == null: return "Layered actors require an Appearance Profile."
	var selected := Profile.choose(appearance.data(), attributes, [])
	if not selected.error.is_empty(): return selected.error
	if not selected.matches: return "Unknown layered actor attributes: " + ", ".join(attributes)
	_selected = selected.attributes
	refresh_appearance()
	return condition_error

func set_actor_preview_attributes(attributes) -> void:
	_preview_attribute_override = attributes.duplicate() if attributes is PackedStringArray else null
	if Engine.is_editor_hint() and is_inside_tree(): refresh_appearance()

func bind_story(context: Dictionary) -> void:
	_story_context = context.duplicate(true)
	_story_bound = true

func refresh_story(context: Dictionary) -> String:
	bind_story(context)
	refresh_appearance()
	return condition_error

func story_context() -> Dictionary:
	return (_story_context if _story_bound else preview_variables).duplicate(true)

func refresh_appearance() -> void:
	if appearance == null or not Profile.data_error(appearance.data()).is_empty(): return
	var attributes := Array(_preview_attribute_override if _preview_attribute_override != null else preview_attributes) if Engine.is_editor_hint() else _selected
	var visible_attributes := Profile.visible_attributes(appearance.data(), attributes)
	for node in appearance_parts(self):
		if not node.has_meta("rendot_story_condition"): node.visible = node.matches(visible_attributes)
	condition_error = ""
	_update_story_conditions(_story_context if _story_bound else preview_variables, visible_attributes)
	update_configuration_warnings()

func _update_story_conditions(_context: Dictionary, _attributes: Array) -> void:
	pass

func binding_failure(message: String):
	if condition_error.is_empty(): condition_error = message
	return null

var collection_limits := {}

func collection_value(context: Dictionary, kind: String, clauses: Array, project: Callable, option: Callable):
	var failed := func(): return not condition_error.is_empty()
	var result := preload("res://addons/rendot/language/collection_query.gd").evaluate(context, kind, clauses, project, option, failed, collection_limits)
	return binding_failure(result.error) if result.has("error") else result.get("value")

func story_truth(value) -> bool:
	return condition_error.is_empty() and Operations.truth(value)

func variable_value(context: Dictionary, name: String):
	if not condition_error.is_empty(): return null
	return context[name] if context.has(name) else binding_failure("Missing actor condition variable: " + name)

func member_value(value, member: String):
	if not condition_error.is_empty(): return null
	return value[member] if value is Dictionary and value.has(member) else binding_failure("Missing actor condition data member: " + member)

func item_value(value, key):
	if not condition_error.is_empty(): return null
	if value is Dictionary and value.has(key): return value[key]
	if (value is Array or value is String) and key is int:
		var count: int = value.size() if value is Array else value.length()
		if key >= -count and key < count: return value[key]
	return binding_failure("Invalid actor condition subscript.")

func binary_value(operator: String, left, right):
	if not condition_error.is_empty(): return null
	var result := Operations.binary(operator, left, right)
	return binding_failure(result.error) if result.has("error") else result.value

func unary_value(operator: String, value):
	if not condition_error.is_empty(): return null
	var result := Operations.unary(operator, value)
	return binding_failure(result.error) if result.has("error") else result.value

func comparison_value(operator: String, left, right) -> bool:
	if not condition_error.is_empty(): return false
	var result := Operations.comparison(operator, left, right)
	if result.has("error"): binding_failure(result.error); return false
	return result.value

func pure_value(function: String, args: Array):
	if not condition_error.is_empty(): return null
	match function:
		"bool": return not args.is_empty() and Operations.truth(args[0])
		"len":
			if args[0] is String: return args[0].length()
			if args[0] is Array or args[0] is Dictionary: return args[0].size()
			return binding_failure("len requires a string or collection.")
		"abs":
			if not Operations.numeric(args[0]): return binding_failure("abs requires a finite number.")
			return unary_value("USub", args[0]) if args[0] < 0 else args[0]
	return binding_failure("Unsupported actor condition function: " + function)

func pure_method(value, method: String, args: Array):
	if not condition_error.is_empty(): return null
	if method == "get":
		return value.get(args[0], args[1] if args.size() == 2 else null) if value is Dictionary else binding_failure("get requires a dictionary.")
	if not value is String: return binding_failure(method + " requires a string.")
	match method:
		"strip": return value.strip_edges()
		"lower": return value.to_lower()
		"upper": return value.to_upper()
		"capitalize": return value.left(1).to_upper() + value.substr(1).to_lower()
	return binding_failure("Unsupported actor condition method: " + method)

static func appearance_parts(parent: Node) -> Array:
	var parts := []
	for child in parent.get_children():
		if child is RenDotLayeredActor: continue
		if child is Part: parts.append(child)
		parts.append_array(appearance_parts(child))
	return parts

func capture_actor_state() -> Dictionary:
	return {"attributes": _selected.duplicate()}

func restore_actor_state(state: Dictionary) -> bool:
	if state.size() != 1 or not state.get("attributes") is Array or appearance == null: return false
	var choice := Profile.choose(appearance.data(), state.attributes, [])
	return choice.matches and choice.error.is_empty() and choice.attributes == state.attributes and apply_actor_attributes(state.attributes).is_empty()

func _get_configuration_warnings() -> PackedStringArray:
	if appearance == null: return ["Assign an Appearance Profile."]
	var error := Profile.data_error(appearance.data())
	if not error.is_empty(): return [error]
	if Engine.is_editor_hint():
		var preview := Array(_preview_attribute_override if _preview_attribute_override != null else preview_attributes)
		var choice := Profile.choose(appearance.data(), preview, [])
		if not choice.error.is_empty(): return [choice.error]
		if not choice.matches: return ["Unknown layered preview attributes: " + ", ".join(preview)]
	for node in appearance_parts(self):
		if not node.attribute.is_empty() and node.attribute not in appearance.attributes: return ["Appearance Part uses an unknown attribute: " + node.attribute]
		var problem := Part.condition_error(node.when_expression)
		if not problem.is_empty(): return [problem]
	if not condition_error.is_empty(): return [condition_error]
	return []
