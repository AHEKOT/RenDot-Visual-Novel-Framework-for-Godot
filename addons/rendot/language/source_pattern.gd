@tool
extends RefCounted
## Match whole logical rows with consistent indentation and identifier bindings.
const Parser = preload("res://addons/rendot/language/expression_parser.gd")
var literal_slots := []
var preserve_escapes := false
var rows := []
var cursor := 0
var levels := []
var bindings := {}

# Underscored identifiers bind author-defined names across the reader and writer.
func take(depth: int, pattern: String) -> bool:
	if cursor >= rows.size() or depth > levels.size(): return false
	var row: Dictionary = rows[cursor]
	if row.get("incomplete", false): return false
	if depth < levels.size() and row.indent != levels[depth]: return false
	if depth and row.indent <= levels[depth - 1]: return false
	var lexer := Parser.new()
	lexer.preserve_unknown_string_escapes = preserve_escapes
	var tokens := lexer.lex(row.text)
	var expected := lexer.lex(pattern)
	if not lexer.error.is_empty() or tokens.size() != expected.size(): return false
	var names := bindings.duplicate()
	for i in tokens.size():
		var token: Dictionary = tokens[i]
		var slot: String = expected[i].text
		if slot in literal_slots or slot == "_margin":
			if token.kind != "literal": return false
			if slot == "_margin":
				if not token.value is int or token.value < 0: return false
			elif not token.value is String: return false
			if names.get_or_add(slot, token.value) != token.value: return false
		elif slot.begins_with("_"):
			if token.kind != "name" or token.text in ["len", "renpy", "True", "False", "None"]: return false
			if not names.has(slot) and token.text in names.values(): return false
			if names.get_or_add(slot, token.text) != token.text: return false
		elif slot != token.text or expected[i].get("value") != token.get("value"): return false
	bindings = names
	levels.resize(depth + 1)
	levels[depth] = row.indent
	cursor += 1
	return true
