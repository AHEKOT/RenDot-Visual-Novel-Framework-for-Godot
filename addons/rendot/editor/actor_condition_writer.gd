@tool
extends "res://addons/rendot/editor/gd_expression_writer.gd"
## Import-only generation of pure, lazy story predicates for native actors.
var variables: PackedStringArray = []
func expression(node: Dictionary) -> String:
	match node.get("type"):
		"Name":
			if not local_names.has(node.id) and node.id not in variables: variables.append(node.id)
			return "variable_value(" + scope_name + ", " + JSON.stringify(node.id) + ")"
		"Attribute": return "member_value(" + expression(node.value) + ", " + JSON.stringify(node.attr) + ")"
		"Subscript": return "item_value(" + expression(node.value) + ", " + expression(node.slice) + ")"
		"Compare": return comparison(node, 0, expression(node.left))
		"BoolOp": return lazy_operands(node, "story_truth")
		"IfExp": return "(" + expression(node.body) + " if story_truth(" + expression(node.test) + ") else " + expression(node.orelse) + ")"
		"Call":
			var arguments: Array[String] = []
			for argument in node.args: arguments.append(expression(argument))
			if not node.keywords.is_empty(): errors.append("Actor condition calls do not accept keyword arguments."); return "null"
			if node.func.get("type") == "Name":
				var name: String = node.func.id
				if name == "len" and arguments.size() == 1 or name == "abs" and arguments.size() == 1 or name == "bool" and arguments.size() <= 1:
					return "pure_value(" + JSON.stringify(name) + ", [" + ", ".join(arguments) + "])"
			if node.func.get("type") == "Attribute":
				var method: String = node.func.attr
				if method == "get" and arguments.size() in [1, 2] or method in ["strip", "lower", "upper", "capitalize"] and arguments.is_empty():
					return "pure_method(" + expression(node.func.value) + ", " + JSON.stringify(method) + ", [" + ", ".join(arguments) + "])"
			errors.append("Actor condition calls require a pure supported data operation or an authored native controller.")
			return "null"
	return super.expression(node)

func comparison(node: Dictionary, index: int, left: String) -> String:
	expression_serial += 1
	var lhs := "comparison_left_" + str(expression_serial)
	var rhs := "comparison_right_" + str(expression_serial)
	var result := "comparison_value(" + JSON.stringify(node.ops[index].type) + ", " + lhs + ", " + rhs + ")"
	if index + 1 < node.ops.size(): result += " and " + comparison(node, index + 1, rhs)
	return "(func(" + lhs + "): return (func(" + rhs + "): return " + result + ").call(" + expression(node.comparators[index]) + ")).call(" + left + ")"
