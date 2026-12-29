@tool
extends RefCounted
## Resolve fixed patterns used by generated text functions. No module object or
## compiled regular expression is put into the story's saveable variables.
const Document = preload("res://addons/rendot/language/source_document.gd")
const Parser = preload("res://addons/rendot/language/expression_parser.gd")
const Headers = preload("res://addons/rendot/editor/persistent_helper_import.gd")
var imports := {}
var patterns := {}
var references := {}
var callbacks := {}

static func literal(node: Dictionary):
	if node.get("type") == "Constant" and node.value is String: return node.value
	if node.get("type") == "BinOp" and node.op.type == "Add":
		var a = literal(node.left)
		var b = literal(node.right)
		if a is String and b is String: return a + b
	return null

func collect(sources: Dictionary, counts: Dictionary, candidates: Dictionary) -> void:
	if counts.has("re") or not sources.values().any(func(text): return "import re" in text): return
	for path in sources:
		if "import re" not in sources[path] and "re.compile" not in sources[path]: continue
		var rows := Document.rows(sources[path])
		var depth := -1
		var previous := {}
		for i in rows.size():
			var row: Dictionary = rows[i]
			if row.indent == 0:
				depth = rows[i+1].indent if Headers.initializer.search(row.text) and i+1 < rows.size() and rows[i+1].indent > 0 else -1
				previous = {}
			if row.indent != depth or row.get("incomplete", false): continue
			if row.text == "import re": imports.get_or_add(path, []).append(row)
			var binding := Headers.binding.search(row.text)
			if not binding or binding.get_string().begins_with("store."): continue
			var name := binding.get_string(1)
			var parser := Parser.new()
			var tokens := parser.lex(row.text)
			if tokens.size() < 3 or tokens[1].text != "=": continue
			var value := parser.parse(row.text.substr(tokens[1].end))
			if value.get("type") == "Call" and value.func.get("attr") == "compile" and value.func.value.get("id") == "re" and value.args.size() == 1 and value.keywords.is_empty():
				var arg: Dictionary = value.args[0]
				var pattern = literal(arg)
				var declarations := [row]
				if arg.get("id") == name and previous.get("name") == name:
					pattern = previous.value
					declarations.push_front(previous.row)
				if pattern is String and counts.get(name) == declarations.size() and RegEx.new().compile(pattern, false) == OK:
					patterns[name] = {"pattern":pattern, "file":path, "rows":declarations}
			previous = {"name":name, "value":literal(value), "row":row}
	if imports.is_empty(): return
	# A reference to the compiled object outside the converted functions prevents removal.
	for path in sources:
		if "re" not in sources[path] and not patterns.keys().any(func(name): return name in sources[path]): continue
		for row in Document.rows(sources[path]):
			if row.text == "import re": continue
			if "re" not in row.text and not patterns.keys().any(func(name): return name in row.text): continue
			var parser := Parser.new()
			parser.preserve_unknown_string_escapes = true
			var tokens := parser.lex(row.text)
			for i in tokens.size():
				var name: String = tokens[i].text
				if not patterns.has(name) and name != "re": continue
				if name == "re":
					references.get_or_add("re", []).append([path, row.line])
				elif not (patterns[name].file == path and row in patterns[name].rows):
					references.get_or_add(name, []).append([path, row.line])
					if i+3 >= tokens.size() or tokens[i+1].text != "." or tokens[i+2].text != "sub" or tokens[i+3].text != "(": patterns[name].unsafe = true
				if i+5 >= tokens.size() or tokens[i+1].text != "." or tokens[i+2].text != "sub" or tokens[i+3].text != "(": continue
				var at := i + (6 if name == "re" else 4)
				if at < tokens.size() and candidates.has(tokens[at].text): callbacks[tokens[at].text] = true

func replacements(used: Dictionary, converted: Dictionary) -> Dictionary:
	if used.is_empty(): return {}
	var edits := {}
	for name in used:
		if name == "re": continue
		var spec: Dictionary = patterns[name]
		if not references.get(name, []).all(func(ref): return converted.get(ref[0], {}).has(ref[1])): continue
		edits.get_or_add(spec.file, []).append_array(spec.rows)
		for row in spec.rows: converted.get_or_add(spec.file, {})[row.line] = true
	# An alias, a dynamic pattern or any other use still needs adaptation.
	if references.get("re", []).all(func(ref): return converted.get(ref[0], {}).has(ref[1])):
		for path in imports: edits.get_or_add(path, []).append_array(imports[path])
	return edits

# Separate text from numbered references so '$' stays literal in native output.
static func replacement(text: String, groups: int) -> Array:
	var parts := []
	var chunk := ""
	var i := 0
	while i < text.length():
		if text[i] != "\\":
			chunk += text[i]
			i += 1
			continue
		i += 1
		if i == text.length(): return []
		if text[i] == "\\":
			chunk += "\\"
			i += 1
			continue
		if text[i] not in "123456789": return []
		var start := i
		while i < text.length() and text[i] in "0123456789": i += 1
		var number := text.substr(start, i-start).to_int()
		if number < 1 or number > groups or i-start > 2: return []
		parts.append(chunk)
		parts.append(number)
		chunk = ""
	parts.append(chunk)
	return parts
