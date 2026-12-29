@tool
class_name RenDotAppearancePart
extends Control
## A native scene branch selected by one appearance attribute; empty means always.
const Parser = preload("res://addons/rendot/language/expression_parser.gd")
@export var attribute := "":
	set(value):
		attribute = value
		if Engine.is_editor_hint() and is_inside_tree():
			var parent := get_parent()
			while parent:
				if parent.has_method("refresh_appearance"): parent.call_deferred("refresh_appearance"); break
				parent = parent.get_parent()
@export_multiline var when_expression := "":
	set(value):
		when_expression = value
		if Engine.is_editor_hint() and is_inside_tree(): request_refresh()
var _condition_source := ""
var _condition: Expression
var _condition_names: PackedStringArray = []

func request_refresh() -> void:
	var parent := get_parent()
	while parent:
		if parent.has_method("refresh_appearance"): parent.call_deferred("refresh_appearance"); return
		parent = parent.get_parent()

static func condition_error(source: String) -> String:
	if source.strip_edges().is_empty(): return ""
	var parser := Parser.new()
	var node: Dictionary = parser.parse(source)
	if not parser.error.is_empty(): return parser.error
	var names: PackedStringArray = []
	if not attribute_condition(node, names): return "Appearance conditions accept attribute names, and, or, not and parentheses."
	var expression := Expression.new()
	if expression.parse(native_condition(node, names), input_names(names)) != OK: return expression.get_error_text()
	return ""

static func input_names(names: PackedStringArray) -> PackedStringArray:
	var inputs: PackedStringArray = []
	for index in names.size(): inputs.append("attribute_" + str(index))
	return inputs

static func native_condition(node: Dictionary, names: PackedStringArray) -> String:
	if node.type == "Name": return "attribute_" + str(names.find(node.id))
	if node.type == "UnaryOp": return "(not " + native_condition(node.operand, names) + ")"
	var values: Array[String] = []
	for value in node.values: values.append(native_condition(value, names))
	return "(" + (" and " if node.op.type == "And" else " or ").join(values) + ")"

static func attribute_condition(node: Dictionary, names: PackedStringArray) -> bool:
	if node.get("type") == "Name":
		if node.id not in names: names.append(node.id)
		return true
	if node.get("type") == "UnaryOp" and node.op.type == "Not": return attribute_condition(node.operand, names)
	if node.get("type") == "BoolOp" and node.op.type in ["And", "Or"]:
		for value in node.values:
			if not attribute_condition(value, names): return false
		return true
	return false

func matches(attributes: Array) -> bool:
	if not attribute.is_empty() and attribute not in attributes: return false
	if when_expression.strip_edges().is_empty(): return true
	if _condition == null or _condition_source != when_expression:
		if not condition_error(when_expression).is_empty(): return false
		_condition_source = when_expression
		_condition_names.clear()
		var node := Parser.new().parse(when_expression)
		attribute_condition(node, _condition_names)
		_condition = Expression.new(); _condition.parse(native_condition(node, _condition_names), input_names(_condition_names))
	var inputs := []
	for name in _condition_names: inputs.append(name in attributes)
	return _condition.execute(inputs, null, false, true) == true and not _condition.has_execute_failed()

func _get_configuration_warnings() -> PackedStringArray:
	var error := condition_error(when_expression)
	return [] if error.is_empty() else [error]

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
