@tool
extends "res://addons/rendot/language/source_pattern.gd"
## Import a statement that publishes its own indented body as display text.
## The registration is matched structurally. No file API or callback runs.
const Arguments = preload("res://addons/rendot/language/statement_arguments.gd")
var keywords := []
var separator := ""
var append := false
var margin := 0
var automatic := false

func compile(helper: Dictionary, literals: Dictionary) -> bool:
	if helper.args.size() not in [3, 4]: return false
	literal_slots = ["_separator", "_message"]
	rows = helper.rows
	for i in helper.args.size():
		var arg: String = helper.args[i]
		if not arg.is_valid_identifier() or arg in bindings.values(): return false
		bindings[["_key", "_path", "_line", "_dedent"][i]] = arg
	if not take(0, '_path = _path.replace("game/", "")'): return false
	if not take(0, "with renpy.notl_file(_path) as _file:"): return false
	if not take(1, '_text = _file.read().decode("utf-8")'): return false
	if not take(0, '_rows = [_item.rstrip() for _item in _text.split("\\n")]'): return false
	if not take(0, "_body = []") or not take(0, "_base = 0") or not take(0, "while True:"): return false
	if take(1, "if _line >= len(_rows):"):
		if not take(2, "raise Exception(_message.format(_path))") and not take(2, "raise Exception(_message)"): return false
	if not take(1, "_row = _rows[_line]") or not take(1, "_line += 1"): return false
	if not take(1, "if not _row:") or not take(2, "_body.append(_row)") or not take(2, "continue"): return false
	if not take(1, "_indent = len(_row) - len(_row.lstrip())"): return false
	if not take(1, "if _base == 0:") or not take(2, "_base = _indent") or not take(2, "_body.append(_row[_margin:])"): return false
	if not take(1, "elif _indent >= _base:") or not take(2, "_body.append(_row[_margin:])"): return false
	if not take(1, "else:") or not take(2, "break"): return false
	margin = bindings._margin
	if helper.args.size() == 4:
		automatic = take(0, 'if _dedent == "auto":')
		if automatic:
			if not take(1, "for _item in _body:") or not take(2, "_row = _item.strip().split()"): return false
			if not take(2, "if not _row:") or not take(3, "continue"): return false
			if not take(2, "if _row[0] in _words:") or not take(3, "_dedent = True"): return false
			if not take(2, "else:") or not take(3, "_dedent = False") or not take(2, "break"): return false
			var words: Dictionary = literals.get(bindings._words, {})
			if words.get("type") not in ["List", "Set", "Tuple"]: return false
			for word in words.elts:
				if not word.get("value") is String: return false
				keywords.append(word.value)
		if not take(0, "if _dedent:") or not take(1, "_body = [_item[_base - _margin:] for _item in _body]"): return false
	append = take(0, "if _key in _catalog:")
	if append:
		if not take(1, "_catalog[_key].append(_separator)") or not take(1, "_catalog[_key].extend(_body)") or not take(0, "else:"): return false
		separator = bindings._separator
	if not take(int(append), "_catalog[_key] = _body") or cursor != rows.size(): return false
	var catalog: Dictionary = literals.get(bindings._catalog, {})
	return catalog.get("type") == "Dict" and catalog.keys.is_empty()

func initialization(args: Array, location: Dictionary) -> Dictionary:
	if not args[0] is String or args[1] != location.filename or args[2] != location.number:
		return {"error": "A source excerpt requires the current statement's own filename and line."}
	var lines := PackedStringArray()
	var base := 0
	var dedent = args[3] if args.size() == 4 else false
	var source: PackedStringArray = location.source
	for i in range(location.number, source.size()):
		var text := source[i].strip_edges(false, true)
		if text.is_empty():
			lines.append("")
			continue
		var indent := text.length() - text.strip_edges(true, false).length()
		if not base:
			base = indent
			if not base or base < margin: return {"error": "Invalid source excerpt indentation."}
			if automatic and dedent is String and dedent == "auto":
				dedent = text.strip_edges().replace("\t", " ").get_slice(" ", 0) in keywords
		if indent < base: break
		lines.append(text.substr(base if dedent else margin))
	if not base: return {"error": "Missing source excerpt."}
	var target: String = bindings._catalog
	var key := JSON.stringify(args[0])
	var parts := Arguments.literal(Array(lines))
	if append:
		parts = "(%s[%s] + [%s] if %s in %s else []) + " % [target, key, JSON.stringify(separator), key, target] + parts
	return {"line": "%s[%s] = %s" % [target, key, parts]}
