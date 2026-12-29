@tool
extends EditorDock

const Highlighting = preload("res://addons/rendot/editor/rendot_syntax_highlighter.gd")
const ProjectModel = preload("res://addons/rendot/editor/project_model.gd")
const LiveScript = preload("res://addons/rendot/runtime/live_script.gd")
const StoryBindings = preload("res://addons/rendot/editor/story_bindings.gd")
const Document = preload("res://addons/rendot/language/source_document.gd")
const WORKER := "res://addons/rendot/editor/live_script_worker.gd"

var debugger: EditorDebuggerPlugin
var completion: RefCounted
var editor: CodeEdit
var location: Label
var status: Label
var reload_draft: Button
var debounce: Timer
var disk_poll: Timer
var documents := {}
var state := {}
var session := -1
var path := ""
var next_line_id := 0
var loading := false
var dirty := false
var needs_preview := false
var disk_conflict := false
var pending := {}
var compile_pid := -1
var last_site := []
var retry_site := []

func _init() -> void:
	title = "Live Script"
	layout_key = "RenDotLiveScript"
	default_slot = EditorDock.DOCK_SLOT_RIGHT_UL
	available_layouts = EditorDock.DOCK_LAYOUT_VERTICAL
	transient = true
	icon_name = &"Script"
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED

	var layout := VBoxContainer.new()
	add_child(layout)
	location = Label.new()
	location.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	layout.add_child(location)
	editor = CodeEdit.new()
	editor.size_flags_vertical = Control.SIZE_EXPAND_FILL
	editor.gutters_draw_line_numbers = true
	editor.gutters_draw_executing_lines = true
	editor.highlight_current_line = true
	editor.indent_automatic = true
	editor.indent_use_spaces = true
	editor.indent_size = 4
	editor.auto_brace_completion_enabled = true
	editor.editable = false
	layout.add_child(editor)
	status = Label.new()
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.text = "Run a RenDot game to follow its script."
	layout.add_child(status)
	layout.move_child(status, 1)
	reload_draft = Button.new()
	reload_draft.text = "Discard Draft and Reload…"
	reload_draft.hide()
	layout.add_child(reload_draft)
	layout.move_child(reload_draft, 2)
	var confirm_reload := ConfirmationDialog.new()
	confirm_reload.dialog_text = "Discard the unsaved Live Script draft and reload the saved file?"
	add_child(confirm_reload)
	reload_draft.pressed.connect(func(): confirm_reload.popup_centered())
	confirm_reload.confirmed.connect(discard_draft)
	debounce = Timer.new()
	debounce.one_shot = true
	debounce.wait_time = 0.5
	add_child(debounce)
	debounce.timeout.connect(apply_edit)
	disk_poll = Timer.new()
	disk_poll.wait_time = 0.5
	add_child(disk_poll)
	disk_poll.timeout.connect(check_disk)
	editor.lines_edited_from.connect(track_lines)

func _ready() -> void:
	set_process(false)
	if has_theme_font("source", "EditorFonts"): editor.add_theme_font_override("font", get_theme_font("source", "EditorFonts"))
	editor.syntax_highlighter = Highlighting.create_highlighter(Highlighting.editor_colors(), editor.get_theme_color("font_color"))
	EditorInterface.get_resource_filesystem().resources_reload.connect(on_resources_reload, CONNECT_DEFERRED)

func follow(session_id: int, update: Dictionary) -> void:
	if session >= 0 and session != session_id: return
	if update.is_empty():
		if session == session_id: stop_run()
		return
	if session < 0 and dirty: return
	if not state.is_empty() and state.player != update.player: return
	var config_path := ProjectModel.registration()
	var config := load(config_path) as ProjectModel.Config if not config_path.is_empty() else null
	if config == null or config.source_root != update.root: return
	if update.line <= 0 or update.status not in ["Waiting", "Paused"]:
		return
	if not update.path.begins_with(config.source_root.trim_suffix("/") + "/") or update.path.get_extension() != Document.STORY_EXTENSION or not FileAccess.file_exists(update.path): return
	var first := session < 0
	session = session_id
	state = update
	var prefix := config.source_root.trim_suffix("/") + "/"
	for relative: String in update.sources:
		var source_path: String = update.root.path_join(relative).simplify_path()
		if not documents.has(source_path) and source_path.begins_with(prefix) and source_path.get_extension() == Document.STORY_EXTENSION:
			remember_source(source_path, update.sources[relative])
	if not documents.has(update.path): remember_source(update.path, update.source_hash)
	if first:
		make_visible()
		disk_poll.start()
	if not dirty: show_location()
	if needs_preview and not retry_site.is_empty() and retry_site != [state.path, state.line] and pending.is_empty():
		debounce.start()

static func read_source(file: FileAccess) -> String:
	if file == null: return ""
	var decoded := Document.decode_source(file.get_buffer(file.get_length()))
	if decoded.is_empty(): return ""
	return ("\ufeff" if decoded.has_bom else "") + decoded.text

static func source_hash(raw: String) -> String:
	# Compiler identity excludes the optional byte order mark.
	return raw.trim_prefix("\ufeff").sha256_text()

func remember_source(source_path: String, applied_hash: String) -> void:
	var raw := read_source(FileAccess.open(source_path, FileAccess.READ))
	var lines := source_text(raw).split("\n")
	var identities := PackedInt32Array()
	for line in lines: identities.append(new_line_id())
	var hash := source_hash(raw) if FileAccess.file_exists(source_path) else ""
	documents[source_path] = {"raw": raw, "lines": lines, "ids": identities, "disk_ids": identities, "disk_hash": hash,
		"applied": identities if hash == applied_hash else PackedInt32Array(), "hash": applied_hash}
	if hash != applied_hash:
		needs_preview = true
		debounce.start()

func on_resources_reload(paths: PackedStringArray) -> void:
	if session < 0: return
	for source_path in paths:
		if documents.has(source_path): documents[source_path].erase("disk_stamp")

func check_disk(force := false) -> void:
	var updated := false
	var reload := false
	var now := int(Time.get_unix_time_from_system())
	for source_path: String in documents:
		var document: Dictionary = documents[source_path]
		var exists := FileAccess.file_exists(source_path)
		var stamp := [FileAccess.get_modified_time(source_path), FileAccess.get_size(source_path)] if exists else []
		if not force and not (dirty and source_path == path) and stamp == document.get("disk_stamp") and document.disk_stamp_settled:
			continue
		var file := FileAccess.open(source_path, FileAccess.READ) if exists else null
		if exists and file == null: continue
		document["disk_stamp"] = stamp
		# Check again after a whole-second stamp can no longer hide another edit.
		document["disk_stamp_settled"] = not exists or stamp[0] != now
		var raw := read_source(file)
		var hash: String = document.disk_hash if file != null else ""
		if file != null and (raw != document.raw or hash.is_empty()): hash = source_hash(raw)
		if dirty and source_path == path:
			if editor.text == source_text(document.raw):
				dirty = false
			elif hash != document.disk_hash:
				disk_conflict = true
				status.text = "Save paused. The file changed on disk."
				reload_draft.show()
			elif disk_conflict:
				disk_conflict = false
				reload_draft.hide()
				debounce.start()
			if dirty: continue
			disk_conflict = false
			reload_draft.hide()
		if hash == document.disk_hash:
			if file != null and raw != document.raw: document.raw = raw
			continue
		document.disk_hash = hash
		if file != null and raw != document.raw:
			var lines := source_text(raw).split("\n")
			var ids: PackedInt32Array = document.applied if hash == document.hash else StoryBindings.disk_line_origins(document.lines, lines, document.ids)
			for index in ids.size():
				if ids[index] == 0: ids[index] = new_line_id()
			document.merge({"raw": raw, "lines": lines, "ids": ids, "disk_ids": ids}, true)
		reload = reload or source_path == path
		updated = true
	if updated:
		needs_preview = true
		debounce.start()
		if not dirty: status.text = "Source changed on disk. Updating preview…"
	if reload and not dirty: show_location(true)

func discard_draft() -> void:
	if not dirty: return
	dirty = false
	disk_conflict = false
	reload_draft.hide()
	if session < 0:
		stop_run()
		return
	var document: Dictionary = documents[path]
	document.lines = source_text(document.raw).split("\n")
	document.ids = document.disk_ids
	status.text = "Edits save and apply automatically."
	check_disk(true)
	show_location(true)

func show_location(reload := false) -> void:
	if state.is_empty(): return
	var changed: bool = path != state.path
	path = state.path
	var document: Dictionary = documents[path]
	if changed or reload:
		var caret_line := editor.get_caret_line()
		var caret_column := editor.get_caret_column()
		loading = true
		editor.text = source_text(document.raw)
		editor.clear_undo_history()
		if not changed:
			editor.set_caret_line(mini(caret_line, editor.get_line_count() - 1))
			editor.set_caret_column(caret_column)
		loading = false
	editor.editable = not document.disk_hash.is_empty()
	location.text = "%s:%d" % [path.get_file(), state.line]
	location.tooltip_text = path
	var line: int = state.line - 1
	if document.hash != state.source_hash or not editor.editable:
		line = -1
	elif document.disk_hash != state.source_hash:
		line = document.ids.find(document.applied[line]) if line >= 0 and line < document.applied.size() else -1
	editor.clear_executing_lines()
	if line >= 0 and line < editor.get_line_count():
		editor.set_line_as_executing(line, true)
		var site := [path, line]
		if changed or site != last_site and not editor.has_focus():
			editor.set_caret_line(line)
			editor.set_caret_column(0)
			editor.center_viewport_to_caret()
		last_site = site
	if not editor.editable:
		status.text = "The source file is unavailable on disk."
	elif changed and pending.is_empty() and not needs_preview:
		status.text = "Edits save and apply automatically."

func new_line_id() -> int:
	next_line_id += 1
	return next_line_id

static func source_text(raw: String) -> String:
	return raw.trim_prefix("\ufeff").replace("\r\n", "\n")

func track_lines(from: int, to: int) -> void:
	if loading or not documents.has(path): return
	var document: Dictionary = documents[path]
	if from == to:
		var line := editor.get_line(from)
		if document.lines[from] == line: return
		document.lines[from] = line
	else:
		var lines := editor.text.split("\n")
		var ids := StoryBindings.update_line_origins(document.lines, lines, document.ids, from, to, editor.get_caret_column())
		for index in ids.size():
			if ids[index] == 0: ids[index] = new_line_id()
		document.lines = lines
		document.ids = ids
	dirty = true
	status.text = "Saving…"
	debounce.start()

func save_source() -> bool:
	var document: Dictionary = documents[path]
	if FileAccess.get_sha256(path) != document.raw.sha256_text() or not FileAccess.file_exists(path) or not completion.unsaved_story_sources([path]).is_empty():
		status.text = "Save paused. The file changed on disk or has unsaved changes in the Script editor."
		reload_draft.show()
		return false
	var raw := editor.text
	if "\r\n" in document.raw: raw = raw.replace("\n", "\r\n")
	if document.raw.begins_with("\ufeff"): raw = "\ufeff" + raw
	if raw == document.raw:
		dirty = false
		reload_draft.hide()
		status.text = "Edits save and apply automatically."
		return true
	var service := preload("res://addons/rendot/editor/project_service.gd").new()
	service.publish_story_edits({path: raw}, {path: document.raw.sha256_text()})
	if not service.failures.is_empty():
		status.text = service.failures[0]
		if FileAccess.get_sha256(path) != document.raw.sha256_text(): reload_draft.show()
		return false
	completion.live_source_saved(path, source_text(document.raw), editor.text)
	document.raw = raw
	document.disk_ids = document.ids
	document.disk_hash = source_hash(raw)
	dirty = false
	reload_draft.hide()
	needs_preview = true
	return true

func apply_edit() -> void:
	if compile_pid > 0: return
	if dirty and not save_source(): return
	if session < 0:
		stop_run()
		return
	if not pending.is_empty() or not needs_preview: return
	needs_preview = false
	retry_site.clear()
	var config_path := ProjectModel.registration()
	var config := load(config_path) as ProjectModel.Config
	var edits := {}
	var revisions := {}
	var hashes := {}
	for source_path: String in documents:
		var document: Dictionary = documents[source_path]
		var relative := source_path.trim_prefix(config.source_root.trim_suffix("/") + "/")
		var hash: String = document.disk_hash
		hashes[relative] = hash
		if hash == document.hash: continue
		var same := {}
		var current_ids := {}
		var ids: PackedInt32Array = document.ids if not hash.is_empty() else PackedInt32Array()
		for index in ids.size(): current_ids[ids[index]] = index + 1
		for index in document.applied.size():
			var line: int = current_ids.get(document.applied[index], 0)
			if line > 0: same[index + 1] = line
		edits[relative] = {"before": document.hash, "after": hash, "lines": same}
		revisions[source_path] = {"hash": hash, "ids": ids}
	if revisions.is_empty():
		status.text = "Edits save and apply automatically."
		return
	var request := "%s%d-%d.bin" % [LiveScript.CACHE_PREFIX, OS.get_process_id(), Time.get_ticks_usec()]
	var job := "res://.godot/" + request
	pending = {"request": request, "revisions": revisions, "config_root": config_path.get_base_dir()}
	var file := FileAccess.open(job + ".request", FileAccess.WRITE)
	var written := file != null and file.store_var({"config": config_path, "edits": edits, "hashes": hashes})
	if file != null: file.close()
	if written:
		compile_pid = OS.create_process(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"),
			"--log-file", ProjectSettings.globalize_path(job + ".log"), "--script", WORKER, "--", job])
	if compile_pid <= 0:
		clear_pending()
		status.text = "Saved. Cannot start the live preview compiler."
		return
	status.text = "Saved. Compiling preview…"
	set_process(true)

func _process(_delta: float) -> void:
	if OS.is_process_running(compile_pid): return
	compile_pid = -1
	set_process(false)
	check_disk(true)
	if dirty or needs_preview:
		clear_pending()
		needs_preview = true
		if debounce.is_stopped(): apply_edit.call_deferred()
		return
	var job := "res://.godot/" + str(pending.request)
	var result = JSON.parse_string(FileAccess.get_file_as_string(job + ".result")) if FileAccess.file_exists(job + ".result") else null
	if not result is Dictionary or not result.get("error") is String:
		clear_pending()
		status.text = "Saved. The live preview compiler exited without a result."
		return
	if not result.error.is_empty():
		clear_pending()
		status.text = "Saved. " + result.error
		return
	if not debugger.send_live_script(session, state.player, pending.request):
		clear_pending()
		status.text = "Saved. The live preview is unavailable."
		return
	status.text = "Saved. Updating the running game…"
	show_location()

func apply_result(session_id: int, result: Dictionary) -> void:
	if session_id != session or state.get("player") != result.player or pending.get("request") != result.get("request"): return
	if result.get("sources") is Dictionary:
		for source_path in pending.revisions:
			var revision: Dictionary = pending.revisions[source_path]
			documents[source_path].applied = revision.ids
			documents[source_path].hash = revision.hash
		var warning: String = result.get("warning", "")
		status.text = warning if not warning.is_empty() else "Saved and applied."
	else:
		status.text = result.error
		if result.get("retry", false) and not needs_preview:
			needs_preview = true
			retry_site = [state.path, state.line]
	clear_pending()
	if needs_preview and not dirty and retry_site.is_empty(): apply_edit.call_deferred()

func clear_pending() -> void:
	if compile_pid > 0:
		if OS.kill(compile_pid) == OK:
			DirAccess.remove_absolute(pending.config_root.path_join(".story-bindings-%d.tres" % compile_pid))
		compile_pid = -1
		set_process(false)
	if not pending.is_empty():
		var job := "res://.godot/" + str(pending.request)
		for suffix in ["", ".request", ".result", ".log"]: DirAccess.remove_absolute(job + suffix)
	pending.clear()

func shutdown() -> void:
	stop_run()
	if not dirty: return
	var recovery := "res://.godot/rendot-draft-%s-%s" % [Crypto.new().generate_random_bytes(8).hex_encode(), path.get_file()]
	var error := preload("res://addons/rendot/runtime/file_output.gd").publish(recovery, editor.text.to_utf8_buffer())
	if error == OK:
		push_warning("Live Script could not save %s. Recover your draft from %s." % [path, ProjectSettings.globalize_path(recovery)])
	else:
		push_error("Could not preserve the Live Script draft for %s. %s" % [path, error_string(error)])

func stop_run() -> void:
	debounce.stop()
	disk_poll.stop()
	session = -1
	clear_pending()
	if dirty and not save_source(): return
	state.clear()
	documents.clear()
	path = ""
	last_site.clear()
	retry_site.clear()
	needs_preview = false
	disk_conflict = false
	reload_draft.hide()
	loading = true
	if not editor.text.is_empty(): editor.text = ""
	editor.clear_undo_history()
	editor.editable = false
	loading = false
	location.text = ""
	status.text = "Run a RenDot game to follow its script."
	close()
