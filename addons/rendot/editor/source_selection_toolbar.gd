@tool
extends PanelContainer
## Context actions at the caret or over a selection in the native RenDot CodeEdit.

const RangeContext = preload("res://addons/rendot/editor/source_context.gd")
const Ranges = preload("res://addons/rendot/editor/source_ranges.gd")
const Form = preload("res://addons/rendot/editor/source_context_form.gd")
const Builder = preload("res://addons/rendot/editor/story_builder.gd")
const Document = preload("res://addons/rendot/language/source_document.gd")
const API = preload("res://addons/rendot/language/native_api.gd")

const Compiler = preload("res://addons/rendot/language/native_compiler.gd")
const Decorators = preload("res://addons/rendot/extensions/text_decorators/syntax.gd")
const Placement = preload("res://addons/rendot/editor/story_builder_placement.gd")
const StoryContext = preload("res://addons/rendot/editor/story_builder_context.gd")
const Images = preload("res://addons/rendot/runtime/image_attributes.gd")
const Previews = preload("res://addons/rendot/editor/source_asset_previews.gd")

const EMPTY_RANGE := Vector4i(-1, 0, -1, 0)
const LOOKUP_FIELDS := [
	"character", "dialogue_attributes", "image_attributes", "label", "quoted_label", "screen", "quoted_screen",
	"background", "image", "image_arg", "image_file", "displayable", "layered_asset", "atl_resource",
	"tag", "quoted_tag", "layer", "layer_arg", "quoted_layer", "transform", "transition", "screen_transition",
	"window_transition", "targeted_transition", "transition_target", "channel", "quoted_channel", "audio",
	"voice", "voice_mode", "voice_tag", "video", "font", "color", "environment", "interaction",
	"ending", "quoted_ending", "achievement_id", "cg", "filter_effect", "filter_scope", "filter_block",
	"decorator", "atl_curve", "atl_event", "interpolation",
]
const ADDABLE_FIELDS := ["background", "image", "channel", "audio", "voice", "layer", "transform",
	"transition", "screen_transition", "window_transition", "decorator", "screen", "label", "multiple_dialogue"]
const COLORS := {"White": "#ffffff", "Amber": "#ffc66d", "Blue": "#8ecbff", "Rose": "#ff9db5"}
static var escapes := RegEx.create_from_string(r"\\(?:x[0-9a-fA-F]{2}|u[0-9a-fA-F]{4}|U[0-9a-fA-F]{8}|[\s\S])|\{\{|\[\[")

var editor: CodeEdit
var get_index: Callable
var text_tools := HBoxContainer.new()
var speaker_tools := HBoxContainer.new()
var row_tools := HBoxContainer.new()
var edit_button: Button
var context_button: Button
var diagnostic_button: Button
var speaker_buttons := {}
var speaker_options := {}
var field_options: Array = []
var field_action: Callable
var context_actions: Array = []
var diagnostic_action: Callable
var reference_button: Button
var preview_button: Button
var task_button: Button
var task_composer: Callable
var open_reference: Callable
var completion_visible: Callable
var form: Form
var active_range := EMPTY_RANGE
var caret := Vector2i(-1, -1)
var selections: Array[Vector4i] = []
var parsed_rows: Array = []
var syntax := {}
var source_reference := {}
var media_path := ""
var typed_position := Vector2i(-1, -1)
var typed_at := 0
var view_context := {}
var reference_notes := {}
var option_source := Builder.ChoiceSource.new()
var effects_button: Button
var popup := PopupMenu.new()
var selection := EMPTY_RANGE
var version := -1
var context := {}
var dismissed := false
var keep_selection := false
var previous_deselect := true
var menu_generation := 0


func attach(code: CodeEdit, index_provider: Callable) -> void:
	editor = code
	get_index = index_provider
	top_level = true
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	hide()

	var scale := EditorInterface.get_editor_scale() if Engine.is_editor_hint() else 1.0
	var style := editor.get_theme_stylebox("panel", "PopupMenu").duplicate() as StyleBox
	if style is StyleBoxFlat:
		style.set_corner_radius_all(roundi(9 * scale))
		style.set_border_width_all(maxi(1, roundi(scale)))
		style.border_color = style.bg_color.lerp(editor.get_theme_color("font_color"), 0.16)
		style.content_margin_left = 4 * scale
		style.content_margin_right = 4 * scale
		style.content_margin_top = 2 * scale
		style.content_margin_bottom = 2 * scale
	add_theme_stylebox_override("panel", style)
	var toolbar := HBoxContainer.new()
	add_child(toolbar)
	toolbar.add_child(text_tools)
	toolbar.add_child(speaker_tools)
	toolbar.add_child(row_tools)
	for format in [["B", "Bold", "b"], ["I", "Italic", "i"], ["U", "Underline", "u"], ["S", "Strikethrough", "s"]]:
		var button := tool_button(text_tools, format[0], format[1])
		button.pressed.connect(toggle_tag.bind(format[2]))
	var style_button := tool_button(text_tools, "Style…", "Set font, size or color")
	style_button.pressed.connect(open_menu.bind(style_button, "style"))
	effects_button = tool_button(text_tools, "Effect…", "Apply a text decorator or preset")
	effects_button.pressed.connect(open_menu.bind(effects_button, "effect"))
	var character := tool_button(speaker_tools, "Speaker…", "Choose another speaker on this line")
	character.pressed.connect(open_menu.bind(character, "speaker"))
	var appearance := tool_button(speaker_tools, "Appearance…", "Choose an appearance that persists after this line")
	appearance.pressed.connect(open_menu.bind(appearance, "appearance"))
	var temporary := tool_button(speaker_tools, "This Line…", "Choose a temporary appearance for this line")
	temporary.pressed.connect(open_menu.bind(temporary, "temporary"))
	speaker_buttons = {"speaker": character, "appearance": appearance, "temporary": temporary}

	edit_button = tool_button(row_tools, "", "")
	edit_button.pressed.connect(open_field)
	context_button = tool_button(row_tools, "", "")
	context_button.pressed.connect(open_context_actions)
	diagnostic_button = tool_button(row_tools, "", "")
	diagnostic_button.pressed.connect(func():
		if current() and diagnostic_action.is_valid(): diagnostic_action.call())
	reference_button = tool_button(row_tools, "Open", "Go to the source or registered resource")
	reference_button.pressed.connect(go_to_reference)
	preview_button = tool_button(row_tools, "Preview", "Preview the referenced media")
	preview_button.pressed.connect(preview_media)
	task_button = tool_button(row_tools, "Create Kanban Task…", "Attach this script fragment to a Kanban task")
	task_button.pressed.connect(compose_task)
	form = Form.new()
	form.make_edits = make_edits
	form.get_preview = preview_changes
	form.get_choices = choices
	form.apply_edits = apply_edits
	add_child(form)
	form.visibility_changed.connect(form_visibility)
	form.canceled.connect(dismiss)
	popup.prefer_native_menu = false
	popup.transient = true
	popup.max_size = Vector2i(int(480 * scale), int(360 * scale))
	add_child(popup)
	popup.id_pressed.connect(apply_option)
	popup.window_input.connect(func(event: InputEvent):
		if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE: dismiss())
	popup.popup_hide.connect(restore_selection_setting, CONNECT_DEFERRED)
	editor.gui_input.connect(editor_input)
	editor.text_set.connect(invalidate_selection)
	editor.text_changed.connect(note_typing)


func detach() -> void:
	popup.hide()
	form.hide()
	restore_selection_setting()
	editor.gui_input.disconnect(editor_input)
	editor.text_set.disconnect(invalidate_selection)
	editor.text_changed.disconnect(note_typing)
	hide()
	set_process(false)
	queue_free()


func tool_button(row: HBoxContainer, caption: String, hint: String) -> Button:
	var button := Button.new()
	button.flat = true
	button.focus_mode = Control.FOCUS_NONE
	button.text = caption
	button.tooltip_text = hint
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	row.add_child(button)
	return button


func editor_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed: return
	if visible and event.keycode == KEY_ESCAPE:
		dismiss()
	elif event.keycode == KEY_F10 and event.shift_pressed and not event.echo:
		if editor.has_method("reset_completion"): editor.reset_completion()
		dismissed = false
		_process(0)
		if visible:
			open_keyboard_actions()
			editor.accept_event()


func dismiss() -> void:
	dismissed = true
	hide()

func invalidate_selection() -> void:
	version = -1
	popup.hide()
	hide()


func note_typing() -> void:
	typed_at = Time.get_ticks_msec()
	typed_position = Vector2i(editor.get_caret_line(), editor.get_caret_column())

func _process(_delta: float) -> void:
	if not editor.is_visible_in_tree() or not editor.editable:
		popup.hide()
		form.hide()
		hide()
		return
	if popup.visible or form.visible:
		if editor.get_version() != version:
			popup.hide()
			form.hide()
		return
	if not editor.has_focus() or (completion_visible.is_valid() and completion_visible.call()):
		hide()
		return
	var selected := Ranges.selections(editor)
	var at := Vector2i(editor.get_caret_line(), editor.get_caret_column())
	if editor.has_ime_text() or (Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and (selected != selections or at != caret or editor.is_dragging_cursor())):
		hide()
		return
	if selected.is_empty() and at == typed_position and Time.get_ticks_msec() - typed_at < 310:
		hide()
		return
	if selected != selections or at != caret or version != editor.get_version():
		if version != editor.get_version():
			parsed_rows = Document.story_rows(editor.text)
			view_context.clear()
			reference_notes.clear()
		selections = selected
		caret = at
		selection = selected[0] if selected.size() == 1 and editor.get_caret_count() == 1 else EMPTY_RANGE
		version = editor.get_version()
		dismissed = false
		refresh_context()
	if task_button.visible and task_composer.is_valid(): task_button.text = task_composer.call(editor, [])
	if dismissed or visible_actions().is_empty():
		hide()
		return
	place()

func refresh_context() -> void:
	syntax = RangeContext.analyze(editor, parsed_rows, selection)
	context = {}
	if editor.get_caret_count() > 1:
		syntax = {"kind": "range", "range": selections[0], "fields": []} if not selections.is_empty() else {}
	elif not syntax.is_empty():
		context = selection_context()
		if context.is_empty(): context = speaker_context()
	text_tools.visible = context.get("kind") == "text"
	effects_button.visible = context.get("effects", false)
	source_reference = {}
	media_path = ""
	field_action = Callable()
	diagnostic_action = Callable()
	field_options.clear()
	context_actions.clear()
	speaker_options.clear()
	for button: Button in [edit_button, context_button, diagnostic_button, reference_button, preview_button, task_button]:
		button.hide()
	speaker_tools.hide()
	if syntax.is_empty(): return
	var primary: Dictionary = syntax.get("primary", {})
	var formatting := text_tools.visible
	if not formatting and syntax.kind not in ["range", "blank", "comment"]:
		if not primary.is_empty(): find_reference(primary)
		if context.get("kind") == "speaker": configure_speaker_actions(primary.type)
		configure_field_action(primary)
		if selection == EMPTY_RANGE:
			configure_context_actions(primary)
			configure_diagnostic_action()
	active_range = selection if selection != EMPTY_RANGE else Vector4i(caret.x, caret.y, caret.x, caret.y)
	reference_button.text = "Go to Definition" if str(source_reference.get("path", "")).get_extension() == "rds" else "Open Resource"
	reference_button.visible = not source_reference.is_empty() and open_reference.is_valid() and source_reference.path != media_path
	preview_button.text = "Listen" if media_path.get_extension().to_lower() in Previews.Service.AUDIO else "Preview"
	preview_button.visible = not media_path.is_empty()
	task_button.visible = task_composer.is_valid() and (syntax.kind != "blank" or not selections.is_empty())
	if task_button.visible: task_button.text = task_composer.call(editor, [])
	reset_size()

func visible_actions() -> Array[Button]:
	var buttons: Array[Button] = []
	for group in [text_tools, speaker_tools, row_tools]:
		if not group.visible: continue
		for button: Button in group.get_children():
			if button.visible: buttons.append(button)
	return buttons


func place() -> void:
	var first := editor.get_rect_at_line_column(active_range.x, active_range.y)
	var last_column := active_range.w
	if active_range != Vector4i(caret.x, caret.y, caret.x, caret.y) and last_column > 0:
		last_column = editor.get_previous_composite_character_column(active_range.z, last_column)
	var last := editor.get_rect_at_line_column(active_range.z, last_column)
	if first.position.x < 0 or first.position.y < 0:
		first = last
	if first.position.x < 0 or first.position.y < 0:
		hide()
		return
	var extent := get_combined_minimum_size()
	var anchor := float(first.position.x)
	if first.position.y == last.position.y and last.position.x >= 0:
		anchor = (first.position.x + last.end.x) * 0.5
	var gap := maxf(4, first.size.y * 0.18)
	var top := first.position.y - extent.y - gap
	if top < 0: top = first.end.y + gap
	var offset := Vector2(clampf(anchor - extent.x * 0.5, 0, maxf(0, editor.size.x - extent.x)),
		clampf(top, 0, maxf(0, editor.size.y - extent.y)))
	global_position = editor.get_global_transform() * offset
	show()


func selection_context() -> Dictionary:
	if selection == EMPTY_RANGE: return {}
	for field: Dictionary in syntax.get("fields", []):
		if field.type != "text": continue
		var target: Vector4i = field.range
		if Vector2i(selection.x, selection.y) < Vector2i(target.x, target.y) or Vector2i(selection.z, selection.w) > Vector2i(target.z, target.w): continue
		var before := Ranges.value(editor, Vector4i(target.x, target.y, selection.x, selection.y))
		var selected := Ranges.value(editor, selection)
		var after := Ranges.value(editor, Vector4i(selection.z, selection.w, target.z, target.w))
		if not can_format(field.raw, before.length(), before.length() + selected.length(), field.raw_string): return {}
		var index: RefCounted = get_index.call()
		return {"kind": "text", "selected": selected, "before": before, "after": after,
			"effects": index != null and index.config != null and index.config.text_decorators != null}
	return {}

func speaker_context() -> Dictionary:
	var primary: Dictionary = syntax.get("primary", {})
	if primary.get("type", "") not in ["character", "dialogue_attributes"]: return {}
	var speaker: Dictionary = primary
	if primary.type == "dialogue_attributes":
		for item: Dictionary in syntax.fields:
			if item.type == "character" and not item.raw.is_empty():
				speaker = item
				break
		if speaker == primary: return {}
	var alias: String = speaker.raw
	var index: RefCounted = get_index.call()
	if index == null or alias.is_empty(): return {}
	var attributes: Vector4i = speaker.range
	attributes.y = attributes.w
	var persistent: Array = []
	var temporary: Array = []
	for field: Dictionary in syntax.fields:
		if field.type != "dialogue_attributes" or field.raw.is_empty(): continue
		if field.label == "Appearance": persistent = Images.words(field.raw)
		else: temporary = Images.words(field.raw)
		attributes.z = field.range.z
		attributes.w = field.range.w
	return {"kind": "speaker", "alias": alias, "target": speaker.range, "view": placement(), "attributes": attributes,
		"persistent": persistent, "temporary": temporary}


static func can_format(text: String, start: int, end: int, raw := false) -> bool:
	if text.substr(start, end - start).strip_edges().is_empty(): return false
	# Wrapping across an existing tag could produce overlapping tag pairs.
	for tag in Decorators.tags.search_all(text):
		if start < tag.get_end() and end > tag.get_start(): return false
	var substitutions := RangeContext.interpolation_ranges(text, raw)
	for field in substitutions.fields:
		if (start > field.start and start < field.end) or (end > field.start and end < field.end): return false
	if not substitutions.error.is_empty(): return false
	for escape in escapes.search_all(text):
		if (start > escape.get_start() and start < escape.get_end()) or (end > escape.get_start() and end < escape.get_end()): return false
	return true


func toggle_tag(tag: String) -> void:
	var open := "{%s}" % tag
	var close := "{/%s}" % tag
	if context.before.ends_with(open) and context.after.begins_with(close):
		replace(Vector4i(selection.x, selection.y - open.length(), selection.z, selection.w + close.length()), context.selected)
	else:
		replace(selection, open + context.selected + close)


func open_menu(anchor: Button, kind: String) -> void:
	if not current(): return
	var index: RefCounted = get_index.call()
	reset_popup()
	match kind:
		"style":
			add_action("Color…", edit_selection_tag.bind("color", "Color", "text_color"))
			add_action("Size…", edit_selection_tag.bind("size", "Size", "text_size"))
			add_action("Opacity…", edit_selection_tag.bind("alpha", "Opacity", "text_alpha"))
			add_action("Letter spacing…", edit_selection_tag.bind("k", "Letter spacing", "text_spacing"))
			if syntax.title != "Menu choice":
				add_action("Link…", edit_selection_tag.bind("a", "Link target", "text_link"))
				if syntax.title in ["Dialogue", "Narration", "Extend dialogue", "Menu caption"]:
					add_action("Reading speed…", edit_selection_tag.bind("cps", "Characters per second", "text_speed"))
			if index != null:
				var fonts: Array = index.paths("font", "", true)
				if not fonts.is_empty(): popup.add_separator("Font")
				for font: String in fonts:
					var escaped: String = JSON.stringify(font)
					if not font.contains("}"): add_option(font, wrap_tag("font", "=" + escaped.substr(1, escaped.length() - 2).replace("'", "\\'")))
		"effect":
			if index == null or index.config == null or index.config.text_decorators == null: return
			var settings: Resource = index.config.text_decorators
			if not settings.presets.is_empty(): popup.add_separator("Presets")
			for preset: String in settings.presets:
				if preset.is_valid_identifier() and not settings.resolve(preset).has("error"):
					add_option(preset, wrap_tag("decorate", " " + preset))
			popup.add_separator("Effects")
			for effect: String in Decorators.DEFAULTS:
				if not Decorators.tag(effect, settings).has("error"):
					add_option(effect.capitalize(), wrap_tag(effect))
		"speaker", "appearance", "temporary":
			for option: Dictionary in speaker_options.get(kind, []):
				add_option(option.display, option.value, option.target, option.get("path", ""))
	if popup.item_count > 0: show_popup(anchor)

func reset_popup() -> void:
	popup.clear()
	menu_generation += 1

func show_popup(anchor: Button) -> void:
	hold_selection()
	popup.reset_size()
	var rect := anchor.get_global_rect()
	popup.popup_on_parent(Rect2i(Vector2i(rect.position.x, rect.end.y), Vector2i.ZERO))


func wrap_tag(tag: String, parameter := "") -> String:
	return "{%s%s}%s{/%s}" % [tag, parameter, context.selected, tag]


func add_option(label: String, replacement: String, target := EMPTY_RANGE, path := "") -> void:
	var item := popup.item_count
	popup.add_item(label, item)
	popup.set_item_metadata(item, {"replacement": replacement, "target": selection if target == EMPTY_RANGE else target})
	queue_thumbnail(path, item)

func queue_thumbnail(path: String, item: int) -> void:
	if not path.is_empty() and item < 48 and Engine.is_editor_hint():
		EditorInterface.get_resource_previewer().queue_resource_preview(path, self, &"thumbnail_ready", Vector2i(menu_generation, item))


func thumbnail_ready(_path: String, texture: Texture2D, small: Texture2D, request: Vector2i) -> void:
	if request.x == menu_generation and popup.visible and request.y < popup.item_count:
		popup.set_item_icon_max_width(request.y, roundi(26 * EditorInterface.get_editor_scale()))
		popup.set_item_icon(request.y, small if small != null else texture)


func apply_option(id: int) -> void:
	if id < 0 or id >= popup.item_count: return
	var option = popup.get_item_metadata(id)
	if option is Dictionary: replace(option.target, option.replacement)
	elif option is Callable:
		var target_caret := Vector2i(editor.get_caret_line(), editor.get_caret_column())
		var target_version := editor.get_version()
		var command: Callable = option
		var invoke := func():
			if current() and editor.get_version() == target_version and Vector2i(editor.get_caret_line(), editor.get_caret_column()) == target_caret:
				command.call()
		invoke.call_deferred()


func restore_selection_setting() -> void:
	if keep_selection and not popup.visible and not form.visible:
		editor.deselect_on_focus_loss_enabled = previous_deselect
		keep_selection = false


func current() -> bool:
	return editor.editable and editor.is_visible_in_tree() and editor.get_version() == version and (keep_selection or Ranges.selections(editor) == selections)

func replace(target: Vector4i, replacement: String) -> void:
	apply_edits([{"range": target, "expected": Ranges.value(editor, target), "text": replacement}])

func apply_edits(edits: Array) -> bool:
	if not current() or edits.is_empty(): return false
	var ordered := edits.duplicate()
	ordered.sort_custom(func(a, b): return Vector2i(a.range.x, a.range.y) > Vector2i(b.range.x, b.range.y))
	var previous := Vector2i(editor.get_line_count(), 0)
	for edit: Dictionary in ordered:
		var target: Vector4i = edit.range
		if Vector2i(target.z, target.w) > previous or Ranges.value(editor, target) != edit.expected: return false
		previous = Vector2i(target.x, target.y)
	editor.grab_focus()
	editor.begin_complex_operation()
	editor.deselect()
	for edit: Dictionary in ordered:
		var target: Vector4i = edit.range
		if target.x != target.z or target.y != target.w: editor.remove_text(target.x, target.y, target.z, target.w)
		if not edit.text.is_empty(): editor.insert_text(edit.text, target.x, target.y)
	editor.end_complex_operation()
	var last: Dictionary = ordered.back()
	var lines := str(last.text).split("\n")
	editor.set_caret_line(last.range.x + lines.size() - 1, false)
	editor.set_caret_column((last.range.y if lines.size() == 1 else 0) + lines[-1].length(), false)
	dismissed = true
	hide()
	return true


static func appearance_data(index: RefCounted, stage: Dictionary, alias: String) -> Dictionary:
	var binding := StoryContext.character_binding(index, alias)
	if binding.is_empty(): return {}
	var actors: Dictionary = stage.get(binding.layer, {})
	var active: String = actors.get(binding.tag, "")
	if actors.has(binding.tag) and active.is_empty(): return {}
	var prefix: String = binding.tag if active.is_empty() else active.get_slice(" ", 0)
	var images := StoryContext.image_family(index, prefix)
	var side_previews := {}
	if active.is_empty():
		var side := StoryContext.image_family(index, "side")
		for name: String in side:
			if name == "side " + prefix or name.begins_with("side " + prefix + " "):
				var variant := name.trim_prefix("side ")
				if not images.has(variant): images[variant] = side[name]
				side_previews[variant] = name
	return {"prefix": prefix, "images": images, "active": active, "side_previews": side_previews}


static func fits_appearance(data: Dictionary, persistent: Array, temporary: Array) -> bool:
	if data.is_empty(): return false
	var image: String = data.active
	for attributes in [persistent, temporary]:
		if attributes.is_empty(): continue
		var requested: String = data.prefix + " " + " ".join(attributes)
		if image.is_empty():
			if not Images.possible(data.images, requested): return false
		else:
			var match_result := Images.select(data.images, requested, image)
			if match_result.image.is_empty() or not match_result.error.is_empty(): return false
			image = match_result.image
	return true


func configure_speaker_actions(kind: String) -> void:
	var index: RefCounted = get_index.call()
	var stage := StoryContext.stage_at(context.view)
	var primary: Dictionary = syntax.primary
	for key in speaker_buttons:
		speaker_buttons[key].hide()
	if kind == "character":
		var catalog: Resource = index.config.characters if index.config != null else null
		var options := []
		for alias: String in index.names("character"):
			if alias == context.alias or not alias.is_valid_identifier() or str(index.symbols.character[alias].path).is_empty(): continue
			if not context.persistent.is_empty() or not context.temporary.is_empty():
				if not fits_appearance(appearance_data(index, stage, alias), context.persistent, context.temporary): continue
			var character: Resource = catalog.by_alias(alias) if catalog != null else null
			var caption := "%s (%s)" % [character.display_name, alias] if character != null and not character.display_name.is_empty() else alias
			options.append({"display": caption, "value": alias, "target": context.target})
		speaker_options["speaker"] = options
	var data := appearance_data(index, stage, context.alias)
	if not data.is_empty():
		if kind == "character" or primary.label == "Appearance":
			speaker_options["appearance"] = appearance_options(index, data, false)
		if kind == "character" or primary.label == "This Line":
			speaker_options["temporary"] = appearance_options(index, data, true)
	for key in speaker_options:
		speaker_buttons[key].visible = not speaker_options[key].is_empty()
	speaker_tools.visible = speaker_buttons.values().any(func(button): return button.visible)

func appearance_options(index: RefCounted, data: Dictionary, temporary: bool) -> Array:
	var options := []
	var variants := {}
	for name: String in data.images:
		var attributes := name.trim_prefix(data.prefix).strip_edges()
		if not attributes.is_empty(): variants[attributes] = data.side_previews.get(name, name)
		for attribute: String in data.images[name].get("appearance", {}).get("attributes", []):
			if not variants.has(attribute): variants[attribute] = name
	var names := variants.keys()
	names.sort_custom(func(a: String, b: String): return a.naturalnocasecmp_to(b) < 0)
	for name: String in names:
		var attributes := Images.words(name)
		if not attributes.all(func(value): return str(value).is_valid_identifier()): continue
		var persistent: Array = context.persistent if temporary else attributes
		var transient: Array = attributes if temporary else context.temporary
		if not fits_appearance(data, persistent, transient): continue
		if persistent == context.persistent and transient == context.temporary: continue
		var spelling := (" " + " ".join(persistent)) if not persistent.is_empty() else ""
		if not transient.is_empty(): spelling += " @ " + " ".join(transient)
		options.append({"display": name, "value": spelling, "target": context.attributes,
			"path": Previews.media_path(index, variants[name], false)})
	if not (context.temporary if temporary else context.persistent).is_empty():
		var spelling := (" " + " ".join(context.persistent)) if temporary and not context.persistent.is_empty() else ""
		if not temporary and not context.temporary.is_empty(): spelling += " @ " + " ".join(context.temporary)
		options.append({"display": "Remove temporary appearance" if temporary else "Remove appearance attributes",
			"value": spelling, "target": context.attributes})
	return options

func placement() -> Dictionary:
	if view_context.is_empty() or view_context.caret != editor.get_caret_line() + 1:
		view_context = Placement.context(editor)
	return view_context

func hold_selection() -> void:
	if not keep_selection:
		previous_deselect = editor.deselect_on_focus_loss_enabled
		editor.deselect_on_focus_loss_enabled = false
		keep_selection = true

func form_visibility() -> void:
	if not form.visible:
		restore_selection_setting()
		if is_instance_valid(editor) and editor.is_visible_in_tree(): editor.grab_focus()

func add_action(label: String, action: Callable, path := "") -> void:
	var item := popup.item_count
	popup.add_item(label, item)
	popup.set_item_metadata(item, action)
	queue_thumbnail(path, item)

func configure_field_action(field: Dictionary) -> void:
	if field.get("type", "") == "multiple_dialogue":
		field_action = open_fields.bind("Resize Dialogue Group", [field])
		edit_button.text = "Resize Dialogue Group…"
		edit_button.tooltip_text = "Update the linked dialogue statements together"
	elif field.get("type", "") == "text" and selection == EMPTY_RANGE:
		for item: Dictionary in syntax.fields:
			if item.type != "decorator" or item.get("alias", false): continue
			var presets := available_choices(item)
			if not presets.is_empty():
				field_action = open_field_choices.bind(edit_button, item, presets)
				edit_button.text = "Line Effect…"
				edit_button.tooltip_text = "Apply an effect to the whole line"
			break
	elif field.get("type", "") == "text_tag":
		if field.has("mate") or not field.raw.begins_with("{/"):
			field_action = apply_field_choice.bind(field, "")
			edit_button.text = "Remove Tag"
			edit_button.tooltip_text = "Remove the markup while keeping its text"
	elif field.get("type", "") == "label_name" and field.label == "Name":
		var note := label_references([{"expected": field.raw, "text": field.raw}])
		if not note.is_empty():
			field_action = open_fields.bind("Rename Label", [field], note)
			edit_button.text = "Rename Label…"
			edit_button.tooltip_text = "Preview references to the current label"
	elif context.get("kind") != "speaker" and field.get("type", "") in LOOKUP_FIELDS:
		field_options = available_choices(field)
		if not field_options.is_empty():
			field_action = open_field_choices.bind(edit_button, field, field_options)
			edit_button.text = field.label + "…"
			edit_button.tooltip_text = "Choose " + field.label.to_lower()
	elif field.is_empty() and syntax.get("command") == "scene":
		var raw := Ranges.value(editor, syntax.range)
		if syntax.range.x == syntax.range.z and not raw.ends_with(":"):
			var clear := "scene"
			for item: Dictionary in syntax.fields:
				if item.get("alias", false) or item.raw.is_empty(): continue
				if item.label == "Layer": clear += " onlayer " + item.raw
				if item.label == "Transition": clear += " with " + item.raw
			if raw != clear and syntax.fields.any(func(item): return item.label in ["Background", "Image expression", "Card text"] and not item.raw.is_empty()):
				field_action = replace.bind(syntax.range, clear)
				edit_button.text = "Clear Layer"
				edit_button.tooltip_text = "Keep the selected layer and transition"
	edit_button.visible = field_action.is_valid()

func available_choices(field: Dictionary) -> Array:
	var values := {}
	var options := []
	for option: Dictionary in choices(field):
		if option.value == field.raw or values.has(option.value): continue
		values[option.value] = true
		options.append(option)
	return options

func open_field() -> void:
	if current() and field_action.is_valid(): field_action.call()

func open_field_choices(anchor: Button, field: Dictionary, alternatives: Array) -> void:
	if not current() or alternatives.is_empty(): return
	reset_popup()
	for option: Dictionary in alternatives:
		add_action(option.display, apply_field_choice.bind(field, option.value), option.get("path", ""))
	show_popup(anchor)

func apply_field_choice(field: Dictionary, value: String) -> void:
	if not current(): return
	var result := make_edits([field], [value])
	if result.has("error"):
		show_diagnostic(result.error)
		return
	apply_edits(result.edits)

func open_fields(title_: String, fields: Array, note := "") -> void:
	if not current(): return
	hold_selection()
	form.open(title_, fields, note)

func configure_context_actions(primary: Dictionary) -> void:
	var caption := ""
	if primary.get("type") == "text":
		var here := Vector4i(caret.x, caret.y, caret.x, caret.y)
		var offset := Ranges.value(editor, Vector4i(primary.range.x, primary.range.y, here.x, here.y)).length()
		if not safe_text_point(primary.raw, offset, primary.raw_string): return
		caption = "Insert into Text…"
		var insertion := {"label": "Variable", "type": "variable", "range": here, "raw": "", "before": "[", "after": "]"}
		var alternatives := available_choices(insertion)
		if not alternatives.is_empty():
			context_actions.append({"label": "Insert Variable…", "action": open_field_choices.bind(context_button, insertion, alternatives)})
		if syntax.title in ["Dialogue", "Narration", "Extend dialogue", "Menu caption"]:
			for item in [["Wait for click", "{w}"], ["Paragraph pause", "{p}"], ["Auto-advance", "{nw}"], ["Reveal preceding text immediately", "{fast}"]]:
				context_actions.append({"label": item[0], "action": replace.bind(here, item[1])})

	elif syntax.get("command", "") in ["if", "elif", "else"] and primary.is_empty():
		caption = "Go to Branch…"
		context_actions = branch_actions()
	elif primary.is_empty():
		caption = "Add Clause…"
		for field: Dictionary in syntax.get("fields", []):
			if not field.raw.is_empty() or not field.type in ADDABLE_FIELDS: continue
			if field.type == "multiple_dialogue":
				context_actions.append({"label": "Group consecutive dialogue…", "action": open_fields.bind("Group Dialogue", [field])})
			else:
				var options := available_choices(field)
				if not options.is_empty():
					context_actions.append({"label": field.label + "…", "action": open_field_choices.bind(context_button, field, options)})
	if context_actions.is_empty(): return
	context_button.text = caption if context_actions.size() > 1 else context_actions[0].label
	context_button.tooltip_text = context_button.text
	context_button.show()

func open_context_actions() -> void:
	if not current() or context_actions.is_empty(): return
	if context_actions.size() == 1:
		context_actions[0].action.call()
		return
	reset_popup()
	for item: Dictionary in context_actions: add_action(item.label, item.action)
	show_popup(context_button)

func open_keyboard_actions() -> void:
	if not current(): return
	var buttons := visible_actions()
	if buttons.is_empty(): return
	reset_popup()
	for button in buttons:
		var name := button.tooltip_text if button.text.length() == 1 else button.text
		add_action(name, button.pressed.emit)
	show_popup(buttons[0])

func edit_selection_tag(tag: String, label: String, kind: String) -> void:
	var where := Vector4i(selection.x, selection.y, selection.x, selection.y)
	open_fields(label, [{"label": label, "type": kind, "range": where, "raw": "",
		"before": "{" + tag + "=", "after": "}", "close_tag": "{/" + tag + "}", "close_at": Vector4i(selection.z, selection.w, selection.z, selection.w)}])

func safe_text_point(value: String, at: int, raw: bool) -> bool:
	for tag in Decorators.tags.search_all(value):
		if at > tag.get_start() and at < tag.get_end(): return false
	for escape in escapes.search_all(value):
		if at > escape.get_start() and at < escape.get_end(): return false
	var substitutions := RangeContext.interpolation_ranges(value, raw)
	for item in substitutions.fields:
		if at > item.start and at < item.end: return false
	return substitutions.error.is_empty()

func compose_task() -> void:
	if not current() or not task_composer.is_valid(): return
	var targets: Array = selections
	if targets.is_empty():
		var field: Dictionary = syntax.get("primary", {})
		targets = [field.get("range", syntax.range)]
	var links := []
	for target: Vector4i in targets:
		var link := Ranges.capture(editor.source_path, editor.text, target)
		if not link.is_empty(): links.append(link)
	if not links.is_empty(): task_composer.call(editor, links)

func make_edits(fields: Array, values: Array) -> Dictionary:
	var edits := []
	var warning := ""
	for i in fields.size():
		var field: Dictionary = fields[i]
		var text: String = values[i]
		if text == field.raw: continue
		var range_: Vector4i = field.range
		if field.has("quote"):
			var lexer := Compiler.Expr.new()
			var quote: String = field.quote
			var quoted := ("r" if field.raw_string else "") + quote + text + quote
			var tokens := lexer.lex(quoted)
			if not lexer.error.is_empty() or tokens.size() != 1 or tokens[0].end != quoted.length():
				return {"error": "Keep the string's quotes and escapes valid."}
		if not text.is_empty():
			var problem := field_problem(field, text)
			if not problem.is_empty(): return {"error": problem}
		if field.type == "text_tag" and field.has("mate"):
			var mate: Vector4i = field.mate
			var previous := Ranges.value(editor, mate)
			var original := Decorators.tag_header.search(field.raw.substr(1, field.raw.length() - 2))
			var revised := Decorators.tag_header.search(text.substr(1, text.length() - 2)) if not text.is_empty() else null
			if text.is_empty():
				edits.append({"range": mate, "expected": previous, "text": ""})
			elif revised == null or original == null or revised.get_string(1) != original.get_string(1):
				return {"error": "Edit the tag's parameters or clear the field to remove both tags."}
		if field.type == "multiple_dialogue":
			var group := multiple_edits(field, text)
			if group.has("error"): return group
			edits.append_array(group.edits)
			continue
		if not text.is_empty():
			text = field.get("before", "") + text + field.get("after", "")
			if field.has("close_tag"):
				edits.append({"range": field.close_at, "expected": "", "text": field.close_tag})
		elif field.has("remove"):
			range_ = field.remove
		elif field.type not in ["literal", "text", "text_tag", "interpolation", "nointeract", "loop", "return", "default_token", "auto_token", "multiple_token"] and not field.raw.is_empty():
			return {"error": "%s needs a value." % field.label}
		edits.append({"range": range_, "expected": Ranges.value(editor, range_), "text": text,
			"priority": 1 if field.get("before", "").begins_with(" with ") else 0})
	if not edits.is_empty() and syntax.get("command", "") in ["label", "menu"]:
		warning = label_references(edits)
	if not edits.is_empty() and syntax.get("command", "") == "checkpoint":
		for edit: Dictionary in edits:
			if edit.expected.is_empty() or edit.text.is_empty() or not edit.text.is_valid_identifier(): continue
			for row: Dictionary in parsed_rows:
				if row.line != edit.range.x + 1 and row.text.begins_with("checkpoint " + edit.text + " "):
					return {"error": "This checkpoint ID is already used in this file."}
	return {"edits": merge_insertions(edits), "warning": warning}

func merge_insertions(edits: Array) -> Array:
	var result_: Array = []
	for edit: Dictionary in edits:
		if edit.range.x == edit.range.z and edit.range.y == edit.range.w:
			var prior := result_.find_custom(func(other): return other.range == edit.range)
			if prior >= 0:
				if edit.get("priority", 0) < result_[prior].get("priority", 0):
					result_[prior].text = edit.text + result_[prior].text
				else:
					result_[prior].text += edit.text
				result_[prior]["priority"] = maxi(edit.get("priority", 0), result_[prior].get("priority", 0))
				continue
		result_.append(edit)
	return result_

func label_references(edits: Array) -> String:
	var target := ""
	for edit: Dictionary in edits:
		if not edit.expected.is_empty() and edit.expected.replace(".", "_").is_valid_identifier() and edit.text.replace(".", "_").is_valid_identifier():
			target = edit.expected
			break
	if target.is_empty(): return ""
	var cache_key := "%s:%d" % [target, syntax.range.x]
	if reference_notes.has(cache_key): return reference_notes[cache_key]
	var index: RefCounted = get_index.call()
	var path: String = editor.source_path
	var qualified := target
	if target.begins_with("."): qualified = Placement.global_label(parsed_rows, syntax.range.x + 1).get_slice(".", 0) + target
	var references := PackedStringArray()
	var count := 0
	var files: Dictionary = index.files.duplicate() if index != null else {}
	files[path] = editor.text
	for file in files:
		var entry = files[file]
		var source: String = entry if entry is String else entry.get("text", "")
		for row: Dictionary in Document.rows(source):
			var reference := Document.label_reference(row.text)
			if reference == null or reference.get_string(1) == "label": continue
			var name := reference.get_string(2)
			if name == qualified or (file == path and name == target):
				count += 1
				if references.size() < 8: references.append("%s:%d" % [file.get_file(), row.line])
	if count > references.size(): references.append("and %d more" % (count - references.size()))
	reference_notes[cache_key] = "References to review: " + ", ".join(references) if not references.is_empty() else ""
	return reference_notes[cache_key]

func field_problem(field: Dictionary, text: String) -> String:
	match field.type:
		"text_color":
			return "" if Color.html_is_valid(text) else "Enter a hexadecimal color."
		"text_alpha":
			return "" if text.is_valid_float() and float(text) >= 0 and float(text) <= 1 else "Enter a number from 0 to 1."
		"text_size", "text_speed", "text_spacing":
			return "" if text.is_valid_int() else "Enter an integer."
		"text_link":
			return "" if not text.contains("}") and not text.contains("\n") and not text.contains('"') and not text.contains("'") else "Enter a link without quotes, braces or line breaks."
		"number": return "" if text.is_valid_float() and is_finite(float(text)) and float(text) >= 0 else "Enter a nonnegative duration."
		"integer":
			if text.is_valid_int() and (field.label != "Version" or int(text) > 0): return ""
			return "Enter a valid integer."
		"identifier", "name":
			return "" if text.is_valid_identifier() else "Enter a valid identifier."
		"label_name", "label":
			var header := Document.label_header.search("label " + text + ":")
			return "" if header != null and header.get_string(1) == text else "Enter a valid label name."
		"path_name", "image_name", "dialogue_attributes", "image_attributes", "style_name":
			var type: String = "name" if field.type == "style_name" else field.type
			return Builder.Catalog.field_error(Builder.Catalog.field("", field.label, type), text)
		"state_target":
			var parser := Compiler.Expr.new()
			var node := parser.parse(text)
			return "" if parser.error.is_empty() and API.target_valid(node) else "Enter a writable state path."
		"parameter_separator":
			return "" if text in ["/", "*"] else "Use / or * as a label parameter separator."
		"argument", "label_args", "label_parameters", "parameters", "screen_args", "service_args":
			return argument_problem(field.get("sequence", field.type), text)
		"assignment":
			return "" if text == "=" or Compiler.AUGMENT_OPERATORS.has(text) else "Choose a supported assignment operator."
		"window":
			return "" if text in ["show", "hide", "auto"] else "Choose show, hide or auto."
		"nvl":
			return "" if text in ["show", "hide", "clear"] else "Choose show, hide or clear."
		"loop":
			return "" if text in ["loop", "noloop"] else "Choose loop or noloop."
		"ending_action":
			return "" if text in ["lock", "unlock"] else "Choose lock or unlock."
		"nointeract", "auto_token", "default_token", "multiple_token":
			var flag: String = field.type.trim_suffix("_token")
			return "" if text == flag else "Use " + flag + " or clear the field."
		"multiple_dialogue":
			return "" if text.is_valid_int() and int(text) > 0 and int(text) <= 10000 else "Enter a group size from 1 to 10000."
		"expression", "variable":
			var parser := Compiler.Expr.new()
			parser.parse(text)
			if field.label == "Operator": return "" if text in ["+", "-", "*", "/", "//", "%", "**", "<", ">", "<=", ">=", "==", "!=", "and", "or", "in", "not", "is", "~"] else "Choose a supported operator."
			if not parser.error.is_empty(): return parser.error
		"text_tag":
			if not text.begins_with("{") or not text.ends_with("}"): return "Keep the tag within braces."
		"interpolation":
			var substitution := RangeContext.interpolation_ranges(text, field.get("raw_string", false))
			if substitution.fields.size() != 1 or not substitution.error.is_empty(): return "Enter one bracketed interpolation."
		"character":
			var lexer := Compiler.Expr.new()
			var items := lexer.lex(text)
			if not lexer.error.is_empty() or items.size() != 1 or (items[0].kind != "name" and not items[0].get("value") is String):
				return "Enter a character alias or a quoted name."
	return ""

func argument_problem(kind: String, text: String) -> String:
	if kind == "label_args" or kind == "label_parameters" or kind == "parameters":
		var compiler := Compiler.new()
		compiler.compile({"context.rds": "label start:\n    return"}, [], {}, "rendot-v1")
		match kind:
			"label_args": compiler.label_arguments("(" + text + ")")
			"label_parameters": compiler.label_parameters(text)
			"parameters": compiler.parameters(text)
		for issue: Dictionary in compiler.issues:
			if issue.severity == "error": return issue.message
		return ""
	return Builder.Catalog.field_error(Builder.Catalog.field("", "arguments", "service_args"), text)

func multiple_marker(row: Dictionary) -> Dictionary:
	var context_: Dictionary = RangeContext.analyze(editor, parsed_rows, Vector4i(row.line - 1, 0, row.line - 1, 0))
	if context_.get("title", "") not in ["Dialogue", "Narration"]: return {}
	for item: Dictionary in context_.fields:
		if item.type == "multiple_dialogue": return item
	return {}

func multiple_edits(field: Dictionary, value: String) -> Dictionary:
	var count := int(value)
	var old := int(field.raw)
	var selected: int = syntax.row
	var start := selected
	var indent: int = parsed_rows[selected].indent
	if old > 0:
		var run: Array[int] = [selected]
		for i in range(selected - 1, -1, -1):
			if parsed_rows[i].indent != indent: break
			if parsed_rows[i].text.begins_with("voice "): continue
			var marker := multiple_marker(parsed_rows[i])
			if int(marker.get("raw", "")) != old: break
			run.append(i)
		start = run[(run.size() - 1) % old]
	var edits := []
	var members := 0
	var expected := maxi(old, count)
	for i in range(start, parsed_rows.size()):
		if members >= expected: break
		var row: Dictionary = parsed_rows[i]
		if row.indent != indent: break
		if row.text.begins_with("voice "): continue
		var marker := multiple_marker(row)
		if marker.is_empty(): break
		if members < old and int(marker.raw) != old or members >= old and not marker.raw.is_empty(): break
		var where: Vector4i = marker.range
		var replacement := value if members < count else ""
		if marker.raw.is_empty() and not replacement.is_empty():
			replacement = " (multiple=" + value + ")"
		elif not marker.raw.is_empty() and replacement.is_empty():
			where = marker.remove
			if where.y > 0 and editor.get_line(where.x)[where.y - 1] == " ": where.y -= 1
		if Ranges.value(editor, where) != replacement:
			edits.append({"range": where, "expected": Ranges.value(editor, where), "text": replacement})
		members += 1
	if members != expected: return {"error": "The first %d consecutive interactive lines must be available to update this group." % expected}
	return {"edits": edits}

func branch_actions() -> Array:
	var actions := []
	var row_id: int = syntax.get("row", -1)
	if row_id < 0 or syntax.get("command", "") not in ["if", "elif", "else"]: return actions
	var rows := parsed_rows
	var head := row_id
	while head >= 0 and Placement.word(rows[head]) in ["elif", "else"]:
		var indent: int = rows[head].indent
		head -= 1
		while head >= 0 and rows[head].indent > indent: head -= 1
	if head < 0 or Placement.word(rows[head]) != "if": return actions
	var next := head
	while next < rows.size() and rows[next].indent == rows[head].indent and Placement.word(rows[next]) in ["if", "elif", "else"]:
		if next != row_id:
			actions.append({"label": "Go to " + rows[next].text.get_slice("\n", 0).trim_suffix(":"), "action": goto_row.bind(rows[next].line - 1)})
		next = Placement.after_block(rows, next)
		if next < rows.size() and Placement.word(rows[next]) == "if": break

	return actions

func goto_row(line: int) -> void:
	editor.deselect()
	editor.unfold_line(line)
	editor.set_caret_line(line)
	editor.center_viewport_to_caret()
	editor.grab_focus()

func configure_diagnostic_action() -> void:
	diagnostic_button.text = "Diagnostics…"
	diagnostic_button.tooltip_text = "Show the diagnostic for this line"
	if editor.has_method("show_story_diagnostic"):
		for gutter in editor.get_gutter_count():
			if editor.get_gutter_name(gutter) == "rendot_build_diagnostics" and editor.get_line_gutter_metadata(caret.x, gutter) is Array:
				diagnostic_action = editor.show_story_diagnostic.bind(caret.x, gutter)
				break
	if not diagnostic_action.is_valid() and syntax.kind == "adaptation":
		diagnostic_button.text = "Compatibility…"
		diagnostic_button.tooltip_text = "Open guidance on adapting this source"
		diagnostic_action = open_compatibility
	if not diagnostic_action.is_valid() and not str(syntax.get("error", "")).is_empty():
		diagnostic_action = show_diagnostic.bind(syntax.error)
	diagnostic_button.visible = diagnostic_action.is_valid()

func open_compatibility() -> void:
	var manual := "res://docs/manual/manual.html"
	if FileAccess.file_exists(manual):
		var path := ProjectSettings.globalize_path(manual)
		OS.shell_open("file://" + path.uri_encode().replace("%2F", "/") + "#compatibility")
	else:
		show_diagnostic("See Ren'Py compatibility in the RenDot manual. Native RDS uses initialize, set, invoke and registered scenes.")

func show_diagnostic(message: String) -> void:
	if Engine.is_editor_hint(): EditorInterface.get_editor_toaster().push_toast(message, EditorToaster.SEVERITY_WARNING)

func preview_changes(edits: Array) -> String:
	if edits.is_empty(): return Ranges.value(editor, syntax.range)
	var source := editor.text
	var left := Ranges.offset(source, syntax.range.x, syntax.range.y)
	var right := Ranges.offset(source, syntax.range.z, syntax.range.w)
	var offsets := []
	for edit: Dictionary in edits:
		var a := Ranges.offset(source, edit.range.x, edit.range.y)
		var b := Ranges.offset(source, edit.range.z, edit.range.w)
		left = mini(left, a)
		right = maxi(right, b)
		offsets.append({"a": a, "b": b, "text": edit.text})
	var output := source.substr(left, right - left)
	offsets.sort_custom(func(a, b): return a.a > b.a)
	for edit: Dictionary in offsets:
		output = output.left(edit.a - left) + edit.text + output.substr(edit.b - left)
	return output

func choices(field: Dictionary) -> Array:
	var index: RefCounted = get_index.call()
	if index == null: return []
	var builder := option_source
	if builder.index != index: builder.image_revision = -1
	builder.index = index
	builder.context = placement()
	builder.stage = StoryContext.stage_at(builder.context)
	builder.item = {"title": syntax.get("title", "")}
	var values := {"active": true}
	for item: Dictionary in syntax.get("fields", []):
		match item.label:
			"Character": values["speaker"] = item.raw
			"Layer": values["layer"] = item.raw
			"Channel": values["channel"] = item.raw
			"Mode": values["action"] = item.raw
			"Screen": values["screen"] = item.raw
			"Target": values["target"] = item.raw
			"Service": values["service"] = item.raw
			"Image or tag", "Background": values["image"] = item.raw
	var options: Array = []
	var kind: String = field.type
	match kind:
		"label", "quoted_label":
			var scope := Placement.global_label(parsed_rows, caret.x + 1).get_slice(".", 0)
			for name: String in index.label_locations:
				var value := name.trim_prefix(scope) if name.begins_with(scope + ".") else name
				options.append(builder.option(value))
			if kind == "quoted_label": options = quote_choices(options)
		"variable":
			options = builder.choices("variable", "", values)
			var signatures := PackedStringArray()
			for row: int in builder.context.parents:
				var header: Dictionary = builder.context.rows[row].get("declaration", Document.declaration_header(builder.context.rows[row].text))
				if header.has("parameters"): signatures.append_array(StoryContext.parameter_names(header.parameters, header.kind == "label"))
			options.append_array(builder.options(signatures))
		"displayable": options = builder.choices("image_file", "", values)
		"image_arg": options = quote_choices(builder.choices("image", "", values).filter(func(option): return not option.value.begins_with("expression ")))
		"layer_arg", "quoted_layer": options = quote_choices(builder.choices("layer", "", values))
		"quoted_tag": options = quote_choices(builder.choices("tag", "", values))
		"quoted_channel": options = quote_choices(builder.choices("channel", "", values))
		"quoted_ending": options = quote_choices(builder.choices("ending", "", values))
		"atl_curve": options = builder.options(Compiler.ATL_WARPERS)
		"text_color": options = builder.options(COLORS.values())
		"text_size": options = builder.options(["-4", "+4", "+8", "24", "30"])
		"text_alpha": options = builder.options(["0.25", "0.5", "0.75", "1"])
		"text_spacing": options = builder.options(["-1", "0", "1", "2"])
		"text_speed": options = builder.options(["10", "20", "40"])
		"text_link":
			for label in index.label_locations:
				for protocol in ["jump:", "call:", "call_in_new_context:"]:
					options.append(builder.option(protocol + label))
			if index.config != null:
				for screen in index.config.screen_names(): options.append(builder.option("show:" + screen))
		"atl_event": options = builder.options(["show", "hide", "replace", "replaced"])
		"atl_resource": options = builder.choices("image_file", "", values) + builder.choices("transform", "", values)
		"font": options = builder.options(index.paths("font", "", true), true)
		"achievement_id":
			if index.config != null and index.config.achievements != null:
				options = builder.options(index.config.achievements.entries.filter(func(entry): return entry != null).map(func(entry): return entry.id), true)
		"color": options = builder.options(COLORS.values(), true)
		"interpolation": options = builder.options(index.names("variable").map(func(name): return "[" + name + "]"))
		"voice_mode": options = [builder.option("sustain")] + builder.choices("voice", "", values)
		"filter_effect", "filter_scope", "filter_block":
			var config: Resource = index.config
			if kind == "filter_effect":
				options = builder.options(preload("res://addons/rendot/presentation/visual_filters/catalog.gd").FILTERS.keys(), true)
			elif kind == "filter_scope":
				options = builder.options(preload("res://addons/rendot/presentation/visual_filters/catalog.gd").SCOPES.keys(), true)
			elif config != null:
				var filters := preload("res://addons/rendot/presentation/visual_filters/catalog.gd")
				options = builder.options(Array(filters.block_ids(config.visual_filter_blocks)), true)
		_:
			options = builder.choices(kind, "temporary" if field.label == "This Line" else "", values)
	return options

static func quote_choices(items: Array) -> Array:
	for item in items:
		item.value = JSON.stringify(item.value)
	return items

func find_reference(field: Dictionary) -> void:
	if field.type not in ["label", "quoted_label", "screen", "quoted_screen", "image", "background", "image_arg", "atl_resource",
			"displayable", "image_file", "layered_asset", "audio", "voice", "video", "character", "variable", "transform", "transition", "service", "font"]: return
	var index: RefCounted = get_index.call()
	if index == null: return
	var literal := Compiler.Expr.new().parse(field.raw)
	var name: String = literal.value if literal.get("value") is String else field.raw
	match field.type:
		"label", "quoted_label": source_reference = index.label_location(name, editor.source_path, caret.x + 1)
		"screen", "quoted_screen":
			var screen: PackedScene = index.config.screen_scene(name) if index.config != null else null
			if screen != null and not screen.resource_path.is_empty(): source_reference = {"path": screen.resource_path}
		"character", "variable", "transform", "service", "transition", "font":
			source_reference = index.symbols.get(field.type, {}).get(name, {})
		"video":
			var resolved := Previews.Catalog.resolve(index.assets, name)
			if FileAccess.file_exists(resolved) and ResourceLoader.exists(resolved, "VideoStream"): media_path = resolved
		_:
			if field.type in ["image", "image_file", "background", "image_arg", "atl_resource", "displayable", "layered_asset"]:
				source_reference = index.symbols.image.get(name, {})
				if str(source_reference.get("path", "")).is_empty() and index.config != null:
					var scene: PackedScene = index.config.stage_scenes.get(name)
					if scene != null: source_reference = {"path": scene.resource_path}
			media_path = Previews.media_path(index, name, field.type in ["audio", "voice"])
	if str(source_reference.get("path", "")).is_empty():
		source_reference = {"path": media_path} if not media_path.is_empty() else {}

func go_to_reference() -> void:
	if current() and not source_reference.is_empty(): open_reference.call(source_reference.path, source_reference.get("line", 1))

func preview_media() -> void:
	if current() and not media_path.is_empty() and is_instance_valid(editor.asset_previews):
		editor.asset_previews.open_preview(PackedStringArray([media_path]))
