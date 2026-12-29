@tool
extends RefCounted
## Lower static creator-defined statements before source compilation and catalog extraction.
## Each callback must match a known shape. No source functions are executed.
const Document = preload("res://addons/rendot/language/source_document.gd")
const Parser = preload("res://addons/rendot/language/expression_parser.gd")
const Arguments = preload("res://addons/rendot/language/statement_arguments.gd")
const Choices = preload("res://addons/rendot/language/statement_choices.gd")
const Values = preload("res://addons/rendot/language/value_operations.gd")
const Names = preload("res://addons/rendot/language/expressions.gd")
var commands := {}
var consumed := {}
var early_values := {}
var retained := {}
var uses_excerpts := false
var regions := {}
var region_keys := {}
var reserved := {}
var lines_by_file := {}
var owners := {}
var issues := []
var definition := RegEx.create_from_string("^def\\s+(\\w+)\\s*\\(([^()]*)\\)\\s*:$")
var speaker_call := RegEx.create_from_string("^renpy\\.say\\s*\\(\\s*(eval\\s*\\(\\s*(\\w+)\\s*\\))\\s*,")
var assignment := RegEx.create_from_string("^(?:(?:renpy\\.)?store\\.(\\w+)|persistent\\.\\w+|([a-zA-Z_]\\w*))\\s*(?:[+*/%-]?=)(?!=)")

func collect(scripts: Dictionary) -> void:
	var groups := []
	for path: String in scripts:
		if path.begins_with("tl/") or path.get_extension() != "rpy" or "register_statement" not in scripts[path]: continue
		for block in Document.blocks(scripts[path]):
			if block.header != "python early:" or "register_statement" not in block.text: continue
			var group := registrations(block)
			group.path = path
			group.line = block.line
			groups.append(group)
	uses_excerpts = commands.values().any(func(command): return command.has("excerpt"))
	if commands.values().any(func(command): return command.get("choices", false)):
		var generated := RegEx.create_from_string("rd_choice_[a-f0-9]+_[0-9]+_*")
		for content in scripts.values():
			for found in generated.search_all(content): reserved[found.get_string()] = true
	for group in groups:
		for key in group.names:
			if commands[key].valid and commands[key].get("reachable", false) and group.isolated:
				issues.append({"file":group.path, "line":group.line, "code":"custom-statement-reachable", "severity":"warning", "message":"Native control flow replaces the source reachability analysis for '%s'." % key})
		if not group.isolated:
			for key in group.names: commands[key].valid = false
			continue
		if group.names.is_empty() or not group.names.all(func(key): return commands[key].valid): continue
		if not group.initializers.is_empty(): early_values.get_or_add(group.path, {})[group.line] = group.initializers
		if not group.extra.is_empty(): retained.get_or_add(group.path, {})[group.line] = group.extra
		else: consumed.get_or_add(group.path, {})[group.line] = true
		for key in group.names:
			if commands[key].get("lint", false):
				issues.append({"file":group.path, "line":group.line, "code":"custom-statement-lint", "severity":"warning", "message":"Custom lint for '%s' is not run. Native validation applies to converted statements." % key})

	collect_regions(scripts)

func collect_regions(scripts: Dictionary) -> void:
	var candidates := []
	for path: String in scripts:
		if path.begins_with("tl/") or not path.ends_with(".rpy") or "list_files" not in scripts[path]: continue
		for block in Document.blocks(scripts[path]):
			if block.header != "init python hide:" or "list_files" not in block.text: continue
			var reader := preload("res://addons/rendot/language/source_regions.gd").new()
			if reader.recognize(block): candidates.append({"reader": reader, "file": path, "line": block.line})
	if candidates.is_empty(): return
	for candidate in candidates:
		var target: String = candidate.reader.bindings._catalog
		if not candidate.reader.has_catalog(scripts, early_values): continue
		var result: Dictionary = candidate.reader.collect(scripts, region_keys.get_or_add(target, {}))
		if result.has("message"):
			issues.append(result)
			continue
		regions.get_or_add(candidate.file, {})[candidate.line] = result.lines
		consumed.get_or_add(candidate.file, {})[candidate.line] = true

func registrations(block: Dictionary) -> Dictionary:
	var group := {"names": [], "isolated": true, "initializers": [], "extra": {}}
	var assigned := {}
	var rows := Document.rows(block.text)
	var helpers := {}
	var used := {}
	var i := 1
	while i < rows.size():
		var row: Dictionary = rows[i]
		i += 1
		var start := i
		while i < rows.size() and rows[i].indent > row.indent: i += 1
		var match_def := definition.search(row.text)
		if match_def:
			var key := match_def.get_string(1)
			if helpers.has(key) or assigned.has(key): group.isolated = false
			var body := rows.slice(start, i)
			if not body.is_empty() and Document.is_docstring(body[0]): body.pop_front()
			var flat := not body.is_empty() and body.all(func(child): return child.indent == body[0].indent)
			helpers[key] = {"start": row.line, "end": rows[i-1].end, "args": match_def.get_string(2).replace(" ", "").split(",", false), "body": body.map(func(child): return child.text), "rows": body, "flat": flat}
			continue
		if not row.text.begins_with("renpy.register_statement"):
			# Keep other early code in the migration diagnostics. Only inert literals
			# can coexist with independently resolved statement registrations.
			var target := Arguments.binding.search(row.text)
			if not target or i != start or helpers.has(target.get_string(1)) or target.get_string(1) in ["renpy", "store"]:
				group.isolated = false
				continue
			var literal := Parser.new()
			var value := literal.parse(row.text.substr(target.get_end()))
			if not literal.error.is_empty() or not literal_data(value): group.isolated = false
			assigned[target.get_string(1)] = value
			group.initializers.append("    " + row.text)
			continue
		var parser := Parser.new()
		var call := parser.parse(row.text)
		if not parser.error.is_empty() or call.type != "Call" or Names.new().call_name(call.func) != "renpy.register_statement" or i != start:
			group.isolated = false
			continue
		var options := {}
		var valid: bool = call.args.size() <= 1
		if not call.args.is_empty(): options.name = call.args[0]
		for item in call.keywords:
			if options.has(item.arg) or item.arg not in ["name", "parse", "next", "execute", "block", "execute_init", "init_priority", "init", "lint", "reachable"]: valid = false
			options[item.arg] = item.value
		var name_node: Dictionary = options.get("name", {})
		if name_node.get("type") != "Constant" or not name_node.value is String or not RegEx.create_from_string("^\\w+(?: \\w+)*$").search(name_node.value):
			group.isolated = false
			continue
		var name: String = name_node.value
		var mode: Dictionary = options.get("block", Parser.constant(false))
		var kind: Variant = mode.get("value")
		var script: bool = kind is String and kind in ["script", "script-possible"]
		var choices: bool = kind is bool and kind and not options.has("execute") and not options.has("execute_init") and Choices.matches(
			helpers.get(options.get("parse", {}).get("id", ""), {}), helpers.get(options.get("next", {}).get("id", ""), {}))
		if mode.type != "Constant" or not (script or choices or kind is bool and not kind): valid = false
		var startup = options.get("init", Parser.constant(false)).get("value")
		var priority: Dictionary = options.get("init_priority", Parser.constant(0))
		var order = priority.get("value")
		if priority.get("type") == "UnaryOp" and priority.op.type == "USub" and priority.operand.get("value") is int:
			order = -priority.operand.value
		if not startup is bool or not order is int: valid = false
		if startup is bool and startup and (script or options.has("next")): valid = false
		var spec := {"script": script, "optional": script and kind == "script-possible", "execute": [], "execute_init": [],
			"branch": "False", "reader": Arguments.new(), "valid": valid, "startup": startup is bool and startup, "priority": order, "choices": choices}
		if options.has("reachable"):
			var reachable: String = options.reachable.get("id", "")
			if not helpers.has(reachable): spec.valid = false
			else: used[reachable] = true; spec.reachable = true
		if options.has("lint"):
			var lint: String = options.lint.get("id", "")
			if not helpers.has(lint): spec.valid = false
			else: used[lint] = true; spec.lint = true
		for field in ["parse", "execute", "execute_init", "next"]:
			if not options.has(field) and field != "parse": continue
			var id: String = options.get(field, {}).get("id", "")
			var helper: Dictionary = helpers.get(id, {})
			used[id] = true
			if choices: continue
			if helper.is_empty() or helper.rows.is_empty():
				spec.valid = false
			elif field == "execute_init" and script and excerpt_reader(spec, helper, helpers, assigned, used):
				continue
			elif field == "execute" and not spec.startup:
				if helper.args.size() != 1 or not helper.args[0].is_valid_identifier() or not effects(field, spec, helper, {helper.args[0]: {"index": -1}}, helpers, used, [id]): spec.valid = false
			elif field != "parse" and not helper.flat or not callback(field, helper, spec):
				spec.valid = false
		if spec.branch not in ["True", "False"] and not spec.execute.is_empty():
			# Ren'Py resolves next before execute. Do not invert the order of state reads and writes.
			spec.valid = false
		if commands.has(name):
			spec.valid = false
			spec.script = false
		commands[name] = spec
		group.names.append(name)
	for key in helpers:
		if not used.has(key):
			for n in range(helpers[key].start, helpers[key].end + 1): group.extra[n] = true
	return group

func excerpt_reader(spec: Dictionary, helper: Dictionary, helpers: Dictionary, literals: Dictionary, used: Dictionary) -> bool:
	if helper.args.size() != 1 or helper.body.size() != 1: return false
	var parser := Parser.new()
	var call := parser.parse(helper.body[0])
	if not parser.error.is_empty() or call.type != "Call" or call.func.type != "Name" or not call.keywords.is_empty(): return false
	var reader: Dictionary = helpers.get(call.func.id, {})
	if reader.is_empty() or reader.args.size() != call.args.size(): return false
	var fields := []
	for arg in call.args:
		var field := captured_node(arg, helper.args[0])
		if field.is_empty(): return false
		fields.append(field)
	var excerpt := preload("res://addons/rendot/language/statement_excerpt.gd").new()
	if not excerpt.compile(reader, literals): return false
	used[call.func.id] = true
	spec.excerpt = excerpt
	spec.excerpt_fields = fields
	return true

func callback(field: String, helper: Dictionary, spec: Dictionary) -> bool:
	var args: PackedStringArray = helper.args
	var body: Array = helper.body.duplicate()
	if args.is_empty() or not args[0].is_valid_identifier(): return false
	var param := args[0]
	if field == "next":
		if body.size() != 1: return false
		var result: String = body[0]
		if spec.script:
			if args.size() != 2 or spec.optional and not args[1].ends_with("=None"): return false
			var first := args[1].trim_suffix("=None")
			if not first.is_valid_identifier() or first == param: return false
			if result == "return " + first:
				spec.branch = "True"
				return true
			if result.begins_with("return " + first + " if ") and result.ends_with(" else None"):
				var test := result.trim_prefix("return " + first + " if ").trim_suffix(" else None")
				var field_ref := projection(test.trim_prefix("not "), param)
				if not field_ref.is_empty():
					spec.condition = field_ref
					spec.negated = test.begins_with("not ")
					return true
				if RegEx.create_from_string("^(?:not )?(?:persistent\\.)?\\w+$").search(test) and test.trim_prefix("not ") != first:
					spec.branch = test
					return true
		elif args.size() != 1: return false
		if result in ["return None", "return", "pass"]: return true
		if not result.begins_with("return "): return false
		var destination := result.trim_prefix("return ")
		var reference := projection(destination, param)
		if not reference.is_empty(): spec.destination = reference; return true
		var literal := Parser.new().parse(destination)
		if literal.get("type") != "Constant" or not literal.value is String: return false
		spec.destination = {"literal": literal.value}
		return true
	if args.size() != 1: return false
	if field == "parse":
		spec.empty_block = spec.script and body.all(func(line): return line in ["pass", "return", "return None", param + ".expect_eol()"])
		return spec.reader.compile(param, helper.rows)
	return effects(field, spec, helper, {param: {"index": -1}}, {}, {}, [])

static func literal_data(node: Dictionary) -> bool:
	match node.type:
		"Constant": return true
		"List", "Tuple", "Set": return node.elts.all(literal_data)
		"Dict": return node.keys.all(literal_data) and node.values.all(literal_data)
	return false

# Parse callback-local reads once. Values are substituted as quoted literals,
# while conditions on the live store remain ordinary native story branches.
func captured_field(text: String, param: String) -> Dictionary:
	var parser := Parser.new()
	var node := parser.parse(text)
	if not parser.error.is_empty(): return {}
	return captured_node(node, param)

func captured_node(node: Dictionary, param: String) -> Dictionary:
	if node.type == "Subscript" and node.value.get("id") == param and node.slice.type == "Constant":
		if node.slice.value is String or node.slice.value is int: return {"index": -1, "key": node.slice.value}
	if node.type != "Call" or node.func.get("attr") != "get" or node.func.value.get("id") != param: return {}
	if not node.keywords.is_empty() or node.args.size() not in [1, 2] or node.args[0].type != "Constant" or not node.args[0].value is String: return {}
	var fallback
	if node.args.size() == 2:
		if node.args[1].type == "List" and node.args[1].elts.is_empty(): fallback = []
		elif node.args[1].type == "Constant": fallback = node.args[1].value
		else: return {}
	return {"index": -1, "key": node.args[0].value, "fallback": fallback}

func effects(field: String, spec: Dictionary, helper: Dictionary, captures: Dictionary, helpers: Dictionary, used: Dictionary, stack: Array, depth := 0) -> bool:
	if stack.size() > 16 or helper.rows.is_empty(): return false
	var param: String = helper.args[0] if helper.args.size() else ""
	var globals := []
	var unpacked := 0
	var levels := [helper.rows[0].indent]
	var branch := false
	var can_chain := []
	for row in helper.rows:
		if spec[field].size() > 4096: return false
		if branch:
			if row.indent <= levels.back(): return false
			levels.append(row.indent)
		while not levels.is_empty() and row.indent < levels.back(): levels.pop_back()
		if levels.is_empty() or row.indent != levels.back(): return false
		var indent := depth + levels.size() - 1
		var line: String = row.text
		branch = line.ends_with(":") and (line.begins_with("if ") or line.begins_with("elif ") or line == "else:")
		can_chain.resize(levels.size())
		if branch and not line.begins_with("if ") and not can_chain.back(): return false
		can_chain[-1] = branch and line != "else:"
		if (branch or indent > 0) and (field != "execute" or spec.startup): return false
		if line == "pass":
			if indent > 0: spec[field].append({"source": "pass", "sites": [], "indent": indent, "control": true})
			continue
		if line.begins_with("global "):
			if levels.size() != 1: return false
			for name in line.trim_prefix("global ").replace(" ", "").split(",", false):
				if not name.is_valid_identifier() or captures.has(name): return false
				globals.append(name)
			continue
		if stack.size() <= 1 and line.ends_with(" = " + param) and not unpacked and spec[field].is_empty():
			var names := line.trim_suffix(" = " + param).trim_prefix("(").trim_suffix(")").split(",")
			if names.size() >= 2:
				for item in names:
					var local := item.strip_edges()
					if not local.is_valid_identifier() or local in globals or captures.has(local): return false
					captures[local] = {"index": unpacked}
					unpacked += 1
				continue
		if line.contains("\n"): return false
		var target := assignment.search(line)
		if target:
			var local := target.get_string(2)
			if not local.is_empty() and local not in globals:
				var assign := Arguments.binding.search(line)
				if not assign or indent != 0 or captures.has(local): return false
				var ref := captured_field(line.substr(assign.get_end()), param)
				if ref.is_empty(): return false
				captures[local] = ref
				continue
			if not target.get_string(1).is_empty(): line = line.trim_prefix("renpy.").trim_prefix("store.")
		elif not branch and not line.begins_with("renpy."):
			var reader := Parser.new()
			var call := reader.parse(line)
			if not reader.error.is_empty() or call.type != "Call" or call.func.type != "Name" or not call.keywords.is_empty(): return false
			var id: String = call.func.id
			if not helpers.has(id) or id in stack or captures.has(id) or id in globals: return false
			var called: Dictionary = helpers[id]
			if called.args.size() != call.args.size(): return false
			var inputs := {}
			for index in call.args.size():
				var arg: String = call.args[index].get("id", "")
				if not captures.has(arg) or not called.args[index].is_valid_identifier(): return false
				inputs[called.args[index]] = captures[arg]
			used[id] = true
			var before: int = spec[field].size()
			if not effects(field, spec, called, inputs, helpers, used, stack + [id], indent) or spec[field].size() == before: return false
			continue
		var parser := Parser.new()
		var tokens := parser.lex(line)
		if not parser.error.is_empty() or tokens.is_empty(): return false
		var sites := []
		var speaker := speaker_call.search(line)
		for i in tokens.size():
			var token: Dictionary = tokens[i]
			if token.kind == "expression" or token.text == ";": return false
			if token.text == "eval" and (not speaker or token.start != speaker.get_start(1)): return false
			if not captures.has(token.text) or i > 0 and tokens[i-1].text == ".": continue
			if i == 0: return false
			if i + 1 < tokens.size() and tokens[i+1].text == "=":
				if tokens[i-1].text in ["(", ","]: continue
				return false
			# Only the exact speaker slot of say can refer to a parsed name.
			# Validate the identifier at the use site and omit the eval call.
			var site := {"start": token.start, "end": token.end, "ref": captures[token.text], "speaker": false}
			if speaker and speaker.get_start(2) == token.start:
				site.merge({"start": speaker.get_start(1), "end": speaker.get_end(1), "speaker": true}, true)
			sites.push_front(site)
		spec[field].append({"source": line, "sites": sites, "control": branch, "indent": indent})
	if branch: return false
	if unpacked: spec[field + "_arity"] = unpacked
	return true

# The next callback may route on parsed data, but cannot execute expressions.
func projection(text: String, parameter: String) -> Dictionary:
	if text == parameter: return {"whole": true}
	var node := Parser.new().parse(text)
	if node.type == "Subscript" and node.value.get("id") == parameter and node.slice.type == "Constant":
		if node.slice.value is String or node.slice.value is int: return {"key": node.slice.value}
	return {}

# Fold only literal conditions on the parsed fields. Live store conditions
# stay in the scenario and are evaluated with the normal rollback state.
static func literal_condition(source: String):
	var parser := Parser.new()
	var node := parser.parse(source)
	if not parser.error.is_empty(): return null
	if node.type == "Constant": return Values.truth(node.value)
	if node.type == "Call" and node.func.get("attr") == "get" and node.func.value.type == "Dict" and literal_data(node.func.value) and node.args.all(literal_data) and node.keywords.is_empty():
		var evaluator := Names.new()
		var result = evaluator.eval_node(node, {})
		if evaluator.error.is_empty(): return Values.truth(result)
	if node.type == "UnaryOp" and node.op.type == "Not" and node.operand.type == "Constant": return not Values.truth(node.operand.value)
	if node.type == "Compare" and node.ops.size() == 1 and node.left.type == "Constant" and node.comparators[0].type == "Constant":
		return Values.comparison(node.ops[0].type, node.left.value, node.comparators[0].value).get("value")
	return null

func bind(spec: Dictionary, value: String, scope: String, location := {}) -> Dictionary:
	if not spec.valid: return {"error": "Its registration or callbacks require native adaptation."}
	var parsed: Dictionary = spec.reader.parse("" if spec.empty_block and value == ":" else value, scope, location)
	if parsed.has("error"): return parsed
	var arg = parsed.value
	var result := {"execute": [], "execute_init": [], "branch": spec.branch}
	if spec.has("excerpt"):
		if not arg is Dictionary: return {"error": "A source excerpt requires named fields."}
		var inputs := []
		for ref in spec.excerpt_fields:
			if not arg.has(ref.key) and not ref.has("fallback"): return {"error": "Missing field for source excerpt."}
			inputs.append(arg.get(ref.key, ref.get("fallback")))
		var entry: Dictionary = spec.excerpt.initialization(inputs, location)
		if entry.has("error"): return entry
		if region_keys.get(spec.excerpt.bindings._catalog, {}).has(inputs[0]):
			return {"error": "A statement and a marked region share the same key: " + str(inputs[0])}
		result.execute_init.append(entry.line)
	for field in ["condition", "destination"]:
		if not spec.has(field): continue
		var ref: Dictionary = spec[field]
		var resolved = ref.get("literal", arg)
		if ref.has("key"):
			var key = ref.key
			var item := Values.subscript(arg, key)
			if item.has("error"): return {"error": "Missing parsed field in next callback."}
			resolved = item.value
		if field == "condition": result.branch = "True" if Values.truth(resolved) != spec.negated else "False"
		elif resolved != null:
			if not resolved is String or not RegEx.create_from_string("^[A-Za-z_]\\w*(?:\\.[A-Za-z_]\\w*)?$").search(resolved):
				return {"error": "The next callback requires a label name."}
			result.destination = resolved
	for field in ["execute_init", "execute"]:
		var count: int = spec.get(field + "_arity", 0)
		if count and (not arg is Array or arg.size() != count): return {"error": "Parsed fields do not match callback unpacking."}
		var branches := []
		for effect in spec[field]:
			var line: String = effect.source
			var arm: bool = effect.control and line != "pass"
			var chained := arm and not line.begins_with("if ")
			if branches.size() < effect.indent: continue # Omitted parent branch.
			while branches.size() > effect.indent + int(chained):
				var prior: Dictionary = branches.pop_back()
				if prior.get("empty_at") == result.execute.size(): result.execute.append("    ".repeat(prior.depth) + "pass")
			if effect.indent > 0 and not branches[effect.indent - 1].active: continue
			if chained and branches.size() == effect.indent: return {"error": "Missing if branch."}
			if chained and branches.back().get("empty_at") == result.execute.size():
				result.execute.append("    ".repeat(branches.back().depth) + "pass")
			if chained and branches.back().taken: branches.back().active = false; continue
			for site in effect.sites:
				var ref: Dictionary = site.ref
				var field_value = arg if ref.index < 0 else arg[ref.index]
				if ref.has("fallback"):
					if not field_value is Dictionary: return {"error": "Expected a dictionary of parsed fields."}
					field_value = field_value.get(ref.key, ref.fallback)
				elif ref.has("key"):
					var item := Values.subscript(field_value, ref.key)
					if item.has("error"): return {"error": "Missing parsed field in execution callback."}
					field_value = item.value
				var replacement := Arguments.literal(field_value)
				if site.speaker:
					if not field_value is String or not field_value.is_valid_identifier(): return {"error": "Expected a single speaker name."}
					replacement = field_value
				line = line.left(site.start) + replacement + line.substr(site.end)
			if spec.startup or field == "execute_init": result.execute_init.append(line)
			elif arm:
				if not chained:
					var depth: int = 0 if branches.is_empty() else branches.back().depth
					branches.append({"active": false, "taken": false, "dynamic": false, "depth": depth})
				var state: Dictionary = branches.back()
				var condition := line.trim_prefix("elif ").trim_prefix("if ").trim_suffix(":")
				var enabled = true if line == "else:" else literal_condition(condition)
				state.active = enabled == null or enabled
				state.taken = enabled != null and enabled
				if not state.active: continue
				if enabled != null and not state.dynamic: continue
				var header := "else:" if enabled != null else ("elif " if state.dynamic else "if ") + condition + ":"
				if not state.dynamic: state.depth += 1
				state.dynamic = true
				result.execute.append("    ".repeat(state.depth - 1) + header)
				state.empty_at = result.execute.size()
			else:
				var depth: int = 0 if branches.is_empty() else branches.back().depth
				result.execute.append("    ".repeat(depth) + ("" if effect.control else "$ ") + line)
		for state in branches:
			if state.get("empty_at") == result.execute.size(): result.execute.append("    ".repeat(state.depth) + "pass")
	return result

func command_name(text: String) -> String:
	var best := ""
	for key: String in commands:
		if key.length() > best.length() and text.begins_with(key) and (text.length() == key.length() or text[key.length()] in [" ", "\t", ":"]): best = key
	return best

func expand(path: String, source: String, original_source := "") -> String:
	if commands.is_empty() and not regions.has(path) and "style " not in source: return source
	var lines := source.trim_prefix("\ufeff").split("\n")
	var rows := Document.rows(source)
	var original := PackedStringArray()
	if uses_excerpts: original = lines if original_source.is_empty() else original_source.trim_prefix("\ufeff").split("\n")
	var story := false
	var base := 0
	var shift := 0
	var skip := -1
	var root_line := 0
	var scope := ""
	var label_depth := -1
	var label_body := -1
	var lifted_label := false
	var outer_shift := 0
	var inserts := {}
	var headers := {}
	var scripts := []
	var declaration := RegEx.create_from_string("^(?:(?:define|default|image|transform|screen|style|layeredimage|translate)\\s+|init(?:\\s+-?\\d+)?(?:\\s+python)?\\s*:$)")
	var container := RegEx.create_from_string("^(?:(?:if|elif|while|menu|label)\\b|else:|[\"'])")
	for index in rows.size():
		var row: Dictionary = rows[index]
		if skip >= 0 and row.indent > skip:
			if shift and not lines[row.line-1].is_empty(): lines[row.line-1] = " ".repeat(row.indent + shift) + lines[row.line-1].lstrip(" \t")
			continue
		skip = -1
		var text: String = row.text
		var name := command_name(text)
		var standalone: bool = row.indent == 0 and not name.is_empty() and commands[name].startup
		var children: bool = index + 1 < rows.size() and rows[index+1].indent > row.indent
		var declarations_end := -1
		if row.indent == 0 and not story and children and not name.is_empty() and commands[name].valid and commands[name].script:
			# A declaration-only block outside the story has no run-time entry point.
			var end := index + 1
			while end < rows.size() and rows[end].indent > 0:
				if rows[end].indent == rows[index+1].indent and not declaration.search(rows[end].text): break
				end += 1
			if end == rows.size() or rows[end].indent == 0:
				declarations_end = rows[end-1].end
				standalone = true
		while not scripts.is_empty() and row.indent <= scripts.back(): scripts.pop_back()
		if row.indent == 0:
			label_depth = -1
			lifted_label = false
			label_body = -1
			outer_shift = 0
			shift = 0
			if regions.get(path, {}).has(row.line):
				inserts.get_or_add(row.line, []).append({"line":row.line, "lines":regions[path][row.line], "single":true})
			if early_values.get(path, {}).has(row.line):
				var init := PackedStringArray(["init -999 python:"])
				init.append_array(early_values[path][row.line])
				inserts.get_or_add(row.line, []).append({"line": row.line, "lines": init, "single": true})
			if retained.get(path, {}).has(row.line):
				# Let the native function importer handle the unrelated early helpers.
				var extra: Dictionary = retained[path][row.line]
				var end := index + 1
				while end < rows.size() and rows[end].indent > 0:
					for n in range(rows[end].line, rows[end].end + 1):
						if not extra.has(n - row.line + 1): lines[n-1] = ""
					end += 1
				story = false
				skip = 0
				continue
			if consumed.get(path, {}).has(row.line):
				var end := index + 1
				while end < rows.size() and rows[end].indent > 0: end += 1
				for i in range(row.line - 1, rows[end-1].end): lines[i] = ""
				story = false
				skip = 0
				continue
			if standalone:
				root_line = row.line
				story = false
			elif story and not name.is_empty(): outer_shift = base
			else:
				root_line = row.line
				var declared := Document.label_name(text)
				story = not declared.is_empty()
				if story: scope = Document.qualify_label(declared, scope)
				if story: base = rows[index+1].indent if children else Document.INDENT_SIZE
				continue
		if not story and not standalone: continue
		if row.indent < label_depth:
			label_depth = -1
			lifted_label = false
		if row.indent <= label_body: label_body = -1
		if row.indent == label_depth and not Document.label_name(text).is_empty():
			# An unconditional script directly under a story label can fall through
			# to its own labels. Their bodies share the outer story indentation.
			lifted_label = true
			scope = Document.qualify_label(Document.label_name(text), scope)
			owners.get_or_add(path, {})[row.line] = root_line
			lines[row.line-1] = lines[row.line-1].strip_edges()
			if children:
				label_body = row.indent
				shift = base - int(rows[index+1].indent)
			continue
		if label_body < 0: shift = base - label_depth if lifted_label else outer_shift
		var prefix := " ".repeat(row.indent + shift)
		if (not scripts.is_empty() or text.begins_with("style ")) and declaration.search(text) and name.is_empty():
			# Style declarations and script-block definitions initialize independently of story flow.
			var end := index + 1
			while end < rows.size() and rows[end].indent > row.indent: end += 1
			var lifted := PackedStringArray()
			for i in range(row.line - 1, rows[end-1].end):
				var indent := maxi(0, Document.indentation_columns(lines[i]) - row.indent)
				lifted.append(" ".repeat(indent) + lines[i].lstrip(" \t"))
				lines[i] = ""
			inserts.get_or_add(root_line, []).append({"line": row.line, "lines": lifted})
			lines[row.line-1] = prefix + "pass"
			skip = row.indent
			continue
		if shift: lines[row.line-1] = " ".repeat(row.indent + shift) + lines[row.line-1].lstrip(" \t")
		if name.is_empty():
			if children and not container.search(text): skip = row.indent
			continue
		var spec: Dictionary = commands[name]
		var value := text.substr(name.length()).strip_edges()
		var nested: bool = spec.script and children
		if spec.valid and spec.choices and children and value == ":":
			var draw := Choices.expand(rows, index, prefix, path, headers, reserved)
			if not draw.is_empty():
				lines[row.line-1] = draw
				continue
		var location := {"filename": "game/" + path, "number": row.line, "source": original}
		if nested and not spec.reader.child_name.is_empty():
			location["children"] = []
			for child in range(index + 1, rows.size()):
				if rows[child].indent <= row.indent: break
				if rows[child].indent == rows[index + 1].indent: location.children.append(rows[child])
		var data := bind(spec, value, scope, location) if not spec.choices else {"error": "Expected a block of complete statements."}
		var branch: String = data.get("branch", spec.branch)
		var direct: bool = nested and branch == "True" and scripts.is_empty() and row.indent + shift == base
		if direct: label_depth = rows[index+1].indent
		if nested: scripts.append(row.indent)
		var output := PackedStringArray()
		if not data.has("error") and (nested or not children and (spec.optional or not spec.script)):
			if not data.execute_init.is_empty():
				var init := PackedStringArray(["init %d python:" % spec.priority])
				for line in data.execute_init: init.append("    " + line)
				owners.get_or_add(path, {})[row.line] = root_line
				inserts.get_or_add(root_line, []).append({"line": row.line, "lines": init, "single": true})
			if declarations_end >= 0:
				var depth: int = rows[index + 1].indent
				for n in range(row.end, declarations_end):
					lines[n] = " ".repeat(maxi(0, Document.indentation_columns(lines[n]) - depth)) + lines[n].lstrip(" \t")
				skip = 0
			else:
				for line in data.execute: output.append(prefix + line)
				if data.has("destination"): output.append(prefix + "jump " + data.destination)
		else:
			var reason: String = data.get("error", "Incorrect block form.")
			var diagnostic := "Adapt the registered statement '%s' and its callbacks to native commands." % name
			if spec.valid: diagnostic = "Statement '%s': %s" % [name, reason]
			issues.append({"file": path, "line": row.line, "code": "custom-statement", "severity": "error", "message": diagnostic})
			var pending := "migration.pending(" + JSON.stringify("%s:%d" % [path, row.line]) + ")"
			output.append("init python:\n    " + pending if standalone else prefix + "$ " + pending)
			if children and not nested:
				# An opaque custom grammar must not be reinterpreted as story code.
				var end := index + 1
				while end < rows.size() and rows[end].indent > row.indent: end += 1
				for i in range(row.end, rows[end-1].end): lines[i] = ""
				skip = row.indent
		if declarations_end < 0 and nested and not (direct and not Document.label_name(rows[index+1].text).is_empty()):
			output.append(prefix + "if " + branch + ":")
		if output.is_empty() and not standalone: output.append(prefix + "pass")
		lines[row.line-1] = "\n".join(output)
		for i in range(row.line, row.end): lines[i] = ""
	var expanded := PackedStringArray()
	var mapping := {}
	for i in lines.size():
		for item in inserts.get(i + 1, []):
			owners.get_or_add(path, {})[item.line] = i + 1
			for offset in item.lines.size():
				expanded.append(item.lines[offset])
				mapping[expanded.size()] = item.line if item.get("single", false) else item.line + offset
		if headers.has(i + 1):
			expanded.append(headers[i + 1])
			mapping[expanded.size()] = i + 1
		for line in lines[i].split("\n"):
			expanded.append(line)
			if expanded.size() != i + 1: mapping[expanded.size()] = i + 1
	if not mapping.is_empty(): lines_by_file[path] = mapping
	return "\n".join(expanded)
