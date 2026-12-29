@tool
extends RefCounted
## Exact spans in the live CodeEdit buffer. Vector4i stores start/end line and column.

const Document = preload("res://addons/rendot/language/source_document.gd")
const NONE := Vector4i(-1, 0, -1, 0)

static func selections(editor: CodeEdit) -> Array[Vector4i]:
	var result: Array[Vector4i] = []
	for caret in editor.get_caret_count():
		if editor.has_selection(caret):
			result.append(Vector4i(editor.get_selection_from_line(caret), editor.get_selection_from_column(caret),
				editor.get_selection_to_line(caret), editor.get_selection_to_column(caret)))
	return result

static func offset(source: String, line: int, column: int) -> int:
	var start := 0
	for row in line:
		start = source.find("\n", start) + 1
	return start + column

static func point(source: String, position: int) -> Vector2i:
	var prefix := source.left(position)
	return Vector2i(prefix.count("\n"), position - prefix.rfind("\n") - 1)

static func span(source: String, start: int, end: int) -> Vector4i:
	var a := point(source, start)
	var b := point(source, end)
	return Vector4i(a.x, a.y, b.x, b.y)

static func value(editor: CodeEdit, range_: Vector4i) -> String:
	if range_.x == range_.z: return editor.get_line(range_.x).substr(range_.y, range_.w - range_.y)
	var lines := PackedStringArray([editor.get_line(range_.x).substr(range_.y)])
	for line in range(range_.x + 1, range_.z):
		lines.append(editor.get_line(line))
	lines.append(editor.get_line(range_.z).left(range_.w))
	return "\n".join(lines)

static func capture(path: String, source: String, range_: Vector4i) -> Dictionary:
	var start := offset(source, range_.x, range_.y)
	var end := offset(source, range_.z, range_.w)
	var fragment := source.substr(start, end - start)
	if fragment.is_empty(): return {}
	var scope := scope_at(label_scopes(source), start)
	var duplicate := source.find(fragment, start + 1)
	var duplicate_before := source.find(fragment, scope.start)
	return {
		"path": path, "line": range_.x + 1, "last_line": range_.z + (1 if range_.w > 0 else 0),
		"start": start, "length": fragment.length(), "sample": fragment.left(160),
		"digest": fragment.sha256_text(), "revision": source.sha256_text(),
		"label": scope.name.get_slice(".", 0), "scope": scope.name,
		"ambiguous": (duplicate >= 0 and duplicate < scope.end) or (duplicate_before >= 0 and duplicate_before < start),
		"before": source.substr(maxi(0, start - 80), mini(start, 80)), "after": source.substr(end, 80),
	}

static func caption(link: Dictionary) -> String:
	var lines := str(int(link.line))
	if link.last_line > link.line: lines += "–" + str(int(link.last_line))
	return "%s · %s" % [link.path.get_file(), lines]

static func label_scopes(source: String) -> Array[Dictionary]:
	var line_offsets := PackedInt32Array([0])
	var newline := source.find("\n")
	while newline >= 0:
		line_offsets.append(newline + 1)
		newline = source.find("\n", newline + 1)
	var scopes: Array[Dictionary] = [{"name": "", "start": 0, "end": source.length()}]
	var global := ""
	for row: Dictionary in Document.story_rows(source):
		var header: Dictionary = row.get("declaration", {})
		if header.get("kind", "") != "label" or row.indent != 0: continue
		var name: String = header.name
		if not name.begins_with("."): global = name
		var start: int = line_offsets[row.line - 1]
		scopes.back().end = start
		scopes.append({"name": Document.qualify_label(name, global), "start": start, "end": source.length()})
	return scopes

static func scope_at(scopes: Array[Dictionary], start: int) -> Dictionary:
	var low := 0
	var high := scopes.size()
	while low + 1 < high:
		var mid := (low + high) >> 1
		if scopes[mid].start <= start: low = mid
		else: high = mid
	return scopes[low]

static func resolve(source: String, link: Dictionary) -> Vector4i:
	var length := int(link.length)
	var origin := int(link.start)
	if link.revision == source.sha256_text():
		if origin >= 0 and length > 0 and origin + length <= source.length() and source.substr(origin, length).sha256_text() == link.digest:
			return span(source, origin, origin + length)
		return NONE
	var in_scope: Array[int] = []
	var matching: Array[int] = []
	var scopes := label_scopes(source)
	var found := source.find(link.sample)
	while found >= 0:
		var end := found + length
		if end <= source.length() and source.substr(found, length).sha256_text() == link.digest:
			var scope := scope_at(scopes, found)
			var same_scope: bool = scope.name == link.scope if link.has("scope") else scope.name.get_slice(".", 0) == link.label
			if same_scope: in_scope.append(found)
			var before: String = link.before
			var after: String = link.after
			if source.substr(maxi(0, found - before.length()), mini(found, before.length())) == before and source.substr(end, after.length()) == after:
				if not before.is_empty() or not after.is_empty(): matching.append(found)
		found = source.find(link.sample, found + 1)
	if matching.size() == 1: return span(source, matching[0], matching[0] + length)
	if in_scope.size() == 1 and not link.get("ambiguous", false): return span(source, in_scope[0], in_scope[0] + length)
	return NONE
