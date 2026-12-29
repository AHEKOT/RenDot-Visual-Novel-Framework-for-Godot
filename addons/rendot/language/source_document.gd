@tool
extends RefCounted

## Read the supported Ren'Py say argument without evaluating source code.
static func say_multiple(tokens: Array, start: int) -> Dictionary:
	if start + 1 >= tokens.size() or tokens[start].text != "(" or tokens[start + 1].text != "multiple": return {}
	var end := start + 4
	if end < tokens.size() and tokens[end].text == ",": end += 1
	var error := "Expected (multiple=N) with a positive literal integer."
	if end >= tokens.size() or tokens[start + 2].text != "=" or tokens[end].text != ")": return {"error": error}
	var number: Dictionary = tokens[start + 3]
	if not number.get("value") is int or number.value <= 0 or number.value > 10000: return {"error": error}
	return {"count": number.value, "literal": number.text, "end": end + 1}
## Shared lossless source spans for the compiler, catalog and importer.
const STORY_EXTENSION := "rds"
const INTRO_PATH := "scripts/intro." + STORY_EXTENSION
const INTRO_LABELS := ["splashscreen", "before_main_menu", "main_menu", "main_menu_screen"]
const INDENT_SIZE := 4
static var priority_header := RegEx.create_from_string("^(define|default)\\s+(-?\\d+)\\s+")
static var value_header := RegEx.create_from_string("^(define|default)\\s+([A-Za-z_][A-Za-z_0-9.]*)\\s*=\\s*([\\s\\S]+)$")
static var update_header := RegEx.create_from_string("^define\\s+([A-Za-z_][A-Za-z_0-9.]*)\\s*(?:\\[|[+|]=)")
static var label_header := RegEx.create_from_string("^label\\s+(\\.?[A-Za-z_][A-Za-z_0-9.]*)\\s*(?:\\(([\\s\\S]*)\\))?\\s*:$")
static var menu_header := RegEx.create_from_string("^menu(?:\\s+(\\.?[A-Za-z_][A-Za-z_0-9.]*))?\\s*(\\([\\s\\S]*\\))?\\s*:$")
static var layered_image_header := RegEx.create_from_string("^layeredimage\\s+([A-Za-z_][A-Za-z_0-9]*(?:\\s+[A-Za-z_][A-Za-z_0-9]*)*)\\s*:$")
static var image_header := RegEx.create_from_string("^image\\s+([^=:]+?)\\s*(=|:)\\s*([\\s\\S]*)$")
static var node_header := RegEx.create_from_string("^(transform|screen)\\s+(\\w+)\\s*(?:\\((.*?)\\))?\\s*:$")
static var label_target_header := RegEx.create_from_string("^(\\.?[A-Za-z_][A-Za-z_0-9.]*)([\\s\\S]*)$")
static var label_reference_header := RegEx.create_from_string("^\\s*(jump|call|label)\\s+(\\.?[A-Za-z_][A-Za-z_0-9.]*)")

static func decode_source(bytes: PackedByteArray) -> Dictionary:
	var source := bytes.get_string_from_utf8()
	var has_bom := bytes.slice(0, 3) == PackedByteArray([0xef, 0xbb, 0xbf])
	if ("\ufeff" + source if has_bom else source).to_utf8_buffer() != bytes: return {}
	return {"text": source, "has_bom": has_bom}

static func declaration_header(text: String) -> Dictionary:
	if text.begins_with("define") or text.begins_with("default"):
		var order := priority_header.search(text)
		var definition := order.get_string(1) + " " + text.substr(order.get_end()) if order else text
		var found := value_header.search(definition)
		if found:
			return {"kind": found.get_string(1), "name": found.get_string(2), "expression": found.get_string(3), "priority": int(order.get_string(2)) if order else 0}
		found = update_header.search(definition)
		if found:
			return {"kind": "define_update", "name": found.get_string(1), "assignment": definition.trim_prefix("define").strip_edges(), "priority": int(order.get_string(2)) if order else 0}
		if order: return {"normalized": definition}
	elif text.begins_with("label"):
		var found := label_header.search(text)
		if found: return {"kind": "label", "name": found.get_string(1), "parameters": found.get_string(2)}
	elif text.begins_with("image"):
		var found := image_header.search(text)
		if found:
			return {"kind": "image", "name": found.get_string(1).strip_edges(), "expression": found.get_string(3), "block": found.get_string(2) == ":"}
	elif text.begins_with("transform") or text.begins_with("screen"):
		var found := node_header.search(text)
		if found: return {"kind": found.get_string(1), "name": found.get_string(2), "parameters": found.get_string(3)}
	return {}

static func qualify_label(name: String, scope: String) -> String:
	return scope.get_slice(".", 0) + name if name.begins_with(".") else name

static func label_reference(text: String) -> RegExMatch:
	var found := label_reference_header.search(text)
	if found == null or found.get_string(1) == "label": return found
	var following := text.substr(found.get_end(2))
	if following.begins_with(" ") and found.get_string(2) == "expression": return null
	if following.begins_with(" ") and found.get_string(1) == "call" and found.get_string(2) == "screen": return null
	return found

static func indentation_columns(line: String) -> int:
	var columns := 0
	for character in line:
		match character:
			" ": columns += 1
			"\t": columns += INDENT_SIZE - columns % INDENT_SIZE
			_: break
	return columns

static func rows(source: String) -> Array:
	var result := []
	var lines := source.trim_prefix("\ufeff").split("\n")
	var quote := ""
	var depth := 0
	var text := ""
	var start := 1
	var indent := 0
	for number in lines.size():
		var line := lines[number]
		if text.is_empty():
			start = number + 1
			indent = indentation_columns(line)
		var clean := ""
		var i := 0
		while i < line.length():
			var c := line[i]
			if not quote.is_empty():
				if c == "\\" and i + 1 < line.length():
					clean += line.substr(i, 2)
					i += 2
					continue
				if line.substr(i, quote.length()) == quote:
					clean += quote
					i += quote.length()
					quote = ""
					continue
			elif c == "#": break
			elif c in ['"', "'"] or line.substr(i, 3) == "```":
				quote = c.repeat(3) if line.substr(i, 3) == c.repeat(3) else c
				clean += quote
				i += quote.length()
				continue
			elif c in ["(", "[", "{"]: depth += 1
			elif c in [")", "]", "}"]: depth -= 1
			clean += c
			i += 1
		var continued := quote.is_empty() and clean.rstrip(" \r").ends_with("\\")
		text += clean.rstrip(" \r").trim_suffix("\\") + " " if continued else clean + "\n"
		if quote.is_empty() and depth <= 0 and not continued:
			if not text.strip_edges().is_empty(): result.append({"line": start, "end": number + 1, "indent": indent, "text": text.strip_edges(), "raw": text})
			text = ""
	if not text.strip_edges().is_empty(): result.append({"line": start, "end": lines.size(), "indent": indent, "text": text.strip_edges(), "raw": text, "incomplete": true})
	return result

static func story_rows(source: String) -> Array:
	var result := rows(source)
	for row: Dictionary in result:
		var header := declaration_header(row.text)
		if not header.is_empty(): row["declaration"] = header
	return result

static func is_docstring(row: Dictionary) -> bool:
	if row.get("incomplete", false): return false
	var text: String = row.text
	var delimiter := text.left(3)
	return text.length() >= 6 and delimiter in ['"""', "'''"] and text.ends_with(delimiter)

static func has_script_payload(source: String) -> bool:
	var initializer := RegEx.create_from_string("^(?:init(?:\\s+-?\\d+)?(?:\\s+python)?|initialize\\s+[+-]?\\d+)\\s*:$")
	var in_initializer := false
	for row in rows(source):
		if row.get("incomplete", false): return true
		if row.indent == 0:
			in_initializer = initializer.search(row.text) != null
			if in_initializer or is_docstring(row): continue
		elif in_initializer and is_docstring(row): continue
		if row.text not in ["pass", "$ pass"]: return true
	return false

static func blocks(source: String, attach_docstrings := false) -> Array:
	var starts := []
	for row in rows(source):
		if row.indent == 0 and not (attach_docstrings and is_docstring(row)): starts.append(row)
	var lines := source.trim_prefix("\ufeff").split("\n")
	var result := []
	if starts.is_empty(): return [{"line": 1, "text": source, "header": ""}]
	if starts[0].line > 1: result.append({"line": 1, "text": "\n".join(lines.slice(0, starts[0].line - 1)) + "\n", "header": ""})
	for i in starts.size():
		var end: int = starts[i + 1].line - 1 if i + 1 < starts.size() else lines.size()
		result.append({"line": starts[i].line, "text": "\n".join(lines.slice(starts[i].line - 1, end)) + "\n", "header": starts[i].text})
	return result

static func category(header: String) -> String:
	if RegEx.create_from_string("^(define|default)\\s+persistent\\.").search(header): return "persistent"
	if RegEx.create_from_string("^define\\s+\\w+\\s*=\\s*(Character|DynamicCharacter|NVLCharacter)\\s*\\(").search(header): return "characters"
	if header.begins_with("image ") or header.begins_with("layeredimage "):
		var tag := header.substr(13 if header.begins_with("layeredimage ") else 6).get_slice(" ", 0).trim_suffix(":").to_lower()
		if tag in ["bg", "background"]: return "backgrounds"
		if tag == "cg": return "cg"
		return "sprites"
	if RegEx.create_from_string("^(define|default)\\s+audio\\.").search(header): return "audio"
	if header.begins_with("define ") or header.begins_with("default "): return "variables"
	if header.begins_with("screen ") or header.begins_with("style "): return "gui"
	if header.begins_with("label "): return "story"
	if header.begins_with("init ") or header == "init:" or header.begins_with("initialize "): return "initialization"
	if header.begins_with("transform "): return "transforms"
	return "extensions"

static func label_name(header: String) -> String:
	var label := RegEx.create_from_string("^label\\s+(\\.?[A-Za-z_][A-Za-z_0-9.]*)\\s*[:(]").search(header)
	return label.get_string(1) if label else ""

static func catalog_target(section: String, relative: String) -> String:
	if section == "intro": return INTRO_PATH
	if section == "story":
		var path := relative.trim_prefix("scripts/").trim_prefix("script/")
		return "scripts/story/" + path.get_basename() + "." + STORY_EXTENSION
	if section == "gui": return "gui/" + relative
	if section in ["initialization", "transforms", "extensions"]:
		var suffix: String = {"initialization": "init", "transforms": "transforms", "extensions": "extensions"}[section]
		return "scripts/" + section + "/" + relative.get_basename() + "." + suffix + ".rpy"
	return "scripts/" + section + ".rpy"

static func import_key(path: String) -> String:
	return path.trim_prefix("scripts/") if path.begins_with("scripts/") else "../" + path

static func import_files(directory: String, problems: Array) -> Array[String]:
	return files(directory, "", 0, problems, ProjectSettings.globalize_path(directory).simplify_path())

static func internal_file_link(access: DirAccess, path: String, root: String) -> bool:
	var target := access.read_link(path.get_file())
	if target.is_empty(): return false
	if OS.has_feature("windows"): target = target.replace("\\", "/")
	var resolved := ProjectSettings.globalize_path(path.get_base_dir()).simplify_path()
	if target.is_absolute_path():
		var prefix := root.trim_suffix("/") + "/"
		if not target.begins_with(prefix): return false
		resolved = root
		target = target.trim_prefix(prefix)
	# Walk in filesystem order so a directory link before ".." cannot be folded away.
	for part in target.split("/", false):
		if part == ".": continue
		if part == "..":
			if resolved == root: return false
			resolved = resolved.get_base_dir()
		else:
			resolved = resolved.path_join(part)
			if access.is_link(resolved): return false
	return resolved.begins_with(root.trim_suffix("/") + "/") and FileAccess.file_exists(resolved)

static func files(directory: String, extension := "", depth := 0, problems: Array = [], link_root := "") -> Array[String]:
	var result: Array[String] = []
	if depth > 64:
		problems.append({"file": directory, "line": 1, "severity": "error", "code": "source-directory", "message": "Directory nesting exceeds 64 levels; reorganize this source directory."})
		return result
	var access := DirAccess.open(directory)
	if access == null:
		problems.append({"file": directory, "line": 1, "severity": "error", "code": "source-directory", "message": "Cannot read this source directory."})
		return result
	for file in DirAccess.get_files_at(directory):
		if not extension.is_empty() and file.get_extension() != extension: continue
		var path := directory.path_join(file)
		if not link_root.is_empty() and access.is_link(file) and not internal_file_link(access, path, link_root):
			problems.append({"file": path, "line": 1, "severity": "error", "code": "source-file-link", "message": "File symlinks must refer directly to a file inside the source directory."})
			continue
		result.append(path)
	for folder in DirAccess.get_directories_at(directory):
		if folder.begins_with(".") or folder in ["cache", "saves", "__pycache__"]: continue
		if access.is_link(folder):
			problems.append({"file": directory.path_join(folder), "line": 1, "severity": "error", "code": "source-directory", "message": "Directory symlinks are not followed. Supply a regular source directory to preserve and import its contents."})
			continue
		result.append_array(files(directory.path_join(folder), extension, depth + 1, problems, link_root))
	result.sort()
	return result
