@tool
extends "res://addons/rendot/runtime/native_extension.gd"
## Argument binding for the GDScript methods emitted by the importer.
const Factory = preload("res://addons/rendot/runtime/record_factory.gd")

func signatures() -> Dictionary:
	return {}

func execute(_name: String, _runner, _scope: Dictionary):
	return null

func invoke(name: String, args: Array, kwargs: Dictionary, runner) -> Dictionary:
	var signature: Dictionary = signatures().get(name, {})
	if signature.is_empty(): return {"handled": false}
	var problem := Factory.argument_error(name, signature, args.size(), kwargs.keys())
	if not problem.is_empty():
		runner.expressions.fail(problem)
		return {"handled": true, "value": null}
	var scope: Dictionary = runner.variables.duplicate()
	for key in signature.locals: scope.erase(key)
	scope.merge(signature.defaults, true)
	for index in args.size(): scope[signature.parameters[index]] = args[index]
	scope.merge(kwargs, true)
	return {"handled": true, "value": execute(name, runner, scope)}

const Operations = preload("res://addons/rendot/language/value_operations.gd")
var _patterns := {}

func loop_items(ev, value) -> Array:
	var items := Operations.builtin("list", [value], {})
	if items.has("error"):
		ev.fail(items.error)
		return []
	return items.value

func remove_item(ev, value, index) -> void:
	if not value is Array or not index is int or index < -value.size() or index >= value.size():
		ev.fail("Invalid list removal in imported function.")
		return
	value.remove_at(index if index >= 0 else value.size() + index)

# A translation callback can decode one quoted string. Reject expressions,
# concatenations and formatted strings without invoking the story evaluator.
func quoted_text(ev, value):
	if value is String and value.length() >= 2 and value[0] in ['"', "'"] and value[-1] == value[0]:
		var parser := preload("res://addons/rendot/language/expression_parser.gd").new()
		parser.preserve_unknown_string_escapes = true
		var tokens := parser.lex(value)
		if parser.error.is_empty() and tokens.size() == 1 and tokens[0].kind == "literal" and tokens[0].value is String:
			return tokens[0].value
	return ev.fail("A translated match must be a single quoted string.")

func substitute(runner, pattern: String, replacement, text):
	var ev = runner.expressions
	if not ev.error.is_empty(): return null
	if not text is String or text.length() > Operations.MAX_ITEMS: return ev.fail("Invalid text for substitution.")
	if not _patterns.has(pattern):
		var compiled := RegEx.new()
		if compiled.compile(pattern, false) != OK: return ev.fail("Invalid substitution pattern.")
		_patterns[pattern] = compiled
	var regex: RegEx = _patterns[pattern]
	var result := PackedStringArray()
	var offset := 0
	var size: int = text.length()
	for hit in regex.search_all(text):
		var fragment := ""
		if replacement is String:
			var captures := {}
			for i in hit.get_group_count() + 1:
				captures[i] = hit.get_string(i) if hit.get_start(i) >= 0 else null
			for key in regex.get_names():
				captures[key] = hit.get_string(key) if hit.get_start(key) >= 0 else null
			var output = invoke(replacement, [captures], {}, runner).get("value")
			if not ev.error.is_empty(): return null
			if output != null and not output is String: return ev.fail("A substitution callback must return text.")
			if output != null: fragment = output
		else:
			for part in replacement:
				fragment += hit.get_string(part) if part is int else part
		size += fragment.length() - (hit.get_end() - hit.get_start())
		if size > Operations.MAX_ITEMS: return ev.fail("Substitution exceeds the native size limit.")
		result.append(text.substr(offset, hit.get_start() - offset))
		result.append(fragment)
		offset = hit.get_end()
	result.append(text.substr(offset))
	return "".join(result)
