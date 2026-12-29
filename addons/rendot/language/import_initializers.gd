@tool
extends RefCounted
## Import-only lowering with unchanged line numbers for source diagnostics.
static func valid_image_name(name: String) -> bool:
	return not name.is_empty() and RegEx.create_from_string("^[\\p{L}\\p{M}\\p{N}_. -]+$").search(name) != null

static func image_registration(node: Dictionary, copy: bool) -> Dictionary:
	var fields := ["old", "new"] if copy else ["name", "d"]
	if node.args.size() > 2: return {"error":"Image registration accepts two arguments."}
	var options := {}
	for index in node.args.size(): options[fields[index]] = node.args[index]
	for keyword in node.keywords:
		if keyword.arg not in fields or options.has(keyword.arg): return {"error":"Unknown or duplicate image argument: " + str(keyword.arg)}
		options[keyword.arg] = keyword.value
	for field in fields:
		if not options.has(field): return {"error":"Missing image argument: " + field}
		if field == "d":
			if options.d.type == "Constant" and options.d.value == null: return {"error":"An image requires a displayable."}
			continue
		var name := preload("res://addons/rendot/runtime/stage_calls.gd").literal_name(options[field])
		if not valid_image_name(name):
			return {"error":"Use a literal image name or tuple for " + field + "."}
		options[field] = name
	return options

static func registered_copy(call: Dictionary, target: String) -> Dictionary:
	if call.args.size() + call.keywords.size() != 1 or not call.keywords.is_empty() and call.keywords[0].arg != "name":
		return {"error":"Expected a single registered image name."}
	var source := preload("res://addons/rendot/runtime/stage_calls.gd").literal_name(call.args[0] if not call.args.is_empty() else call.keywords[0].value)
	if source.is_empty(): return {"error":"Image registration requires a literal source name."}
	return {"old":source, "new":target, "exact":true}

# Specialize static registration tables without calling source functions. Only
# pure expressions over the current row are evaluated. Displayables remain ASTs.
const Parser = preload("res://addons/rendot/language/expression_parser.gd")
const Values = preload("res://addons/rendot/language/expressions.gd")

static func image_argument(node: Dictionary, scope: Dictionary, evaluator: Values) -> Dictionary:
	if node.type == "Constant": return node
	if node.type in ["List", "Tuple"]:
		var sequence := node.duplicate()
		sequence.elts = node.elts.map(func(item): return image_argument(item, scope, evaluator))
		return sequence
	if node.type == "Call" and (evaluator.call_name(node.func) in Values.CONSTRUCTORS or evaluator.call_name(node.func) in ["renpy.get_registered_image", "ParameterizedText", "renpy.ParameterizedText", "LayeredImageProxy", "LayeredImage", "Attribute", "Always", "Condition", "ConditionGroup"]):
		return image_call(node, scope, evaluator)
	var value = evaluator.eval_node(node, scope)
	if value is Array or value is Dictionary: evaluator.fail("Use scalar fields or a tuple of image name components.")
	return Parser.constant(value)

static func image_call(node: Dictionary, scope: Dictionary, evaluator: Values) -> Dictionary:
	var call := node.duplicate()
	call.args = node.args.map(func(item): return image_argument(item, scope, evaluator))
	call.keywords = []
	for option: Dictionary in node.keywords:
		call.keywords.append(option.merged({"value":image_argument(option.value, scope, evaluator)}, true))
	return call

static func image_loop(body: Array, target: Dictionary, source: Dictionary) -> Dictionary:
	if body.is_empty() or not body[0].text.begins_with("renpy."): return {}
	var evaluator := Values.new()
	var calls := []
	for row in body:
		var parser := Parser.new()
		var node := parser.parse(row.text)
		if row.indent != body[0].indent or not parser.error.is_empty() or node.type != "Call" or evaluator.call_name(node.func) not in ["renpy.image", "renpy.copy_images"]: return {}
		calls.append(node)
	var items := Values.Operations.builtin("list", [evaluator.eval_node(source, {})], {})
	if items.has("error") or not evaluator.error.is_empty(): return {"error":"Image registration loops require a constant collection."}
	if items.value.size() * calls.size() > 4096: return {"error":"Split registration tables exceeding 4096 calls."}
	var scope := {}
	var commands := []
	for item in items.value:
		evaluator.assign(target, item, scope)
		if not evaluator.error.is_empty(): return {"error":evaluator.error}
		if scope.values().any(func(value): return value is Array or value is Dictionary):
			return {"error":"Unpack registration tables into individual scalar fields."}
		for index in calls.size():
			var bound := image_call(calls[index], scope, evaluator)
			if not evaluator.error.is_empty(): return {"error":evaluator.error}
			commands.append({"node":bound, "line":body[index].line})
	return {"commands":commands, "bindings":scope}

static func stage_layer(node: Dictionary) -> Dictionary:
	const FIELDS := ["layer", "above", "below", "menu_clear", "sticky"]
	if node.args.size() > FIELDS.size(): return {"error":"Too many renpy.add_layer arguments."}
	var options := {}
	for index in node.args.size(): options[FIELDS[index]] = node.args[index]
	for keyword in node.keywords:
		if keyword.arg not in FIELDS or options.has(keyword.arg): return {"error":"Unknown or duplicate layer option: " + str(keyword.arg)}
		options[keyword.arg] = keyword.value
	for field in options:
		var argument: Dictionary = options[field]
		if argument.get("type") != "Constant": return {"error":"renpy.add_layer requires literal settings."}
		options[field] = argument.value
	if (options.get("above") == null) == (options.get("below") == null): return {"error":"Set exactly one of above or below in renpy.add_layer."}
	for field in ["layer", "above", "below"]:
		var value = options.get(field)
		if field != "layer" and value == null: continue
		if not value is String or not value.is_valid_identifier(): return {"error":"Expected a layer identifier for " + field + "."}
	if not options.get("menu_clear", true) is bool or options.get("sticky") != null and not options.sticky is bool:
		return {"error":"Use Boolean menu_clear and Boolean or None sticky."}
	return options

static func canvas_fov(node: Dictionary) -> float:
	var value = null
	if node.args.size() == 3 and node.keywords.is_empty(): value = node.args[2].get("value")
	elif node.args.size() == 2 and node.keywords.size() == 1 and node.keywords[0].arg == "fov": value = node.keywords[0].value.get("value")
	elif node.args.size() == 2 and node.keywords.is_empty(): return 75.0
	return float(value) if (value is float or value is int) and value > 0 and value < 180 else 0.0

static func movement_family(node: Dictionary) -> Dictionary:
	const ATL = preload("res://addons/rendot/presentation/atl.gd")
	const FIELDS := ["prefix", "delay", "time_warp", "in_time_warp", "out_time_warp", "old", "layers"]
	if node.args.size() > FIELDS.size(): return {"error": "Too many movement family arguments."}
	var options := {}
	for index in node.args.size(): options[FIELDS[index]] = node.args[index]
	for keyword in node.keywords:
		if keyword.arg not in FIELDS or options.has(keyword.arg): return {"error": "Unknown or duplicate movement option: " + str(keyword.arg)}
		options[keyword.arg] = keyword.value
	var prefix = options.get("prefix", {}).get("value")
	if not prefix is String or not prefix.is_valid_identifier(): return {"error": "A movement family requires a literal identifier prefix."}
	var duration = options.get("delay", {}).get("value")
	if not (duration is int or duration is float) or not is_finite(duration) or duration < 0:
		return {"error": "A movement family requires a literal finite non-negative delay."}
	var common := [str(duration)]
	if options.has("old"):
		var old = options.old.get("value")
		if not old is bool: return {"error": "A movement family requires a Boolean old option."}
		common.append("old=True" if old else "old=False")
	if options.has("layers"):
		var names := []
		if options.layers.type not in ["List", "Tuple"]: return {"error": "A movement family requires a literal layer list."}
		for entry in options.layers.elts:
			if not entry.get("value") is String or entry.value.is_empty(): return {"error": "Expected a movement layer name."}
			names.append(entry.value)
		common.append("layers=" + JSON.stringify(names))
	var curves := {}
	for key in ["time_warp", "in_time_warp", "out_time_warp"]:
		if not options.has(key): continue
		var option: Dictionary = options[key]
		if option.type == "Constant" and option.get("value") == null: continue
		if option.type != "Attribute" or option.value.get("id") != "_warper" or option.attr not in ATL.CURVES:
			return {"error": "Movement families support built-in _warper curves only."}
		curves[key] = JSON.stringify(option.attr)
	if curves.has("time_warp"): common.append("time_warp=" + curves.time_warp)
	var declarations := PackedStringArray(["define %s = MoveTransition(%s)" % [prefix, ", ".join(common)]])
	for phase in ["in", "out"]:
		var keyword := "enter" if phase == "in" else "leave"
		for edge in ["left", "right", "top", "bottom"]:
			var axis := "x" if edge in ["left", "right"] else "y"
			var sign := 0 if edge in ["left", "top"] else 1
			var values := common.duplicate()
			values.append("%s=Transform(%spos=%d.0, %sanchor=%d.0)" % [keyword, axis, sign, axis, 1 - sign])
			if curves.has(phase + "_time_warp"): values.append(keyword + "_time_warp=" + curves[phase + "_time_warp"])
			declarations.append("define %s%s%s = MoveTransition(%s)" % [prefix, phase, edge, ", ".join(values)])
	return {"declarations": declarations}

static func achievement(node: Dictionary) -> Dictionary:
	var options := {}
	if node.args.size() > 1: return {}
	if not node.args.is_empty():
		if node.args[0].type != "Constant": return {}
		options.name = node.args[0].value
	for keyword in node.keywords:
		if keyword.arg not in ["name", "steam", "steam_stat", "stat_max"] or options.has(keyword.arg) or keyword.value.type != "Constant": return {}
		options[keyword.arg] = keyword.value.value
	var id = options.get("name")
	var maximum = options.get("stat_max", 1)
	if not id is String or not id.is_valid_ascii_identifier(): return {}
	if not maximum is int or maximum < 1 or maximum > 2147483647: return {}
	if not options.get("steam", "") is String or not options.get("steam_stat", "") is String: return {}
	return options

static func console_setting(source: String) -> bool:
	var found := RegEx.create_from_string("^config\\.console\\s*=\\s*(True|False)$").search(source)
	return found != null

static func variants(source: String) -> String:
	var lines := source.split("\n")
	var rows := preload("res://addons/rendot/language/source_document.gd").rows(source)
	for index in rows.size() - 1:
		var row: Dictionary = rows[index]
		var next: Dictionary = rows[index + 1]
		if row.text != "@gui.variant" or row.indent != next.indent: continue
		var declaration := RegEx.create_from_string("^def ([A-Za-z_][A-Za-z_0-9]*)\\(\\s*\\):$").search(next.text)
		if declaration == null: continue
		lines[row.line - 1] = ""
		lines[next.line - 1] = " ".repeat(next.indent) + "if renpy.variant(" + JSON.stringify(declaration.get_string(1)) + "):"
	return "\n".join(lines)

static func export_call(node: Dictionary) -> bool:
	if node.get("type") != "Call" or not node.keywords.is_empty(): return false
	var name := preload("res://addons/rendot/language/expressions.gd").new().call_name(node.func)
	if name == "build.documentation": return not node.args.is_empty() and node.args.all(func(arg): return arg.type == "Constant" and arg.value is String)
	if name in ["build.classify", "build.classify_renpy"]: return node.args.size() == 2 and node.args.all(func(arg): return arg.type == "Constant")
	return false

static func search_directory(node: Dictionary) -> String:
	if node.get("type") != "Call" or node.args.size() != 1 or not node.keywords.is_empty(): return ""
	var names := preload("res://addons/rendot/language/expressions.gd").new()
	if names.call_name(node.func) != "config.searchpath.append": return ""
	var value: Dictionary = node.args[0]
	# The SDK lesson uses a path relative to the tutorial project directory.
	if value.get("type") == "Constant" and value.value == "../launcher/game/fonts": return "launcher/game/fonts"
	if value.get("type") != "BinOp" or value.op.type != "Add" or names.call_name(value.left) != "config.renpy_base": return ""
	if value.right.get("type") != "Constant" or not value.right.value is String: return ""
	var directory: String = value.right.value.trim_prefix("/")
	if directory.is_empty() or directory.is_absolute_path() or ".." in directory.split("/") or "\\" in directory: return ""
	return directory

const MathFunctions = preload("res://addons/rendot/runtime/math_functions.gd")
static var math_module := RegEx.create_from_string("^import\\s+math(?:\\s+as\\s+([a-zA-Z_]\\w*))?$")
static var math_members := RegEx.create_from_string("^from\\s+math\\s+import\\s+(.+)$")
static var math_member := RegEx.create_from_string("^([a-zA-Z_]\\w*)(?:\\s+as\\s+([a-zA-Z_]\\w*))?$")

static func math_import(text: String) -> Dictionary:
	var module := math_module.search(text)
	var members := math_members.search(text)
	if not module and not members: return {}
	var calls := {}
	var values := {}
	var names := {}
	if module:
		var alias := module.get_string(1)
		if alias.is_empty(): alias = "math"
		if not alias.is_valid_identifier(): return {}
		values[alias] = MathFunctions.CONSTANTS
		names[alias] = "math"
		for function in MathFunctions.ARITY: calls[alias + "." + function] = function
		return {"calls": calls, "values": values, "names": names}
	for item in members.get_string(1).split(","):
		var match_name := math_member.search(item.strip_edges())
		if not match_name: return {}
		var op := match_name.get_string(1)
		var name := match_name.get_string(2)
		if name.is_empty(): name = op
		if not name.is_valid_identifier() or names.has(name): return {}
		names[name] = op
		if op in MathFunctions.CONSTANTS: values[name] = MathFunctions.CONSTANTS[op]
		elif op in MathFunctions.ARITY: calls[name] = op
		else: return {}
	return {"calls": calls, "values": values, "names": names}
