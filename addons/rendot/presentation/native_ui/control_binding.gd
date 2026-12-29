@tool
extends Node
## Attach to an authored Control under a NativeScreen; edit data bindings in Inspector.
const Parser = preload("res://addons/rendot/language/expression_parser.gd")
const Expressions = preload("res://addons/rendot/language/expressions.gd")
const Repeater = preload("res://addons/rendot/presentation/native_ui/repeater.gd")
const RangeBinding = preload("res://addons/rendot/presentation/native_ui/range_binding.gd")
const Visual = preload("res://addons/rendot/presentation/native_ui/visual.gd")
const HISTORY_INPUT := "_history_list"
@export_node_path("Control") var target: NodePath
## Show the current speaker's side image in a native Visual node.
@export var side_image := false
@export_group("Expressions")
@export_multiline var text_expression := ""
@export_multiline var visible_expression := ""
@export_multiline var action_expression := ""
@export_multiline var enabled_expression := ""
@export_multiline var selected_expression := ""
@export_multiline var items_expression := ""
@export_multiline var value_expression := ""
@export_group("Value")
@export_enum("number", "StaticValue", "AnimatedValue", "VariableValue", "ScreenVariableValue", "LocalVariableValue", "DictValue", "FieldValue", "Preference", "MixerValue", "AudioPositionValue") var value_kind := "number"
@export var substitute_text := true
const FIELDS := ["text_expression", "visible_expression", "action_expression", "enabled_expression", "selected_expression", "items_expression", "value_expression"]
var source_stamp := []
var expressions := {}
var diagnostic := ""
var reads_history := false
var range_binding: Node
var action_control: BaseButton
var action_host

func target_control() -> Control:
	return get_parent() as Control if target.is_empty() else get_node_or_null(target) as Control

func parse() -> String:
	var sources := FIELDS.map(func(field): return get(field))
	if sources == source_stamp: return diagnostic
	source_stamp = sources
	var parsed := parse_sources(sources)
	expressions = parsed.get("expressions", {})
	diagnostic = parsed.get("error", "")
	reads_history = expressions.values().any(references_history)
	return diagnostic

static func parse_sources(sources: Array) -> Dictionary:
	var parsed := {}
	var index := 0
	for field in FIELDS:
		var source: String = sources[index]
		index += 1
		if source.strip_edges().is_empty(): continue
		var parser := Parser.new()
		var ast := parser.parse(source)
		if not parser.error.is_empty(): return {"error": field + ": " + parser.error}
		parsed[field] = ast
	return {"expressions": parsed}

static func references_history(node: Variant) -> bool:
	if node is Array: return node.any(references_history)
	if not node is Dictionary: return false
	if node.get("type") == "Name": return node.get("id") == HISTORY_INPUT
	return node.values().any(references_history)

func _get_configuration_warnings() -> PackedStringArray:
	var warnings := PackedStringArray()
	var problem := parse()
	if not problem.is_empty(): warnings.append(problem)
	if target_control() == null: warnings.append("Choose a Control target or attach the binding to a Control.")
	elif side_image and not target_control() is Visual: warnings.append("Side Image requires a native Visual target.")
	var parent := get_parent()
	while parent != null and not parent.has_method("refresh_shared"): parent = parent.get_parent()
	if parent == null: warnings.append("A Control Binding requires an owning NativeScreen.")
	elif target_control() != null and target_control() != parent and not parent.is_ancestor_of(target_control()): warnings.append("Choose a target inside the owning NativeScreen.")
	return warnings

func refresh_binding(context: Dictionary, host) -> void:
	var problem := parse()
	if not problem.is_empty(): host.binding_failure(name + ": " + problem); return
	var control := target_control()
	if control == null: host.binding_failure(name + ": missing Control target"); return
	if control != host and not host.is_ancestor_of(control): host.binding_failure(name + ": target must belong to the owning NativeScreen"); return
	if side_image and not control is Visual: host.binding_failure(name + ": Side Image requires a native Visual target"); return
	if is_instance_valid(range_binding) and (range_binding.get_parent() != control or not expressions.has("value_expression")): range_binding.free()
	if is_instance_valid(action_control) and (action_control != control or not expressions.has("action_expression")): release_action()
	if (expressions.has("text_expression") and not control is Label and not control is RichTextLabel and not control is Button) or ((expressions.has("action_expression") or expressions.has("enabled_expression") or expressions.has("selected_expression")) and not control is BaseButton) or (expressions.has("items_expression") and not control is Repeater) or (expressions.has("value_expression") and not control is Range):
		host.binding_failure(name + ": expressions do not match the target Control type"); return
	var evaluator := Expressions.new()
	# Data-only evaluation: no gameplay/native service adapter is installed.
	if reads_history and not context.has(HISTORY_INPUT): host.read_context(context, HISTORY_INPUT)
	var values := {}
	for field in expressions:
		values[field] = evaluator.eval_node(expressions[field], context)
		if not evaluator.error.is_empty(): host.binding_failure(name + "/" + field + ": " + evaluator.error); return
	if values.has("text_expression"):
		var item_caption: bool = evaluator.call_name(expressions.text_expression) == host.item_variable + ".caption"
		host.update_text(control, values.text_expression, context, substitute_text, item_caption)
	if values.has("visible_expression"): control.visible = evaluator.truth(values.visible_expression)
	if side_image: control.update_portrait(host.service("SideImage"), host)
	if values.has("action_expression"):
		host.bind_action(control, values.action_expression, evaluator.truth(values.get("enabled_expression", true)), evaluator.truth(values.selected_expression) if values.has("selected_expression") else null)
		action_control = control; action_host = host
	else:
		if values.has("enabled_expression"): control.disabled = not evaluator.truth(values.enabled_expression)
		if values.has("selected_expression"): control.toggle_mode = true; control.set_pressed_no_signal(evaluator.truth(values.selected_expression))
	if values.has("items_expression"): control.synchronize(values.items_expression, context.duplicate(), host)
	if values.has("value_expression"):
		if not is_instance_valid(range_binding):
			range_binding = RangeBinding.new(); range_binding.name = "InspectorValueBinding"; control.add_child(range_binding)
		range_binding.value_kind = value_kind; range_binding.configure(values.value_expression, host)

func release_action() -> void:
	if is_instance_valid(action_control) and is_instance_valid(action_host): action_host.unbind_action(action_control)
	action_control = null; action_host = null

func _exit_tree() -> void:
	release_action()
	if is_instance_valid(range_binding): range_binding.queue_free()
