@tool
extends RefCounted
## Reads the same story and drafts used by the RenDot editor.

const Service = preload("res://addons/rendot/editor/project_service.gd")
const Model = preload("res://addons/rendot/editor/project_model.gd")
const Document = preload("res://addons/rendot/language/source_document.gd")
const Index = preload("res://addons/rendot/editor/completion_index.gd")
const Board = preload("res://addons/rendot/editor/story_board_model.gd")
const Catalog = preload("res://addons/rendot/editor/story_builder_catalog.gd")
const Placement = preload("res://addons/rendot/editor/story_builder_placement.gd")
const Edit = preload("res://addons/rendot/editor/story_bindings.gd")
const Tool = preload("res://addons/rendot/extensions/localization_mcp/agent.gd")

var completion: RefCounted

func _init(source_editors: RefCounted) -> void:
	completion = source_editors

static func definitions() -> Array[Dictionary]:
	var string := {"type": "string"}
	var integer := {"type": "integer"}
	var target := {"path": string, "label": string, "line": integer, "limit": integer, "offset": integer}
	var inspect_fields := target.merged({"action": {"enum": ["read", "symbols", "graph", "elements"]},
		"kind": {"enum": ["label", "character", "image", "audio", "variable", "transform", "transition", "screen", "service"]}, "query": string})
	var edits := {"path": string, "revision": string, "old_text": string, "new_text": string,
		"element": string, "line": integer, "values": {"type": "object"}}
	return [
		Tool.tool("rendot_script_inspect", "Read a .rds file or label, find symbols and story links, or list Script Elements. Uses the open editor draft when present.", inspect_fields, ["action"], true),
		Tool.tool("rendot_script_check", "Compile the current RenDot source and editor drafts without publishing a build. Returns diagnostics with file and line.", {"offset": integer, "limit": integer}, [], true),
		Tool.tool("rendot_script_preview", "Compile a proposed revision-checked exact text replacement or Script Element insertion and show the affected text.", edits, ["path", "revision"], true),
		Tool.tool("rendot_script_apply", "Apply a checked .rds replacement or Script Element insertion. Open scripts receive one Undo step in their buffer. Closed scripts are saved with a source revision check.", edits, ["path", "revision"], false),
		Tool.tool("rendot_script_save", "Save one checked .rds editor buffer without saving other tabs.", {"path": string, "revision": string}, ["path", "revision"], false),
	]

func dispatch(name: String, args: Dictionary) -> Dictionary:
	var registration := Model.registration()
	var config := load(registration) as Model.Config if not registration.is_empty() else null
	if config == null: return problem("NO_GAME", "Register a RenDot game first.")
	if name == "rendot_script_save": return save_draft(config, args)
	var overlays := drafts(config)
	match name:
		"rendot_script_inspect": return inspect(config, overlays, args)
		"rendot_script_check": return diagnostics(Service.new().preview_registration(registration, overlays), args)
		"rendot_script_preview", "rendot_script_apply":
			return change(config, overlays, args, name == "rendot_script_apply")
	return problem("UNKNOWN_TOOL", name)

func drafts(config: Resource) -> Dictionary:
	var result := {}
	var prefix: String = config.source_root.trim_suffix("/") + "/"
	for editor: CodeEdit in completion.documents:
		var path: String = completion.documents[editor].resource_path
		if path.begins_with(prefix) and FileAccess.file_exists(path) and editor.text != normalized(FileAccess.get_file_as_string(path)):
			result[path.trim_prefix(prefix)] = editor.text
	return result

static func normalized(source: String) -> String:
	return source.replace("\r\n", "\n").trim_prefix("\ufeff")

static func project_path(path: String) -> bool:
	if not path.begins_with("res://") or path != path.simplify_path() or "\\" in path or ":" in path.trim_prefix("res://"):
		return false
	var current := "res://"
	for part in path.trim_prefix("res://").split("/", false):
		if part.begins_with("."): return false
		var directory := DirAccess.open(current)
		if directory != null and directory.is_link(part): return false
		current = current.path_join(part)
	return current == path

func snapshot(config: Resource, input: String) -> Dictionary:
	var path: String = input if input.begins_with("res://") else config.source_root.path_join(input)
	var prefix: String = config.source_root.trim_suffix("/") + "/"
	if not project_path(path) or not path.begins_with(prefix) or path.get_extension() != Document.STORY_EXTENSION or path.trim_prefix(prefix).begins_with("tl/"):
		return problem("INVALID_PATH", "Choose a .rds file under the registered story root.")
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		if FileAccess.get_open_error() == ERR_FILE_NOT_FOUND: return problem("NOT_FOUND", "Story file not found: " + path)
		return problem("READ_FAILED", "Cannot read story file: " + path)
	var size := file.get_length()
	var bytes := file.get_buffer(size)
	file.close()
	if bytes.size() != size: return problem("CONFLICT", "The story file changed while reading. Read it again.")
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	if not bytes.is_empty(): digest.update(bytes)
	var hash := digest.finish().hex_encode()
	var decoded := Document.decode_source(bytes)
	if decoded.is_empty():
		return problem("INVALID_ENCODING", "Story files must contain valid UTF-8.")
	var disk: String = decoded.text
	var state := {"path": path, "relative": path.trim_prefix(prefix), "text": disk, "disk_hash": hash, "has_bom": decoded.has_bom,
		"draft": false, "editor": null, "disk_conflict": false}
	for editor: CodeEdit in completion.documents:
		if completion.documents[editor].resource_path != path: continue
		state.editor = editor
		state.draft = editor.text != normalized(disk)
		state.text = editor.text
		if state.draft:
			var tracked: Dictionary = completion.story_edits.get(editor, {})
			var text_hash := disk.sha256_text()
			state.disk_conflict = tracked.get("before", text_hash) != text_hash
		break
	state.revision = JSON.stringify([path, hash, state.text.sha256_text()]).sha256_text()
	return state

func symbols(config: Resource, overlays: Dictionary) -> RefCounted:
	var index := Index.new()
	index.configure(config)
	for path in overlays: index.update_file(config.source_root.path_join(path), overlays[path], false)
	if not overlays.is_empty(): index.rebuild()
	return index

func inspect(config: Resource, overlays: Dictionary, args: Dictionary) -> Dictionary:
	match str(args.get("action")):
		"read":
			var path := str(args.get("path", ""))
			var label := str(args.get("label", ""))
			if path.is_empty() and not label.is_empty():
				path = symbols(config, overlays).label_locations.get(label, {}).get("path", "")
				if path.is_empty(): return problem("NOT_FOUND", "Unknown story label: " + label)
			var state := snapshot(config, path)
			if state.has("error"): return state
			var lines: PackedStringArray = state.text.split("\n")
			var line := maxi(1, int(args.get("line", 1)))
			if not label.is_empty():
				var row: Dictionary = symbols(config, overlays).label_locations.get(label, {})
				if row.get("path", "") != state.path: return problem("NOT_FOUND", "Label not found in the selected file.")
				line = maxi(line, row.line)
				for declaration in Document.story_rows(state.text):
					if declaration.line > row.line and declaration.get("declaration", {}).get("kind") == "label":
						lines = lines.slice(0, declaration.line - 1)
						break
			var start := mini(line - 1, lines.size())
			var end := mini(lines.size(), start + clampi(int(args.get("limit", 60)), 1, 200))
			var text := "\n".join(lines.slice(start, end))
			if text.length() > 48000: return problem("RESULT_TOO_LARGE", "Read fewer lines.")
			return {"path": state.path, "revision": state.revision, "draft": state.draft, "disk_conflict": state.disk_conflict,
				"line": line, "text": text, "next_line": end + 1 if end < lines.size() else null}
		"symbols":
			var index := symbols(config, overlays)
			var kind := str(args.get("kind", "label"))
			var query := str(args.get("query", "")).to_lower()
			var names: Array = index.names(kind).filter(func(value): return query in str(value).to_lower())
			var items := names.map(func(name): return index.symbols[kind][name])
			return page(items, args).merged({"kind": kind})
		"graph":
			var preview := Service.new().preview_registration(config.resource_path, overlays)
			if not preview.success: return diagnostics(preview, args)
			var graph := Board.new().build(preview.program, config.ending_ids, false)
			var label := str(args.get("label", ""))
			if not label.is_empty() and not graph.nodes.has(label): return problem("NOT_FOUND", "Unknown label: " + label)
			var links: Array = graph.links
			if not label.is_empty(): links = links.filter(func(link): return label in [link.from, link.to])
			return page(links, args).merged({"nodes": graph.nodes.keys().size(), "dynamic_targets": graph.dynamic_targets})
		"elements":
			var elements := []
			for section in Catalog.sections().values():
				for item in section: elements.append({"name": item.title, "fields": item.fields})
			var query := str(args.get("query", "")).to_lower()
			return page(elements.filter(func(item): return query in item.name.to_lower()), args)
	return problem("INVALID_ACTION", "Choose read, symbols, graph or elements.")

func change(config: Resource, overlays: Dictionary, args: Dictionary, apply: bool) -> Dictionary:
	var state := snapshot(config, str(args.get("path", "")))
	if state.has("error"): return state
	if state.disk_conflict or state.revision != args.get("revision"):
		return problem("CONFLICT", "The story revision changed. Read the current draft before editing.")
	var previous: String = state.text
	var edit := replacement(previous, args)
	if edit.has("error"): return edit
	var candidate: String = previous.left(edit.start) + edit.text + previous.substr(edit.end)
	if candidate == previous: return {"changed": false, "path": state.path, "revision": state.revision}
	if candidate.to_utf8_buffer().size() > 2 * 1024 * 1024: return problem("TOO_LARGE", "The proposed script exceeds 2 MiB.")
	if apply and state.editor == null: overlays = {}
	overlays[state.relative] = candidate
	var mappings := {} if state.draft else {state.relative: line_mapping(previous, candidate)}
	var checked := Service.new().preview_registration(config.resource_path, overlays, mappings)
	var result := diagnostics(checked, {})
	result.merge({"path": state.path, "revision": state.revision, "line": previous.left(edit.start).count("\n") + 1,
		"before": previous.substr(edit.start, edit.end - edit.start), "after": edit.text, "changed": false})
	if not apply or not checked.success: return result
	var current := snapshot(config, state.path)
	if current.get("revision") != state.revision or current.get("disk_conflict", true):
		return problem("CONFLICT", "The story changed during validation. Read its current revision.")
	if state.editor != null:
		var editor: CodeEdit = state.editor
		var first := position(previous, edit.start)
		var last := position(previous, edit.end)
		editor.begin_complex_operation()
		editor.remove_secondary_carets()
		editor.set_caret_line(first.x)
		editor.set_caret_column(first.y)
		if first != last: editor.select(first.x, first.y, last.x, last.y)
		else: editor.deselect()
		if edit.text.is_empty(): editor.delete_selection()
		else: editor.insert_text_at_caret(edit.text)
		editor.end_complex_operation()
		result["destination"] = "editor_buffer"
	else:
		var saved := publish(config, state, candidate, mappings)
		if saved.has("error"): return saved
		result.merge(saved, true)
		result["destination"] = "disk"
	result["changed"] = true
	result["revision"] = snapshot(config, state.path).get("revision", "")
	return result

func save_draft(config: Resource, args: Dictionary) -> Dictionary:
	var state := snapshot(config, str(args.get("path", "")))
	if state.has("error"): return state
	if state.disk_conflict or state.revision != args.get("revision"):
		return problem("CONFLICT", "The story changed. Read its current revision before saving.")
	if not state.draft: return {"changed": false, "revision": state.revision}
	var checked := Service.new().preview_registration(config.resource_path, {state.relative: state.text})
	if not checked.success: return diagnostics(checked, {})
	var published := publish(config, state, state.text)
	if published.has("error"): return published
	state.editor.tag_saved_version()
	return published.merged({"changed": true, "path": state.path, "revision": snapshot(config, state.path).get("revision", "")})

func publish(config: Resource, state: Dictionary, text: String, mappings := {}) -> Dictionary:
	var writer := Service.new()
	if state.has_bom: text = "\ufeff" + text.trim_prefix("\ufeff")
	writer.publish_build({state.path: text}, {state.path: state.disk_hash})
	if not writer.failures.is_empty(): return problem("WRITE_FAILED", "\n".join(writer.failures))
	var output := {}
	if FileAccess.file_exists(config.resource_path.get_base_dir().path_join(Edit.FILE_NAME)):
		if state.editor != null: mappings = completion.saved_story_edits(config)
		var bindings := Service.new().build_registration(config.resource_path, Service.BuildMode.BINDINGS, {"editor_tree": true, "edits": mappings})
		if bindings.success and state.editor != null: completion.finish_story_edits(config, mappings, true)
		if not bindings.success: output["binding_warning"] = bindings.get("message", "Refresh story bindings with Build.")
	elif state.editor != null:
		completion.reset_story_edit(state.editor)
	EditorInterface.get_resource_filesystem().update_file(state.path)
	return output

static func replacement(source: String, args: Dictionary) -> Dictionary:
	if args.has("element"):
		if args.has("old_text") or args.has("new_text"): return problem("INVALID_EDIT", "Choose a Script Element or an exact replacement.")
		var line := int(args.get("line", 0))
		var lines := source.split("\n")
		if line < 1 or line > lines.size(): return problem("INVALID_EDIT", "Choose an existing insertion line.")
		var values = args.get("values", {})
		if not values is Dictionary or values.values().any(func(value): return not value is String):
			return problem("INVALID_EDIT", "Script Element values must be strings.")
		for section in Catalog.sections().values():
			for item in section:
				if item.title != args.element: continue
				var code := Catalog.render(item, values)
				if not code.error.is_empty(): return problem("INVALID_ELEMENT", code.error)
				var buffer := CodeEdit.new()
				buffer.text = source
				buffer.set_caret_line(line - 1)
				var target := Placement.anchor(Placement.context(buffer), item, values)
				buffer.free()
				if not target.error.is_empty(): return problem("INVALID_ELEMENT", target.error)
				var offset := 0
				for i in mini(target.position - 1, lines.size()): offset += lines[i].length() + 1
				var indent := " ".repeat(target.indent)
				var fragment: String = indent + code.code.replace("\n", "\n" + indent)
				if offset > source.length(): return {"start": source.length(), "end": source.length(), "text": "\n" + fragment}
				return {"start": offset, "end": offset + (lines[target.position - 1].length() if target.replace else 0),
					"text": fragment if target.replace else fragment + "\n"}
		return problem("INVALID_ELEMENT", "Unknown Script Element.")
	var needle = args.get("old_text")
	var update = args.get("new_text")
	if not needle is String or needle.is_empty() or not update is String:
		return problem("INVALID_EDIT", "Supply nonempty old_text and a string new_text.")
	var start := source.find(needle)
	if start == -1: return problem("NOT_FOUND", "The exact text is absent in this revision.")
	if source.find(needle, start + 1) != -1: return problem("NOT_UNIQUE", "Include enough surrounding source to select one occurrence.")
	return {"start": start, "end": start + needle.length(), "text": update}

static func line_mapping(before: String, after: String) -> Dictionary:
	var old := before.split("\n")
	var origins := Edit.disk_line_origins(old, after.split("\n"), PackedInt32Array(range(1, old.size() + 1)))
	var lines := {}
	for index in origins.size():
		if origins[index] > 0: lines[origins[index]] = index + 1
	return {"before": before.sha256_text(), "after": after.sha256_text(), "lines": lines}

static func position(text: String, offset: int) -> Vector2i:
	var prefix := text.left(offset)
	return Vector2i(prefix.count("\n"), offset - prefix.rfind("\n") - 1)

static func diagnostics(result: Dictionary, args: Dictionary) -> Dictionary:
	var report: Dictionary = result.get("report", {})
	var issues: Array = report.get("issues", result.get("issues", []))
	return page(issues, args).merged({"runnable": result.success, "message": result.get("message", ""),
		"errors": report.get("errors", 0 if result.success else 1), "warnings": report.get("warnings", 0)})

static func page(items: Array, args: Dictionary) -> Dictionary:
	var offset := clampi(int(args.get("offset", 0)), 0, items.size())
	var end := mini(items.size(), offset + clampi(int(args.get("limit", 30)), 1, 100))
	return {"items": items.slice(offset, end), "total": items.size(), "next_offset": end if end < items.size() else null}

static func problem(code: String, message: String) -> Dictionary:
	return {"error": message, "code": code}
