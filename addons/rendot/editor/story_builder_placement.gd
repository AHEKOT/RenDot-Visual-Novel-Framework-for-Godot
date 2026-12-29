@tool
extends RefCounted

const Document = preload("res://addons/rendot/language/source_document.gd")

static func context(editor: CodeEdit) -> Dictionary:
	var rows := Document.rows(editor.text)
	var caret := editor.get_caret_line() + 1
	var current := -1
	for index in rows.size():
		if rows[index].line > caret: break
		current = index
	var position := caret
	var indent := Document.indentation_columns(editor.get_line(caret - 1))
	var replace := editor.get_line(caret - 1).strip_edges().is_empty()
	var incomplete := false
	if current >= 0:
		var row: Dictionary = rows[current]
		if caret <= row.end:
			position = row.end + 1
			indent = row.indent
			replace = false
			incomplete = row.get("incomplete", false)
			if row.text.ends_with(":"): indent = child_indent(rows, current)
		elif replace and indent == 0:
			indent = child_indent(rows, current) if row.text.ends_with(":") else row.indent
	var parents := []
	var outer_indent := indent
	for index in range(current, -1, -1):
		var row: Dictionary = rows[index]
		if row.indent >= outer_indent: continue
		if not row.text.ends_with(":"): break
		parents.push_front(index)
		outer_indent = row.indent
	return {"rows": rows, "caret": caret, "current": current, "position": position, "indent": indent, "replace": replace, "parents": parents, "incomplete": incomplete}

static func word(row: Dictionary) -> String:
	return str(row.text).get_slice(" ", 0).get_slice("(", 0).trim_suffix(":")

static func child_indent(rows: Array, index: int) -> int:
	var indent: int = rows[index].indent
	if index + 1 < rows.size() and rows[index + 1].indent > indent: return rows[index + 1].indent
	return indent + Document.INDENT_SIZE

static func after_block(rows: Array, index: int) -> int:
	var indent: int = rows[index].indent
	for sibling in range(index + 1, rows.size()):
		if rows[sibling].indent <= indent: return sibling
	return rows.size()

static func anchor(view: Dictionary, item: Dictionary, values: Dictionary = {}) -> Dictionary:
	var rows: Array = view.rows
	var parents: Array = view.parents
	var root := "" if parents.is_empty() else word(rows[parents[0]])
	var parent := "" if parents.is_empty() else word(rows[parents.back()])
	var scope: String = item.scope
	var position: int = view.position
	var indent: int = view.indent
	var replace: bool = view.replace
	if view.incomplete: return {"error": "Finish the current statement before inserting."}
	if scope == "top" or (scope == "declaration" and not (root == "initialize" and parent == "initialize")):
		var end := 0
		for row in rows:
			if row.line > view.caret and row.indent == 0:
				# A new global label must stay after the preceding label's local declarations.
				if item.title != "Label" or str(values.get("name", "")).begins_with(".") or word(row) == "label" and not str(row.text).begins_with("label ."):
					break
			end = row.end
		if item.title == "Label" and str(values.get("name", "")).begins_with(".") and global_label(rows, end + 1).is_empty():
			return {"error": "Place the caret after a global label to add a local label."}
		position = end + 1
		indent = 0
		replace = view.replace and position == view.caret
	elif scope == "branch" or scope == "layered_branch":
		var branch := branch_anchor(view, scope == "layered_branch", item.title in ["Else", "Fallback image"])
		if branch.is_empty(): return {"error": "Place the caret in the matching if / elif block."}
		position = branch.position
		indent = branch.indent
		replace = false
	elif scope == "menu":
		var enclosing := nearest(rows, parents, ["menu"])
		if root != "label" or enclosing < 0 or nearest(rows, parents, ["scene", "show"]) > enclosing:
			return {"error": "Place the caret inside a scenario menu."}
		indent = child_indent(rows, enclosing)
		if item.title == "Menu set":
			for index in range(enclosing + 1, after_block(rows, enclosing)):
				if rows[index].indent == indent and word(rows[index]) == "set": return {"error": "This menu already has a set clause."}
		position = at_child_boundary(view, enclosing, indent)
		replace = view.replace and position == view.caret
	elif scope == "atl" or scope == "atl_start":
		var animation := nearest(rows, parents, ["transform", "image", "scene", "show"])
		if animation < 0 or root == "layeredimage": return {"error": "Place the caret inside an ATL block."}
		if scope == "atl_start":
			if word(rows[animation]) != "image": return {"error": "The animation timebase belongs at the start of an image block."}
			for index in range(animation + 1, after_block(rows, animation)):
				if rows[index].text == "animation": return {"error": "This image already has an animation timebase."}
			position = rows[animation].end + 1
			indent = child_indent(rows, animation)
			replace = false
	elif scope == "layered" or scope == "layered_root":
		if root != "layeredimage" or parent != "layeredimage" and (scope != "layered" or parent != "group"):
			return {"error": "Place the caret in the layered image or a compatible attribute group."}
	elif scope == "style":
		if parent != "style": return {"error": "Place the caret inside a style block."}
	elif scope in ["story", "shared"]:
		var allowed_root := root == "label" or root == "initialize" and scope == "shared"
		if not allowed_root or parent == "menu" or nearest(rows, parents, ["scene", "show", "image", "transform", "style", "layeredimage"]) >= 0:
			return {"error": "Place the caret inside a compatible scenario block."}
	return {"position": position, "indent": indent, "replace": replace, "error": ""}

static func nearest(rows: Array, parents: Array, words: Array) -> int:
	for parent in range(parents.size() - 1, -1, -1):
		var index: int = parents[parent]
		if word(rows[index]) in words: return index
	return -1

static func at_child_boundary(view: Dictionary, parent: int, indent: int) -> int:
	var rows: Array = view.rows
	var current: int = view.current
	if current == parent: return rows[parent].end + 1
	while current > parent and rows[current].indent > indent: current -= 1
	if current <= parent: return rows[parent].end + 1
	var last := after_block(rows, current) - 1
	return maxi(rows[last].end + 1, view.position) if view.replace and view.indent == indent else rows[last].end + 1

static func branch_anchor(view: Dictionary, layered: bool, add_else: bool) -> Dictionary:
	var rows: Array = view.rows
	var parents: Array = view.parents
	if parents.is_empty(): return {}
	var root := word(rows[parents[0]])
	if (layered and root != "layeredimage") or (not layered and root not in ["label", "initialize"]): return {}
	if nearest(rows, parents, ["scene", "show", "image", "transform"]) >= 0: return {}
	var first := nearest(rows, parents, ["if", "elif", "else"])
	if first < 0: return {}
	var indent: int = rows[first].indent
	while word(rows[first]) != "if":
		first -= 1
		while first >= 0 and rows[first].indent > indent: first -= 1
		if first < 0 or rows[first].indent != indent or word(rows[first]) not in ["if", "elif"]: return {}
	var next := after_block(rows, first)
	while next < rows.size() and rows[next].indent == indent and word(rows[next]) == "elif":
		next = after_block(rows, next)
	if add_else and next < rows.size() and rows[next].indent == indent and word(rows[next]) == "else": return {}
	return {"position": rows[next - 1].end + 1, "indent": indent}

static func global_label(rows: Array, position: int) -> String:
	var name := ""
	for row in rows:
		if row.line >= position: break
		if row.indent == 0:
			var header := Document.declaration_header(row.text)
			if header.get("kind") == "label" and not str(header.name).begins_with("."): name = header.name
		elif word(row) == "menu":
			var menu := Document.menu_header.search(row.text)
			if menu != null and not menu.get_string(1).is_empty() and not menu.get_string(1).begins_with("."): name = menu.get_string(1)
	return name

static func insert(editor: CodeEdit, code: String, target: Dictionary, select_name := "") -> void:
	var position: int = target.position - 1
	var indent := " ".repeat(target.indent)
	var snippet := indent + code.replace("\n", "\n" + indent)
	editor.begin_complex_operation()
	var start := position
	if position >= editor.get_line_count():
		start = editor.get_line_count() - 1
		editor.set_caret_line(start)
		editor.set_caret_column(editor.get_line(start).length())
		editor.insert_text_at_caret("\n" + snippet, 0)
		start += 1
	else:
		editor.set_caret_line(position)
		editor.set_caret_column(0)
		if target.replace:
			editor.select(position, 0, position, editor.get_line(position).length(), 0)
			editor.insert_text_at_caret(snippet, 0)
		else:
			editor.insert_text_at_caret(snippet + "\n", 0)
	if not select_name.is_empty():
		var column := indent.length() + 6
		editor.set_caret_line(start)
		editor.set_caret_column(column + select_name.length())
		editor.select(start, column, start, column + select_name.length(), 0)
	elif position < editor.get_line_count():
		var last := start + code.count("\n")
		editor.set_caret_line(last)
		editor.set_caret_column(editor.get_line(last).length())
	editor.end_complex_operation()
	editor.grab_focus()
	editor.adjust_viewport_to_caret()
