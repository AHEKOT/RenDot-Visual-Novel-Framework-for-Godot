@tool
extends VBoxContainer
## Detached render surface inside the 2D editor; never edits the authored scene.
const NativeScreen = preload("res://addons/rendot/presentation/native_ui/screen.gd")
const GuiScene = preload("res://addons/rendot/presentation/native_ui/gui_scene.gd")
const Host = preload("res://addons/rendot/editor/gui_preview_host.gd")
var edited_scene: Control
var view: Control
var views: Array[Control] = []
var module_picker: OptionButton
var alongside: MenuButton
var host: RefCounted
var viewport: SubViewport
var surface: Control
var inputs: CodeEdit
var status: Label
var canvas: TextureRect
var caption: Label
var sample_text := ""
const Service = preload("res://addons/rendot/editor/project_service.gd")
const Defaults = preload("res://addons/rendot/editor/gui_preview_defaults.gd")

func _init() -> void:
	name = "GUIPreview"
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	custom_minimum_size = Vector2(0, 380)
	var toolbar := HBoxContainer.new()
	add_child(toolbar)
	caption = Label.new()
	caption.text = "Open a GUI scene in the 2D editor."
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	toolbar.add_child(caption)
	module_picker = OptionButton.new()
	module_picker.accessibility_name = "GUI module"
	module_picker.item_selected.connect(select_module)
	toolbar.add_child(module_picker)
	alongside = MenuButton.new()
	alongside.text = "Show Alongside"
	alongside.get_popup().hide_on_checkable_item_selection = false
	alongside.get_popup().id_pressed.connect(toggle_alongside)
	toolbar.add_child(alongside)
	var refresh := Button.new()
	refresh.text = "Update Preview"
	refresh.pressed.connect(update_preview)
	toolbar.add_child(refresh)
	var reset := Button.new()
	reset.text = "Reset Inputs"
	reset.pressed.connect(reset_inputs)
	toolbar.add_child(reset)
	var split := HSplitContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(split)
	canvas = TextureRect.new()
	canvas.custom_minimum_size = Vector2(480, 270)
	canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	canvas.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	canvas.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	split.add_child(canvas)
	var controls := VBoxContainer.new()
	controls.custom_minimum_size.x = 300
	controls.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_child(controls)
	var label := Label.new()
	label.text = "Sample inputs (Godot Dictionary)"
	controls.add_child(label)
	inputs = CodeEdit.new()
	inputs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	inputs.syntax_highlighter = CodeHighlighter.new()
	controls.add_child(inputs)
	status = Label.new()
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.custom_minimum_size.y = 40
	add_child(status)
	viewport = SubViewport.new()
	viewport.disable_3d = true
	viewport.gui_disable_input = true
	viewport.transparent_bg = false
	viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	add_child(viewport)
	surface = Control.new()
	surface.mouse_filter = Control.MOUSE_FILTER_IGNORE
	viewport.add_child(surface)
	surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	canvas.texture = viewport.get_texture()

func select_scene(scene: Node) -> void:
	edited_scene = scene as Control
	caption.text = str(scene.name) if edited_scene != null else "Open a GUI scene in the 2D editor."
	update_modules()
	reset_inputs()

func update_modules() -> void:
	var previous := selected_module()
	var popup := alongside.get_popup()
	var checked := []
	for index in popup.item_count:
		if popup.is_item_checked(index): checked.append(popup.get_item_metadata(index))
	module_picker.clear()
	popup.clear()
	module_picker.visible = edited_scene is GuiScene
	alongside.visible = module_picker.visible
	if not edited_scene is GuiScene: return
	for name: String in edited_scene.modules:
		var path: NodePath = edited_scene.modules[name]
		var module := edited_scene.get_node_or_null(path)
		if not module is NativeScreen: continue
		add_module(name, path, previous)
		popup.add_check_item(name)
		var index := popup.item_count - 1
		popup.set_item_metadata(index, path)
		popup.set_item_checked(index, path in checked)
		for folder in module.find_children("*", "Node", true, false):
			if not folder.has_meta(GuiScene.TEMPLATES): continue
			for template in folder.get_children():
				add_module(name + " / " + str(module.get_path_to(template)), edited_scene.get_path_to(template), previous)
	if module_picker.selected == -1 and module_picker.item_count > 0: module_picker.select(0)

func add_module(label: String, path: NodePath, previous: NodePath) -> void:
	module_picker.add_item(label)
	var index := module_picker.item_count - 1
	module_picker.set_item_metadata(index, path)
	if path == previous: module_picker.select(index)

func selected_module() -> NodePath:
	return module_picker.get_selected_metadata() if module_picker != null and module_picker.selected >= 0 else NodePath("")

func select_module(_index: int) -> void:
	var module := edited_scene.get_node_or_null(selected_module())
	if Engine.is_editor_hint() and module != null:
		var selection := EditorInterface.get_selection()
		selection.clear()
		selection.add_node(module)
		EditorInterface.inspect_object(module)
	reset_inputs()

func toggle_alongside(index: int) -> void:
	var popup := alongside.get_popup()
	popup.set_item_checked(index, not popup.is_item_checked(index))
	update_preview()

func refresh_visible_preview() -> void:
	if is_visible_in_tree() and is_instance_valid(edited_scene):
		update_modules()
		if inputs.text == sample_text: reset_inputs()
		else: update_preview()

func reset_inputs() -> void:
	var sample := {}
	var module: Control = edited_scene
	if edited_scene is GuiScene:
		module = edited_scene.get_node_or_null(selected_module()) as Control if not selected_module().is_empty() else null
	if is_instance_valid(module) and module is NativeScreen:
		sample = module.parameter_defaults.duplicate(true)
		var data := preview_defaults()
		if data != null:
			var available: Dictionary = data.context
			for screen in [module] + module.find_children("*", "Control", true, false):
				if not screen is NativeScreen: continue
				for path in screen.binding_inputs:
					if not path.is_empty() and path[0] not in ["gui", "config", "renpy", "audio", "build"] and available.has(path[0]):
						merge_inputs(sample, {path[0]: available[path[0]]})
		merge_inputs(sample, module.editor_preview_inputs)
	sample_text = var_to_str(sample)
	if sample_text != inputs.text: inputs.text = sample_text
	update_preview()

func update_preview() -> void:
	for rendered in views:
		surface.remove_child(rendered)
		rendered.queue_free()
	views.clear()
	view = null
	host = null
	if not is_instance_valid(edited_scene):
		status.text = "No GUI scene selected."
		return
	var overrides = str_to_var(inputs.text)
	if not overrides is Dictionary:
		status.text = "Inputs must be a Godot Dictionary."
		return
	var game := preload("res://addons/rendot/editor/bundled_fonts.gd").game_for_path(edited_scene.scene_file_path)
	surface.theme = game.interface_theme() if game != null else null
	host = Host.new()
	host.game_config = game
	if game != null: host.design_size = game.design_size
	var data := preview_defaults(game)
	if data != null:
		host.assets = data.assets
		host.images = data.images
		if game == null or game.use_source_canvas: host.design_size = Vector2(data.canvas_size)
		host.vm.variants = Array(data.variants)
		host.vm.service_values = data.service_values.duplicate(true)
		host.vm.ui_adjustments.state = data.adjustments.duplicate(true)
	if game != null:
		host.vm.service_values.merge(game.interface_preview_samples.get("services", {}), true)
		host.vm.service_results = game.interface_preview_samples.get("service_results", {})
	viewport.size = Vector2i(host.design_size)
	if edited_scene is GuiScene:
		var selection := selected_module()
		var popup := alongside.get_popup()
		for index in popup.item_count:
			var path: NodePath = popup.get_item_metadata(index)
			if path != selection and popup.is_item_checked(index):
				var alongside_view := copy_module(path)
				if alongside_view != null: views.append(alongside_view)
		if not selection.is_empty(): view = copy_module(selection)
	else:
		view = copy_control(edited_scene)
	if view != null: views.append(view)
	for rendered in views:
		render_view(rendered, data, overrides)
	status.text = ("Preview only · actions disabled" if host.vm.diagnostics.is_empty() else "\n".join(host.vm.diagnostics)) if not views.is_empty() else "Select a GUI module."

func copy_module(path: NodePath) -> Control:
	var source := edited_scene.get_node_or_null(path) as Control
	if source == null: return null
	var copy := copy_control(source)
	if copy == null: return null
	copy.set_meta(GuiScene.CAPTION_FILE, edited_scene.scene_file_path)
	copy.set_meta(GuiScene.CAPTION_PATH, str(path))
	GuiScene.prepare_view(copy)
	return copy

func copy_control(source: Control) -> Control:
	# Copy live editor nodes so unsaved Inspector overrides appear in the preview.
	var copy := source.duplicate(Node.DUPLICATE_SIGNALS | Node.DUPLICATE_GROUPS | Node.DUPLICATE_SCRIPTS) as Control
	if copy == null: return null
	for child in source.find_children("*", "", true, false):
		var target := copy.get_node_or_null(source.get_path_to(child))
		if target == null or child.owner == null: continue
		var original_owner: Node = child.owner
		target.owner = copy.get_node_or_null(source.get_path_to(original_owner)) if source.is_ancestor_of(original_owner) else copy
	return copy

func render_view(rendered: Control, data: Resource, overrides: Dictionary) -> void:
	var context: Dictionary = data.context.duplicate(true) if data != null else {}
	if rendered is NativeScreen:
		host.vm.service_values["CurrentScreenName"] = rendered.screen_name
		context.merge(rendered.parameter_defaults, false)
		merge_inputs(context, rendered.editor_preview_inputs)
		merge_inputs(context, overrides)
		host.vm.variables = context
		rendered.preview = true
		rendered.editor_preview = true
		rendered.player = host
		rendered.state = {"preview": true}
		host.ui_invalidated.connect(rendered.invalidate)
	surface.add_child(rendered)
	rendered.show()
	if rendered is NativeScreen and rendered.anchor_left == rendered.anchor_right and rendered.anchor_top == rendered.anchor_bottom: rendered.size = host.design_size
	rendered.set_process(false)
	if rendered is NativeScreen: rendered.refresh(context)
	else:
		for control in [rendered] + rendered.find_children("*", "Control", true, false):
			if control.has_method("render_preview"): control.render_preview(overrides)

func preview_defaults(game: Resource = null) -> Resource:
	if game == null:
		game = preload("res://addons/rendot/editor/bundled_fonts.gd").game_for_path(edited_scene.scene_file_path)
	if game == null: return Defaults.new().create({}, {})
	var root: String = game.resource_path.get_base_dir()
	var assets: Dictionary = Service.asset_index(game, root, true).assets
	var compiled := Service.StoryProgram.read(game.compiled_program)
	if compiled.is_empty():
		compiled["native_initialization"] = Service.StoryCatalogImport.records(game.characters, game.initial_state, [], game.settings)
	return Defaults.new().create(compiled, assets)

static func merge_inputs(target: Dictionary, values: Dictionary) -> void:
	for key in values:
		if values[key] is Dictionary and target.get(key) is Dictionary: merge_inputs(target[key], values[key])
		else: target[key] = values[key].duplicate(true) if values[key] is Dictionary or values[key] is Array else values[key]
