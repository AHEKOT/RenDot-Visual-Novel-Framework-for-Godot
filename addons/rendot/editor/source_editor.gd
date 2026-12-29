@tool
extends CodeEdit
## Native CodeEdit completion, including multiword names and quoted asset paths.
const WorldEdit = preload("res://addons/rendot/editor/world_alias_edit.gd")
const Completion = preload("res://addons/rendot/editor/source_completion.gd")
const Compiler = preload("res://addons/rendot/language/native_compiler.gd")
const Document = preload("res://addons/rendot/language/source_document.gd")
const Service = preload("res://addons/rendot/editor/project_service.gd")
const Previews = preload("res://addons/rendot/editor/source_asset_previews.gd")
const SelectionToolbar = preload("res://addons/rendot/editor/source_selection_toolbar.gd")
static var parameter_header := RegEx.create_from_string("^(?:label|transform)\\s+[\\w.]+\\s*\\((.*)\\)\\s*:$")
static var alias_name := RegEx.create_from_string("^[a-zA-Z_][a-zA-Z_0-9]*(?: [a-zA-Z_0-9]+)*$")
var completion := Completion.new()
var source_path := "":
	set(value):
		source_path = value
		accepted_version = -1
var refresh_symbols: Callable
var prepare_completion: Callable
var completion_context := {}
var completion_line := -1
var completion_column := -1
var completion_text := ""
var completion_timer: Timer
var asset_previews: Previews
var selection_toolbar: SelectionToolbar
var accepted_version := -1
var previous_completion_settings := {}
const INSERT_ASSET := TextEdit.MENU_MAX + 1
const DIAGNOSTICS_GUTTER := "rendot_build_diagnostics"

func set_story_diagnostics(lines: Dictionary) -> void:
	for index in get_gutter_count():
		if get_gutter_name(index) == DIAGNOSTICS_GUTTER:
			remove_gutter(index)
			break
	if lines.is_empty(): return
	# Keep diagnostics first and remove them before the preview gutter.
	var index := 0
	add_gutter(index)
	set_gutter_name(index, DIAGNOSTICS_GUTTER)
	set_gutter_type(index, TextEdit.GUTTER_TYPE_ICON)
	set_gutter_width(index, get_theme_font_size("font_size"))
	for line in lines:
		if line >= get_line_count(): continue
		var issues: Array = lines[line]
		var is_error := issues.any(func(issue): return issue.severity == "error")
		set_line_gutter_icon(line, index, get_theme_icon("StatusError" if is_error else "StatusWarning", "EditorIcons"))
		set_line_gutter_metadata(line, index, issues)
		set_line_gutter_clickable(line, index, true)

func show_story_diagnostic(line: int, index: int) -> void:
	if get_gutter_name(index) != DIAGNOSTICS_GUTTER: return
	var issues = get_line_gutter_metadata(line, index)
	if not issues is Array: return
	var messages := PackedStringArray()
	for issue in issues: messages.append(issue.message)
	EditorInterface.get_editor_toaster().push_toast("\n".join(messages), EditorToaster.SEVERITY_WARNING)

func asset_context() -> String:
	if not editable or get_caret_count() != 1 or has_selection(): return "invalid"
	var line := get_line(get_caret_line())
	if not line.substr(get_caret_column()).strip_edges().is_empty(): return "invalid"
	var command := line.strip_edges()
	if command.is_empty() or command in ["show", "scene", "scene3d", "voice"]: return command
	if RegEx.create_from_string("^(play|queue)\\s+[A-Za-z_][A-Za-z_0-9]*$").search(command): return command
	return "invalid"

func update_asset_menu() -> void:
	get_menu().set_item_disabled(get_menu().get_item_index(INSERT_ASSET), asset_context() == "invalid")

func choose_asset(id: int) -> void:
	if id != INSERT_ASSET or not prepare_completion.is_valid(): return
	prepare_completion.call(false)
	var command := asset_context()
	if completion.index == null or completion.index.config == null or command == "invalid": return
	var root: String = completion.index.config.asset_root.trim_suffix("/")
	var audio := command == "voice" or command.begins_with("play ") or command.begins_with("queue ")
	var dialog := EditorFileDialog.new()
	dialog.title = "Insert Story Asset"
	dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	dialog.access = FileDialog.ACCESS_RESOURCES
	dialog.display_mode = FileDialog.DISPLAY_THUMBNAILS
	dialog.root_subfolder = root.path_join("sounds") if audio else root
	dialog.current_dir = dialog.root_subfolder
	dialog.filters = ["*.ogg,*.mp3,*.wav ; Audio"] if audio else ["*.png,*.jpg,*.jpeg,*.webp,*.svg,*.bmp ; Images"] if not command.is_empty() else ["*.png,*.jpg,*.jpeg,*.webp,*.svg,*.bmp,*.ogg,*.mp3,*.wav ; Images and audio"]
	if command == "scene3d":
		dialog.root_subfolder = "res://"
		dialog.current_dir = root
		dialog.filters = [WorldEdit.SCENE_FILTER]
	add_child(dialog)
	dialog.file_selected.connect(func(path: String):
		if command == "scene3d":
			if asset_context() == command:
				var space := "" if get_line(get_caret_line()).left(get_caret_column()).ends_with(" ") else " "
				insert_text_at_caret(space + JSON.stringify(path) + " alias ")
			dialog.queue_free()
			return
		var relative := path.trim_prefix(root + "/")
		var folder := relative.get_slice("/", 0)
		var is_audio := folder == "sounds" and path.get_extension().to_lower() in ["ogg", "mp3", "wav"]
		var is_image := folder in ["sprites", "backgrounds", "cg", "images"] and path.get_extension().to_lower() in ["png", "jpg", "jpeg", "webp", "svg", "bmp"]
		if not path.begins_with(root + "/") or not ((audio or command.is_empty()) and is_audio or not audio and is_image):
			EditorInterface.get_editor_toaster().push_toast("Choose an image under sprites, backgrounds, cg or images, or audio under sounds.", EditorToaster.SEVERITY_WARNING)
		elif asset_context() == command:
			var uid := ResourceLoader.get_resource_uid(path)
			var reference := JSON.stringify(ResourceUID.id_to_text(uid) if uid != ResourceUID.INVALID_ID else relative)
			var statement := command
			if statement.is_empty():
				statement = ("play music" if relative.begins_with("sounds/music/") else "play sound") if is_audio else ("scene" if folder == "backgrounds" else "show")
			var insertion := statement if command.is_empty() else ""
			if not insertion.is_empty() or not get_line(get_caret_line()).left(get_caret_column()).ends_with(" "): insertion += " "
			insert_text_at_caret(insertion + ("" if is_audio else "expression ") + reference)
		dialog.queue_free()
	)
	dialog.canceled.connect(dialog.queue_free)
	dialog.popup_centered_ratio(0.65)


func _ready() -> void:
	indent_automatic = true
	line_folding = true
	enable_completion()

func _notification(what: int) -> void:
	if what == EditorSettings.NOTIFICATION_EDITOR_SETTINGS_CHANGED and completion_timer != null:
		# Godot reapplies its global indentation settings before notifying this tab.
		apply_story_indentation()

func apply_story_indentation() -> void:
	previous_completion_settings["indent_use_spaces"] = indent_use_spaces
	previous_completion_settings["indent_size"] = indent_size
	indent_use_spaces = true
	indent_size = Document.INDENT_SIZE

func enable_completion() -> void:
	if completion_timer != null: return
	previous_completion_settings = {
		"code_completion_enabled": code_completion_enabled,
		"code_completion_prefixes": code_completion_prefixes,
		"gutters_draw_breakpoints_gutter": gutters_draw_breakpoints_gutter,
		"gutters_draw_executing_lines": gutters_draw_executing_lines,
		"symbol_lookup_on_click": symbol_lookup_on_click,
		"delimiter_comments": delimiter_comments,
		"delimiter_strings": delimiter_strings,
	}
	apply_story_indentation()
	code_completion_enabled = true
	code_completion_prefixes = [".", " ", "\"", "'", "/", "(", "[", "{"]
	if not has_comment_delimiter("#"): add_comment_delimiter("#", "", true)
	for quote in ['"""', "'''", '"', "'"]:
		if not has_string_delimiter(quote): add_string_delimiter(quote, quote, quote.length() == 1)
	completion_timer = Timer.new()
	completion_timer.one_shot = true
	completion_timer.wait_time = 0.18
	add_child(completion_timer)
	completion_timer.timeout.connect(request_after_typing)
	text_changed.connect(queue_completion)
	focus_exited.connect(reset_completion)
	visibility_changed.connect(cancel_when_hidden)
	gui_input.connect(completion_shortcut)
	gutter_clicked.connect(show_story_diagnostic)
	get_menu().add_item("Insert Story Asset…", INSERT_ASSET)
	get_menu().about_to_popup.connect(update_asset_menu)
	get_menu().id_pressed.connect(choose_asset)
	if Engine.is_editor_hint():
		asset_previews = Previews.new()
		add_child(asset_previews)
		asset_previews.attach(self)
		selection_toolbar = SelectionToolbar.new()
		add_child(selection_toolbar)
		selection_toolbar.attach(self, func():
			if prepare_completion.is_valid(): prepare_completion.call(false)
			return completion.index)
		selection_toolbar.completion_visible = func(): return get_code_completion_selected_index() >= 0 or asset_previews.popup.visible

func disable_completion() -> void:
	if completion_timer == null: return
	reset_completion()
	set_story_diagnostics({})
	if is_instance_valid(asset_previews):
		asset_previews.detach()
		asset_previews = null
	if is_instance_valid(selection_toolbar):
		selection_toolbar.detach()
		selection_toolbar = null
	text_changed.disconnect(queue_completion)
	focus_exited.disconnect(reset_completion)
	visibility_changed.disconnect(cancel_when_hidden)
	gui_input.disconnect(completion_shortcut)
	gutter_clicked.disconnect(show_story_diagnostic)
	get_menu().id_pressed.disconnect(choose_asset)
	get_menu().about_to_popup.disconnect(update_asset_menu)
	get_menu().remove_item(get_menu().get_item_index(INSERT_ASSET))
	completion_timer.queue_free()
	completion_timer = null
	for property in previous_completion_settings: set(property, previous_completion_settings[property])

func request_after_typing() -> void:
	if has_focus() and is_visible_in_tree(): request_code_completion(false)

func queue_completion() -> void:
	cancel_code_completion()
	if is_instance_valid(asset_previews): asset_previews.hide_completion()
	# A completion insertion must not schedule another popup for the same edit.
	if get_version() == accepted_version: return
	accepted_version = -1
	if editable and has_focus(): completion_timer.start()

func cancel_when_hidden() -> void:
	if not is_visible_in_tree(): reset_completion()

func completion_shortcut(event: InputEvent) -> void:
	if event is InputEventKey and is_instance_valid(asset_previews) and asset_previews.completion_key(event):
		accept_event()
		return
	# Control+Space may be reserved by the OS. Command/Control+J is an
	# additional local shortcut; no editor or operating-system settings change.
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_J and event.is_command_or_control_pressed():
		request_code_completion(true)
		accept_event()
	elif event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		reset_completion()
	elif event is InputEventKey and event.pressed and not event.echo and not event.is_command_or_control_pressed() and event.keycode in [KEY_ENTER, KEY_KP_ENTER]:
		if commit_scene_alias(): accept_event()

func commit_scene_alias() -> bool:
	if not editable or get_caret_count() != 1 or has_selection():
		return false
	var number := get_caret_line()
	var line := get_line(number)
	if not line.substr(get_caret_column()).strip_edges().is_empty(): return false
	var text_before_indent := line.lstrip(" \t")
	var command := text_before_indent.get_slice(" ", 0)
	if command not in ["scene", "scene3d", "camera3d"] or " alias " not in text_before_indent: return false
	var rows := Document.rows(text_before_indent)
	if rows.size() != 1: return false
	var statement: String = rows[0].text
	var parts := Compiler.split_clause(statement.substr(command.length()).strip_edges(), "alias")
	if parts.size() != 2: return false
	if prepare_completion.is_valid(): prepare_completion.call(false)
	if source_path.get_extension() != Document.STORY_EXTENSION or completion.index == null or completion.index.config == null: return false
	completion.index.update_file(source_path, text)
	if command != "scene":
		var result := WorldEdit.assign(completion.index.config, statement, WorldEdit.active_world(self, number))
		if result.is_empty(): return false
		if result.has("error"):
			alias_warning(result.error)
			return true
		var prefix := line.left(line.length() - text_before_indent.length()) + str(result.text)
		begin_complex_operation()
		set_line(number, prefix + text_before_indent.substr(statement.length()))
		set_caret_column(prefix.length())
		end_complex_operation()
		reset_completion()
		completion.index.refresh_assets()
		return true
	if statement.substr(6).strip_edges() in completion.index.names("image"): return false
	var name: String = parts[1]
	if not alias_name.search(name) or Array(name.split(" ")).any(func(word): return word in ["expression", "as", "at", "onlayer", "zorder", "behind", "with"]):
		alias_warning("Enter a valid image name after alias.")
		return true
	var reference: String = parts[0].trim_prefix("expression ").strip_edges()
	if reference.begins_with('"') or reference.begins_with("'"):
		var parsed := Compiler.Expr.new().parse(reference)
		reference = parsed.get("value", "") if parsed.get("value") is String else ""
	var config: Resource = completion.index.config
	var root := config.resource_path.get_base_dir()
	var indexed := Service.asset_index(config, root, true)
	var path := Service.Catalog.resolve(indexed.assets, reference)
	if path.get_extension().to_lower() not in Service.IMAGES:
		alias_warning("Choose an unambiguous image file for this alias.")
		return true
	var existing: String = indexed.bindings.get(name, "")
	var symbol: Dictionary = completion.index.symbols.image.get(name, {})
	if (not existing.is_empty() and existing != path) or symbol.get("path", "").get_extension() == Document.STORY_EXTENSION or config.stage_scenes.has(name) or config.environment_scenes.has(name):
		alias_warning("Image name is already assigned: " + name)
		return true
	if config.characters != null:
		for character in config.characters.characters:
			if character != null and character.sprite_name_overrides.any(func(pose): return pose != null and (character.stage_tag() + " " + pose.attributes.strip_edges()).strip_edges() == name):
				alias_warning("Image name is already assigned to a character pose: " + name)
				return true
	if existing.is_empty():
		var service := Service.new()
		service.write_asset_aliases(config, root, {name: path})
		if not service.failures.is_empty():
			alias_warning("\n".join(service.failures))
			return true
		if Engine.is_editor_hint():
			var catalog := Service.Catalog.Aliases.catalog_path(root, Service.Catalog.Aliases.group_for(config.asset_root, path))
			EditorInterface.get_resource_filesystem().update_file(catalog)
	var indent := line.substr(0, line.length() - text_before_indent.length())
	var trailing := text_before_indent.substr(statement.length())
	begin_complex_operation()
	set_line(number, indent + "scene " + name + trailing)
	set_caret_column(indent.length() + 6 + name.length())
	end_complex_operation()
	reset_completion()
	completion.index.refresh_assets()
	return true

func alias_warning(message: String) -> void:
	EditorInterface.get_editor_toaster().push_toast(message, EditorToaster.SEVERITY_WARNING)

func reset_completion() -> void:
	if completion_timer != null: completion_timer.stop()
	if is_instance_valid(asset_previews): asset_previews.hide_completion()
	cancel_code_completion()
	completion_context.clear()

func _request_code_completion(force: bool) -> void:
	reset_completion()
	if not editable or get_caret_count() != 1 or has_selection() or (not force and get_version() == accepted_version): return
	completion_line = get_caret_line()
	completion_column = get_caret_column()
	completion_text = get_line(completion_line)
	if not force and completion_text.left(completion_column).strip_edges().is_empty(): return
	if is_in_comment(completion_line, completion_column) != -1: return
	var string_start := -1
	var string_index := is_in_string(completion_line, completion_column)
	if string_index != -1:
		var position := get_delimiter_start_position(completion_line, completion_column)
		# Multiline prose is highlighted, but does not request path completions.
		if int(position.y) != completion_line: return
		string_start = int(position.x)
	if prepare_completion.is_valid(): prepare_completion.call(force)
	if completion.index == null or source_path.is_empty(): return
	if force and refresh_symbols.is_valid(): refresh_symbols.call()
	completion.index.update_file(source_path, text)
	var header := enclosing_header()
	var arguments := parameter_header.search(header)
	var parameters: Array = Compiler.new().parameters(arguments.get_string(1)).map(func(parameter): return parameter.name) if arguments else []
	if completion_text.strip_edges().begins_with("camera3d"):
		completion.active_world = WorldEdit.active_world(self, completion_line)
	completion_context = completion.complete(completion_text, completion_column, string_start, header.get_slice(" ", 0).trim_suffix(":"), parameters)
	if completion_context.options.is_empty(): return
	if is_instance_valid(asset_previews) and asset_previews.show_completion(completion_context.options, completion.index): return
	for option in completion_context.options:
		add_code_completion_option(option.kind, option.display_text, option.insert_text, get_theme_color("font_color"))
	update_code_completion_options(true)

func enclosing_header() -> String:
	for number in range(get_caret_line(), -1, -1):
		var line := get_line(number)
		if line.is_empty() or line.begins_with("#") or line[0] in [" ", "\t"]: continue
		return line
	return ""

func _filter_code_completion_candidates(candidates: Array[Dictionary]) -> Array[Dictionary]:
	# CodeEdit's word filter cannot match "bg office day" as one target.
	return candidates

func _confirm_code_completion(_replace: bool) -> void:
	var selected := get_code_completion_selected_index()
	if selected < 0 or completion_context.is_empty(): return
	confirm_completion(get_code_completion_option(selected).display_text)

func confirm_completion(selected_name: String) -> void:
	if get_caret_line() != completion_line or get_caret_column() != completion_column or get_line(completion_line) != completion_text:
		reset_completion()
		return
	var matches: Array = completion_context.options.filter(func(item): return item.display_text == selected_name)
	if matches.is_empty(): return
	var option: Dictionary = matches[0]
	var insertion: String = option.insert_text
	var start: int = completion_context.start
	var end: int = completion_context.end
	var back := 0
	if option.callable and completion_text.substr(end, 1) != "(":
		insertion += "()"
		back = 1
	elif insertion.ends_with("}") and completion_text.substr(end, 1) == "}": end += 1
	elif insertion.ends_with("=") and completion_text.substr(end, 1) == "=": end += 1
	begin_complex_operation()
	select(completion_line, start, completion_line, end)
	insert_text_at_caret(insertion)
	if back: set_caret_column(get_caret_column() - back)
	end_complex_operation()
	accepted_version = get_version()
	reset_completion()
