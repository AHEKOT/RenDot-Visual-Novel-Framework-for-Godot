@tool
extends Control
## Editor-only previews of file-backed story references.

const Catalog = preload("res://addons/rendot/runtime/asset_catalog.gd")
const Compiler = preload("res://addons/rendot/language/native_compiler.gd")
const Document = preload("res://addons/rendot/language/source_document.gd")
const Service = preload("res://addons/rendot/editor/project_service.gd")
const IMAGE_CLAUSES := ["at", "as", "onlayer", "zorder", "behind", "with", "alias"]
static var stage_line := RegEx.create_from_string("^(?:scene|show)\\s+(.+)$")
static var audio_line := RegEx.create_from_string("^(?:(?:play|queue)\\s+\\w+|voice)\\s+(.+)$")
static var dialogue_pose := RegEx.create_from_string("^(\\w+)\\s+([\\w+ \\-]+)\\s+[\"']")

var editor: CodeEdit
const PREVIEW_GUTTER := "rendot_asset_previews"
var gutter: int:
	get:
		for index in editor.get_gutter_count():
			if editor.get_gutter_name(index) == PREVIEW_GUTTER: return index
		return -1
var popup := PanelContainer.new()
var choices := ItemList.new()
var button := Button.new()
var selected_option := 0
var dialog: AcceptDialog
var audio_player: AudioStreamPlayer
var selected_path := ""
var thumbnails := {}
var pending := {}
var visible_lines := {}
var image_icons := {}
var gutter_hover := Vector2(-1, -1)
var gutter_tooltip := PanelContainer.new()
var gutter_preview := TextureRect.new()
var last_area := Vector4i(-1, -1, -1, -1)
var icon_revision := 0

func attach(code: CodeEdit) -> void:
	editor = code
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# Godot 4.8 checks the removed gutter index against the line count.
	# Insert at the front so even a one-line document can release this column.
	editor.add_gutter(0)
	editor.set_gutter_name(0, PREVIEW_GUTTER)
	editor.set_gutter_type(gutter, TextEdit.GUTTER_TYPE_CUSTOM)
	editor.set_gutter_custom_draw(gutter, draw_gutter_icon)
	editor.set_gutter_overwritable(gutter, true)
	editor.gutter_clicked.connect(open_line)
	editor.gui_input.connect(track_gutter_hover)
	editor.mouse_exited.connect(clear_gutter_hover)
	gutter_tooltip.top_level = true
	gutter_tooltip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gutter_tooltip.hide()
	add_child(gutter_tooltip)
	gutter_preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gutter_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	gutter_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	gutter_tooltip.add_child(gutter_preview)
	popup.top_level = true
	popup.hide()
	add_child(popup)
	var content := HBoxContainer.new()
	popup.add_child(content)
	choices.focus_mode = Control.FOCUS_NONE
	choices.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	content.add_child(choices)
	choices.gui_input.connect(hover_completion)
	choices.item_clicked.connect(func(index: int, _position: Vector2, mouse_button: int):
		if mouse_button == MOUSE_BUTTON_LEFT: editor.confirm_completion(choices.get_item_text(index))
	)
	button.focus_mode = Control.FOCUS_NONE
	button.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	button.expand_icon = true
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.hide()
	content.add_child(button)
	button.pressed.connect(func(): open_preview(PackedStringArray([selected_path])))
	EditorInterface.get_resource_previewer().preview_invalidated.connect(invalidate_thumbnail)
	var timer := Timer.new()
	timer.wait_time = 0.08
	timer.autostart = true
	timer.timeout.connect(refresh)
	add_child(timer)

func detach() -> void:
	editor.gutter_clicked.disconnect(open_line)
	editor.gui_input.disconnect(track_gutter_hover)
	editor.mouse_exited.disconnect(clear_gutter_hover)
	var index := gutter
	if index >= 0: editor.remove_gutter(index)
	close_preview()
	queue_free()

func refresh() -> void:
	if is_queued_for_deletion(): return
	if not editor.is_visible_in_tree():
		clear_gutter_hover()
		hide_completion()
		close_preview()
		return
	var index: RefCounted = editor.completion.index
	if index == null: return
	var first := editor.get_first_visible_line()
	var last_full := maxi(first, editor.get_last_full_visible_line())
	var last := mini(last_full + editor.get_next_visible_line_offset_from(last_full, 1), editor.get_line_count() - 1)
	var area := Vector4i(first, last, editor.get_version(), index.generation)
	if area != last_area:
		last_area = area
		refresh_gutter(index, first, last)
	if popup.visible:
		if editor.get_caret_line() != editor.completion_line or editor.get_caret_column() != editor.completion_column:
			hide_completion()
		else: place_completion()
	if gutter_hover.x >= 0: update_gutter_hover()

func refresh_gutter(index: RefCounted, first: int, last: int) -> void:
	editor.set_gutter_width(gutter, clampi(editor.get_line_height(), 15, 27))
	var current_lines := {}
	var line := first
	while line <= last:
		var source := editor.get_line(line)
		var previous: Dictionary = visible_lines.get(line, {})
		var paths := PackedStringArray()
		if editor.is_in_string(line, 0) < 0:
			paths = previous.paths if previous.get("source") == source and previous.get("generation") == index.generation else line_media(source, index)
		var icon: Texture2D = null if paths.is_empty() else gutter_icon(paths[0])
		current_lines[line] = {"source": source, "generation": index.generation, "paths": paths, "icon": icon}
		editor.set_line_gutter_clickable(line, gutter, not paths.is_empty())
		line += maxi(1, editor.get_next_visible_line_offset_from(line, 1))
	for old_line in image_icons.keys():
		if not current_lines.has(old_line): image_icons.erase(old_line)
	visible_lines = current_lines
	editor.queue_redraw()

func draw_gutter_icon(line: int, _gutter: int, area: Rect2) -> void:
	image_icons.erase(line)
	var entry: Dictionary = visible_lines.get(line, {})
	var icon: Texture2D = entry.get("icon")
	if icon == null or icon.get_size().x <= 0 or icon.get_size().y <= 0: return
	var available := area.size - (area.size / 6.0).floor() * 2.0
	var ratio := available / icon.get_size()
	var extent := (icon.get_size() * minf(ratio.x, ratio.y)).floor()
	var bounds := Rect2(area.get_center() - extent * 0.5, extent)
	editor.draw_texture_rect(icon, bounds, false)
	if entry.paths[0].get_extension().to_lower() in Catalog.IMAGE_EXTENSIONS:
		image_icons[line] = bounds

func track_gutter_hover(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		gutter_hover = event.position
		update_gutter_hover()

func clear_gutter_hover() -> void:
	gutter_hover = Vector2(-1, -1)
	gutter_tooltip.hide()

func update_gutter_hover() -> void:
	var line := editor.get_line_column_at_pos(Vector2i(gutter_hover), false).y
	var bounds: Rect2 = image_icons.get(line, Rect2())
	var entry: Dictionary = visible_lines.get(line, {})
	if popup.visible or is_instance_valid(dialog) or not bounds.has_point(gutter_hover) or entry.get("source") != editor.get_line(line):
		gutter_tooltip.hide()
		return
	var preview := thumbnail(entry.paths[0])
	if preview == null:
		gutter_tooltip.hide()
		return
	var scale := EditorInterface.get_editor_scale()
	gutter_preview.custom_minimum_size = (Vector2(256, 144) * scale).min(editor.size * 0.75)
	gutter_preview.texture = preview
	gutter_tooltip.reset_size()
	var extent := gutter_tooltip.get_combined_minimum_size()
	var offset := Vector2(bounds.end.x + 8 * scale, bounds.position.y)
	offset = offset.clamp(Vector2.ZERO, (editor.size - extent).max(Vector2.ZERO))
	gutter_tooltip.global_position = editor.get_global_transform() * offset
	gutter_tooltip.show()

func gutter_icon(path: String) -> Texture2D:
	var theme := EditorInterface.get_editor_theme()
	if path.get_extension().to_lower() in Service.AUDIO: return theme.get_icon("AudioStreamPlayer", "EditorIcons")
	var preview := thumbnail(path)
	return preview if preview != null else theme.get_icon("ImageTexture", "EditorIcons")

func show_completion(options: Array, index: RefCounted) -> bool:
	var prefix: String = editor.completion_text.strip_edges()
	var command := prefix.get_slice(" ", 0)
	var paths := PackedStringArray()
	for option in options:
		var name: String = option.display_text
		var audio := command in ["play", "queue", "voice"] or name.get_extension().to_lower() in Service.AUDIO
		var path := media_path(index, name, audio) if option.kind == CodeEdit.KIND_FILE_PATH or audio or command in ["scene", "show"] else ""
		paths.append(path)
	if Array(paths).all(func(path): return path.is_empty()): return false
	choices.clear()
	var font := editor.get_theme_font("font")
	var font_size := editor.get_theme_font_size("font_size")
	choices.add_theme_font_override("font", font)
	choices.add_theme_font_size_override("font_size", font_size)
	var width := 0.0
	for i in options.size():
		var name: String = options[i].display_text
		width = maxf(width, font.get_string_size(name, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x)
		choices.add_item(name)
		choices.set_item_metadata(i, paths[i])
	var scale := EditorInterface.get_editor_scale()
	choices.custom_minimum_size = Vector2(
		minf(clampf(width + 24 * scale, 165 * scale, 450 * scale), editor.size.x * 0.62),
		mini(options.size(), 7) * (font.get_height(font_size) + choices.get_theme_constant("v_separation")) + 12 * scale,
	)
	popup.show()
	select_completion(0)
	return true

func hover_completion(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var index := choices.get_item_at_position(event.position, true)
		if index >= 0 and index != selected_option: select_completion(index)

func completion_key(event: InputEventKey) -> bool:
	if not popup.visible or not event.pressed or event.is_command_or_control_pressed() or event.alt_pressed: return false
	match event.keycode:
		KEY_UP, KEY_DOWN, KEY_PAGEUP, KEY_PAGEDOWN:
			var delta: int = {KEY_UP: -1, KEY_DOWN: 1, KEY_PAGEUP: -7, KEY_PAGEDOWN: 7}[event.keycode]
			select_completion(clampi(selected_option + delta, 0, choices.item_count - 1))
			choices.ensure_current_is_visible()
		KEY_ENTER, KEY_KP_ENTER, KEY_TAB:
			editor.confirm_completion(choices.get_item_text(selected_option))
		KEY_ESCAPE:
			editor.reset_completion()
		_: return false
	return true

func select_completion(index: int) -> void:
	selected_option = index
	choices.select(index)
	refresh_completion_preview()
	place_completion()

func refresh_completion_preview() -> void:
	var path: String = choices.get_item_metadata(selected_option)
	selected_path = path
	button.visible = not path.is_empty()
	if path.is_empty(): return
	var audio := path.get_extension().to_lower() in Service.AUDIO
	var preview: Texture2D = null if audio else thumbnail(path)
	button.icon = preview
	button.text = "Listen" if audio else ("Preview Image" if preview == null else "")
	button.tooltip_text = ("Listen to " if audio else "Enlarge ") + path.get_file()
	var scale := EditorInterface.get_editor_scale()
	var extent := Vector2(112, 29) if audio else Vector2(150, 86)
	button.custom_minimum_size = Vector2(minf(extent.x * scale, editor.size.x * 0.34), extent.y * scale)

func place_completion() -> void:
	var start: int = editor.completion_context.start
	var caret := editor.get_rect_at_line_column(editor.completion_line, start)
	if caret.size.y <= 0:
		hide_completion()
		return
	popup.reset_size()
	var extent := popup.get_combined_minimum_size()
	var top := float(caret.end.y)
	if top + extent.y > editor.size.y: top = maxf(0, caret.position.y - extent.y)
	var offset := Vector2(clampf(caret.position.x, 0, maxf(0, editor.size.x - extent.x)), top)
	popup.global_position = editor.get_global_transform() * offset

func hide_completion() -> void:
	popup.hide()

func thumbnail(path: String) -> Texture2D:
	if thumbnails.has(path): return thumbnails[path]
	if not pending.has(path):
		pending[path] = true
		EditorInterface.get_resource_previewer().queue_resource_preview(path, self, &"thumbnail_ready", null)
	return null

func thumbnail_ready(path: String, preview: Texture2D, small: Texture2D, _data: Variant) -> void:
	pending.erase(path)
	if thumbnails.size() >= 128: thumbnails.erase(thumbnails.keys()[0])
	thumbnails[path] = preview if preview != null else small
	last_area = Vector4i(-1, -1, -1, -1)
	if popup.visible and path == selected_path: refresh_completion_preview()

func invalidate_thumbnail(path: String) -> void:
	thumbnails.erase(path)
	last_area = Vector4i(-1, -1, -1, -1)
	if popup.visible and path == selected_path: refresh_completion_preview()

func open_line(line: int, clicked_gutter: int) -> void:
	if clicked_gutter != gutter or editor.completion.index == null: return
	open_preview(line_media(editor.get_line(line), editor.completion.index))

func open_preview(paths: PackedStringArray) -> void:
	if paths.is_empty() or paths[0].is_empty(): return
	clear_gutter_hover()
	close_preview()
	editor.reset_completion()
	var path := paths[0]
	dialog = AcceptDialog.new()
	dialog.title = path.get_file()
	dialog.ok_button_text = "Close"
	add_child(dialog)
	dialog.confirmed.connect(close_preview)
	dialog.canceled.connect(close_preview)
	dialog.close_requested.connect(close_preview)
	var scale := EditorInterface.get_editor_scale()
	if path.get_extension().to_lower() in Service.AUDIO:
		var layout := VBoxContainer.new()
		dialog.add_child(layout)
		var player := AudioStreamPlayer.new()
		audio_player = player
		layout.add_child(player)
		var select_track := OptionButton.new()
		for file in paths:
			select_track.add_item(file.get_file())
		if paths.size() > 1: layout.add_child(select_track)
		else: select_track.free()
		var play := Button.new()
		play.text = "Play / Stop"
		layout.add_child(play)
		var load_track := func(number: int):
			player.stop()
			player.stream = ResourceLoader.load(paths[number], "AudioStream") as AudioStream
			dialog.title = paths[number].get_file()
			play.disabled = player.stream == null
			play.text = "Audio unavailable" if play.disabled else "Play / Stop"
			if player.stream != null: player.play()
		if paths.size() > 1: select_track.item_selected.connect(load_track)
		play.pressed.connect(func():
			if player.playing: player.stop()
			elif player.stream != null: player.play()
		)
		dialog.popup_centered(Vector2i(Vector2(290, 110) * scale))
		load_track.call(0)
		return
	if path.get_extension().to_lower() == "ogv":
		var video := VideoStreamPlayer.new()
		video.expand = true
		video.stream = ResourceLoader.load(path, "VideoStream") as VideoStream
		dialog.add_child(video)
		if video.stream == null:
			dialog.dialog_text = "Video preview unavailable."
		else:
			video.autoplay = true
		var available := Vector2(editor.get_window().size) * 0.8
		dialog.popup_centered(Vector2i((Vector2(780, 480) * scale).min(available)))
		return
	var image := TextureRect.new()
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	image.texture = ResourceLoader.load(path, "Texture2D") as Texture2D
	dialog.add_child(image)
	if image.texture == null: dialog.dialog_text = "Image preview unavailable."
	var room := Vector2(editor.get_window().size) * 0.8
	dialog.popup_centered(Vector2i((Vector2(920, 620) * scale).min(room)))

func close_preview() -> void:
	if not is_instance_valid(dialog): return
	if is_instance_valid(audio_player): audio_player.stop()
	audio_player = null
	var closed := dialog
	dialog = null
	closed.hide()
	closed.queue_free()

static func media_path(index: RefCounted, name: String, audio: bool) -> String:
	var kind := "audio" if audio else "image"
	var key := "audio." + name if audio and name.is_valid_identifier() else name
	var item: Dictionary = index.symbols.get(kind, {}).get(key, {})
	var reference: String = item.get("reference", "")
	if not reference.is_empty(): name = reference
	var path := Catalog.resolve_audio(index.assets, name) if audio else Catalog.resolve(index.assets, name)
	return path if audio or path.get_extension().to_lower() in Catalog.IMAGE_EXTENSIONS else ""

static func line_media(line: String, index: RefCounted) -> PackedStringArray:
	var result := PackedStringArray()
	var trimmed := line.strip_edges()
	if not stage_line.search(trimmed) and not audio_line.search(trimmed):
		var pose := dialogue_pose.search(trimmed)
		if pose == null or index.config == null or index.config.characters == null: return result
		var speaker = index.config.characters.by_alias(pose.get_string(1))
		if speaker == null: return result
		var name: String = speaker.stage_tag() + " " + pose.get_string(2).strip_edges()
		var path := media_path(index, name, false)
		if path.is_empty(): path = media_path(index, "side " + name, false)
		if not path.is_empty(): result.append(path)
		return result
	var source := Document.rows(line)
	if source.size() != 1: return result
	var statement: String = source[0].text
	var stage := stage_line.search(statement)
	if stage:
		var target := stage.get_string(1).trim_suffix(":")
		if target.begins_with("screen "): return result
		var depth := 0
		for token in Compiler.Expr.new().lex(target):
			if token.kind == "symbol" and token.text in ["(", "[", "{"]: depth += 1
			elif token.kind == "symbol" and token.text in [")", "]", "}"]: depth -= 1
			elif depth == 0 and token.kind == "name" and token.text in IMAGE_CLAUSES:
				target = target.left(token.start).strip_edges()
				break
		if target.begins_with("expression ") or target.begins_with('"') or target.begins_with("'"):
			target = Service.literal_image_reference(Compiler.Expr.new().parse(target.trim_prefix("expression ")))
		var path := media_path(index, target, false)
		if not path.is_empty(): result.append(path)
		return result
	var audio := audio_line.search(statement)
	if not audio: return result
	var parser := Compiler.Expr.new()
	parser.tokens = parser.lex(audio.get_string(1))
	var expression := parser.expression(0)
	var items: Array = expression.elts if expression.get("type") == "List" else [expression]
	for item: Dictionary in items:
		var name = item.get("value", "")
		if item.get("type") in ["Name", "Attribute"]: name = Compiler.Expressions.new().call_name(item)
		if not name is String: continue
		var path := media_path(index, name, true)
		if not path.is_empty(): result.append(path)
	return result
