@tool
extends EditorDock

const Catalog = preload("res://addons/rendot/editor/story_builder_catalog.gd")
const Placement = preload("res://addons/rendot/editor/story_builder_placement.gd")
const InstanceContext = preload("res://addons/rendot/editor/story_builder_context.gd")
const Images = preload("res://addons/rendot/runtime/image_attributes.gd")
const StageState = preload("res://addons/rendot/runtime/stage_state.gd")
const StageCalls = preload("res://addons/rendot/runtime/stage_calls.gd")
const Previews = preload("res://addons/rendot/editor/source_asset_previews.gd")
const Vocabulary = preload("res://addons/rendot/editor/source_completion.gd")
const NativeAPI = preload("res://addons/rendot/language/native_api.gd")
const Endings = preload("res://addons/rendot/extensions/endings/ending_progress.gd")
const Achievements = preload("res://addons/rendot/extensions/achievements/achievements.gd")
const Decorators = preload("res://addons/rendot/extensions/text_decorators/syntax.gd")

const Geometry = preload("res://addons/rendot/runtime/transition_geometry.gd")
const GEOMETRY_TRANSITIONS := ['CropMove(0.5, "slideright")', 'PushMove(0.5, "pushright")']
const SCREEN_TRANSITIONS := ["None", "dissolve", "fade", "Dissolve(0.5)", "Fade(0.25, 0.0, 0.25)"] + Geometry.CROP + Geometry.PUSH + GEOMETRY_TRANSITIONS
const BLENDS := ["Swing()", "Dissolve(0.5)", 'ImageDissolve("mask.png", 0.5, ramplen=8)', 'AlphaDissolve("mask.png", delay=0.5)', "Pixellate(1.0, 5)"] + GEOMETRY_TRANSITIONS
const CONSTRUCTOR_TRANSITIONS := BLENDS + ["Fade(0.25, 0.0, 0.25)"]
const STAGE_TRANSITIONS := CONSTRUCTOR_TRANSITIONS + ["MoveTransition(0.5)", 'MultipleTransition([False, dissolve, Solid("#000"), dissolve, True])', "ComposeTransition(dissolve, before=moveoutleft, after=moveinright)"]
const TARGETED_TRANSITIONS := ["swing", "dissolve", "blinds", "squares", "pixellate"] + Geometry.CROP + Geometry.PUSH + BLENDS
const PAIRED_TAGS := ["b", "i", "u", "s", "color=#ffffff", "size=24", "font=font.ttf", "alpha=0.5", "cps=20", "k=2", "alt", "noalt", "a=jump:label", "a=call:label", "a=show:screen", "a=showmenu:save", "a=https://example.org"]
const SINGLE_TAGS := ["w", "w=0.5", "p", "p=0.5", "nw", "fast", "space=20", "vspace=20"]

var completion: RefCounted
var editor: CodeEdit
var index: RefCounted
var item := {}
var context := {}
var stage := {}
var option_source := ChoiceSource.new()
var version := -1
var controls := {}
var dependent_pickers := {}
var catalog_sections := Catalog.sections()
var search: LineEdit
var tree: Tree
var form_scroll: ScrollContainer
var form: VBoxContainer
var preview: CodeEdit
var status: Label
var actions: HBoxContainer
var insert_button: Button
var picker: PopupPanel
var picker_search: LineEdit
var picker_list: ItemList
var picker_values: Array = []
var picker_control: LineEdit
var picker_append := false
var picker_kind := ""
var picker_generation := 0

func _init() -> void:
	title = "Script Elements"
	layout_key = "RenDotStoryBuilder"
	default_slot = EditorDock.DOCK_SLOT_RIGHT_UL
	global = false
	transient = true
	available_layouts = EditorDock.DOCK_LAYOUT_VERTICAL
	icon_name = &"Script"
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED

func _ready() -> void:
	var scale := EditorInterface.get_editor_scale()
	var layout := VBoxContainer.new()
	layout.custom_minimum_size.x = 270 * scale
	add_child(layout)
	search = LineEdit.new()
	search.placeholder_text = "Search elements"
	search.clear_button_enabled = true
	search.text_changed.connect(refresh_tree)
	layout.add_child(search)
	tree = Tree.new()
	tree.hide_root = true
	tree.custom_minimum_size.y = 150 * scale
	tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tree.item_selected.connect(select_item)
	tree.button_clicked.connect(activate_item)
	layout.add_child(tree)
	form_scroll = ScrollContainer.new()
	form_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	form_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	form_scroll.custom_minimum_size.y = 170 * scale
	form_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout.add_child(form_scroll)
	form = VBoxContainer.new()
	form.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	form_scroll.add_child(form)
	preview = CodeEdit.new()
	preview.editable = false
	preview.context_menu_enabled = false
	preview.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	preview.custom_minimum_size.y = 64 * scale
	preview.tooltip_text = "Generated RenDot Script"
	layout.add_child(preview)
	status = Label.new()
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layout.add_child(status)
	actions = HBoxContainer.new()
	layout.add_child(actions)
	var cancel := Button.new()
	cancel.text = "Cancel"
	cancel.pressed.connect(clear_form)
	actions.add_child(cancel)
	insert_button = Button.new()
	insert_button.text = "Insert"
	insert_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	insert_button.pressed.connect(commit)
	actions.add_child(insert_button)
	setup_picker()
	clear_form()

func set_editor(next: CodeEdit) -> void:
	if is_instance_valid(editor) and editor == next: return
	editor = next
	index = null
	option_source.image_revision = -1
	clear_form()
	if editor != null:
		completion.prepare(false, editor)
		index = editor.completion.index
		search.clear()
		refresh_tree()
	else:
		tree.clear()

func refresh_tree(query := "") -> void:
	tree.clear()
	var root := tree.create_item()
	var groups := catalog_sections.duplicate()
	var extras := Catalog.extension_sections(index.config if index != null else null)
	if not extras.is_empty(): groups["Extensions"] = extras
	for title in groups:
		var category: TreeItem = null
		for entry in groups[title]:
			if not query.is_empty() and query.to_lower() not in (entry.title + " " + entry.template + " " + title).to_lower(): continue
			if category == null:
				category = tree.create_item(root)
				category.set_text(0, title)
				category.set_selectable(0, false)
				category.collapsed = query.is_empty() and title not in ["Story", "Stage"]
			var row := tree.create_item(category)
			row.set_text(0, entry.title)
			row.set_metadata(0, entry)
			row.add_button(0, tree.get_theme_icon("Add", "EditorIcons"), 0, false, "Insert label" if entry.title == "Label" else "Choose options")

func clear_form() -> void:
	item = {}
	context = {}
	controls.clear()
	dependent_pickers.clear()
	if not is_instance_valid(form): return
	picker.hide()
	for child in form.get_children():
		form.remove_child(child)
		child.queue_free()
	form_scroll.hide()
	preview.hide()
	status.text = "Choose an element."
	actions.hide()

func select_item() -> void:
	var row := tree.get_selected()
	if row != null: open_form(row.get_metadata(0))

func activate_item(row: TreeItem, _column: int, _id: int, mouse_button: int) -> void:
	if mouse_button != MOUSE_BUTTON_LEFT: return
	row.select(0)
	var selected: Dictionary = row.get_metadata(0)
	open_form(selected)
	if selected.title == "Label" and writable():
		var box: LineEdit = controls.name
		var name := next_label()
		box.text = name
		commit(name)

func writable() -> bool:
	if not is_instance_valid(editor) or not editor.is_visible_in_tree() or not editor.editable or editor.get_caret_count() != 1 or editor.has_selection(): return false
	var active := EditorInterface.get_script_editor().get_current_editor()
	return active != null and active.get_base_editor() == editor

func open_form(selected: Dictionary) -> void:
	clear_form()
	if not writable():
		status.text = "Place one caret in an editable RenDot script."
		return
	item = selected
	version = editor.get_version()
	context = Placement.context(editor)
	stage = InstanceContext.stage_at(context)
	completion.prepare(false, editor)
	index = editor.completion.index
	form_scroll.show()
	var heading := Label.new()
	heading.text = item.title
	heading.add_theme_font_size_override("font_size", form.get_theme_default_font_size() + 2)
	form.add_child(heading)
	for spec in item.fields:
		if spec.kind == "decorator" and (index.config == null or index.config.text_decorators == null): continue
		add_field(spec)
	preview.show()
	actions.show()
	refresh_preview()
	for control in controls.values():
		if control is LineEdit and control.text.is_empty() or control is TextEdit and control.text.is_empty():
			control.grab_focus()
			break

func add_field(spec: Dictionary) -> void:
	var label := Label.new()
	label.text = spec.label
	form.add_child(label)
	if spec.kind in ["block", "dialogue"]:
		var multiline := TextEdit.new()
		multiline.text = spec.value
		multiline.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
		multiline.custom_minimum_size.y = 62 * EditorInterface.get_editor_scale()
		multiline.text_changed.connect(refresh_preview)
		form.add_child(multiline)
		controls[spec.key] = multiline
		if spec.kind == "dialogue": add_markup_button(multiline)
		return
	var row := HBoxContainer.new()
	form.add_child(row)
	var input := LineEdit.new()
	input.text = spec.value
	input.placeholder_text = "Optional" if spec.optional else ""
	input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	input.text_changed.connect(refresh_preview.unbind(1))
	input.text_submitted.connect(func(_text): commit())
	row.add_child(input)
	controls[spec.key] = input
	if spec.kind not in ["name", "label_name", "path_name", "image_name", "quoted", "string_or_none", "literal", "number", "integer", "positive", "expression"]:
		var choose := Button.new()
		choose.text = "Choose"
		choose.tooltip_text = spec.label
		choose.pressed.connect(open_picker.bind(spec, input))
		row.add_child(choose)
		if spec.kind in ["dialogue_attributes", "image_attributes", "tag", "tags", "label_args", "transform_args", "screen_args", "input_args", "service_args", "achievement_arguments", "cg", "window_transition", "audio"]:
			dependent_pickers[spec.key] = {"button": choose, "kind": spec.kind}

func form_values() -> Dictionary:
	var values := {}
	for key in controls: values[key] = controls[key].text
	return values

func refresh_preview() -> void:
	if item.is_empty(): return
	var values := form_values()
	for key in dependent_pickers:
		var picker_field: Dictionary = dependent_pickers[key]
		if picker_field.kind in ["dialogue_attributes", "image_attributes"]:
			picker_field.button.disabled = appearance_details(picker_field.kind, values).get("attributes", []).is_empty()
		elif picker_field.kind == "audio":
			picker_field.button.disabled = values.has("channel") and str(values.channel).strip_edges() not in index.channels
		else:
			picker_field.button.disabled = choices(picker_field.kind, key, values).is_empty()
	var result := Catalog.render(item, values)
	var target := Placement.anchor(context, item, values)
	var problem: String = target.error
	if problem.is_empty(): problem = result.error
	if problem.is_empty(): problem = context_error(values, target)
	insert_button.disabled = not problem.is_empty()
	preview.text = result.code if target.error != "" else " ".repeat(target.indent) + result.code.replace("\n", "\n" + " ".repeat(target.indent))
	status.text = problem if not problem.is_empty() else "Insert at line %d." % target.position

func context_error(values: Dictionary, target: Dictionary) -> String:
	if not str(values.get("attrs", "")).strip_edges().is_empty() or not str(values.get("temporary", "")).strip_edges().is_empty():
		var details := appearance_details("dialogue_attributes", values)
		if details.is_empty(): return "Choose a character with a known image family before adding attributes."
		var current: String = details.current
		for field in ["attrs", "temporary"]:
			var attributes := Images.words(str(values.get(field, "")).replace("\t", " "))
			for attribute in attributes:
				if attribute.trim_prefix("-") not in details.attributes:
					return "Unknown attribute for %s: %s." % [details.prefix, attribute]
			if not attributes.is_empty() and not current.is_empty() and details.images.has(current):
				var selection := Images.select(details.images, details.prefix + " " + " ".join(attributes), current)
				if not selection.error.is_empty(): return selection.error
				if selection.image.is_empty(): return "No appearance matches these attributes for %s." % details.prefix
				current = selection.image
	if not str(values.get("appearance", "")).strip_edges().is_empty():
		var details := appearance_details("image_attributes", values)
		if details.is_empty(): return "Choose a named image before adding attributes."
		for attribute in Images.words(values.appearance):
			if attribute.trim_prefix("-") not in details.attributes:
				return "Unknown attribute for %s: %s." % [details.prefix, attribute]
		if not Images.possible(details.images, details.current + " " + str(values.appearance)):
			return "No appearance matches these attributes for %s." % details.prefix
	if values.has("layer") and not str(values.layer).strip_edges().is_empty():
		var layers: Array = StageState.image_layers(["master"] if index.config == null else index.config.stage_layers)
		if str(values.layer).strip_edges() not in layers: return "Choose a stage layer from this project."
	if values.has("channel") and str(values.channel).strip_edges() not in index.channels:
		return "Choose an audio channel from this project."
	if item.title == "Label" or item.title == "Menu" and not str(values.get("name", "")).strip_edges().is_empty():
		var name: String = str(values.get("name", "")).strip_edges()
		if name.begins_with("."):
			name = Placement.global_label(context.rows, target.position) + name
		if index.label_locations.has(name): return "This label already exists."
	if item.title == "Invoke":
		var service: String = str(values.get("service", "")).strip_edges()
		if service not in services(): return "Choose a known service or registered method."
		if service in preload("res://addons/rendot/extensions/vnccs_flow/state.gd").NAMES + ["story.exit", "stage.environment", "stage.transition", "media.cutscene"] and not str(values.get("result", "")).strip_edges().is_empty():
			return "This service has no result target."
	return ""

func next_label() -> String:
	var number := 1
	var name := "new_label"
	while index.label_locations.has(name):
		number += 1
		name = "new_label_%d" % number
	return name

func commit(select_name := "") -> void:
	if item.is_empty(): return
	if not writable() or editor.get_version() != version:
		clear_form()
		status.text = "The source changed. Choose the element again."
		return
	completion.prepare(false, editor)
	index = editor.completion.index
	refresh_preview()
	if insert_button.disabled: return
	var values := form_values()
	var result := Catalog.render(item, values)
	var target := Placement.anchor(context, item, values)
	Placement.insert(editor, result.code, target, select_name)
	clear_form()
	status.text = "Inserted at line %d." % target.position

func setup_picker() -> void:
	picker = PopupPanel.new()
	picker.transient = true
	add_child(picker)
	var box := VBoxContainer.new()
	picker.add_child(box)
	picker_search = LineEdit.new()
	picker_search.placeholder_text = "Filter choices"
	picker_search.clear_button_enabled = true
	picker_search.text_changed.connect(refresh_picker)
	picker_search.text_submitted.connect(func(_text):
		if picker_list.item_count > 0:
			var selected := picker_list.get_selected_items()
			use_choice(selected[0] if not selected.is_empty() else 0))
	box.add_child(picker_search)
	picker_list = ItemList.new()
	picker_list.fixed_icon_size = Vector2i.ONE * int(56 * EditorInterface.get_editor_scale())
	picker_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	picker_list.item_activated.connect(use_choice)
	picker_list.item_clicked.connect(func(row: int, _position: Vector2, button: int):
		if button == MOUSE_BUTTON_LEFT: use_choice(row))
	box.add_child(picker_list)

func open_picker(spec: Dictionary, input: LineEdit) -> void:
	picker_kind = spec.kind
	picker_values = choices(spec.kind, spec.key, form_values())
	picker_control = input
	picker_append = spec.kind in ["tags", "screen_args", "menu_args", "input_args", "label_args", "transform_args", "service_args", "character_args", "decorator"] or spec.kind == "transform" and spec.key in ["transforms", "at"]
	picker_search.clear()
	refresh_picker()
	picker.popup_centered(Vector2i(420, 370) * EditorInterface.get_editor_scale())
	picker_search.grab_focus()

func refresh_picker(query := "") -> void:
	picker_generation += 1
	picker_list.clear()
	var thumbnails := 0
	for option in picker_values:
		var display: String = option.display
		if not query.is_empty() and query.to_lower() not in display.to_lower(): continue
		var row := picker_list.add_item(display)
		picker_list.set_item_metadata(row, option)
		if not option.path.is_empty() and thumbnails < 48:
			EditorInterface.get_resource_previewer().queue_resource_preview(option.path, self, &"picker_thumbnail", Vector2i(picker_generation, row))
			thumbnails += 1
	if picker_list.item_count == 0: picker_list.add_item("No matching choices", null, false)

func picker_thumbnail(_path: String, texture: Texture2D, small: Texture2D, request: Vector2i) -> void:
	if request.x != picker_generation or not is_instance_valid(picker) or not picker.visible or request.y >= picker_list.item_count: return
	picker_list.set_item_icon(request.y, texture if texture != null else small)

func use_choice(row: int) -> void:
	if not picker.visible or not is_instance_valid(picker_control): return
	var option = picker_list.get_item_metadata(row)
	if not option is Dictionary: return
	if picker_kind in ["dialogue_attributes", "image_attributes"]:
		var selected := Images.words(option.value)
		var names := selected.map(func(attribute): return attribute.trim_prefix("-"))
		var previous := [] if option.get("replace", false) else Images.words(picker_control.text.replace("\t", " ")).filter(func(attribute): return attribute.trim_prefix("-") not in names)
		picker_control.text = " ".join(previous + selected)
	elif picker_append and not picker_control.text.strip_edges().is_empty():
		var keyword: String = option.value.get_slice("=", 0).strip_edges() if option.value.contains("=") else ""
		if keyword.is_valid_identifier() and picker_kind in ["screen_args", "menu_args", "input_args", "label_args", "service_args", "character_args", "transform_args"]:
			var previous := Catalog.Compiler.split_expressions(picker_control.text)
			picker_control.text = ", ".join(previous.filter(func(part): return not (part.contains("=") and part.get_slice("=", 0).strip_edges() == keyword)) + [option.value])
		else:
			picker_control.text += ", " + option.value
	else:
		picker_control.text = option.value
	picker.hide()
	picker_control.grab_focus()
	picker_control.caret_column = picker_control.text.length()
	refresh_preview()

func add_markup_button(text: TextEdit) -> void:
	var button := MenuButton.new()
	button.text = "Insert text markup"
	var popup := button.get_popup()
	var paired := PAIRED_TAGS.duplicate()
	var single := SINGLE_TAGS.duplicate()
	if index.config != null and index.config.text_decorators != null:
		paired.append_array(Decorators.DEFAULTS.keys())
		for preset in index.config.text_decorators.presets: paired.append("decorate " + str(preset))
		single.append("paragraph")
	var tags := paired + single
	for tag in tags: popup.add_item("{" + tag + "}")
	popup.add_item("Interpolation [expression]")
	popup.id_pressed.connect(func(id: int):
		var selected := text.get_selected_text()
		var insertion := "[" + (selected if not selected.is_empty() else "expression") + "]"
		if id < tags.size():
			var tag: String = tags[id]
			insertion = "{" + tag + "}"
			if id < paired.size():
				insertion += selected + "{/" + tag.get_slice("=", 0).get_slice(" ", 0) + "}"
			else: insertion += selected
		text.insert_text_at_caret(insertion)
		text.grab_focus())
	form.add_child(button)

func current_choices() -> ChoiceSource:
	option_source.index = index
	option_source.item = item
	option_source.context = context
	option_source.stage = stage
	return option_source

func choices(kind: String, field_name: String, values: Dictionary) -> Array:
	return current_choices().choices(kind, field_name, values)

func services() -> Array:
	return current_choices().services()

func appearance_details(kind: String, values: Dictionary) -> Dictionary:
	return current_choices().appearance_details(kind, values)

class ChoiceSource extends RefCounted:
	var index: RefCounted
	var item := {}
	var context := {}
	var stage := {}
	var image_families := {}
	var image_revision := -1

	func in_initializer() -> bool:
		return not context.is_empty() and not context.parents.is_empty() and Placement.word(context.rows[context.parents[0]]) == "initialize"

	func services() -> Array:
		return index.service_names(true, in_initializer())

	func option(value: String, display := "", path := "") -> Dictionary:
		return {"value": value, "display": value if display.is_empty() else display, "path": path}

	func options(values: Array, quoted := false) -> Array:
		var result := []
		for value in values:
			var name := str(value)
			result.append(option(JSON.stringify(name) if quoted else name, name))
		return result

	func image_choices(kind: String) -> Array:
		var result := []
		if kind == "background":
			var names: Array = index.names("image", Vocabulary.SCENE_IMAGES)
			var backgrounds: Array = index.paths("image", "", true, Vocabulary.SCENE_IMAGES)
			result.append(option("black"))
			for name in names: result.append(option(name, name, Previews.media_path(index, name, false)))
			for path in backgrounds: result.append(option(JSON.stringify(path), path, Previews.media_path(index, path, false)))
			for name in index.names("image"):
				if name not in names: result.append(option(name, name, Previews.media_path(index, name, false)))
			for path in index.paths("image", "", true):
				if path not in backgrounds: result.append(option(JSON.stringify(path), path, Previews.media_path(index, path, false)))
			return result
		if kind == "image":
			var preferred: Array = index.names("image", Vocabulary.STAGE_IMAGES)
			var rest: Array = index.names("image").filter(func(name): return name not in preferred)
			for name in preferred + rest: result.append(option(name, name, Previews.media_path(index, name, false)))
		else:
			if kind == "layered_asset": result.append(option("null"))
			for name in index.names("image"): result.append(option(JSON.stringify(name), name, Previews.media_path(index, name, false)))
		var paths: Array = index.paths("image", "", true)
		for path in paths:
			var value := JSON.stringify(path)
			if kind == "image": value = "expression " + value
			result.append(option(value, path, Previews.media_path(index, path, false)))
		if kind == "displayable":
			result.append_array(options(['Image("image.png")', 'Solid("#ffffff")', 'Text("Text")', "Null()", 'Frame("image.png", Borders(8, 8, 8, 8))', "Fixed()", "HBox()", "VBox()", 'Transform("image.png", zoom=1.0)', 'Composite((800, 600), (0, 0), "image.png")', 'LiveComposite((800, 600), (0, 0), "image.png")', 'ConditionSwitch("True", "image.png")', 'Crop((0, 0, 100, 100), "image.png")', 'Tile("image.png")', 'Animation("first.png", 0.5, "second.png", 0.5)', 'Movie(play="video/intro.ogv")', 'LayeredImageProxy("character")']))
		return result

	func choices(kind: String, field_name := "", values := {}) -> Array:
		var config: Resource = index.config
		match kind:
			"background", "image", "image_file", "layered_asset", "displayable": return image_choices(kind)
			"label": return options(index.label_locations.keys())
			"character": return options(index.names("character"))
			"character_kind": return options(["adv", "nvl"] + index.names("character"))
			"variable": return options(index.names("variable"))
			"dialogue_attributes", "image_attributes": return appearance_choices(kind, field_name, values)
			"data_items":
				return [
					option('[("Choice", "choice")]', "Choice and value"),
					option('[("Choice", story.choice("value", icon=""))]', "Choice with presentation arguments"),
					option('[("Heading", None), ("Choice", "choice")]', "Caption and choice"),
				]
			"transform": return options(index.names("transform"))
			"transition": return options(index.names("transition") + ["None"] + STAGE_TRANSITIONS)
			"screen_transition": return options(SCREEN_TRANSITIONS)
			"window_transition": return [] if values.get("action", "") in ["auto", "clear"] else options(["None"] + CONSTRUCTOR_TRANSITIONS)
			"targeted_transition": return options(TARGETED_TRANSITIONS)
			"layer": return options(StageState.image_layers(["master"] if config == null else config.stage_layers))
			"tag", "tags":
				var tags: Array = stage.get(selected_layer(values), {}).keys()
				if kind == "tags":
					if item.get("title") == "Scene": return []
					var own_tag := str(values.get("tag", "")).strip_edges()
					if own_tag.is_empty(): own_tag = "text" if item.get("title") == "Show text" else str(values.get("image", "")).strip_edges().get_slice(" ", 0)
					tags.erase(own_tag)
				tags.sort()
				return options(tags)
			"image_tag": return options(tag_names(), true)
			"screen": return options([] if config == null else config.screen_names())
			"quoted_screen": return options([] if config == null else config.screen_names(), true)
			"screen_args", "menu_args", "input_args": return screen_argument_choices(kind, values)
			"label_args", "transform_args", "service_args", "character_args": return call_argument_choices(kind, values)
			"channel": return options(index.channels)
			"audio", "voice":
				var categories: Array = ["voice"] if kind == "voice" else []
				if kind == "audio" and values.has("channel"):
					var channel := str(values.channel).strip_edges()
					if channel not in index.channels: return []
					categories = index.audio_categories(channel)
				return options(index.names("audio", categories)) + options(index.paths("audio", "", true, categories), true)
			"voice_tag":
				var tags: Array = []
				if config != null and config.characters != null:
					for character in config.characters.characters:
						if character != null and not character.voice_tag.is_empty() and character.voice_tag not in tags: tags.append(character.voice_tag)
				return options(tags, true)
			"video": return options(index.paths("video", "", true), true)
			"environment": return [option("None")] + options([] if config == null else config.environment_scenes.keys(), true)
			"interaction": return options([] if config == null else config.interaction_scenes.keys(), true)
			"transition_target":
				var targets := ["stage", "characters", "environment"]
				var layers: Array = StageState.image_layers(["master"] if config == null else config.stage_layers)
				for layer in layers: targets.append("layer:" + layer)
				for layer in stage:
					for tag in stage[layer]:
						targets.append("actor:" + (layer + "::" if layer != "master" else "") + tag)
				return options(targets, true)
			"service": return options(services())
			"ending": return options([] if config == null else Array(config.ending_ids) + ["all"])
			"ending_action": return options(["lock", "unlock"])
			"achievement_action": return options(Achievements.COMMANDS.keys().map(func(name): return name.trim_prefix("achievement.")))
			"achievement_arguments":
				if config != null and config.achievements != null and values.get("action", "") not in ["show", "sync"]:
					return options(config.achievements.entries.filter(func(entry): return entry != null).map(func(entry): return str(entry.id)), true)
			"gallery_action": return options(["open", "unlock", "show"])
			"cg": return [] if values.get("action", "") == "open" else options(index.names("cg"), true)
			"decorator":
				if config != null and config.text_decorators != null:
					var effects := []
					for name in Decorators.DEFAULTS:
						var arguments := PackedStringArray()
						for key in Decorators.DEFAULTS[name]:
							var value = Decorators.DEFAULTS[name][key]
							var literal := ("True" if value else "False") if value is bool else JSON.stringify(value)
							arguments.append(key + "=" + literal)
						effects.append(option(name + "(" + ", ".join(arguments) + ")", name))
					return effects + options(config.text_decorators.presets.keys())
			"curve": return options(Catalog.Compiler.ATL_WARPERS.filter(func(curve): return curve != "pause"))
			"atl_property": return options(Catalog.Compiler.ATL_PROPERTIES)
			"style_property": return options(Catalog.Compiler.SCREEN_PROPERTIES + ["properties", "size_group", "box_wrap", "box_wrap_spacing"])
			"assignment": return options(["="] + Catalog.Compiler.AUGMENT_OPERATORS.keys())
			"menu_type": return options(["menu", "nvl"], true)
			"loop": return options(["loop", "noloop"])
			"boolean": return options(["True", "False"])
			"window": return options(["show", "hide", "auto"])
			"nvl": return options(["show", "hide", "clear"])
			"nointeract": return options(["nointeract"])
			"default_token": return options(["default"])
			"multiple_token": return options(["multiple"])
			"auto_token": return options(["auto"])
		return []


	func tag_names() -> Array:
		var tags := {}
		for name: String in index.names("image"):
			tags[name.get_slice(" ", 1) if name.begins_with("side ") else name.get_slice(" ", 0)] = true
		for layer in stage:
			for tag in stage[layer]: tags[tag] = true
		return tags.keys()

	func selected_layer(values: Dictionary) -> String:
		var layer := str(values.get("layer", "")).strip_edges()
		return "master" if layer.is_empty() else layer

	func family(tag: String) -> Dictionary:
		if image_revision != index.generation:
			image_families.clear()
			image_revision = index.generation
		if not image_families.has(tag): image_families[tag] = InstanceContext.image_family(index, tag)
		return image_families[tag]

	func appearance_details(kind: String, values: Dictionary) -> Dictionary:
		var prefix := ""
		var current := ""
		var sides := ""
		if kind == "dialogue_attributes":
			var binding := InstanceContext.character_binding(index, values.get("speaker", ""))
			if binding.is_empty(): return {}
			var actors: Dictionary = stage.get(binding.layer, {})
			prefix = binding.tag
			if actors.has(binding.tag):
				current = actors[binding.tag]
				if current.is_empty(): return {}
				prefix = current.get_slice(" ", 0)
			else: sides = "side " + prefix
		else:
			var image := str(values.get("image", "")).strip_edges()
			if image.is_empty() or image.begins_with("expression ") or image[0] in ['"', "'"]: return {}
			prefix = image.get_slice(" ", 0)
			current = image
		var images := family(prefix)
		var attributes := InstanceContext.appearance_attributes(images, prefix)
		if not sides.is_empty():
			for attribute in InstanceContext.appearance_attributes(family("side"), sides):
				if attribute not in attributes: attributes.append(attribute)
		attributes.sort()
		return {"prefix": prefix, "current": current, "images": images, "attributes": attributes}

	func appearance_choices(kind: String, key: String, values: Dictionary) -> Array:
		var details := appearance_details(kind, values)
		if details.is_empty(): return []
		var current: String = details.current
		var images: Dictionary = details.images
		var selected := Images.words(str(values.get(key, "")).replace("\t", " "))
		var result := []
		for attribute: String in details.attributes:
			if kind == "dialogue_attributes" and not attribute.is_valid_identifier(): continue
			if attribute not in selected: result.append(option(attribute))
			if "-" + attribute not in selected: result.append(option("-" + attribute, "Remove " + attribute))
		for name: String in images:
			var pose := name.trim_prefix(details.prefix).strip_edges()
			if not pose.contains(" ") or name == current or pose == " ".join(selected): continue
			if kind == "dialogue_attributes" and not Images.words(pose).all(func(part): return part.is_valid_identifier()): continue
			if kind == "dialogue_attributes":
				var preset := option(pose, pose, Previews.media_path(index, name, false))
				preset["replace"] = true
				result.append(preset)
		return result

	func argument_options(parameters: Array, prefix := "") -> Array:
		return parameters.map(func(parameter): return option(prefix + str(parameter) + "=", prefix + str(parameter)))

	func call_argument_choices(kind: String, values: Dictionary) -> Array:
		match kind:
			"label_args":
				var label := str(values.get("target", "")).strip_edges()
				if label.begins_with(".") and not context.is_empty(): label = Placement.global_label(context.rows, context.position) + label
				var target: Dictionary = index.label_locations.get(label, {})
				return argument_options(InstanceContext.parameter_names(target.get("parameters", ""), true))
			"transform_args":
				var target: Dictionary = index.symbols.transform.get(str(values.get("transform", "")).strip_edges(), {})
				return argument_options(InstanceContext.parameter_names(target.get("parameters", "")))
			"service_args":
				var name := str(values.get("service", "")).strip_edges()
				var method: Dictionary = index.story_methods.get(name, {})
				if not method.is_empty(): return argument_options(method.args.map(func(parameter): return parameter.name))
				if StageCalls.PARAMETERS.has(name):
					return argument_options(StageCalls.PARAMETERS[name].filter(func(parameter): return parameter not in ["what", "atl", "transient", "munge_name"]))
				return argument_options(service_parameters(name))
			"character_args":
				return argument_options(["image_layer", "color", "who_color", "who_size", "who_font", "who_prefix", "who_suffix", "what_color", "what_size", "what_font", "what_prefix", "what_suffix", "what_slow_cps", "what_slow_cps_multiplier", "what_slow_abortable", "slow_abortable", "what_xalign", "window_background"])
		return []

	func service_parameters(name: String) -> Array:
		match name:
			"story.input": return preload("res://addons/rendot/runtime/input_request.gd").PARAMETERS.filter(func(key): return key != "with_none")
			"story.menu": return preload("res://addons/rendot/language/menu_contract.gd").KEYS.filter(func(key): return not key.begins_with("_") and key != "interact")
			"audio.voice": return ["filename", "tag"]
			"flow.play", "flow.set", "flow.reset": return ["layer"]
			"stage.environment": return ["interactive"]
			"stage.transition": return ["target"]
			"sound.play", "music.play": return ["channel", "loop", "fadein", "fadeout", "volume"]
			"sound.stop", "music.stop": return ["channel", "fadeout"]
			"text.filter_tags": return ["allow", "deny"]
		return []

	func screen_argument_choices(kind: String, values: Dictionary) -> Array:
		var config: Resource = index.config
		var result := []
		var name := str(values.get("screen", "")).strip_edges()
		if kind == "menu_args":
			result.append(option("nvl=True"))
			if config != null:
				for screen in config.screen_names(): result.append(option("screen=" + JSON.stringify(screen), screen))
				name = config.screen_route("choice")
				for part in Catalog.Compiler.split_expressions(values.get("args", "")):
					var argument := part.split("=", true, 1)
					if argument.size() != 2: continue
					if argument[0].strip_edges() == "screen": name = literal_string(argument[1])
					elif argument[0].strip_edges() == "nvl" and argument[1].strip_edges() == "True" and name == config.screen_route("choice"): name = config.screen_route("nvl")
		if config == null: return result
		if kind == "input_args": name = config.screen_route("input") if name.is_empty() else literal_string(name)
		var parameters := InstanceContext.screen_parameters(config.screen_scene(name))
		if kind == "menu_args": parameters = parameters.filter(func(parameter): return parameter not in ["items", "dialogue"])
		if kind == "input_args": parameters.erase("prompt")
		return result + argument_options(parameters, "show_" if kind == "input_args" else "")

	func literal_string(text: String) -> String:
		var node := Catalog.Compiler.Expr.new().parse(text)
		return node.value if node.get("type") == "Constant" and node.value is String else ""
