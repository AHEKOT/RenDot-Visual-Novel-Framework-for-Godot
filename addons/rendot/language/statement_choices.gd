@tool
extends RefCounted
## A subblock lexer that collects complete statements for one random draw.
## The callback names, temporary names and registered keyword belong to the author.
const Document = preload("res://addons/rendot/language/source_document.gd")
static var sublexer := RegEx.create_from_string("^(\\w+)\\s*=\\s*(\\w+)\\.subblock_lexer\\(\\)$")
static var sequence := RegEx.create_from_string("^(\\w+)\\s*=\\s*\\[\\s*\\]$")
static var item := RegEx.create_from_string("^(\\w+)\\s*=\\s*(\\w+)\\.renpy_statement\\(\\)$")
static var selector := RegEx.create_from_string("^return\\s+renpy\\.random\\.choice\\(\\s*(\\w+)\\s*\\)$")

static func matches(reader: Dictionary, route: Dictionary) -> bool:
	if reader.is_empty() or route.is_empty() or reader.args.size() != 1 or route.args.size() != 1 or route.body.size() != 1: return false
	var draw := selector.search(route.body[0])
	if not draw or draw.get_string(1) != route.args[0]: return false
	var rows: Array = reader.rows
	if rows.size() < 5 or rows.size() > 7: return false
	var lexer := sublexer.search(rows[0].text)
	var array := sequence.search(rows[1].text)
	if not lexer or not array or lexer.get_string(2) != reader.args[0]: return false
	var child := lexer.get_string(1)
	var values := array.get_string(1)
	var base: int = rows[0].indent
	if child == values or rows[1].indent != base or rows[2].indent != base or rows[-1].indent != base: return false
	if rows[2].text != "while " + child + ".advance():" or rows[-1].text != "return " + values: return false
	var index := 3
	if rows[index].indent <= base: return false
	if rows[index].text == "with " + child + ".catch_error():":
		if rows[index+1].indent <= rows[index].indent: return false
		index += 1
	var read := item.search(rows[index].text)
	var argument := child + ".renpy_statement()"
	if read:
		if read.get_string(2) != child or read.get_string(1) in [child, values] or rows[index+1].indent != rows[index].indent: return false
		argument = read.get_string(1)
		index += 1
	return index == rows.size() - 2 and rows[index].text == values + ".append(" + argument + ")"

static func expand(rows: Array, index: int, prefix: String, path: String, headers: Dictionary, names: Dictionary) -> String:
	var arms := PackedInt32Array()
	var indent: int = rows[index+1].indent
	for i in range(index+1, rows.size()):
		var row: Dictionary = rows[i]
		if row.indent < indent: break
		if row.indent > indent: continue
		if row.text == "else:" or row.text.begins_with("elif "): continue
		if not Document.label_name(row.text).is_empty(): return ""
		arms.append(row.line)
	if arms.is_empty(): return ""
	# One native random draw keeps rollback and the following RNG stream intact.
	var key := "rd_choice_" + path.sha256_text().left(10) + "_" + str(rows[index].line)
	while names.has(key): key += "_"
	names[key] = true
	var indices := PackedStringArray()
	for i in arms.size():
		indices.append(str(i))
		var test := ("if " if i == 0 else "elif ") + key + " == " + str(i) + ":"
		headers[arms[i]] = prefix + test
	return prefix + "$ " + key + " = renpy.random.choice([" + ", ".join(indices) + "])"
