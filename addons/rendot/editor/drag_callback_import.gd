@tool
extends "res://addons/rendot/editor/gd_expression_writer.gd"
## Convert simple named drag callbacks to methods on their owning screen.
## Unsupported definitions remain visible to the normal migration diagnostics.
const Document = preload("res://addons/rendot/language/source_document.gd")
const Compiler = preload("res://addons/rendot/language/native_compiler.gd")
const Headers = preload("res://addons/rendot/editor/persistent_helper_import.gd")
const ARITY := {"activated": 1, "dragging": 1, "dragged": 2, "dropped": 2, "clicked": 1, "drag_joined": 1,
	"snapped": 4, "drop_allowable": 2, "drag_offscreen": 2, "hovered": 0, "unhovered": 0, "alternate": 0}
const ACCESS := {"drag_name": "drag_name", "x": "position.x", "y": "position.y", "w": "size.x", "h": "size.y",
	"drag_group": "drag_group", "draggable": "draggable", "droppable": "droppable"}
static var header := RegEx.create_from_string(r"^def\s+([a-zA-Z_]\w*)\s*\(([^()]*)\)\s*:$")
var candidates := {}
var locations := {}
var locals := {}
var globals := {}
var pure := false

func collect(sources: Dictionary) -> void:
	var counts := {}
	for path in sources:
		var rows := Document.rows(sources[path])
		var top := -1
		for index in rows.size():
			var row: Dictionary = rows[index]
			if row.indent == 0:
				top = rows[index + 1].indent if Headers.initializer.search(row.text) and index + 1 < rows.size() else -1
			if top <= 0 or row.indent != top: continue
			var found := Headers.definition.search(row.text)
			if found == null: found = Headers.binding.search(row.text)
			if found == null: continue
			var key := found.get_string(1)
			counts[key] = counts.get(key, 0) + 1
			var match_header := header.search(row.text)
			if match_header == null or rows[index - 1].text.begins_with("@"): continue
			var end := index + 1
			while end < rows.size() and rows[end].indent > top: end += 1
			candidates[key] = {"path": path, "line": row.line, "parameters": match_header.get_string(2), "indent": top, "rows": rows.slice(index + 1, end)}
	for key in candidates.keys():
		if counts[key] != 1: candidates.erase(key)

func bind(name: String, event: String, root: Control) -> String:
	if not candidates.has(name) or not ARITY.has(event): return ""
	var source: Dictionary = candidates[name]
	var params := PackedStringArray()
	locals.clear()
	globals.clear()
	errors.clear()
	pure = event in ["drag_joined", "drop_allowable", "drag_offscreen"]
	for part in source.parameters.split(",", false):
		var parameter: String = part.strip_edges()
		if not parameter.is_valid_identifier() or locals.has(parameter): return ""
		locals[parameter] = "input" + str(params.size())
		params.append(locals[parameter])
	if params.size() != ARITY[event] and not (event == "clicked" and params.is_empty()): return ""
	var compiler := Compiler.new()
	compiler.program = {"expressions": {}, "transforms": {}, "definitions": {}}
	compiler.file = source.path
	compiler.rows = source.rows.duplicate(true)
	for row in compiler.rows:
		if row.text.contains("__rendot_drag_return") or row.get("incomplete", false): return ""
		if row.text == "return" or row.text.begins_with("return "):
			var value := str(row.text).trim_prefix("return").strip_edges()
			row.text = "__rendot_drag_return = " + ("None" if value.is_empty() else "(" + value + ")")
		elif row.text.begins_with("global "):
			for part in row.text.trim_prefix("global ").split(","):
				var key: String = part.strip_edges()
				if not key.is_valid_identifier() or locals.has(key): return ""
				globals[key] = true
			row.text = "pass"
	var body := compiler.python_children(source.indent)
	if body.is_empty() or compiler.cursor != compiler.rows.size() or not compiler.issues.is_empty(): return ""
	var code := block(body, "\t")
	# Python locals are scoped to the whole callback, including branches.
	var declarations := ""
	for local in locals.values():
		if local.begins_with("local"): declarations += "\tvar " + local + "\n"
	code = declarations + code
	if not errors.is_empty(): return ""
	if event == "clicked" and params.is_empty(): params.append("_item")
	var method := "_drag_callback_" + name + "_" + event
	var methods: Dictionary = root.get_meta("rendot_drag_methods", {})
	methods[method] = "\nfunc " + method + "(" + ", ".join(params) + "):\n" + code
	root.set_meta("rendot_drag_methods", methods)
	locations.get_or_add(source.path, {})[source.line] = name
	return method

func block(body: Array, indent: String) -> String:
	var code := ""
	for statement in body:
		match statement.type:
			"If":
				code += indent + "if " + condition(statement.test) + ":\n" + block(statement.body, indent + "\t")
				if not statement.orelse.is_empty(): code += indent + "else:\n" + block(statement.orelse, indent + "\t")
			"Assign":
				if statement.targets.size() != 1: errors.append("assignment"); continue
				var target: Dictionary = statement.targets[0]
				var value := expression(statement.value)
				if target.get("id") == "__rendot_drag_return":
					code += indent + "return " + value + "\n"
				elif not pure and (target.type == "Name" and globals.has(target.id) or target.type == "Attribute" and target.value.get("id") == "store"):
					var field: String = target.get("id", target.get("attr", ""))
					if field.begins_with("_") or field in ["persistent", "config", "store", "renpy", "gui", "preferences"]: errors.append("target"); continue
					code += indent + 'if not write_drag_value(' + JSON.stringify(field) + ', ' + value + '): return null\n'
				elif target.type == "Name" and not globals.has(target.id):
					if not locals.has(target.id):
						locals[target.id] = "local" + str(locals.size())
					code += indent + locals[target.id] + " = " + value + "\n"
				else: errors.append("target")
			"Expr":
				var call: Dictionary = statement.value
				if call.get("id") == "pass": code += indent + "pass\n"; continue
				if pure or call.type != "Call" or call.func.get("attr") not in ["snap", "top", "bottom"]:
					errors.append("operation"); continue
				var args := PackedStringArray()
				for arg in call.args: args.append(expression(arg))
				if call.func.attr == "snap":
					if args.size() == 2 and call.keywords.size() == 1 and call.keywords[0].arg == "delay":
						args.append(expression(call.keywords[0].value))
					elif args.size() not in [2, 3] or not call.keywords.is_empty(): errors.append("snap"); continue
				elif not args.is_empty() or not call.keywords.is_empty(): errors.append("ordering"); continue
				code += indent + expression(call.func.value) + "." + call.func.attr + "(" + ", ".join(args) + ")\n"
			_: errors.append("statement")
	if code.is_empty(): errors.append("empty")
	return code

func expression(node: Dictionary) -> String:
	match node.get("type"):
		"Name":
			if locals.has(node.id): return locals[node.id]
			if globals.has(node.id): return 'read_context(player.vm.variables, ' + JSON.stringify(node.id) + ')'
		"Attribute":
			if node.value.get("id") == "store": return 'read_context(player.vm.variables, ' + JSON.stringify(node.attr) + ')'
			if ACCESS.has(node.attr):
				var value: String = expression(node.value) + "." + ACCESS[node.attr]
				return "int(" + value + ")" if node.attr in ["x", "y", "w", "h"] else value
		"Call":
			if node.func.get("attr") == "get_child_by_name" and node.args.size() == 1 and node.keywords.is_empty():
				return expression(node.func.value) + ".get_child_by_name(" + expression(node.args[0]) + ")"
		"Constant", "Subscript", "List", "Tuple", "Dict", "IfExp", "Compare", "BinOp", "BoolOp", "UnaryOp":
			return super.expression(node)
	errors.append("expression")
	return "null"
