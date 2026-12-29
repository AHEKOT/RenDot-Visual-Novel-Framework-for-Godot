@tool
extends EditorPlugin
## Hosts project settings and integrates RenDot with Godot’s toolchain.
const NativeScreen = preload("res://addons/rendot/presentation/native_ui/screen.gd")
const Config = preload("res://addons/rendot/runtime/game_config.gd")
const Workspace = preload("res://addons/rendot/editor/workspace.gd")
const ProjectModel = preload("res://addons/rendot/editor/project_model.gd")
const ProjectService = preload("res://addons/rendot/editor/project_service.gd")
const StoryHighlighter = preload("res://addons/rendot/editor/rendot_syntax_highlighter.gd")
const StoryBuilder = preload("res://addons/rendot/editor/story_builder.gd")
const MCP_MENU_ITEM := "RenDot MCP Connection"
var story_highlighter: EditorSyntaxHighlighter
var story_completion := preload("res://addons/rendot/editor/rendot_completion.gd").new()
var story_builder: StoryBuilder
var panel: Workspace
var script_task_composer: ConfirmationDialog
var gui_preview: Control
var gui_preview_button: Button
var game_exporter := preload("res://addons/rendot/editor/export_plugin.gd").new()
var translation_parser := preload("res://addons/rendot/editor/source_translation_parser.gd").new()
var projects_initialized := false
var refresh_story_index := false
var playtest_debugger: EditorDebuggerPlugin
var debug_data_dock: EditorDock
var debug_data_playing := false
var live_script: EditorDock
var execution_session := -1
var live_trace_session := -1
var font_inspector := preload("res://addons/rendot/editor/font_inspector.gd").new()
var character_inspector := preload("res://addons/rendot/editor/character_inspector.gd").new()
var alias_inspector := preload("res://addons/rendot/editor/asset_alias_inspector.gd").new()
var decorator_inspector := preload("res://addons/rendot/extensions/text_decorators/inspector_preview.gd").new()
var binding_inspector: EditorInspectorPlugin
var story_binding_poll := 0.0

func _enter_tree() -> void:
	add_translation_parser_plugin(translation_parser)
	var highlighter := StoryHighlighter.new()
	highlighter.attach_completion = story_completion.attach
	story_highlighter = highlighter
	var script_editor := EditorInterface.get_script_editor()
	script_editor.register_syntax_highlighter(story_highlighter)
	story_builder = StoryBuilder.new()
	story_builder.completion = story_completion
	add_dock(story_builder)
	story_builder.close()
	story_completion.document_view_changed.connect(update_story_builder, CONNECT_DEFERRED)
	script_editor.visibility_changed.connect(update_story_builder, CONNECT_DEFERRED)
	EditorInterface.get_resource_filesystem().filesystem_changed.connect(story_completion.invalidate)
	EditorInterface.get_resource_filesystem().resources_reimported.connect(story_completion.invalidate.unbind(1))
	EditorInterface.get_resource_filesystem().resources_reload.connect(story_completion.invalidate.unbind(1))
	EditorInterface.get_resource_filesystem().filesystem_changed.connect(ProjectService.AssetIndex.invalidate_folders)
	EditorInterface.get_resource_filesystem().resources_reimported.connect(ProjectService.AssetIndex.invalidate_folders)
	var settings := EditorInterface.get_editor_settings()
	var extensions_changed := ProjectModel.enable_story_text_files(str(settings.get_setting(ProjectModel.TEXT_EXTENSIONS)))
	refresh_story_index = extensions_changed and EditorInterface.get_resource_filesystem().get_filesystem() != null
	if extensions_changed: settings.emit_signal.call_deferred("settings_changed")
	binding_inspector = preload("res://addons/rendot/editor/binding_inspector.gd").new()
	binding_inspector.undo_redo = get_undo_redo()
	binding_inspector.edit_node = func(node): EditorInterface.edit_node(node)
	binding_inspector.scene_root = func(): return EditorInterface.get_edited_scene_root()
	add_inspector_plugin(binding_inspector)
	character_inspector.undo_redo = get_undo_redo()
	add_inspector_plugin(character_inspector)
	add_inspector_plugin(font_inspector)
	alias_inspector.undo_redo = get_undo_redo()
	add_inspector_plugin(alias_inspector)
	add_inspector_plugin(decorator_inspector)
	gui_preview = preload("res://addons/rendot/editor/gui_preview_panel.gd").new()
	gui_preview_button = add_control_to_bottom_panel(gui_preview, "GUI Preview")
	scene_changed.connect(preview_scene_changed)
	gui_preview.visibility_changed.connect(gui_preview.refresh_visible_preview, CONNECT_DEFERRED)
	get_undo_redo().history_changed.connect(gui_preview.refresh_visible_preview, CONNECT_DEFERRED)
	get_undo_redo().version_changed.connect(gui_preview.refresh_visible_preview, CONNECT_DEFERRED)
	scene_saved.connect(gui_preview.refresh_visible_preview.unbind(1), CONNECT_DEFERRED)
	preview_scene_changed(EditorInterface.get_edited_scene_root())
	panel = Workspace.new()
	game_exporter.setup_in_progress = func(): return is_instance_valid(panel) and panel.job != null
	game_exporter.source_edits = story_completion.saved_story_edits
	add_export_plugin(game_exporter)
	playtest_debugger = preload("res://addons/rendot/editor/playtest_debugger.gd").new()
	live_script = preload("res://addons/rendot/editor/live_script_dock.gd").new()
	live_script.completion = story_completion
	live_script.debugger = playtest_debugger
	add_dock(live_script)
	live_script.close()
	playtest_debugger.state_received.connect(live_script.follow, CONNECT_DEFERRED)
	playtest_debugger.live_script_result.connect(live_script.apply_result, CONNECT_DEFERRED)
	playtest_debugger.breakpoints = settings.get_project_metadata("rendot", "breakpoints", {})
	story_completion.breakpoints = playtest_debugger.breakpoints
	story_completion.breakpoints_changed.connect(update_story_breakpoints)
	playtest_debugger.watches = settings.get_project_metadata("rendot", "watches", [])
	playtest_debugger.watches_changed.connect(func(paths): settings.set_project_metadata("rendot", "watches", paths))
	playtest_debugger.source_requested.connect(story_completion.open_source)
	playtest_debugger.state_received.connect(update_story_execution)
	setup_debug_data_dock()
	add_debugger_plugin(playtest_debugger)
	panel.theme = EditorInterface.get_editor_theme()
	panel.scale_factor = EditorInterface.get_editor_scale()
	panel.name = "RenDot"
	EditorInterface.get_editor_main_screen().add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.localization.source_edits = story_completion.saved_story_edits
	panel.localization.saved_sources.connect(func(config, edits): story_completion.finish_story_edits(config, edits, true))
	panel.localization.source_requested.connect(story_completion.open_source)
	script_task_composer = preload("res://addons/rendot/extensions/kanban/script_task_composer.gd").new()
	script_task_composer.board = panel.kanban.board
	add_child(script_task_composer)
	story_completion.task_composer = func(editor: CodeEdit, links: Array):
		if links.is_empty(): return script_task_composer.caption()
		script_task_composer.open(editor, links)
		return ""
	panel.kanban.open_script_link = story_completion.open_script_link
	panel.kanban.reattach_script_link.connect(script_task_composer.begin_reattach)
	EditorInterface.get_resource_filesystem().filesystem_changed.connect(panel.localization.invalidate, CONNECT_DEFERRED)
	var localization_extension := preload("res://addons/rendot/extensions/localization_mcp/extension.gd")
	var extension := localization_extension.new(panel.localization, panel.sprite_generation.batch, panel.kanban.board)
	extension.development = localization_extension.Development.new(panel, story_completion, playtest_debugger)
	extension.sprite_setup.address_source = panel.sprite_generation.client
	extension.sprite_setup.default_resolution = func(): return panel.sprite_generation.resolution.value
	extension.sprite_setup.costume_reference = panel.sprite_generation.library.costume_reference
	extension.sprite_setup.prepared.connect(panel.sprite_generation.open_batch)
	extension.sprite_pose.setup(panel.sprite_generation)
	extension.sprite_sides.setup(panel.sprite_generation)
	extension.backgrounds.setup(panel.sprite_generation)
	extension.backgrounds_3d.setup(panel.sprite_generation)
	extension.scenes.setup(panel.sprite_generation)
	extension.retag.unsaved_sources = story_completion.unsaved_story_sources
	extension.retag.sources_changed = func(_paths: Array): EditorInterface.get_resource_filesystem().scan()
	panel.sprite_generation.library.unsaved_sources = story_completion.unsaved_story_sources
	panel.sprite_generation.library.source_saved.connect(story_completion.live_source_saved)
	panel.sprite_generation.library.source_saved.connect(func(_path, _previous, _updated): EditorInterface.get_resource_filesystem().scan())
	# Godot can reparent the main screen into a dock, which stops child servers.
	add_child(extension)
	add_tool_menu_item(MCP_MENU_ITEM, extension.show_connection)
	_make_visible(false)
	update_story_builder.call_deferred()

func setup_debug_data_dock() -> void:
	debug_data_dock = EditorDock.new()
	debug_data_dock.title = "Debug Data"
	debug_data_dock.layout_key = "RenDotDebugData"
	debug_data_dock.default_slot = EditorDock.DOCK_SLOT_RIGHT_UL
	debug_data_dock.available_layouts = EditorDock.DOCK_LAYOUT_VERTICAL
	debug_data_dock.transient = true
	debug_data_dock.set_global(false)
	debug_data_dock.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	var debug_data := preload("res://addons/rendot/editor/debug_data_panel.gd").new()
	debug_data_dock.add_child(debug_data)
	playtest_debugger.data_panel = debug_data
	debug_data.command.connect(playtest_debugger.send_data_command)
	add_dock(debug_data_dock)
	debug_data_dock.close()

func update_story_builder() -> void:
	if not is_instance_valid(story_builder) or story_builder.is_queued_for_deletion(): return
	var script_editor := EditorInterface.get_script_editor()
	var tab := script_editor.get_current_editor()
	var editor := tab.get_base_editor() as CodeEdit if tab != null and script_editor.is_visible_in_tree() else null
	if editor != null and editor.is_visible_in_tree() and story_completion.documents.has(editor):
		story_builder.open()
		story_builder.set_editor(editor)
	else:
		story_builder.set_editor(null)
		story_builder.close()

func update_story_breakpoints(path: String, lines: Array) -> void:
	if lines.is_empty(): playtest_debugger.breakpoints.erase(path)
	else: playtest_debugger.breakpoints[path] = lines
	EditorInterface.get_editor_settings().set_project_metadata("rendot", "breakpoints", playtest_debugger.breakpoints)
	playtest_debugger.sync_settings()

func update_story_execution(session_id: int, state: Dictionary) -> void:
	var status: String = state.get("status", "")
	if status in ["Paused", "Running", "Waiting"]:
		live_trace_session = session_id
		panel.story_board.set_live_trace(state)
	elif session_id == live_trace_session:
		live_trace_session = -1
		panel.story_board.set_live_trace({})
	if status == "Paused":
		execution_session = session_id
		story_completion.set_execution_location(state.path, state.line, state.source_hash)
	elif session_id == execution_session:
		execution_session = -1
		story_completion.set_execution_location()

func _process(delta: float) -> void:
	var playing := EditorInterface.is_playing_scene()
	if playing != debug_data_playing:
		debug_data_playing = playing
		if playing: debug_data_dock.open()
		else: debug_data_dock.close()
	if not projects_initialized:
		var filesystem := EditorInterface.get_resource_filesystem()
		if filesystem.get_filesystem() != null and not filesystem.is_scanning() and not filesystem.is_importing():
			if refresh_story_index:
				refresh_story_index = false
				filesystem.scan()
			else:
				projects_initialized = true
				panel.ready_for_setup = true
				panel.refresh_projects()
	if story_completion.story_edits.values().any(func(edit): return edit.changed and not edit.attempted):
		story_binding_poll += delta
		if story_binding_poll >= 0.5:
			story_binding_poll = 0.0
			sync_story_bindings()

func _save_external_data() -> void:
	sync_story_bindings()

func sync_story_bindings() -> void:
	var path := ProjectModel.registration()
	if path.is_empty() or not FileAccess.file_exists(path.get_base_dir().path_join(ProjectService.StoryBindings.FILE_NAME)): return
	var config := load(path) as Config
	if config == null: return
	var edits := story_completion.saved_story_edits(config)
	if edits.is_empty(): return
	var result := ProjectService.new().build_registration(path, ProjectService.BuildMode.BINDINGS, {"editor_tree": true, "edits": edits})
	story_completion.finish_story_edits(config, edits, result.success)
	if result.success:
		var voice_issues: Array = result.get("issues", []).filter(func(issue): return issue.code == "story-voice")
		if not voice_issues.is_empty():
			var issue: Dictionary = voice_issues[0]
			push_warning("RenDot: %d voice bindings need attention. %s:%d: %s" % [voice_issues.size(), issue.file, issue.line, issue.message])
	elif result.has("message"): push_warning("RenDot: " + result.message)

func _build() -> bool:
	if panel.job != null: return reject_play("Wait for RenDot project setup to finish.")
	var path := ProjectModel.registration()
	if path.is_empty(): return true
	EditorInterface.get_script_editor().save_all_scripts()
	var config := load(path) as Config
	var edits := story_completion.saved_story_edits(config) if config != null else {}
	var result := ProjectService.new().build_registration(path, ProjectService.BuildMode.BUILD, {"editor_tree": true, "edits": edits})
	if config != null: story_completion.set_diagnostics(config.source_root, result.get("report", {}))
	if not result.get("runnable", false):
		var report := path.get_base_dir().path_join("build/report.json") if result.has("report") else ""
		return reject_play(result.message, report)
	if config != null: story_completion.finish_story_edits(config, edits, true)
	var localization_warnings: int = result.report.get("localization_warnings", 0)
	if localization_warnings > 0: panel.show_status(result.message, false, path.get_base_dir().path_join("build/report.json"))
	else: panel.show_status("Game compiled successfully.")
	return true

func reject_play(message: String, report := "") -> bool:
	panel.show_status(message, true, report)
	push_error("RenDot: " + message + (" Report: " + report if not report.is_empty() else ""))
	return false

func _has_main_screen() -> bool:
	return true

func _get_plugin_name() -> String:
	return "RenDot"

func _get_plugin_icon() -> Texture2D:
	return EditorInterface.get_editor_theme().get_icon("Script", "EditorIcons")

func _make_visible(value: bool) -> void:
	if not is_instance_valid(panel): return
	panel.visible = value
	if value and panel.save_button.disabled: panel.load_values()

func _exit_tree() -> void:
	remove_tool_menu_item(MCP_MENU_ITEM)
	if is_instance_valid(live_script):
		live_script.shutdown()
		remove_dock(live_script)
		live_script.queue_free()
	remove_translation_parser_plugin(translation_parser)
	EditorInterface.get_resource_filesystem().filesystem_changed.disconnect(story_completion.invalidate)
	EditorInterface.get_resource_filesystem().resources_reimported.disconnect(story_completion.invalidate.unbind(1))
	EditorInterface.get_resource_filesystem().resources_reload.disconnect(story_completion.invalidate.unbind(1))
	EditorInterface.get_resource_filesystem().filesystem_changed.disconnect(ProjectService.AssetIndex.invalidate_folders)
	EditorInterface.get_resource_filesystem().resources_reimported.disconnect(ProjectService.AssetIndex.invalidate_folders)
	story_completion.breakpoints_changed.disconnect(update_story_breakpoints)
	story_completion.document_view_changed.disconnect(update_story_builder)
	EditorInterface.get_script_editor().visibility_changed.disconnect(update_story_builder)
	if is_instance_valid(story_builder):
		remove_dock(story_builder)
		story_builder.queue_free()
	story_completion.detach_all()
	if story_highlighter != null: EditorInterface.get_script_editor().unregister_syntax_highlighter(story_highlighter)
	remove_inspector_plugin(font_inspector)
	remove_inspector_plugin(character_inspector)
	remove_inspector_plugin(alias_inspector)
	remove_inspector_plugin(decorator_inspector)
	if binding_inspector != null: remove_inspector_plugin(binding_inspector)
	if playtest_debugger != null: remove_debugger_plugin(playtest_debugger)
	if is_instance_valid(debug_data_dock):
		remove_dock(debug_data_dock)
		debug_data_dock.queue_free()
	if is_instance_valid(gui_preview):
		remove_control_from_bottom_panel(gui_preview)
		gui_preview.queue_free()
	if game_exporter != null: remove_export_plugin(game_exporter)
	story_completion.task_composer = Callable()
	if is_instance_valid(script_task_composer):
		script_task_composer.queue_free()
		script_task_composer = null
	if is_instance_valid(panel):
		EditorInterface.get_resource_filesystem().filesystem_changed.disconnect(panel.localization.invalidate)
		# Godot can detach the main screen's wrapper before plugin shutdown.
		# Release it only when it is orphaned and contains just this panel.
		var dock := panel.get_parent() as EditorDock
		if dock != null and dock.get_parent() == null and dock.get_child_count() == 1 and dock.get_child(0) == panel:
			dock.queue_free()
		else:
			panel.queue_free()

func preview_scene_changed(scene: Node) -> void:
	if not is_instance_valid(gui_preview): return
	var supported: bool = scene is Control and (scene is NativeScreen or str(scene.scene_file_path).contains("/gui/"))
	gui_preview_button.visible = supported
	gui_preview.select_scene(scene if supported else null)
