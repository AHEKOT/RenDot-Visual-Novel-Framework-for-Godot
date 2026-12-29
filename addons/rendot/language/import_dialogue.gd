@tool
extends RefCounted
## Expand source monologues before labels from the same file are split across catalogs.
const Document = preload("res://addons/rendot/language/source_document.gd")
const DELIMITERS := {"double": "\n\n", "single": "\n", "none": ""}
static var directive := RegEx.create_from_string("^rpy\\s+monologue\\s+(single|double|none)$")
static var opening := RegEx.create_from_string("^(?:(?:\\w+|\"(?:[^\"\\\\]|\\\\.)*\"|'(?:[^'\\\\]|\\\\.)*')(?:\\h+(?:-?\\w+|@))*\\h+)?(r?)(\"\"\"|'''|```)")
static var line_edges := RegEx.create_from_string(" *\\n *")
static var spaces := RegEx.create_from_string(" +")
static var wrapped := RegEx.create_from_string("[ \\n]+")
static var escape := RegEx.create_from_string("\\\\(u([0-9a-fA-F]{1,4})|.)")

static func unescape(text: String) -> String:
	var result := ""
	var start := 0
	for found in escape.search_all(text):
		result += text.substr(start, found.get_start() - start)
		var code := found.get_string(1)
		if code in ["{", "[", "%"]: result += code + code
		elif code == "n": result += "\n"
		elif found.get_string(2) != "": result += String.chr(found.get_string(2).hex_to_int())
		else: result += code
		start = found.get_end()
	return result + text.substr(start)

static func expand(source: String) -> String:
	if not (source.contains('"""') or source.contains("'''") or source.contains("```") or source.contains("rpy")): return source
	var lines := source.split("\n")
	var delimiter: String = DELIMITERS.double
	var dialogue := false
	var python := -1
	for row in Document.rows(source):
		var text: String = row.text
		if row.indent == 0:
			var mode := directive.search(text)
			if mode:
				delimiter = DELIMITERS[mode.get_string(1)]
				lines[row.line - 1] = ""
			dialogue = text.begins_with("label ") or text.begins_with("translate ") and not text.ends_with(" strings:") and not text.ends_with(" python:")
			python = -1
			continue
		if not dialogue or row.get("incomplete", false): continue
		if python >= 0:
			if row.indent > python: continue
			python = -1
		if text == "python:" or text.begins_with("python "):
			python = row.indent
			continue
		var match_open := opening.search(text)
		if not match_open or text.get_slice(" ", 0) in ["show", "scene", "hide", "play", "queue", "voice", "return", "call", "jump", "pause", "with"]: continue
		var quote := match_open.get_string(2)
		var first := match_open.get_end()
		var end := first
		while end < text.length() and text.substr(end, 3) != quote:
			end += 2 if text[end] == "\\" else 1
		if end >= text.length(): continue
		var suffix := text.substr(end + 3)
		if suffix.ends_with(":"): continue
		var prefix := " ".repeat(row.indent) + text.left(match_open.get_start(1))
		var body := text.substr(first, end - first)
		for i in range(row.line - 1, row.end): lines[i] = ""
		if match_open.get_string(1) == "r":
			lines[row.line - 1] = prefix + JSON.stringify(body) + suffix
			continue
		body = line_edges.sub(body.replace("\r\n", "\n"), "\n", true)
		var parts := PackedStringArray([body]) if delimiter.is_empty() else body.split(delimiter)
		var offset: int = row.line - 1
		for part in parts:
			var paragraph := part.strip_edges()
			if not paragraph.is_empty():
				var position := offset + part.left(part.find(paragraph)).count("\n")
				var value := unescape((spaces if delimiter.is_empty() else wrapped).sub(paragraph, " ", true))
				lines[position] = " ".repeat(row.indent) + "nvl clear" if value == "{clear}" else prefix + JSON.stringify(value) + suffix
			offset += part.count("\n") + delimiter.length()
	return "\n".join(lines)
