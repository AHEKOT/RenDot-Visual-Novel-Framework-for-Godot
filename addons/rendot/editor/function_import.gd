@tool
extends RefCounted
## Emit only fixed GDScript templates. Expressions stay data for the story evaluator.
const Document = preload("res://addons/rendot/language/source_document.gd")
const Compiler = preload("res://addons/rendot/language/native_compiler.gd")
const Headers = preload("res://addons/rendot/editor/persistent_helper_import.gd")
const Records = preload("res://addons/rendot/editor/record_import.gd")
const Names = Records.Names
const RETURN := "__rendot_function_return"
static var header := RegEx.create_from_string("^def +(" + Headers.IDENTIFIER + ")\\s*(\\([\\s\\S]*\\))\\s*:$")
var globals := {}
var locals := {}
var expressions := []
var valid := true
const RegexImport = preload("res://addons/rendot/editor/regex_import.gd")
const Factory = preload("res://addons/rendot/runtime/record_factory.gd")
var regex: RegexImport
var patterns := {}
var known := {}
var captures := ""
var groups := []
var callback_groups := {}
var writes_store := false
var parameters := []
var loops := 0
var language := false

static func available(name: String) -> bool:
	return name.is_valid_identifier() and not name.begins_with("__") and name not in Records.RESERVED and name not in Names.BUILTIN_ARITIES and name not in Names.CONSTRUCTORS and name not in Records.API.SOURCE_NAMES

# A print-only lint hook is development code. Keep the block for normal
# diagnostics if anything else can refer to the function or callback list.
static func exclude_lint_stats(scripts: Dictionary, issues: Array) -> void:
	var owners := scripts.keys().filter(func(path): return "lint_stats_callbacks" in scripts[path])
	if owners.size() != 1: return
	var path: String = owners[0]
	var source: String = scripts[path]
	if not path.ends_with(".rpy") or path.begins_with("tl/") or source.count("lint_stats_callbacks") != 1: return
	for block in Document.blocks(source):
		if not Headers.initializer.search(block.header) or "lint_stats_callbacks" not in block.text: continue
		var rows := Document.rows(block.text)
		for i in range(1, rows.size() - 2):
			if rows[i].indent != rows[1].indent or not rows[i].text.begins_with("def "): continue
			var hook := preload("res://addons/rendot/language/source_pattern.gd").new()
			hook.literal_slots = ["_format"]
			hook.rows = rows.slice(i, i + 3)
			if not hook.take(0, "def _hook():"): continue
			if not hook.take(1, "print(_format)") and not hook.take(1, "print(_format.format(len(_items)))"): continue
			if not hook.take(0, "config.lint_stats_callbacks.append(_hook)"): continue
			var name: String = hook.bindings._hook
			if not available(name): return
			var reference := RegEx.create_from_string("\\b" + name + "\\b")
			if reference.search_all(source).size() != 2: return
			for other in scripts:
				if other != path and name in scripts[other] and reference.search(scripts[other]): return
			var lines := source.split("\n")
			var start: int = block.line + rows[i].line - 2
			for line in range(start, block.line + rows[i+2].end - 1): lines[line] = ""
			lines[start] = " ".repeat(rows[i].indent) + "pass"
			scripts[path] = "\n".join(lines)
			issues.append({"file":path, "line":start+1, "code":"development-source", "severity":"warning", "message":"Excluded Ren'Py lint statistics callback: " + name})
			return

static func scan(sources: Dictionary, native_calls: PackedStringArray) -> Dictionary:
	var result := {"signatures": {}, "locations": {}, "early": {}, "script": null}
	if not sources.values().any(func(source): return "def " in source): return result
	var counts := {}
	var candidates := {}
	var early := {}
	for path in sources:
		var rows := Document.rows(sources[path])
		var depth := -1
		var first := 0
		var in_function := false
		for index in rows.size():
			var row: Dictionary = rows[index]
			if row.indent == 0:
				first = row.line if row.text == "python early:" else 0
				depth = rows[index+1].indent if (first or Headers.initializer.search(row.text)) and index+1 < rows.size() and rows[index+1].indent > 0 else -1
			if row.indent == 0 or row.indent == depth:
				in_function = row.indent == depth and row.text.begins_with("def ")
			elif in_function:
				# A local assignment cannot replace a module-level function.
				if row.text.begins_with("global "):
					for part in row.text.substr(7).split(","):
						var key: String = part.strip_edges()
						counts[key] = counts.get(key, 0) + 1
				if row.text.begins_with("store."):
					var binding := Headers.binding.search(row.text)
					if binding: counts[binding.get_string(1)] = 2
				continue
			var declaration := Headers.definition.search(row.text)
			if not declaration: declaration = Headers.binding.search(row.text)
			if declaration:
				var key := declaration.get_string(1)
				counts[key] = counts.get(key, 0) + 1
			if row.indent != depth: continue
			if first: early.get_or_add(path, {}).get_or_add(first, []).append(row.line)
			var found := header.search(row.text)
			if not found or row.get("incomplete", false) or rows[index-1].indent == depth and rows[index-1].text.begins_with("@"): continue
			var name := found.get_string(1)
			if not available(name) or name in native_calls: continue
			var end := index + 1
			while end < rows.size() and rows[end].indent > depth: end += 1
			candidates[name] = {"file": path, "line": row.line, "arguments": found.get_string(2), "rows": rows.slice(index+1, end), "indent": depth}
	var methods := ""
	var dispatch := ""
	var regexes := RegexImport.new()
	regexes.collect(sources, counts, candidates)
	var used := {}
	var converted := {}
	var pure := {}
	var groups_by_function := {}
	# Emit leaves before callers. Unresolved and recursive call graphs stay blocked.
	var pending := candidates.keys()
	while not pending.is_empty():
		var retry := []
		for name in pending:
			if counts[name] != 1: continue
			var entry: Dictionary = candidates[name]
			var signature := Records.signature(entry.arguments)
			if signature.is_empty() or not signature.parameters.all(available): continue
			var method := "helper_" + str(result.signatures.size())
			var writer = new()
			writer.known = pure
			writer.callback_groups = groups_by_function
			writer.regex = regexes
			writer.parameters = signature.parameters
			if regexes.callbacks.has(name) and signature.parameters.size() == 1: writer.captures = signature.parameters[0]
			var code: String = writer.convert(entry, signature, method)
			if code.is_empty():
				retry.append(name)
				continue
			methods += code
			dispatch += "\t\t" + JSON.stringify(name) + ": return " + method + "(runner, scope)\n"
			result.signatures[name] = signature
			if not writer.writes_store:
				pure[name] = signature
				groups_by_function[name] = writer.groups
			result.locations.get_or_add(entry.file, {})[entry.line] = "function:" + name
			used.merge(writer.patterns)
			for row in entry.rows: converted.get_or_add(entry.file, {})[row.line] = true
		if retry.size() == pending.size(): break
		pending = retry
	result.regex_edits = regexes.replacements(used, converted)
	if methods.is_empty(): return result
	# A mixed early block still needs its own migration diagnostic.
	for path in early:
		for line in early[path]:
			if early[path][line].all(func(n): return result.locations.get(path, {}).has(n)):
				result.early.get_or_add(path, []).append(line)
	var script := GDScript.new()
	script.source_code = '@tool\nextends "res://addons/rendot/runtime/imported_functions.gd"\n\nconst SIGNATURES := ' + var_to_str(result.signatures) + '\n\nfunc signatures() -> Dictionary:\n\treturn SIGNATURES\n\nfunc call_names() -> PackedStringArray:\n\treturn PackedStringArray(' + JSON.stringify(result.signatures.keys()) + ')\n\nfunc execute(name: String, runner, scope: Dictionary):\n\tmatch name:\n' + dispatch + '\treturn null\n' + methods
	if script.reload() == OK and script.can_instantiate(): result.script = script
	return result

func convert(entry: Dictionary, signature: Dictionary, method: String) -> String:
	var compiler := Compiler.new()
	compiler.program = {"expressions": {}, "transforms": {}, "definitions": {}}
	compiler.file = entry.file
	compiler.rows = entry.rows.duplicate(true)
	if compiler.rows.is_empty(): return ""
	var depth: int = compiler.rows[0].indent
	if Records.docstring(compiler.rows[0]): compiler.rows.pop_front()
	var declarations := true
	for row in compiler.rows:
		if row.text.contains(RETURN) or row.get("incomplete", false) or row.indent < depth: return ""
		if row.text.begins_with("global "):
			if not declarations or row.indent != depth: return ""
			for part in row.text.substr(7).split(","):
				var key: String = part.strip_edges()
				if not available(key) or key in signature.parameters or key.begins_with("_"): return ""
				globals[key] = true
			row.text = "pass"
		else: declarations = false
		# The statement reader lowers list.append(x) to += [x]. Only an
		# actual assignment makes the name local throughout the function.
		if row.text.contains("="):
			var tokens := Records.Parser.new().lex(row.text)
			if tokens.size() >= 2 and (tokens[1].text == "=" or tokens[1].text in Compiler.AUGMENT_OPERATORS) and not globals.has(tokens[0].text):
				locals[tokens[0].text] = true
		if row.text == "return" or row.text.begins_with("return "):
			var value := str(row.text).trim_prefix("return").strip_edges()
			row.text = RETURN + " = " + ("None" if value.is_empty() else "(" + value + ")")
	var body := compiler.python_children(entry.indent, true)
	if body.is_empty() or compiler.cursor != compiler.rows.size() or not compiler.issues.is_empty(): return ""
	var code := block(body, "\t")
	if not valid: return ""
	signature.locals = locals.keys()
	if loops: code = "\tvar remaining := Operations.MAX_ITEMS\n" + code
	if language: code = '\tscope["__rendot_locale"] = runner.voice_locale\n' + code
	return "\nfunc " + method + "(runner, scope: Dictionary):\n\tconst DATA := " + var_to_str(expressions) + "\n\tvar ev = runner.expressions\n" + code + "\treturn null\n"

func substitution(node: Dictionary) -> String:
	var name: String = node.func.value.get("id", "")
	if name in locals or name in parameters or regex.imports.is_empty() or not node.keywords.is_empty(): return ""
	var pattern
	if name == "re" and node.args.size() == 3:
		pattern = RegexImport.literal(node.args[0])
	elif node.args.size() == 2 and regex.patterns.has(name) and not regex.patterns[name].get("unsafe", false):
		pattern = regex.patterns[name].pattern
	if not pattern is String: return ""
	var compiled := RegEx.new()
	if compiled.compile(pattern, false) != OK: return ""
	var replace: Dictionary = node.args[-2]
	var replacement := ""
	if replace.get("value") is String:
		var parts := RegexImport.replacement(replace.value, compiled.get_group_count())
		if parts.is_empty(): return ""
		replacement = var_to_str(parts)
	elif replace.get("id") in known and replace.id not in locals and replace.id not in parameters and known[replace.id].parameters.size() == 1:
		for group in callback_groups.get(replace.id, []):
			if group is int and (group < 0 or group > compiled.get_group_count()): return ""
			if group is String and group not in compiled.get_names(): return ""
		replacement = JSON.stringify(replace.id)
	else: return ""
	patterns[name] = true
	return "substitute(runner, %s, %s, %s)" % [JSON.stringify(pattern), replacement, expression(node.args[-1])]

func group_call(node: Dictionary) -> bool:
	return not captures.is_empty() and node.get("type") == "Call" and node.func.get("attr") == "group" and node.func.value.get("id") == captures and node.args.size() == 1 and node.keywords.is_empty() and node.args[0].get("type") == "Constant" and (node.args[0].value is int or node.args[0].value is String)

func expression(node: Dictionary) -> String:
	if node.get("type") == "Call" and node.func.get("attr") == "sub":
		var code := substitution(node)
		if code.is_empty(): valid = false
		return code
	if node.get("type") == "Call" and node.func.get("id") == "eval" and node.args.size() == 1 and node.keywords.is_empty() and group_call(node.args[0]) and node.args[0].args[0].value == 0:
		return "quoted_text(ev, " + expression(node.args[0]) + ")"
	if node.get("type") == "UnaryOp" and node.op.type == "Not":
		return "(not ev.truth(" + expression(node.operand) + "))"
	if node.get("type") == "Call" and node.func.get("id") == "isinstance" and node.args.size() == 2 and node.keywords.is_empty() and node.args[1].get("id") == "list":
		return "(" + expression(node.args[0]) + " is Array)"
	if not supported(node): valid = false
	expressions.append(node)
	return "ev.eval_node(DATA[%d], scope)" % (expressions.size()-1)

func supported(node) -> bool:
	if node is Array: return node.all(supported)
	if not node is Dictionary: return true
	match node.get("type"):
		"Constant": return true
		"Name": return available(node.id)
		"Attribute":
			if node.value.get("id") == "_preferences" and node.attr == "language":
				language = true
				node.clear()
				node.merge({"type":"Name", "id":"__rendot_locale"})
				return true
			return node.value.get("id") == "persistent" and not node.attr.begins_with("_")
		"Call":
			if group_call(node):
				var index: Dictionary = node.args[0]
				groups.append(index.value)
				node.clear()
				node.merge({"type":"Subscript", "value":{"type":"Name","id":captures}, "slice":index})
				return true
			if node.func.get("id") == "__" and node.args.size() == 1 and node.keywords.is_empty():
				node.func = {"type":"Attribute", "value":{"type":"Name","id":"text"}, "attr":"translate"}
				return supported(node.args)
			if node.func.type == "Attribute":
				var method: String = node.func.attr
				if method not in Names.Operations.VALUE_METHODS or not node.keywords.is_empty(): return false
				match method:
					"replace":
						if node.args.size() != 2: return false
					"join":
						if node.args.size() != 1: return false
					"get":
						if node.args.size() not in [1, 2]: return false
					"format": pass
					_:
						if not node.args.is_empty(): return false
				return supported(node.func.value) and supported(node.args)
			var name: String = node.func.get("id", "")
			if name in known and name not in locals and name not in parameters:
				return Factory.argument_error(name, known[name], node.args.size(), node.keywords.map(func(kw): return kw.arg)).is_empty() and supported(node.args) and node.keywords.all(func(kw): return supported(kw.value))
			return name in Names.BUILTIN_ARITIES and node.keywords.is_empty() and Names.Operations.builtin_shape(name, node.args.size(), []).is_empty() and supported(node.args)
		"BinOp", "BoolOp", "UnaryOp", "Compare":
			for key in node:
				if key not in ["op", "ops"] and not supported(node[key]): return false
			return true
		"IfExp", "Subscript", "Slice", "List", "Tuple", "Set", "Dict": return supported(node.values())
	return false

func block(body: Array, indent: String, looping := false) -> String:
	var code := ""
	for item in body:
		if item.type == "If":
			code += indent + "if ev.truth(" + expression(item.test) + "):\n" + block(item.body, indent + "\t", looping)
			if not item.orelse.is_empty(): code += indent + "else:\n" + block(item.orelse, indent + "\t", looping)
		elif item.type in ["While", "For"]:
			loops += 1
			var inner := indent + "\t"
			if item.type == "For":
				if not available(item.variable) or item.variable in globals: valid = false; return ""
				locals[item.variable] = true
				code += indent + "for item%d in loop_items(ev, %s):\n" % [loops, expression(item.iterable)]
				code += inner + "scope[%s] = item%d\n" % [JSON.stringify(item.variable), loops]
			else:
				code += indent + "while ev.truth(" + expression(item.test) + "):\n"
			code += inner + "remaining -= 1\n" + inner + 'if remaining < 0: return ev.fail("Function loop exceeds the native iteration limit.")\n'
			code += block(item.body, inner, true)
			code += indent + "if not ev.error.is_empty(): return null\n"
		elif looping and item.type in ["break", "continue"]: code += indent + item.type + "\n"
		elif item.type == "Expr" and item.value.get("type") == "Call" and item.value.func.get("attr") in ["pop", "extend"]:
			var call: Dictionary = item.value
			var key: String = call.func.value.get("id", "")
			if not available(key) or not call.keywords.is_empty() or key not in locals: valid = false; return ""
			if call.func.attr == "pop" and call.args.size() <= 1:
				code += indent + "remove_item(ev, %s, %s)\n" % [expression(call.func.value), expression(call.args[0]) if call.args.size() else "-1"]
			elif call.func.attr == "extend" and call.args.size() == 1:
				code += indent + 'ev.augment(%s, "Add", {"type":"Constant","value":loop_items(ev, %s)}, scope)\n' % [var_to_str(call.func.value), expression(call.args[0])]
			else: valid = false; return ""
			code += indent + "if not ev.error.is_empty(): return null\n"
		elif item.type == "Expr" and item.value.get("id") == "pass": code += indent + "pass\n"
		elif item.type == "Assign" and item.targets.size() == 1 or item.type == "AugAssign":
			var target: Dictionary = item.target if item.type == "AugAssign" else item.targets[0]
			var key: String = target.get("id", target.get("attr", ""))
			var value := expression(item.value)
			if target.type == "Name" and key == RETURN:
				code += indent + "return " + value + "\n"
				continue
			var owner := "scope"
			if target.type == "Name" and available(key):
				if key in globals: owner = "runner.variables"
				elif item.type == "Assign": locals[key] = true
			elif target.type == "Attribute" and target.value.get("id") == "persistent" and supported(target): owner = "runner.persistent"
			else: valid = false; return ""
			if owner != "scope" or item.type == "AugAssign" and key not in locals: writes_store = true
			if item.type == "AugAssign":
				expressions.append(target)
				code += indent + 'ev.augment(DATA[%d], "%s", {"type": "Constant", "value": %s}, %s)\n' % [expressions.size()-1, item.op.type, value, "runner.variables" if key in globals else "scope"]
			else:
				code += indent + 'ev.assign_member(%s, %s, %s)\n' % [owner, JSON.stringify(key), value]
			code += indent + "if not ev.error.is_empty(): return null\n"
			if owner == "runner.variables": code += indent + 'scope[%s] = runner.variables[%s]\n' % [JSON.stringify(key), JSON.stringify(key)]
		else: valid = false; return ""
	if code.is_empty(): valid = false
	return code
