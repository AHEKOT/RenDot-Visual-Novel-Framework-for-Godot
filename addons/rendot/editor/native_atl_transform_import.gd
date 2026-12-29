@tool
extends RefCounted
## Resolve named source ATL at import; only native tracks leave this reader.
const Expr = preload("res://addons/rendot/language/expression_parser.gd")
const Evaluator = preload("res://addons/rendot/language/expressions.gd")
const BUILTINS := ["left", "center", "right", "truecenter"]
var program: Dictionary
var values
var error := ""
var included: Array = []
var count := 0

func fail(message: String) -> void:
	if error.is_empty(): error = message

func node(source) -> Dictionary:
	if source is Dictionary: return source
	if program.get("expressions", {}).has(str(source)): return program.expressions[str(source)]
	var parser := Expr.new(); var result := parser.parse(str(source))
	if not parser.error.is_empty(): fail(parser.error)
	return result

func evaluate(source, scope: Dictionary):
	var evaluator := Evaluator.new()
	var value = evaluator.eval_node(node(source), scope)
	if not evaluator.error.is_empty(): fail("Named ATL requires pure import-time values: " + evaluator.error)
	return value

static func name_of(expression: Dictionary) -> String:
	if expression.get("type") == "Name": return expression.id
	if expression.get("type") == "Call" and expression.func.get("type") == "Name": return expression.func.id
	return ""

static func has_references(value, expressions: Dictionary) -> bool:
	if value is Dictionary: return value.values().any(func(child): return has_references(child, expressions))
	if value is Array: return value.any(func(child): return has_references(child, expressions))
	if value is String and expressions.has(value):
		return not name_of(expressions[value]).is_empty()
	return false

func bind(expression: Dictionary, caller: Dictionary) -> Dictionary:
	var name := name_of(expression)
	if name.is_empty() or not values.named_atl.has(name): fail("Unknown named ATL transform: " + name); return {}
	if values.atl_errors.has(name): fail(values.atl_errors[name]); return {}
	var definition: Dictionary = values.named_atl[name]
	var parameters: Array = definition.get("parameters", [])
	var args: Array = expression.get("args", [])
	if args.size() > parameters.size(): fail("Too many transform parameters: " + name); return {}
	var supplied := {}
	for index in args.size(): supplied[parameters[index].name] = evaluate(args[index], caller)
	for keyword in expression.get("keywords", []):
		if supplied.has(keyword.arg) or not parameters.any(func(parameter): return parameter.name == keyword.arg): fail("Invalid transform parameter: " + str(keyword.arg)); return {}
		supplied[keyword.arg] = evaluate(keyword.value, caller)
	var scope: Dictionary = values.context.duplicate(true)
	scope.merge(values.atl_defaults.get(name, {}).duplicate(true), true)
	scope.merge(supplied, true)
	for parameter in parameters:
		if parameter.required and not supplied.has(parameter.name): fail("Missing transform parameter: " + parameter.name); return {}
	if scope.get("child") != null and parameters.any(func(parameter): return parameter.name == "child"):
		fail("Child-bound transforms require native scene composition: " + name); return {}
	if name not in included: included.append(name)
	return {"name": name, "scope": scope, "block": definition.atl}

func builtin(name: String) -> Dictionary:
	var properties := [["xalign", Expr.constant({"left": 0.0, "center": 0.5, "right": 1.0, "truecenter": 0.5}[name])], ["yalign", Expr.constant(0.5 if name == "truecenter" else 1.0)]]
	return {"type": "RawBlock", "fields": {"statements": [{"type": "RawMultipurpose", "fields": {"warper": null, "duration": null, "properties": properties, "expressions": [], "revolution": null}}]}}

func resolve_reference(source, scope: Dictionary, chain: Array) -> Dictionary:
	var expression := node(source); var name := name_of(expression)
	if name in BUILTINS and not values.named_atl.has(name) and not values.context.has(name) and expression.get("type") == "Name":
		return {"name": name, "scope": scope, "block": builtin(name)}
	if name in chain or chain.size() >= 32: fail("Named ATL dependencies must be acyclic and at most 32 transforms deep: " + name); return {}
	return bind(expression, scope)

func static_properties(source, scope: Dictionary, chain: Array) -> Array:
	var binding := resolve_reference(source, scope, chain)
	if binding.is_empty(): return []
	var result := []
	# Match source ATLTransform.properties: direct zero-duration interpolation
	# statements only. An included child block is not an interpolation target.
	for statement in binding.block.get("fields", {}).get("statements", []):
		count += 1
		if count > 8192: fail("Named ATL expansion exceeds 8192 statements."); return []
		var fields: Dictionary = statement.get("fields", {})
		if statement.get("type") != "RawMultipurpose" or not fields.get("expressions", []).is_empty() or fields.get("revolution") != null or fields.get("warper") != null and evaluate(fields.duration, binding.scope) != 0:
			fail("ATL interpolation targets require direct static transform properties: " + binding.name); return []
		for pair in fields.get("properties", []): result.append([pair[0], Expr.constant(evaluate(pair[1], binding.scope))])
	return result

func expand(block: Dictionary, scope: Dictionary, chain: Array = [], depth := 0) -> Dictionary:
	var result := block.duplicate(true)
	if depth > 32: fail("Named ATL block nesting exceeds 32 levels."); return result
	var statements := []
	for statement in block.get("fields", {}).get("statements", []):
		count += 1
		if count > 8192: fail("Named ATL expansion exceeds 8192 statements."); break
		if not error.is_empty(): break
		var item: Dictionary = statement.duplicate(true)
		var fields: Dictionary = item.get("fields", {})
		match item.type:
			"RawBlock": item = expand(item, scope, chain, depth + 1)
			"RawParallel":
				var branches := []
				for branch in fields.blocks: branches.append(expand(branch, scope, chain, depth + 1))
				fields.blocks = branches
			"RawOn":
				for event in fields.handlers: fields.handlers[event] = expand(fields.handlers[event], scope, chain, depth + 1)
			"RawRepeat":
				if fields.repeats != null: fields.repeats = Expr.constant(evaluate(fields.repeats, scope))
			"RawMultipurpose":
				var expressions: Array = fields.get("expressions", [])
				var expression_name := name_of(node(expressions[0][0])) if expressions.size() == 1 else ""
				var named: bool = not expression_name.is_empty() and (values.named_atl.has(expression_name) or not scope.has(expression_name))
				if fields.get("warper") == null and fields.properties.is_empty() and named:
					if expressions[0][1] != null: fail("Named ATL child transitions require native scene adaptation."); break
					var binding := resolve_reference(expressions[0][0], scope, chain)
					if not binding.is_empty(): item = expand(binding.block, binding.scope, chain + [binding.name], depth + 1)
				else:
					var properties := []
					for pair in fields.properties: properties.append([pair[0], Expr.constant(evaluate(pair[1], scope))])
					if fields.get("warper") != null or not properties.is_empty():
						for pair in expressions:
							if pair[1] != null: fail("ATL interpolation target transitions require native adaptation.")
							properties.append_array(static_properties(pair[0], scope, chain))
						fields.expressions = []
					else:
						for pair in expressions:
							pair[0] = Expr.constant(evaluate(pair[0], scope))
							if pair[1] != null:
								pair[1] = Expr.constant(evaluate(pair[1], scope))
					fields.properties = properties
					if fields.get("duration") != null: fields.duration = Expr.constant(evaluate(fields.duration, scope))
		statements.append(item)
	result.fields.statements = statements
	return result
