@tool
extends RefCounted
## Recognizes complete persistent-flag helpers without evaluating source Python.
const Document = preload("res://addons/rendot/language/source_document.gd")
const Expr = preload("res://addons/rendot/language/expression_parser.gd")
const Names = preload("res://addons/rendot/language/expressions.gd")
const IDENTIFIER := "[A-Za-z_][A-Za-z_0-9]*"
const TABLE := "persistent\\s*\\.\\s*(" + IDENTIFIER + ")"
static var initializer := RegEx.create_from_string("^init(?:\\s+-?\\d+)?\\s+python\\s*:$")
static var header := RegEx.create_from_string("^def +(" + IDENTIFIER + ")\\s*\\(\\s*(" + IDENTIFIER + ")?\\s*\\)\\s*:$")
static var definition := RegEx.create_from_string("^(?:async\\s+)?(?:def|class)\\s+(" + IDENTIFIER + ")\\b")
static var binding := RegEx.create_from_string("^(?:(?:define|default|\\$)\\s+)?(?:store\\.)?(" + IDENTIFIER + ")\\s*(?:[+*/%-]?=(?!=))")
static var guard := RegEx.create_from_string("^if\\s+(" + IDENTIFIER + ")\\s+in\\s+" + TABLE + "\\s*:$")
static var assignment := RegEx.create_from_string("^" + TABLE + "\\s*\\[\\s*(" + IDENTIFIER + ")\\s*\\]\\s*=\\s*(True|False)$")
static var flush := RegEx.create_from_string("^renpy\\s*\\.\\s*save_persistent\\s*\\(\\s*\\)$")
static var all_count := RegEx.create_from_string("^sum\\s*\\(\\s*1\\s+for\\s+(" + IDENTIFIER + ")\\s+in\\s+" + TABLE + "\\s*\\.\\s*values\\s*\\(\\s*\\)\\s+if\\s+\\1\\s*\\)$")
static var subset_count := RegEx.create_from_string("^sum\\s*\\(\\s*1\\s+for\\s+(" + IDENTIFIER + ")\\s+in\\s+(" + IDENTIFIER + ")\\s+if\\s+([\\s\\S]+)\\)\\s*$")
static var list_binding := RegEx.create_from_string("^(" + IDENTIFIER + ")\\s*=\\s*([\\s\\S]+)$")

static func scan(sources: Dictionary, native_calls: PackedStringArray) -> Dictionary:
	var bindings := {}
	var candidates := []
	for path in sources:
		var rows := Document.rows(sources[path])
		var init_indent := -1
		for index in rows.size():
			var row: Dictionary = rows[index]
			if row.indent == 0:
				init_indent = int(rows[index + 1].indent) if initializer.search(row.text) and index + 1 < rows.size() and rows[index + 1].indent > 0 else -1
			var declaration := definition.search(row.text)
			if declaration == null: declaration = binding.search(row.text)
			if declaration != null:
				var name := declaration.get_string(1)
				bindings[name] = int(bindings.get(name, 0)) + 1
			if row.indent != init_indent or row.get("incomplete", false): continue
			var found := header.search(row.text)
			if found == null or rows[index - 1].indent == init_indent and rows[index - 1].text.begins_with("@"): continue
			var end := index + 1
			while end < rows.size() and rows[end].indent > init_indent: end += 1
			var rule := recognize(found.get_string(2), rows.slice(index + 1, end))
			if not rule.is_empty():
				candidates.append({"name": found.get_string(1), "file": path, "line": row.line, "rule": rule})
	var rules := {}
	var locations := {}
	var reserved := ["persistent", "renpy", "len", "sum", "_", "__", "_p", "str", "int", "float", "bool", "min", "max", "abs", "range", "enumerate", "hasattr"]
	for candidate in candidates:
		var name: String = candidate.name
		var rule: Dictionary = candidate.rule
		if bindings[name] != 1 or name in native_calls or name in reserved or name in Names.CONSTRUCTORS: continue
		if rule.op == "size" and bindings.has("len") or rule.op == "count" and bindings.has("sum"): continue
		rules[name] = rule
		locations.get_or_add(candidate.file, {})[candidate.line] = name
	return {"rules": rules, "locations": locations}

static func recognize(parameter: String, rows: Array) -> Dictionary:
	if rows.is_empty() or parameter in ["persistent", "renpy"]: return {}
	var indent: int = rows[0].indent
	if rows[0].text.begins_with('"""') or rows[0].text.begins_with("'''"):
		var docstring := parse(rows[0].text)
		if docstring.get("type") != "Constant" or not docstring.get("value") is String: return {}
		rows.pop_front()
	if rows.is_empty() or rows[0].indent != indent or rows.any(func(row): return row.get("incomplete", false)): return {}
	var text: String = rows[0].text
	if not parameter.is_empty():
		if rows.size() == 1 and text.begins_with("return "):
			var rule := lookup(text.substr(7), parameter)
			if not rule.is_empty(): rule["parameter"] = parameter
			return rule
		return guarded_writes(parameter, rows, indent)
	if rows.size() == 1 and text.begins_with("return "):
		var expression := text.substr(7)
		var count := all_count.search(expression)
		if count != null: return {"op": "count", "table": count.get_string(2)}
		var call := parse(expression)
		var table := table_name(len_argument(call))
		return {} if table.is_empty() else {"op": "size", "table": table}
	if rows.size() != 2 or rows[1].indent != indent or not rows[1].text.begins_with("return "): return {}
	var local := list_binding.search(text)
	if local == null or local.get_string(1) in ["len", "sum", "persistent"]: return {}
	var list := parse(local.get_string(2))
	if list.get("type") not in ["List", "Tuple"] or not list.elts.all(func(item): return item.get("type") == "Constant" and item.get("value") is String): return {}
	var keys: Array = list.elts.map(func(item): return item.value)
	var expression: String = rows[1].text.substr(7)
	if len_argument(parse(expression)).get("id") == local.get_string(1): return {"op": "size", "keys": keys}
	var count := subset_count.search(expression)
	if count == null or count.get_string(2) != local.get_string(1) or count.get_string(1) == "persistent": return {}
	var rule := lookup(count.get_string(3), count.get_string(1))
	if not rule.is_empty(): rule.merge({"op": "count", "keys": keys}, true)
	return rule

static func guarded_writes(parameter: String, rows: Array, indent: int) -> Dictionary:
	var writes := []
	var index := 0
	while index + 1 < rows.size():
		var condition := guard.search(rows[index].text)
		var write := assignment.search(rows[index + 1].text)
		var child_indent: int = rows[index + 1].indent
		if rows[index].indent != indent or child_indent <= indent or condition == null or write == null: return {}
		if condition.get_string(1) != parameter or write.get_string(2) != parameter or condition.get_string(2) != write.get_string(1): return {}
		index += 2
		var save: bool = index < rows.size() and rows[index].indent == child_indent and flush.search(rows[index].text) != null
		writes.append({"table": write.get_string(1), "value": write.get_string(3) == "True", "flush": save})
		if save: index += 1
	return {"op": "write", "parameter": parameter, "writes": writes} if index == rows.size() and not writes.is_empty() else {}

static func parse(text: String) -> Dictionary:
	var parser := Expr.new()
	var node := parser.parse(text)
	return node if parser.error.is_empty() else {}

static func len_argument(node: Dictionary) -> Dictionary:
	if node.get("type") != "Call" or node.func.get("id") != "len" or node.args.size() != 1 or not node.keywords.is_empty(): return {}
	return node.args[0]

static func lookup(expression: String, parameter: String) -> Dictionary:
	var node := parse(expression)
	if node.get("type") != "Call" or node.func.get("attr") != "get" or node.args.size() not in [1, 2] or not node.keywords.is_empty() or node.args[0].get("id") != parameter: return {}
	var table := table_name(node.func.value)
	var fallback: Dictionary = node.args[1] if node.args.size() == 2 else Expr.constant(null)
	if table.is_empty() or fallback.get("type") != "Constant" or (fallback.value != null and not fallback.value is bool): return {}
	return {"op": "get", "table": table, "fallback": fallback.value}

static func table_name(node: Dictionary) -> String:
	if node.get("type") != "Attribute" or node.value.get("id") != "persistent": return ""
	return node.attr

static func extension(rules: Dictionary) -> GDScript:
	var script := GDScript.new()
	script.source_code = "@tool\nextends \"res://addons/rendot/runtime/persistent_helpers.gd\"\n\nconst HELPERS := " + var_to_str(rules) + "\n\nfunc rules() -> Dictionary:\n\treturn HELPERS\n"
	return script if script.reload() == OK and script.can_instantiate() else null
