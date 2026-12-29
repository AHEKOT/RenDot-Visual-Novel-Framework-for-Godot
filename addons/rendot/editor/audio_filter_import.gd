@tool
extends RefCounted
## Resolve documented filter module aliases without loading Python modules.
const Document = preload("res://addons/rendot/language/source_document.gd")
const Parser = preload("res://addons/rendot/language/expression_parser.gd")
const Headers = preload("res://addons/rendot/editor/persistent_helper_import.gd")
const API = preload("res://addons/rendot/language/native_api.gd")
static var definition := RegEx.create_from_string("^define +(" + Headers.IDENTIFIER + ") *=[ ]*renpy\\.audio\\.filter$")
static var module := RegEx.create_from_string("^import +renpy\\.audio\\.filter +as +(" + Headers.IDENTIFIER + ")$")

static func aliases(sources: Dictionary) -> Dictionary:
	var declared := {}
	var rejected := {}
	for path in sources:
		if "renpy.audio.filter" not in sources[path]: continue
		var rows := Document.rows(sources[path])
		var depth := -1
		for i in rows.size():
			var row: Dictionary = rows[i]
			if row.indent == 0:
				depth = rows[i+1].indent if Headers.initializer.search(row.text) and i+1 < rows.size() else -1
			elif row.indent != depth: continue
			var match_row := definition.search(row.text) if row.indent == 0 else module.search(row.text)
			if not match_row or row.get("incomplete", false): continue
			var alias := match_row.get_string(1)
			if declared.has(alias) or alias in ["renpy", "audio", "store", "persistent", "config", "gui"]: rejected[alias] = true
			declared[alias] = {"path": path, "line": row.line, "indent": row.indent}
	if declared.is_empty(): return {}
	# Preserve diagnostics for modules used as data, rebound names and unknown methods.
	for path in sources:
		for row in Document.rows(sources[path]):
			if not declared.keys().any(func(alias): return alias in row.text): continue
			var tokens := Parser.new().lex(row.text)
			for i in tokens.size():
				var alias: String = tokens[i].text
				if tokens[i].kind != "name" or not declared.has(alias) or i > 0 and tokens[i-1].text == ".": continue
				if declared[alias].path == path and declared[alias].line == row.line: continue
				if i+3 >= tokens.size() or tokens[i+1].text != "." or tokens[i+3].text != "(" or not API.SOURCE_NAMES.has("renpy.audio.filter." + tokens[i+2].text):
					rejected[alias] = true
	var result := {}
	for alias in declared:
		if rejected.has(alias): continue
		var record: Dictionary = declared[alias]
		var lines: PackedStringArray = sources[record.path].split("\n")
		lines[record.line-1] = "" if record.indent == 0 else " ".repeat(record.indent) + "pass"
		sources[record.path] = "\n".join(lines)
		for name in API.SOURCE_NAMES:
			if name.begins_with("renpy.audio.filter."): result[alias + "." + name.get_slice(".", 3)] = API.SOURCE_NAMES[name]
	return result
