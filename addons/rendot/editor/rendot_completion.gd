@tool
extends RefCounted
## Adds RenDot completion to the existing CodeEdit inside each RenDot Script tab.
signal breakpoints_changed(path: String, lines: Array)
signal document_view_changed
const SourceEditor = preload("res://addons/rendot/editor/source_editor.gd")
const Index = preload("res://addons/rendot/editor/completion_index.gd")
const GameConfig = preload("res://addons/rendot/runtime/game_config.gd")
const ProjectModel = preload("res://addons/rendot/editor/project_model.gd")
const Document = preload("res://addons/rendot/language/source_document.gd")
const Ranges = preload("res://addons/rendot/editor/source_ranges.gd")
const StoryBindings = preload("res://addons/rendot/editor/story_bindings.gd")

var task_composer: Callable
var documents := {}
var indexes := {}
var revision := 0
var breakpoints := {}
var execution_path := ""
var execution_hash := ""
var execution_line := 0
var pending_source := {}
var diagnostics := {}
var story_edits := {}

func attach(editor: CodeEdit, resource: Resource) -> void:
	if resource.resource_path.get_extension() != Document.STORY_EXTENSION or editor.get_script() != null: return
	editor.set_script(SourceEditor)
	editor.enable_completion()
	editor.prepare_completion = prepare.bind(editor)
	documents[editor] = resource
	if is_instance_valid(editor.selection_toolbar):
		editor.selection_toolbar.task_composer = task_composer
		editor.selection_toolbar.open_reference = open_context_reference
	editor.gutters_draw_breakpoints_gutter = true
	editor.gutters_draw_executing_lines = true
	editor.symbol_lookup_on_click = true
	for line in breakpoints.get(resource.resource_path, []):
		if line > 0 and line <= editor.get_line_count(): editor.set_line_as_breakpoint(line - 1, true)
	editor.breakpoint_toggled.connect(on_breakpoint_toggled.bind(editor))
	editor.symbol_validate.connect(validate_symbol.bind(editor))
	editor.symbol_lookup.connect(lookup_symbol.bind(editor))
	editor.text_changed.connect(refresh_source_marks.bind(editor))
	editor.text_set.connect(refresh_source_marks.bind(editor))
	editor.lines_edited_from.connect(track_story_edit.bind(editor))
	editor.text_set.connect(reset_story_edit.bind(editor))
	reset_story_edit(editor)
	editor.visibility_changed.connect(document_view_changed.emit)
	editor.tree_exiting.connect(forget.bind(editor), CONNECT_ONE_SHOT)
	prepare.call_deferred(false, editor)
	refresh_source_marks(editor)
	if pending_source.get("path") == resource.resource_path:
		var request := pending_source.duplicate()
		pending_source.clear()
		if request.has("link"):
			reveal_link.call_deferred(editor, request.link)
		else:
			jump_to_line(editor, request.line, request.source_hash)
	document_view_changed.emit()

func on_breakpoint_toggled(_line: int, editor: CodeEdit) -> void:
	var lines: Array = Array(editor.get_breakpointed_lines()).map(func(line): return line + 1)
	breakpoints_changed.emit(documents[editor].resource_path, lines)

func label_location(line: int, column: int, editor: CodeEdit) -> Dictionary:
	if line < 0 or line >= editor.get_line_count(): return {}
	var reference := Document.label_reference(editor.get_line(line))
	if reference == null or column < reference.get_start(2) or column >= reference.get_end(2): return {}
	prepare(false, editor)
	if editor.completion.index == null: return {}
	return editor.completion.index.label_location(reference.get_string(2), documents[editor].resource_path, line + 1)

func validate_symbol(_symbol: String, editor: CodeEdit) -> void:
	var position := editor.get_line_column_at_pos(editor.get_local_mouse_position(), false, false)
	editor.set_symbol_lookup_word_as_valid(not label_location(position.y, position.x, editor).is_empty())

func lookup_symbol(_symbol: String, line: int, column: int, editor: CodeEdit) -> void:
	var location := label_location(line, column, editor)
	if not location.is_empty(): open_source(location.path, location.line)

func open_source(path: String, line: int, source_hash := "") -> void:
	if not path.begins_with("res://") or path.get_extension() != Document.STORY_EXTENSION or not FileAccess.file_exists(path): return
	pending_source.clear()
	for editor in documents:
		if documents[editor].resource_path != path: continue
		EditorInterface.edit_resource(documents[editor])
		jump_to_line(editor, line, source_hash)
		return
	pending_source = {"path": path, "line": line, "source_hash": source_hash}
	if not source_hash.is_empty() or not activate_text_file(path):
		EditorInterface.select_file(path)

func open_script_link(link: Dictionary) -> String:
	var path: String = link.path
	if not FileAccess.file_exists(path): return "The linked RDS file no longer exists."
	for editor in documents:
		if documents[editor].resource_path != path: continue
		if Ranges.resolve(editor.text, link) == Ranges.NONE: return "The linked fragment moved or changed. Reattach it from the script editor."
		EditorInterface.set_main_screen_editor("Script")
		EditorInterface.edit_resource(documents[editor])
		reveal_link.call_deferred(editor, link)
		return ""
	var source := FileAccess.get_file_as_string(path).replace("\r\n", "\n")
	if Ranges.resolve(source, link) == Ranges.NONE: return "The linked fragment moved or changed. Reattach it from the script editor."
	pending_source = {"path": path, "link": link}
	if not activate_text_file(path):
		pending_source.clear()
		return "Godot could not open the RDS file. Check that it is visible in FileSystem."
	return ""

func activate_text_file(path: String) -> bool:
	var dock := EditorInterface.get_file_system_dock()
	dock.navigate_to_path(path)
	# RDS opens as a Godot text file. Drive the dock's normal activation for the exact path.
	for node in dock.find_children("*", "Tree", true, false):
		var tree := node as Tree
		var selected := tree.get_selected()
		if selected != null and selected.get_metadata(0) == path:
			tree.item_activated.emit()
			return true
	for node in dock.find_children("*", "ItemList", true, false):
		var files := node as ItemList
		for item in files.item_count:
			if files.get_item_metadata(item) == path:
				files.item_activated.emit(item)
				return true
	return false

func reveal_link(editor: CodeEdit, link: Dictionary) -> void:
	if not is_instance_valid(editor): return
	var target := Ranges.resolve(editor.text, link)
	if target == Ranges.NONE:
		EditorInterface.get_editor_toaster().push_toast("The linked fragment changed. Reattach it from the script editor.", EditorToaster.SEVERITY_WARNING)
		return
	editor.remove_secondary_carets()
	editor.unfold_line(target.x)
	editor.unfold_line(target.z)
	editor.set_caret_line(target.x)
	editor.set_caret_column(target.y)
	editor.center_viewport_to_caret()
	editor.grab_focus()
	editor.select(target.x, target.y, target.z, target.w)
	var version := editor.get_version()
	var generation := int(editor.get_meta("rendot_script_link_reveal", 0)) + 1
	editor.set_meta("rendot_script_link_reveal", generation)
	var state := {"interacted": false}
	var on_input := func(event: InputEvent):
		if (event is InputEventKey or event is InputEventMouseButton) and event.is_pressed():
			state.interacted = true
	editor.gui_input.connect(on_input)
	await editor.get_tree().create_timer(1.4).timeout
	if not is_instance_valid(editor): return
	editor.gui_input.disconnect(on_input)
	if editor.get_meta("rendot_script_link_reveal") == generation and not state.interacted and editor.get_version() == version and Ranges.selections(editor) == [target]:
		editor.deselect()
		editor.set_caret_line(target.x)
		editor.set_caret_column(target.y)

func open_context_reference(path: String, line: int) -> void:
	if path.get_extension() == "rds":
		open_source(path, line)
	elif path.get_extension() == "tscn":
		EditorInterface.open_scene_from_path(path)
	elif ResourceLoader.exists(path):
		EditorInterface.edit_resource(load(path))

func jump_to_line(editor: CodeEdit, line: int, source_hash: String) -> void:
	if not source_hash.is_empty() and not source_matches(editor, source_hash):
		EditorInterface.get_editor_toaster().push_toast("The running game uses an earlier revision of this story file.", EditorToaster.SEVERITY_WARNING)
		return
	if line > 0 and line <= editor.get_line_count():
		editor.set_caret_line(line - 1)
		editor.center_viewport_to_caret()

func set_execution_location(path := "", line := 0, source_hash := "") -> void:
	execution_path = path
	execution_line = line
	execution_hash = source_hash
	for editor in documents: update_execution_marker(editor)

func update_execution_marker(editor: CodeEdit) -> void:
	editor.clear_executing_lines()
	if documents[editor].resource_path == execution_path and execution_line > 0 and execution_line <= editor.get_line_count() and source_matches(editor, execution_hash):
		editor.set_line_as_executing(execution_line - 1, true)

func source_matches(editor: CodeEdit, expected: String) -> bool:
	if expected.is_empty(): return false
	if editor.text.sha256_text() == expected: return true
	var saved := FileAccess.get_file_as_string(documents[editor].resource_path)
	return saved.sha256_text() == expected and saved.replace("\r\n", "\n") == editor.text

func set_diagnostics(root: String, report: Dictionary) -> void:
	diagnostics.clear()
	var hashes: Dictionary = report.get("source_hashes", {})
	for issue in report.get("issues", []):
		if not hashes.has(issue.file) or int(issue.line) <= 0: continue
		var path := root.path_join(issue.file)
		var entry: Dictionary = diagnostics.get_or_add(path, {"hash": hashes[issue.file], "lines": {}})
		entry.lines.get_or_add(int(issue.line) - 1, []).append(issue)
	for editor in documents: refresh_diagnostics(editor)

func refresh_diagnostics(editor: CodeEdit) -> void:
	var entry: Dictionary = diagnostics.get(documents[editor].resource_path, {})
	editor.set_story_diagnostics(entry.lines if not entry.is_empty() and source_matches(editor, entry.hash) else {})

func refresh_source_marks(editor: CodeEdit) -> void:
	update_execution_marker(editor)
	refresh_diagnostics(editor)

func reset_story_edit(editor: CodeEdit) -> void:
	var text := FileAccess.get_file_as_string(documents[editor].resource_path)
	var lines := text.replace("\r\n", "\n").split("\n")
	var origins := PackedInt32Array()
	origins.resize(lines.size())
	for index in lines.size(): origins[index] = index + 1
	story_edits[editor] = {"before": text.sha256_text(), "latest": lines, "origins": origins, "changed": false, "attempted": false}

func track_story_edit(from: int, to: int, editor: CodeEdit) -> void:
	var edit: Dictionary = story_edits[editor]
	var lines := editor.text.split("\n")
	if lines == edit.latest: return
	edit.origins = StoryBindings.update_line_origins(edit.latest, lines, edit.origins, from, to, editor.get_caret_column())
	edit.latest = lines
	edit.changed = true
	edit.attempted = false

func saved_story_edits(config: Resource) -> Dictionary:
	var result := {}
	var prefix: String = config.source_root.trim_suffix("/") + "/"
	for editor: CodeEdit in story_edits:
		var edit: Dictionary = story_edits[editor]
		var path: String = documents[editor].resource_path
		if not edit.changed or not path.begins_with(prefix) or not FileAccess.file_exists(path): continue
		var saved := FileAccess.get_file_as_string(path)
		var hash := saved.sha256_text()
		if hash == edit.before: continue
		if saved.replace("\r\n", "\n") != editor.text and StoryBindings.layout_hash(Document.rows(saved), true) != StoryBindings.layout_hash(Document.rows(editor.text), true): continue
		var lines := {}
		for index in edit.origins.size():
			if edit.origins[index] > 0: lines[edit.origins[index]] = index + 1
		result[path.trim_prefix(prefix)] = {"before": edit.before, "after": hash, "lines": lines}
	return result

func unsaved_story_sources(paths: Array) -> PackedStringArray:
	var dirty := PackedStringArray()
	for editor: CodeEdit in documents:
		var path: String = documents[editor].resource_path
		if path in paths and editor.text != FileAccess.get_file_as_string(path).replace("\r\n", "\n").trim_prefix("\ufeff"):
			dirty.append(path)
	return dirty

func live_source_saved(path: String, previous: String, updated: String) -> void:
	for editor: CodeEdit in documents:
		if documents[editor].resource_path != path or editor.text != previous: continue
		var line := editor.get_caret_line()
		var column := editor.get_caret_column()
		editor.text = updated
		editor.clear_undo_history()
		editor.set_caret_line(mini(line, editor.get_line_count() - 1))
		editor.set_caret_column(column)
	invalidate()

func finish_story_edits(config: Resource, edits: Dictionary, saved: bool) -> void:
	var prefix: String = config.source_root.trim_suffix("/") + "/"
	for editor: CodeEdit in story_edits:
		var path: String = documents[editor].resource_path
		if not path.begins_with(prefix) or not edits.has(path.trim_prefix(prefix)): continue
		if saved: reset_story_edit(editor)
		else: story_edits[editor].attempted = true

func prepare(force: bool, editor: CodeEdit) -> void:
	if not is_instance_valid(editor) or not documents.has(editor): return
	var resource: Resource = documents[editor]
	var path := resource.resource_path
	if editor.source_path != path:
		indexes.erase(editor.source_path)
		editor.source_path = path
		invalidate()
	var config := GameConfig.for_source(path, ProjectModel.registrations())
	var key := config.resource_path if config != null else path
	var entry: Dictionary = indexes.get(key, {})
	if entry.is_empty() or entry.index.config != config:
		var index := Index.new()
		index.configure(config)
		entry = {"index": index, "revision": revision}
		indexes[key] = entry
	elif force or entry.revision != revision:
		entry.index.refresh()
		entry.revision = revision
	var changed := false
	for tab in documents:
		var draft: String = documents[tab].resource_path
		if tab != editor and (config == null or not draft.begins_with(config.source_root.trim_suffix("/") + "/")): continue
		if entry.index.update_file(draft, tab.text, false): changed = true
	if changed: entry.index.rebuild()
	editor.completion.index = entry.index
	editor.completion.native_profile = true

func invalidate() -> void:
	revision += 1
	for editor in documents:
		if editor.is_visible_in_tree(): prepare.call_deferred(false, editor)

func forget(editor: CodeEdit) -> void:
	indexes.erase(documents[editor].resource_path)
	documents.erase(editor)
	story_edits.erase(editor)
	invalidate()
	document_view_changed.emit()

func detach_all() -> void:
	for editor in documents.keys():
		if not is_instance_valid(editor): continue
		editor.tree_exiting.disconnect(forget.bind(editor))
		editor.breakpoint_toggled.disconnect(on_breakpoint_toggled.bind(editor))
		editor.symbol_validate.disconnect(validate_symbol.bind(editor))
		editor.symbol_lookup.disconnect(lookup_symbol.bind(editor))
		editor.text_changed.disconnect(refresh_source_marks.bind(editor))
		editor.text_set.disconnect(refresh_source_marks.bind(editor))
		editor.lines_edited_from.disconnect(track_story_edit.bind(editor))
		editor.text_set.disconnect(reset_story_edit.bind(editor))
		editor.visibility_changed.disconnect(document_view_changed.emit)
		editor.clear_executing_lines()
		editor.clear_breakpointed_lines()
		if editor.get_script() == SourceEditor:
			editor.disable_completion()
			editor.set_script(null)
	documents.clear()
	story_edits.clear()
	indexes.clear()
