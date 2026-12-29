@tool
extends RefCounted
## Read legacy extension declarations without running user constructors in the editor.
const Document = preload("res://addons/rendot/language/source_document.gd")
const Expr = preload("res://addons/rendot/language/expression_parser.gd")
const PersistentHelpers = preload("res://addons/rendot/runtime/persistent_helpers.gd")
static var call_names_body := RegEx.create_from_string("(?ms)^func call_names\\([^\\n]*?:(.*?)(?=^func |\\z)")
static var literal_return := RegEx.create_from_string("(?s)^return\\s+(?:PackedStringArray\\s*\\(\\s*)?(\\[.*?\\])\\s*\\)?$")
static var inherited_append := RegEx.create_from_string("^var (\\w+)\\s*:?=\\s*super\\.call_names\\(\\)$")

static func extension_names(extension: Script, unresolved := []) -> Array:
	if extension == null: return []
	var names := extension_names(extension.get_base_script(), unresolved)
	if extension.get_base_script() == PersistentHelpers:
		var helpers = extension.get_script_constant_map().get("HELPERS")
		if helpers is Dictionary:
			unresolved.clear()
			names = helpers.keys()
	if not extension is GDScript: return names
	var body_match := call_names_body.search(extension.source_code)
	if not body_match: return names
	var rows := Document.rows(body_match.get_string(1))
	if rows.size() == 1:
		unresolved.clear()
		var returned: String = rows[0].text.trim_prefix("return ").strip_edges()
		if returned.begins_with("PackedStringArray("): returned = returned.trim_prefix("PackedStringArray(").trim_suffix(")").strip_edges()
		if returned.is_valid_identifier():
			var value = extension.get_script_constant_map().get(returned)
			if value is Array or value is PackedStringArray:
				return Array(value).filter(func(item): return item is String)
		var literal := literal_return.search(rows[0].text)
		if literal:
			var parsed := Expr.new().parse(literal.get_string(1))
			if parsed.get("type") == "List":
				return parsed.elts.filter(func(item): return item.get("type") == "Constant" and item.get("value") is String).map(func(item): return item.value)
	if rows.size() >= 3:
		var inherited := inherited_append.search(rows[0].text)
		if inherited and rows.back().text == "return " + inherited.get_string(1):
			var append := RegEx.create_from_string("^" + inherited.get_string(1) + "\\.append\\(\\s*(.+)\\s*\\)$")
			for row in rows.slice(1, -1):
				var found := append.search(row.text)
				if not found: unresolved.append(extension); return names
				var argument := Expr.new().parse(found.get_string(1))
				if argument.get("type") == "Constant" and argument.get("value") is String: names.append(argument.value)
				else: unresolved.append(extension)
			return names
	unresolved.append(extension)
	return names
