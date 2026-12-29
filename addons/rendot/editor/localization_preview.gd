@tool
extends VBoxContainer
## Inert render of a registered scene using a draft catalog and declarative samples.

const Host = preload("res://addons/rendot/editor/gui_preview_host.gd")
const Defaults = preload("res://addons/rendot/editor/gui_preview_defaults.gd")
const NativeScreen = preload("res://addons/rendot/presentation/native_ui/screen.gd")
const GuiScene = preload("res://addons/rendot/presentation/native_ui/gui_scene.gd")
const GuiPreview = preload("res://addons/rendot/editor/gui_preview_panel.gd")
const Substitution = preload("res://addons/rendot/language/text_substitution.gd")

var canvas: TextureRect
var viewport: SubViewport
var surface: Control
var sample: VBoxContainer
var note: Label
var view: NativeScreen
var host: Host
var source_scene: PackedScene
var source_module := NodePath("")
var config: Resource
var defaults: Resource
var full_screen := false
var toolbar: HBoxContainer
var scroll: ScrollContainer
var outline: ReferenceRect
var selected_control: Control
var sample_state := ""
var selected_entry := ""
var option_control: OptionButton
var original_option := -1
var domain_name: StringName

func _ready() -> void:
	canvas = TextureRect.new()
	canvas.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	canvas.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if full_screen:
		size_flags_vertical = Control.SIZE_EXPAND_FILL
		size_flags_stretch_ratio = 3.0
		toolbar = HBoxContainer.new()
		add_child(toolbar)
		note = Label.new()
		note.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		toolbar.add_child(note)
		var zoom := OptionButton.new()
		zoom.accessibility_name = "Preview scale"
		zoom.add_item("Fit")
		zoom.add_item("100%")
		zoom.item_selected.connect(set_zoom)
		toolbar.add_child(zoom)
		scroll = ScrollContainer.new()
		scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		add_child(scroll)
		canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
		scroll.add_child(canvas)
		set_zoom(0)
	else:
		canvas.custom_minimum_size.y = 220
		add_child(canvas)
	viewport = SubViewport.new()
	viewport.disable_3d = true
	viewport.gui_disable_input = true
	viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	add_child(viewport)
	canvas.texture = viewport.get_texture()
	surface = Control.new()
	viewport.add_child(surface)
	surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if full_screen:
		domain_name = StringName("rendot/localization-preview/%d" % get_instance_id())
		surface.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		surface.set_translation_domain(domain_name)
		outline = ReferenceRect.new()
		outline.editor_only = false
		outline.border_color = Color("#74caff")
		outline.border_width = 4.0
		outline.mouse_filter = Control.MOUSE_FILTER_IGNORE
		outline.z_index = 4096
		surface.add_child(outline)
		outline.hide()
		return
	var panel := PanelContainer.new()
	add_child(panel)
	sample = VBoxContainer.new()
	panel.add_child(sample)
	note = Label.new()
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(note)

func _exit_tree() -> void:
	if not domain_name.is_empty(): TranslationServer.remove_domain(domain_name)

func _process(_delta: float) -> void:
	if full_screen and is_visible_in_tree(): update_outline()

func render(game: Resource, program: Dictionary, entry: Dictionary, text: String, options: Array[String], catalog: Translation) -> void:
	if config != game or defaults == null:
		config = game
		defaults = Defaults.new().create(program, {})
	var role := "choice" if entry.kind == "choice" else "say"
	if entry.kind == "dialogue" and config.characters != null:
		for character in config.characters.characters:
			if character != null and character.alias == entry.who and character.dialogue_mode == 1: role = "nvl"; break
	var source: Dictionary = config.screen_source(config.screen_route(role))
	var scene: PackedScene = source.get("scene")
	var path: NodePath = source.get("path", NodePath(""))
	var game_theme: Theme = game.interface_theme()
	if source_scene != scene or source_module != path or view == null:
		mount(scene, game_theme, path)
	if view == null:
		show_sample(entry, text, options, game_theme, "Text preview · scene layout unavailable")
		return
	var context := preview_context()
	var who: Variant = entry.speaker if entry.kind == "dialogue" and entry.speaker != "Narration" else null
	if entry.kind == "dialogue":
		text = sample_fields(text, context)
		context["who"] = who
		context["what"] = text
		if role == "nvl": context["dialogue"] = [{"who": who, "what": text, "who_id": "who_0", "what_id": "what_0", "window_id": "window_0", "current": true}]
	elif entry.kind == "choice":
		context["items"] = options.map(func(value): return {"caption": sample_fields(value, context), "action": null, "chosen": false, "args": [], "kwargs": {}})
	host.preview_catalog = catalog
	refresh_scene(context, entry.kind == "dialogue")
	if not host.vm.diagnostics.is_empty():
		show_sample(entry, text, options, game_theme, "Text preview · " + host.vm.diagnostics[0])
		return
	canvas.show()
	sample.get_parent().hide()
	note.hide()

func render_interface(game: Resource, program: Dictionary, assets: Dictionary, entry: Dictionary,
		catalog: Translation, messages: Dictionary, draft_slots: Dictionary) -> void:
	if is_instance_valid(option_control): option_control.select(original_option)
	option_control = null
	if config != game or defaults == null:
		config = game
		defaults = Defaults.new().create(program, assets)
		if not game.use_source_canvas:
			defaults.context.config.merge({"screen_width": game.design_size.x, "screen_height": game.design_size.y}, true)
	var scene := ResourceLoader.load(entry.file, "PackedScene") as PackedScene
	var path := NodePath("")
	var entry_path: String = str(entry.node)
	for candidate in GuiScene.module_paths(scene).values():
		var prefix := str(candidate)
		if entry_path == prefix or entry_path.begins_with(prefix + "/"):
			path = candidate
			break
	if source_scene != scene or source_module != path or view == null or host.game_config != game:
		mount(scene, game.interface_theme(), path)
		selected_entry = ""
	if view == null:
		set_selected(null)
		set_note("Screen layout unavailable")
		return
	var samples: Dictionary = game.interface_preview_samples
	var states: Dictionary = samples.get("states", {})
	if host.preview_catalog != catalog:
		var domain := TranslationServer.get_or_add_domain(domain_name)
		domain.clear()
		domain.add_translation(catalog)
		domain.set_locale_override(catalog.locale)
		surface.propagate_notification(NOTIFICATION_TRANSLATION_CHANGED)
	host.preview_catalog = catalog
	host.preview_messages = messages
	host.vm.service_values.merge(samples.get("services", {}), true)
	host.vm.service_results = samples.get("service_results", {})
	var control := view.get_node_or_null(entry.node if path.is_empty() else NodePath("." if entry_path == str(path) else entry_path.trim_prefix(str(path) + "/"))) as Control
	var selection_changed: bool = selected_entry != entry.id
	var candidates: Array = [""] + states.keys() if selection_changed else [sample_state]
	var chosen: String = candidates[0]
	for state: String in candidates:
		chosen = state
		refresh_scene(interface_context(catalog, states.get(state, {})))
		if is_instance_valid(control) and control.is_visible_in_tree():
			break
	if chosen != "" and (control == null or not control.is_visible_in_tree()):
		refresh_scene(interface_context(catalog, {}))
		chosen = ""
	selected_entry = entry.id
	sample_state = chosen
	var slots: Dictionary = catalog.get_meta(&"rendot_native_captions", {}).get(entry.file, {}).duplicate()
	slots.merge(draft_slots, true)
	NativeScreen.apply_catalog_captions(view, GuiScene.relative_slots(slots, str(path)), host.translated)
	if control is OptionButton and entry.property.begins_with("popup/"):
		option_control = control
		original_option = control.selected
		control.select(entry.property.get_slice("/", 1).trim_prefix("item_").to_int())
	set_selected(control)
	var title: String = entry.get("screen_title", view.screen_name.capitalize())
	if not sample_state.is_empty(): title += " · " + sample_state
	if control == null or not control.is_visible_in_tree():
		title += " · Selected control is hidden in the preview"
	elif entry.property == "tooltip_text" or entry.property.begins_with("accessibility_"):
		title += " · " + entry.field
	if not host.vm.diagnostics.is_empty():
		title += " · Preview needs samples"
	set_note(title, "\n".join(host.vm.diagnostics))
	if selection_changed and scroll.horizontal_scroll_mode != ScrollContainer.SCROLL_MODE_DISABLED: center_selection.call_deferred()

func interface_context(catalog: Translation, inputs: Dictionary) -> Dictionary:
	var context := preview_context()
	GuiPreview.merge_inputs(context, inputs)
	context.preferences.language = catalog.locale
	GuiPreview.merge_inputs(context.gui, catalog.get_meta(&"rendot_gui", {}))
	return context

func preview_context() -> Dictionary:
	var context: Dictionary = defaults.context.duplicate(true)
	context.merge(view.parameter_defaults, false)
	GuiPreview.merge_inputs(context, view.editor_preview_inputs)
	return context

func refresh_scene(context: Dictionary, dialogue := false) -> void:
	host.vm.variables = context
	host.vm.diagnostics.clear()
	host.vm.error = ""
	host.vm.ui_adjustments.state = defaults.adjustments.duplicate(true)
	view.state = {"preview": true, "locals": context, "captured_dialogue": dialogue}
	view.refresh(context)

func set_note(value: String, details := "") -> void:
	note.text = value
	note.tooltip_text = value if details.is_empty() else value + "\n" + details

func set_selected(control: Control) -> void:
	selected_control = control
	update_outline()

func update_outline() -> void:
	outline.visible = is_instance_valid(selected_control) and selected_control.is_visible_in_tree()
	if not outline.visible: return
	# A container can move an ancestor without emitting a rect signal on the control.
	var to_surface := surface.get_global_transform_with_canvas().affine_inverse()
	var bounds := to_surface * selected_control.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, selected_control.size)
	outline.position = bounds.position
	outline.size = bounds.size

func set_zoom(index: int) -> void:
	var mode := ScrollContainer.SCROLL_MODE_AUTO if index == 1 else ScrollContainer.SCROLL_MODE_DISABLED
	scroll.horizontal_scroll_mode = mode
	scroll.vertical_scroll_mode = mode
	canvas.custom_minimum_size = Vector2(viewport.size) if index == 1 else Vector2.ZERO
	if index == 1: center_selection.call_deferred()

func center_selection() -> void:
	update_outline()
	if not outline.visible: return
	var origin := outline.get_rect().get_center() - scroll.size * 0.5
	scroll.scroll_horizontal = roundi(maxf(0.0, origin.x))
	scroll.scroll_vertical = roundi(maxf(0.0, origin.y))

static func sample_fields(text: String, context: Dictionary) -> String:
	var fields := Substitution.new().fields(text)
	fields.reverse()
	for field: Dictionary in fields:
		if not field.conversions.is_empty() or not field.format.is_empty(): continue
		var value: Variant = context
		for name in field.expression.split("."):
			value = value.get(name) if value is Dictionary else null
		if value is String or value is int or value is float or value is bool:
			text = text.substr(0, field.start) + str(value) + text.substr(field.end)
	return text

func mount(scene: PackedScene, game_theme: Theme, path := NodePath("")) -> void:
	if full_screen: set_selected(null)
	if view != null:
		surface.remove_child(view)
		view.queue_free()
	view = null
	source_scene = scene
	source_module = path
	if scene == null: return
	var node := scene.instantiate()
	if not path.is_empty():
		var document := node
		node = GuiScene.take_module(document, path)
		document.free()
	if not node is NativeScreen:
		if node != null: node.free()
		return
	view = node
	host = Host.new()
	host.game_config = config
	host.design_size = Vector2(defaults.canvas_size) if config.use_source_canvas else config.design_size
	host.assets = defaults.assets
	host.images = defaults.images
	host.vm.variants = Array(defaults.variants)
	host.vm.service_values = defaults.service_values.duplicate(true)
	view.preview = true
	view.editor_preview = true
	view.player = host
	view.state = {"preview": true}
	surface.theme = game_theme
	viewport.size = Vector2i(host.design_size)
	if full_screen and scroll.horizontal_scroll_mode != ScrollContainer.SCROLL_MODE_DISABLED:
		canvas.custom_minimum_size = Vector2(viewport.size)
	surface.add_child(view)
	view.show()
	if view.anchor_left == view.anchor_right and view.anchor_top == view.anchor_bottom: view.size = host.design_size
	view.set_process(false)

func show_sample(entry: Dictionary, text: String, options: Array[String], game_theme: Theme, explanation: String) -> void:
	canvas.hide()
	var panel := sample.get_parent() as Control
	panel.theme = game_theme
	panel.show()
	for child in sample.get_children():
		sample.remove_child(child)
		child.queue_free()
	var lines := options
	if entry.kind != "choice": lines = [text]
	for line in lines:
		var item := Label.new()
		item.text = line
		item.text_direction = Control.TEXT_DIRECTION_AUTO
		item.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		sample.add_child(item)
	note.text = explanation
	note.show()
