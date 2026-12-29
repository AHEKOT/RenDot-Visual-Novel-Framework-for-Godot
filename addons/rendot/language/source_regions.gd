@tool
extends "res://addons/rendot/language/source_pattern.gd"
## Convert a hidden initialization loop that publishes marked regions as display text.
## Only the script strings already read by the importer are available to the scanner.
const Document = preload("res://addons/rendot/language/source_document.gd")
const Arguments = preload("res://addons/rendot/language/statement_arguments.gd")
var opening := ""
var closing := ""
var strip_bom := false

# Only literal comment markers and a single word capture. Never run a supplied regex.
static func marker(pattern: String) -> String:
	if not pattern.begins_with("\\s*#") or not pattern.ends_with(" (\\w+)"): return ""
	var word := pattern.trim_prefix("\\s*#").trim_suffix(" (\\w+)")
	return "#" + word + " " if word.is_valid_identifier() else ""

func recognize(block: Dictionary) -> bool:
	rows = Document.rows(block.text)
	literal_slots = ["_start", "_end", "_duplicate", "_missing", "_unfinished"]
	preserve_escapes = true
	if not take(0, "init python hide:"): return false
	if not take(1, "import os.path") and not take(1, "import os"): return false
	if not take(1, "import re") or not take(1, "_files = []"): return false
	if not take(1, "for _item in renpy.list_files():"): return false
	if not take(2, 'if _item.endswith(".rpy"):') or not take(3, "_files.append(_item)"): return false
	if not take(1, "for _path in _files:"): return false
	var guarded := take(2, "try:")
	if not take(2 + int(guarded), 'with open(os.path.join(renpy.config.gamedir, _path), "r") as _stream:'): return false
	if not take(3 + int(guarded), "_lines = _stream.readlines()"): return false
	if guarded and (not take(2, "except Exception:") or not take(3, "_lines = []")): return false
	if not take(2, "_active = set()") or not take(2, "for _line in _lines:"): return false
	if not take(3, "_line = _line.rstrip()"): return false
	strip_bom = take(3, '_line = _line.lstrip("\\ufeff")')
	if not take(3, "_match = re.match(_start, _line)") or not take(3, "if _match:"): return false
	if not take(4, "_key = _match.group(1)") or not take(4, "if _key in _catalog:"): return false
	if not take(5, "raise Exception(_duplicate, _key)") and not take(5, "raise Exception(_duplicate)"): return false
	if not take(4, "_active.add(_key)") or not take(4, "_catalog[_key] = []") or not take(4, "continue"): return false
	if not take(3, "_match = re.match(_end, _line)") or not take(3, "if _match:"): return false
	if not take(4, "_key = _match.group(1)") or not take(4, "if _key not in _active:"): return false
	if not take(5, "raise Exception(_missing, _key)") and not take(5, "raise Exception(_missing)"): return false
	if not take(4, "_active.remove(_key)") or not take(4, "continue"): return false
	var iterator := "_item" if take(3, "for _item in _active:") else "_entry"
	if iterator == "_entry" and not take(3, "for _entry in _active:"): return false
	if not take(4, "_catalog[" + iterator + "].append(_line)") or not take(2, "if _active:"): return false
	if not take(3, "raise Exception(_unfinished % (_active, _path))") and not take(3, "raise Exception(_unfinished)"): return false
	if cursor != rows.size(): return false
	for slot in bindings:
		if slot not in literal_slots and bindings[slot] in ["re", "os", "set", "open", "Exception", "store"]: return false
	opening = marker(bindings._start)
	closing = marker(bindings._end)
	return not opening.is_empty() and not closing.is_empty() and opening != closing

# Require a single empty dictionary before this reader. Another initializer
# writing into the same table could make a marker overwrite a live entry.
func has_catalog(scripts: Dictionary, early_values: Dictionary) -> bool:
	var target: String = bindings._catalog
	var empty := RegEx.create_from_string("^" + target + "\\s*=\\s*\\{\\s*\\}$")
	var write := RegEx.create_from_string("^(?:store\\.)?" + target + "\\s*(?:\\[|\\.|[+|]?=(?!=))")
	var earlier := RegEx.create_from_string("^init +-[1-9][0-9]* +python *:$")
	var declared := false
	for path: String in scripts:
		if path.begins_with("tl/") or not path.ends_with(".rpy") or target not in scripts[path]: continue
		for block in Document.blocks(scripts[path]):
			if target not in block.text: continue
			var declaration := Document.declaration_header(block.header)
			if declaration.get("name") == target and declaration.get("kind") in ["define", "default", "define_update"]: return false
			var early: bool = early_values.get(path, {}).has(block.line)
			if not early and not block.header.ends_with("python:"): continue
			var body := Document.rows(block.text)
			for row in body.slice(1):
				if early and row.indent > body[1].indent: continue
				if not write.search(row.text): continue
				if declared or row.indent != body[1].indent or not empty.search(row.text): return false
				if not early and not earlier.search(block.header): return false
				declared = true
	return declared

static func problem(path: String, number: int, message: String) -> Dictionary:
	return {"file":path, "line":number, "code":"source-region", "severity":"error", "message":message}

func collect(scripts: Dictionary, keys: Dictionary) -> Dictionary:
	var entries := {}
	var word := RegEx.create_from_string("^[\\p{L}\\p{N}_]+")
	var paths := scripts.keys()
	paths.sort()
	for path: String in paths:
		if not path.ends_with(".rpy") or path.begins_with("saves/"): continue
		var source: String = scripts[path]
		if opening not in source and closing not in source: continue
		var active := {}
		var lines := source.trim_prefix("\ufeff").split("\n")
		for i in lines.size():
			var text := lines[i].strip_edges(false, true)
			if strip_bom: text = text.lstrip("\ufeff")
			var trimmed := text.strip_edges(true, false)
			var prefix := opening if trimmed.begins_with(opening) else closing
			if trimmed.begins_with(prefix):
				var found := word.search(trimmed.substr(prefix.length()))
				if found:
					var name := found.get_string()
					if prefix == opening:
						if name in entries or name in keys: return problem(path, i+1, "Duplicate source region: " + name)
						active[name] = i+1
						entries[name] = []
					elif not active.erase(name): return problem(path, i+1, "Source region is not open: " + name)
					continue
			for key in active: entries[key].append(text)
		if not active.is_empty():
			var key: String = active.keys()[0]
			return problem(path, active[key], "Unclosed source region: " + key)
	var output := PackedStringArray(["init python:"])
	for key in entries:
		keys[key] = true
		output.append("    %s[%s] = %s" % [bindings._catalog, JSON.stringify(key), Arguments.literal(entries[key])])
	if entries.is_empty(): output.append("    pass")
	return {"lines": output}
