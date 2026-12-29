@tool
extends RefCounted
## One-time PackedScene/controller conversion. Build never calls this writer.
const Code = preload("res://addons/rendot/editor/gd_expression_writer.gd")
const FocusButton = preload("res://addons/rendot/presentation/native_ui/focus_button.gd")
const Binding = preload("res://addons/rendot/presentation/native_ui/control_binding.gd")
const Screen = preload("res://addons/rendot/presentation/native_ui/screen.gd")
const Repeater = preload("res://addons/rendot/presentation/native_ui/repeater.gd")
const StyleImport = preload("res://addons/rendot/editor/native_style_import.gd")
const ContentSlot = preload("res://addons/rendot/presentation/native_ui/content_slot.gd")
const ThemeImport = preload("res://addons/rendot/editor/native_theme_import.gd")
const NativeContainer = preload("res://addons/rendot/presentation/native_ui/container.gd")
const NativeLayout = preload("res://addons/rendot/presentation/native_ui/layout.gd")
const TextReveal = preload("res://addons/rendot/presentation/text_reveal.gd")
const Paragraph = preload("res://addons/rendot/presentation/native_ui/paragraph_style.gd")
const SegmentedBar = preload("res://addons/rendot/presentation/native_ui/segmented_bar.gd")
const ViewportImport = preload("res://addons/rendot/editor/native_viewport_import.gd")
const ScrollView = preload("res://addons/rendot/presentation/native_ui/viewport.gd")
const BarImport = preload("res://addons/rendot/editor/segmented_bar_import.gd")
const Appearance = preload("res://addons/rendot/presentation/native_ui/appearance.gd")
const Visual = preload("res://addons/rendot/presentation/native_ui/visual.gd")
var issues: Array = []
var warnings: Array = []
var artifacts: Array = []
var written_paths: Array[String] = []
var controllers := {}
var inline_styles := {}
var directory := ""
var serial := 0
var style_import: RefCounted
var screen_definitions: Dictionary = {}
var component_scenes: Dictionary = {}
var named_scenes: Dictionary = {}
var screen_paths: Dictionary = {}
var reserved_paths: Dictionary = {}
var scene_stack: Array[String] = []
var binding_writer := Code.new()
var drag_callbacks := preload("res://addons/rendot/editor/drag_callback_import.gd").new()
var screen_stack: Array[String] = []
var issue_keys: Dictionary = {}
var problem_count := 0
var localized_gui := {}
var localized_styles := {}
var history_tags: Variant
var theme_import: RefCounted
var image_definitions: Dictionary = {}
var character_style_names: Dictionary = {}
var source_program: Dictionary = {}
var preview_defaults: RefCounted
var movie_posters: Dictionary = {}
var call_aliases := {}

func convert(program: Dictionary, target_directory: String, assets: Dictionary = {}) -> Dictionary:
	source_program = program
	history_tags = static_history_tags(program) if not localized_gui.has("history_allow_tags") else null
	issues = []
	warnings = []
	issue_keys = {}
	problem_count = 0
	artifacts = []
	written_paths = []
	controllers.clear()
	serial = 0
	movie_posters.clear()
	directory = target_directory
	style_import = StyleImport.new()
	style_import.styles = program.get("styles", {})
	style_import.localized_styles = localized_styles
	var scene_styles := preload("res://addons/rendot/editor/style_capture.gd").prepare(program, localized_gui, assets, not localized_styles.is_empty())
	style_import.records = scene_styles.records
	for key in program.get("definitions", {}):
		if str(key).begins_with("gui."): style_import.bags.gui_names.append(str(key).trim_prefix("gui."))
	collect_gui_names(program.get("native_initialization", []))
	theme_import = ThemeImport.new()
	theme_import.assets = assets
	screen_definitions = program.get("screens", {}).duplicate(true)
	preload("res://addons/rendot/editor/style_parameters.gd").new().prepare(screen_definitions, program)
	preload("res://addons/rendot/editor/style_capture.gd").inline_typography(screen_definitions, scene_styles.declarations, scene_styles.fields)
	var about_content := {}
	if screen_definitions.has("about"):
		about_content = preload("res://addons/rendot/editor/about_content_import.gd").extract(screen_definitions.about)
	image_definitions = program.get("images", {})
	character_style_names = {}
	for record in program.get("native_initialization", []):
		var value: Dictionary = record.get("value", {}) if record.get("value") is Dictionary else {}
		if value.get("type") == "Call" and value.func.get("id") == "Character":
			for keyword in value.keywords:
				if str(keyword.arg).ends_with("_style") and keyword.value.get("type") == "Constant" and keyword.value.get("value") is String:
					character_style_names.get_or_add(str(keyword.arg).trim_suffix("_style"), []).append(keyword.value.value)
	component_scenes.clear()
	named_scenes.clear()
	screen_paths.clear()
	reserved_paths.clear()
	scene_stack.clear()
	screen_stack = []
	if DirAccess.dir_exists_absolute(directory):
		return {"scenes": {}, "issues": [{"severity": "error", "code": "gui-destination", "file": directory, "line": 1, "message": "GUI destination exists. Choose a new conversion directory."}], "artifacts": []}
	if DirAccess.make_dir_recursive_absolute(directory) != OK:
		return {"scenes": {}, "issues": [{"severity": "error", "code": "gui-destination", "file": directory, "line": 1, "message": "Cannot create GUI conversion directory."}], "artifacts": []}
	preview_defaults = preload("res://addons/rendot/editor/gui_preview_defaults.gd").new()
	theme_import.canvas_width = preview_defaults.create(program, assets).canvas_size.x
	for screen_name: String in screen_definitions:
		if not screen_name.is_valid_filename():
			problem(screen_definitions[screen_name][0], "Screen name must be a valid resource filename: " + screen_name)
			continue
		var folder := directory.path_join(screen_folder(screen_name))
		screen_paths[screen_name] = reserve_path(folder.path_join(screen_name))
		if DirAccess.make_dir_recursive_absolute(folder) != OK:
			problem(screen_definitions[screen_name][0], "Cannot create screen directory: " + folder)
	var scenes := {}
	for screen_name: String in screen_definitions:
		var scene := named_scene(screen_name)
		if scene != null: scenes[screen_name] = scene
	if not inline_styles.is_empty(): import_inline_styles()
	for style_name in style_import.styles:
		if not style_import.used.has(style_name):
			var records: Array = program.get("native_initialization", []).filter(func(record): return record.kind == "style" and record.name == style_name)
			var origin: Dictionary = records[0] if not records.is_empty() else {}
			warnings.append({"severity": "warning", "code": "native-gui-theme", "file": origin.get("file", ""), "line": origin.get("line", 1), "message": "Style has no references in the imported GUI; preserved in original source: " + str(style_name)})
	retain_registered_artifacts(scenes)
	var posters := []
	for texture in movie_posters.values():
		if texture != null and FileAccess.file_exists(texture.resource_path): posters.append(texture.resource_path)
	return {"about_content": about_content if scenes.has("about") else {}, "scene_style_properties": scene_styles.properties, "scene_gui_values": scene_styles.fields, "scenes": scenes, "issues": issues, "warnings": warnings, "artifacts": artifacts, "posters": posters, "transforms": published_transforms()}

# The history row owns a literal tag filter. A scripted or translated policy stays live.
func static_history_tags(program: Dictionary) -> Variant:
	var name := "gui.history_allow_tags"
	var values: Variant
	for record in program.get("native_initialization", []) + program.get("native_defaults", []):
		if record.get("target") is Dictionary and record.target.get("attr") == "history_allow_tags": return null
		if record.get("name") != name: continue
		var node: Dictionary = record.value
		if values != null or record.kind != "define" or record.has("guards") or node.get("type") not in ["Set", "List", "Tuple"]: return null
		if not node.elts.all(func(item): return item.get("type") == "Constant" and item.value is String): return null
		values = PackedStringArray(node.elts.map(func(item): return item.value))
	for instruction in program.get("instructions", []):
		if instruction.get("target") is Dictionary and instruction.target.get("attr") == "history_allow_tags": return null
	return values

func published_transforms() -> Array:
	var names := []
	for artifact in artifacts:
		var scene: PackedScene = load(artifact.scene)
		for name in preload("res://addons/rendot/editor/native_catalogs.gd").published_transforms(scene):
			if name not in names: names.append(name)
	return names

func collect_inline_styles(sources: Dictionary) -> void:
	inline_styles.clear()
	var tags := RegEx.create_from_string("\\{=([a-zA-Z_]\\w*)\\}")
	for path in sources:
		var source: String = sources[path]
		if not source.contains("{="): continue
		for row in preload("res://addons/rendot/language/source_document.gd").rows(source):
			for tag in tags.search_all(row.text.replace("{{", "\u0004")): inline_styles[tag.get_string(1)] = true

func import_inline_styles() -> void:
	var path := directory.get_base_dir().path_join("theme.tres")
	var theme: Theme
	for name in inline_styles:
		if not style_import.styles.has(name): continue
		if theme == null:
			theme = load(path) as Theme
			if theme == null:
				problem({}, "Cannot open the game theme for inline styles.")
				return
		var fields: Dictionary = style_import.resolve(name)
		theme_import.apply_inline(theme, name, fields)
		for error in style_import.errors + theme_import.errors:
			warnings.append({"severity": "warning", "code": "native-gui-theme", "file": path, "line": 1, "message": "Inline style " + name + ". " + error})
		style_import.errors.clear()
		theme_import.errors.clear()
	if theme != null and ResourceSaver.save(theme, path) != OK: problem({}, "Cannot write inline styles to " + path)

func retain_registered_artifacts(scenes: Dictionary) -> void:
	var retained := {}
	var pending: Array = scenes.values().map(func(scene): return scene.resource_path)
	while not pending.is_empty():
		var path: String = pending.pop_back()
		if retained.has(path): continue
		retained[path] = true
		for dependency in ResourceLoader.get_dependencies(path):
			var target: String = str(dependency).split("::")[-1]
			if target.begins_with(directory + "/") and not retained.has(target): pending.append(target)
	for path in written_paths:
		if not retained.has(path) and FileAccess.file_exists(path): DirAccess.remove_absolute(path)
	artifacts = artifacts.filter(func(artifact): return retained.has(artifact.scene))

func problem(node: Dictionary, message: String) -> void:
	var location: Array = node.get("location", ["", 1])
	problem_count += 1
	var key := JSON.stringify([location, message])
	if issue_keys.has(key): return
	issue_keys[key] = true
	issues.append({"severity": "error", "code": "native-gui", "file": location[0], "line": location[1], "message": message})

func text_adaptation(node: Dictionary, property: String, value: Dictionary) -> void:
	if property not in Appearance.TEXT_LAYOUT_KEYS: return
	var location: Array = node.get("location", ["", 1])
	var key := JSON.stringify([location, property, "adaptation"])
	if issue_keys.has(key): return
	issue_keys[key] = true
	var literal: bool = value.get("type") == "Constant"
	if literal and value.get("value") != null:
		if property.ends_with("layout") and value.value not in preload("res://addons/rendot/presentation/native_ui/text_breaks.gd").LAYOUTS:
			problem(node, "Unknown text layout: " + str(value.value)); return
		if property.ends_with("kerning") and not (value.value is int or value.value is float):
			problem(node, "Text kerning requires a number."); return
	if literal and (value.get("value") == null or property.ends_with("layout") and value.value in ["nobreak", "greedy"] or property.ends_with("kerning") and (value.value is int or value.value is float and value.value == roundf(value.value))): return
	if property.ends_with("layout") and node.get("widget") in ["text", "label", "textbutton"]: return
	var message := "This widget uses native Godot word wrapping. Use a text child for balanced lines." if property.ends_with("layout") else "Font spacing uses Godot FontVariation; fractional kerning is rounded to whole pixels."
	warnings.append({"severity": "warning", "code": "native-text-layout", "file": location[0], "line": location[1], "message": message})

func collect_gui_names(value) -> void:
	if value is Dictionary:
		if value.get("type") == "Attribute" and value.get("value", {}).get("type") == "Name" and value.value.id == "gui":
			if value.attr not in style_import.bags.gui_names: style_import.bags.gui_names.append(value.attr)
		for item in value.values(): collect_gui_names(item)
	elif value is Array:
		for item in value: collect_gui_names(item)

static func screen_folder(screen_name: String) -> String:
	match screen_name:
		"say", "choice", "nvl", "input", "bubble", "nvl_dialogue": return "dialogue"
		"main_menu", "game_menu", "save", "load", "file_slots", "history", "preferences", "about", "help": return "menus"
		"confirm", "quick_menu", "skip_indicator", "notify": return "overlays"
		_: return screen_name

func reserve_path(stem: String) -> String:
	var path := stem
	var index := 1
	while reserved_paths.has(path.to_lower()):
		index += 1
		path = stem + "_" + str(index)
	reserved_paths[path.to_lower()] = true
	return path

func named_scene(screen_name: String) -> PackedScene:
	if not screen_paths.has(screen_name): return null
	if not named_scenes.has(screen_name):
		var before := problem_count
		var scene := make_screen_family(screen_definitions[screen_name], screen_paths[screen_name], screen_name)
		named_scenes[screen_name] = scene if scene != null and problem_count == before else null
	return named_scenes[screen_name]

# Keep only image dependencies. Prediction must never run a screen controller,
# mount controls, evaluate a condition or dispatch an action.
static func prediction_value(value: Dictionary, hints: Dictionary, bindings: Dictionary) -> void:
	match value.get("type"):
		"Constant":
			var image = value.get("value")
			if image is String and not image.begins_with("#") and image not in hints.images: hints.images.append(image)
		"Name", "Attribute":
			var key := data_path(value)
			if bindings.has(key): prediction_value(bindings[key], hints, {})
			elif not key.is_empty() and key not in hints.inputs: hints.inputs.append(key)
		"IfExp":
			prediction_value(value.body, hints, bindings)
			prediction_value(value.orelse, hints, bindings)
		"Call":
			if value.func.get("id") not in ["Transform", "Image", "Frame", "Flatten", "Composite", "LiveComposite", "AlphaMask", "AlphaBlend", "ConditionSwitch", "ShowingSwitch"]: return
			for index in value.args.size():
				if value.func.id in ["ConditionSwitch", "ShowingSwitch"] and index % 2 == 0: continue
				prediction_value(value.args[index], hints, bindings)
			for item in value.keywords:
				if item.arg in ["child", "image", "mask", "filename"]: prediction_value(item.value, hints, bindings)

func prediction_nodes(nodes: Array, hints: Dictionary, bindings := {}, parents := []) -> void:
	for node in nodes:
		if node.type == "SLDisplayable":
			if node.widget == "add" and not node.args.is_empty(): prediction_value(node.args[0], hints, bindings)
			for key in ["idle", "hover", "selected_idle", "selected_hover", "insensitive", "ground", "background", "hover_background"]:
				if node.properties.has(key): prediction_value(node.properties[key], hints, bindings)
		elif node.type in ["SLIf", "SLShowIf"]:
			for entry in node.entries: prediction_nodes(entry[1].children, hints, bindings, parents)
		elif node.type == "SLUse" and node.target not in parents:
			for child in screen_definitions.get(node.target, []):
				if child.get("properties", {}).get("predict", {}).get("value") == false: continue
				var inputs := {}
				for parameter in child.parameters:
					if not parameter.required: inputs[parameter.name] = parameter.default
				var index := 0
				for argument in node.arguments:
					var key = argument[0]
					if key == null:
						if index >= child.parameters.size(): break
						key = child.parameters[index].name
						index += 1
					inputs[key] = bindings.get(data_path(argument[1]), argument[1])
				prediction_nodes(child.children, hints, inputs, parents + [node.target])
		if node.has("children"): prediction_nodes(node.children, hints, bindings, parents)

func make_scene(definition: Dictionary, stem: String, identifier: String, item: bool, component := false) -> PackedScene:
	var problems_before := problem_count
	var root: Control = Container.new()
	root.set_script(Screen)
	root.native_layout_enabled = true
	root.arrangement = NativeContainer.Mode.HORIZONTAL if item and definition.get("horizontal", false) else NativeContainer.Mode.VERTICAL if item else NativeContainer.Mode.OVERLAY if component else NativeContainer.Mode.FIXED
	if item and definition.has("item_arrangement"): root.arrangement = definition.item_arrangement
	if definition.has("inherited_arrangement"): root.arrangement = definition.inherited_arrangement
	root.layout_transparent = component or definition.get("layout_transparent", false)
	root.name = identifier.validate_node_name()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.screen_name = identifier
	if not item and not component and definition.get("properties", {}).get("predict", {}).get("value") != false:
		var hints := {"images": [], "inputs": []}
		prediction_nodes(definition.children, hints, {}, [identifier])
		if not hints.images.is_empty() or not hints.inputs.is_empty(): root.set_meta("rendot_prediction", {"": hints})
	root.theme = Theme.new()
	if item: root.spacing = Vector2.ONE * int(definition.get("item_separation", 0))
	var root_properties: Dictionary = definition.get("properties", {})
	var prefix: String = style_import.literal_string(root_properties.get("style_prefix"), "screen style prefix", definition.get("inherited_style_prefix", ""))
	for error in style_import.errors: problem(definition, error)
	style_import.errors.clear()
	for property in root_properties:
		if property == "predict" and value_type_is_bool(root_properties[property]): continue
		if property != "style_prefix": problem(definition, "Screen property requires native conversion: " + str(property))
	if not item:
		if not component: root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		root.screen_tag = str(definition.get("tag")) if definition.get("tag") != null else ""
		for parameter in definition.get("parameters", []):
			root.parameter_names.append(parameter.name)
			if parameter.required:
				root.required_parameters.append(parameter.name)
				continue
			var fallback: Dictionary = parameter.default.duplicate(true)
			if prepare_static_parameter(fallback):
				var evaluator := Code.Names.new()
				var value = evaluator.eval_node(fallback, {})
				if evaluator.error.is_empty() and preload("res://addons/rendot/language/native_api.gd").state_value_valid(value): root.parameter_defaults[parameter.name] = value
				else: problem(definition, "Invalid default for screen parameter %s. %s" % [parameter.name, evaluator.error if not evaluator.error.is_empty() else "Expected finite data."])
			else: problem(definition, "Computed screen parameter defaults require a native controller: " + str(parameter.name))
		for property in ["modal", "zorder"]:
			var expression: Dictionary = definition.get(property, {})
			if expression.get("type") == "Constant": root.set("is_modal" if property == "modal" else "z_index", expression.value)
			elif not expression.is_empty(): problem(definition, "Dynamic screen " + property + " requires a native lifecycle controller.")
	root.editor_preview_inputs = preview_samples(definition)
	var target: Dictionary = definition.get("item_target", {})
	var item_code: bool = target.get("type") not in [null, "Name"]
	if target.get("type") == "Name": root.item_variable = target.id
	root.set_meta("import_bindings", definition.get("declarative", false) or identifier == "choice" and simple_choice(definition.children) or identifier == "say" and passive_dialogue(definition.children))
	var code: Array[String] = []
	screen_stack.append(definition.get("name", identifier))
	scene_stack.append(stem)
	var previous_writer := binding_writer
	binding_writer = Code.new()
	binding_writer.call_aliases = call_aliases
	for key in definition.get("style_choices", {}):
		var choices: Array = definition.style_choices[key]
		root.editor_preview_inputs[key] = choices[0]
		var selector := binding_writer.expression({"type": "Name", "id": key})
		code.append("\tif " + selector + " not in " + JSON.stringify(choices) + ":")
		code.append("\t\tbinding_failure(" + JSON.stringify("Unknown style for screen parameter " + str(key) + ": ") + " + str(" + selector + "))")
		code.append("\t\treturn")
	for child in definition.children: materialize(child, root, root, code, prefix)
	root.remove_meta("import_bindings")
	screen_stack.pop_back()
	scene_stack.pop_back()
	var binding_inputs := binding_writer.inputs
	binding_writer = previous_writer
	if problem_count != problems_before: root.free(); return null
	# A shared system style must be available in every widget branch.
	# Initialize it before visibility conditions, not where first encountered.
	var style_initializers: Array = root.get_meta("rendot_style_initializers", [])
	code.assign(style_initializers + code)
	root.remove_meta("rendot_style_initializers")
	var scene_path := stem + ".tscn"
	written_paths.append(scene_path)
	var artifact := {"scene": scene_path, "source": definition.get("location", []), "screen": identifier}
	if root.theme.get_type_list().is_empty():
		root.theme = null
	else:
		root.theme.resource_name = identifier + " Theme"
	var binding_body := "\tpass\n" if code.is_empty() else "\n".join(code) + "\n"
	var controller_members := ""
	var tag_read := 'member_value(read_context(context, "gui"), "history_allow_tags")'
	if history_tags != null and binding_body.contains(tag_read):
		binding_body = binding_body.replace(tag_read, "Array(allowed_text_tags)")
		binding_inputs.erase(["gui", "history_allow_tags"])
		controller_members = "@export var allowed_text_tags := PackedStringArray(" + JSON.stringify(Array(history_tags)) + ")\n\n"
	var binding_tokens := RegEx.create_from_string(r'"(?:\\.|[^"\\])*"').sub(binding_body, "", true)
	var context_parameter := "context" if RegEx.create_from_string(r"\bcontext\b").search(binding_tokens) else "_context"
	var script_text := "@tool\nextends \"res://addons/rendot/presentation/native_ui/screen.gd\"\n\n" + controller_members
	script_text += "func _update_bindings(" + context_parameter + ": Dictionary) -> void:\n"
	if code.any(func(line): return line.contains("binding_value =")): script_text += "\tvar binding_value\n"
	script_text += binding_body
	if root.has_meta("rendot_drag_methods"):
		script_text += "".join(root.get_meta("rendot_drag_methods").values())
		root.remove_meta("rendot_drag_methods")
	if item_code:
		var writer := Code.new()
		var binding := writer.checked_assignments([definition.item_target], "value", "\t", "false")
		for error in writer.errors: problem(definition, error)
		script_text += "\nfunc bind_item(value, context: Dictionary) -> bool:\n" + "\n".join(binding) + "\n\treturn true\n"
	if not code.is_empty() or item_code:
		var generated: GDScript = controllers.get(script_text)
		if generated == null:
			generated = GDScript.new()
			generated.resource_name = identifier + " Controller"
			generated.source_code = script_text
			if generated.reload() != OK or not generated.can_instantiate():
				problem(definition, "Generated controller failed validation: " + identifier); root.free(); return null
			controllers[script_text] = generated
		root.binding_inputs = binding_inputs
		root.set_meta("rendot_checked_inputs", true)
		var inputs := {}
		for property in ["editor_preview_inputs", "binding_inputs", "screen_name", "parameter_names", "parameter_defaults", "required_parameters", "screen_tag", "is_modal", "native_layout_enabled", "arrangement", "spacing", "widget_style_library", "layout_transparent", "item_variable"]: inputs[property] = root.get(property)
		root.set_script(generated)
		for property in inputs: root.set(property, inputs[property])
		root.pointer_bindings = script_text.contains("ui.pointer_position") or script_text.contains("ui.focus_coordinates") or script_text.contains("GetTooltip") or script_text.contains("GetFocusRect") or script_text.contains('"focus":')
		artifact.controller = script_text
	var packed := PackedScene.new()
	var error := packed.pack(root)
	if error == OK: error = ResourceSaver.save(packed, scene_path)
	root.free()
	if error != OK: problem(definition, "Cannot save native scene: " + error_string(error)); return null
	artifacts.append(artifact)
	return load(scene_path)

func make_screen_family(definitions: Array, stem: String, identifier: String, component := false) -> PackedScene:
	var first_variant: Dictionary = definitions[0].get("variant", {})
	if definitions.size() == 1 and (first_variant.is_empty() or first_variant.get("type") == "Constant" and first_variant.get("value") == null):
		return make_scene(definitions[0], stem, identifier, false, component)
	var variants := {}
	var predictions := {}
	var inputs: Dictionary = {}
	var first := true
	var before := problem_count
	for index in definitions.size():
		var definition: Dictionary = definitions[index]
		var variant: Dictionary = definition.get("variant", {})
		if not variant.is_empty() and (variant.get("type") != "Constant" or variant.get("value") != null and not variant.get("value") is String):
			problem(definition, "Screen variant names require a literal string or None."); continue
		if variant.get("value") is String and variant.value.is_empty():
			problem(definition, "An empty source variant name requires a native controller; the selector reserves its empty key for the default."); continue
		var suffix := str(variant.value).validate_filename() if variant.get("value") != null else "default"
		var variant_path := reserve_path(stem + "_" + suffix)
		var packed := make_scene(definition, variant_path, identifier, false, component)
		if packed == null: continue
		var view := packed.instantiate()
		var signature := {}
		for key in ["parameter_names", "parameter_defaults", "required_parameters", "screen_tag"]: signature[key] = view.get(key)
		if first:
			inputs = signature
			first = false
		elif inputs != signature: problem(definition, "Screen variants with different parameters, defaults or tags require an explicit native controller.")
		var key := str(variant.value) if variant.get("value") != null else ""
		predictions[key] = view.get_meta("rendot_prediction", {}).get("", {})
		view.free()
		variants[key] = packed
	if variants.is_empty() or problem_count != before: return null
	var root := Container.new()
	root.set_script(preload("res://addons/rendot/presentation/native_ui/variant_screen.gd"))
	root.name = identifier.validate_node_name()
	root.screen_name = identifier
	root.native_layout_enabled = true
	root.layout_transparent = component
	root.arrangement = NativeContainer.Mode.OVERLAY if component else NativeContainer.Mode.FIXED
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if not component: root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for key in inputs: root.set(key, inputs[key])
	root.variants.assign(variants)
	if predictions.values().any(func(hints): return not hints.is_empty()): root.set_meta("rendot_prediction", predictions)
	var packed := PackedScene.new()
	var error := packed.pack(root)
	var path := stem + ".tscn"
	if error == OK: error = ResourceSaver.save(packed, path)
	root.free()
	if error != OK: problem(definitions[0], "Cannot save native screen variants: " + error_string(error)); return null
	written_paths.append(path)
	artifacts.append({"scene": path, "source": definitions[0].get("location", []), "screen": identifier, "variants": variants.keys()})
	return load(path)

func gd(node: Dictionary, source: Dictionary, condition := false) -> String:
	var writer := binding_writer
	writer.errors.clear()
	writer.call_aliases = call_aliases
	var result := writer.condition(node) if condition else writer.expression(node)
	for error in writer.errors: problem(source, error)
	return result

func available_name(root: Control, name: String) -> String:
	if name.is_empty(): name = "Widget"
	# These child paths are used by native layout and appearance behaviors.
	if name in ["Layout", "StateStyle", "Motion", "Typewriter", "RangeStyle", "ValueBinding", "AdjustmentX", "AdjustmentY", "Content"]:
		name += "Widget"
	var candidate := name
	var index := 1
	while root.get_node_or_null("%" + candidate) != null:
		index += 1
		candidate = name + str(index)
	return candidate

func widget_name(node: Dictionary) -> String:
	var role: String = str(node.properties.get("id", {}).get("value", ""))
	if role.is_valid_identifier():
		return {"namebox": "Namebox", "who": "SpeakerName", "what": "DialogueText", "window": "DialogueWindow"}.get(role, role.to_pascal_case())
	if node.widget == "textbutton" and not node.args.is_empty():
		var caption: Dictionary = node.args[0]
		if caption.get("type") == "Call" and caption.func.get("id") in ["_", "__", "_p"] and caption.args.size() == 1: caption = caption.args[0]
		if caption.get("value") is String:
			var name := str(caption.value).to_pascal_case()
			if name.length() <= 32 and name.is_valid_identifier(): return name + "Button"
	return {"vbox": "VBox", "hbox": "HBox", "textbutton": "TextButton", "imagebutton": "ImageButton", "add": "Image"}.get(node.widget, str(node.widget).to_pascal_case())

func attach(control: Control, parent: Control, root: Control, prefix: String) -> String:
	serial += 1
	control.name = available_name(root, prefix)
	control.mouse_filter = Control.MOUSE_FILTER_STOP if control is BaseButton or control is LineEdit or control is Range or control is ScrollContainer else Control.MOUSE_FILTER_IGNORE
	parent.add_child(control)
	control.owner = root
	control.unique_name_in_owner = true
	return "get_node(" + JSON.stringify("%" + str(control.name)) + ")"

static func data_path(expression: Dictionary) -> String:
	if expression.get("type") == "Name": return expression.id
	if expression.get("type") == "Attribute":
		var parent := data_path(expression.value)
		if not parent.is_empty(): return parent + "." + expression.attr
	return ""

static func simple_choice(children: Array) -> bool:
	if children.size() != 1: return false
	var node: Dictionary = children[0]
	if node.type == "SLDisplayable" and node.widget in ["vbox", "hbox", "fixed", "frame", "window"]:
		return simple_choice(node.children)
	if node.type != "SLFor" or not str(node.variable).is_valid_identifier() or data_path(node.iterable) != "items" or node.children.size() != 1: return false
	var row: Dictionary = node.children[0]
	if row.type != "SLDisplayable" or row.widget != "textbutton" or not row.children.is_empty() or row.args.size() != 1: return false
	return data_path(row.args[0]) == node.variable + ".caption" and data_path(row.properties.get("action", {})) == node.variable + ".action"

static func passive_dialogue(children: Array) -> bool:
	for node in children:
		match node.type:
			"SLIf", "SLShowIf":
				for entry in node.entries:
					if not passive_dialogue(entry[1].children): return false
			"SLDisplayable", "SLBlock":
				if not passive_dialogue(node.children): return false
			"SLPass": pass
			_: return false
	return true

static func widget_binding(control: Control, root: Control) -> Node:
	var binding := control.get_node_or_null("Binding")
	if binding == null:
		binding = Binding.new()
		binding.name = "Binding"
		control.add_child(binding)
		binding.owner = root
	return binding

func materialize(node: Dictionary, parent: Control, root: Control, code: Array[String], prefix := "") -> void:
	match node.type:
		"SLBlock", "SLScreen":
			for property in node.get("properties", {}): problem(node, "Conditional property requires native conversion: " + str(property))
			for child in node.children: materialize(child, parent, root, code, prefix)
			return
		"SLPass": return
		"SLDefault":
			code.append("\tdefault_local(context, " + JSON.stringify(node.variable) + ", func(): return " + gd(node.value, node) + ")")
			binding_writer.local_names[node.variable] = true
			return
		"SLUse":
			compose(node, parent, root, code, prefix)
			return
		"SLTransclude":
			var slot := ContentSlot.new()
			slot.arrangement = parent.arrangement if parent.has_method("controls") and parent.arrangement != NativeContainer.Mode.SIDE else NativeContainer.Mode.OVERLAY
			var reference := attach(slot, parent, root, "ContentSlot")
			code.append("\tupdate_content_slot(" + reference + ")")
			return
		"SLPython":
			var writer := binding_writer
			writer.errors.clear()
			writer.call_aliases = call_aliases
			serial += 1
			writer.effect_namespace = str(serial)
			var statements := writer.statements(node.body)
			code.append_array(statements)
			for error in writer.errors: problem(node, error)
			if statements.any(func(line): return line.contains("screen_audio_effect(")):
				var location: Array = node.get("location", ["", 1])
				warnings.append({"severity": "warning", "code": "native-screen-audio", "file": location[0], "line": location[1], "message": "Screen audio calls become native effects once per interaction, argument change or conditional re-entry; editor previews do not play them."})
			return
		"SLIf", "SLShowIf":
			if parent is NativeContainer and parent.arrangement == NativeContainer.Mode.GRID:
				if node.entries.any(func(entry): return visual_count(entry[1].children) != 1):
					problem(node, "A conditional grid branch must produce one native cell."); return
			var branches: Array[String] = []
			var clauses: Array[String] = []
			serial += 1
			var selection := "branch_selection_" + str(serial)
			code.append("\tvar " + selection + " := -1")
			var sample_pending := true
			var before := binding_writer.local_names
			var scopes := []
			for entry in node.entries:
				binding_writer.local_names = before.duplicate()
				var branch := NativeContainer.new()
				var sampled: Dictionary = ({"value": true} if entry[0] == null else preview_defaults.sample(entry[0])) if sample_pending else {}
				branch.visible = not sampled.is_empty() and preload("res://addons/rendot/language/value_operations.gd").truth(sampled.value)
				if branch.visible or sampled.is_empty(): sample_pending = false
				branch.layout_transparent = true
				branch.arrangement = parent.arrangement if is_flow(parent) else NativeContainer.Mode.OVERLAY
				branch.fill_available = not is_flow(parent)
				if is_flow(branch):
					var separation := root.theme.get_constant("separation", parent.theme_type_variation) if root.theme.has_constant("separation", parent.theme_type_variation) else 0
					branch.spacing = Vector2.ONE * separation
				var reference := attach(branch, parent, root, "Branch")
				var test := gd(entry[0], node, true) if entry[0] != null else "true"
				var index := branches.size()
				branches.append("\t" + reference + ".visible = " + selection + " == " + str(index))
				clauses.append("\telse:" if entry[0] == null and not clauses.is_empty() else "\t" + ("if " if clauses.is_empty() else "elif ") + test + ":")
				clauses.append("\t\t" + selection + " = " + str(index))
				var nested: Array[String] = []
				materialize(entry[1], branch, root, nested, prefix)
				scopes.append(binding_writer.local_names)
				for line in nested: clauses.append("\t" + line)
			if node.entries.is_empty() or node.entries.back()[0] != null: scopes.append(before)
			binding_writer.local_names = Code.common_locals(scopes)
			code.append_array(clauses)
			code.append_array(branches)
			return
		"SLFor":
			for property in node.get("properties", {}): problem(node, "Repeated property requires native conversion: " + str(property))
			var grid_parent: bool = parent is NativeContainer and parent.arrangement == NativeContainer.Mode.GRID
			if grid_parent and visual_count(node.children) != 1:
				problem(node, "A repeated grid item must produce one native cell."); return
			var parser := preload("res://addons/rendot/language/expression_parser.gd").new()
			var target: Dictionary = parser.parse("(" + str(node.variable) + ")")
			if not parser.error.is_empty(): problem(node, "Invalid item binding: " + parser.error); return
			var repeater := Repeater.new()
			var arrangement: int = parent.arrangement if parent.has_method("controls") else NativeContainer.Mode.OVERLAY
			repeater.arrangement = NativeContainer.Mode.OVERLAY if arrangement == NativeContainer.Mode.SIDE else arrangement
			repeater.layout_transparent = not grid_parent
			repeater.sibling_items = grid_parent
			if grid_parent: repeater.set_meta("rendot_repeat_anchor", true)
			var separation := root.theme.get_constant("separation", parent.theme_type_variation) if root.theme.has_constant("separation", parent.theme_type_variation) else 0
			repeater.spacing = Vector2.ONE * separation
			var reference := attach(repeater, parent, root, "Items")
			repeater.item_variable = node.variable
			var row_name := str(node.variable).to_snake_case() if str(node.variable).is_valid_identifier() and str(node.variable).length() > 1 else "item"
			if row_name == "item" and node.children.size() == 1 and node.children[0].get("widget") in ["button", "imagebutton", "textbutton"]: row_name = "button"
			var row_path := reserve_path(str(scene_stack.back()) + "_" + row_name)
			var row_definition := {"children": node.children, "location": node.get("location", []), "item_target": target, "inherited_style_prefix": prefix, "horizontal": arrangement == NativeContainer.Mode.HORIZONTAL, "item_arrangement": NativeContainer.Mode.OVERLAY if grid_parent or arrangement == NativeContainer.Mode.SIDE else arrangement, "item_separation": separation, "layout_transparent": not grid_parent}
			var declarative: bool = root.screen_name == "choice" and root.get_meta("import_bindings")
			row_definition["declarative"] = declarative
			if root.screen_name == "choice" and target.get("type") == "Name" and node.iterable.get("type") == "Name" and node.iterable.id == "items":
				var items: Array = root.editor_preview_inputs.get("items", [])
				if not items.is_empty(): row_definition.item_preview_inputs = {target.id: items[0]}
			repeater.item_scene = make_scene(row_definition, row_path, row_path.get_file(), true)
			if declarative: widget_binding(repeater, root).items_expression = "items"
			else: code.append("\t" + reference + ".synchronize(" + gd(node.iterable, node) + ", context, self)")
			return
		"SLDisplayable": pass
		_: problem(node, "Convert " + str(node.type) + " to a native component before registration."); return
	if node.widget in ["timer", "on", "key", "dismiss"]:
		materialize_event(node, parent, root, code)
		return
	if node.widget == "imagemap":
		materialize_image_map(node, parent, root, code, prefix)
		return
	materialize_widget(node, parent, root, code, prefix)

func materialize_image_map(node: Dictionary, parent: Control, root: Control, code: Array[String], prefix: String) -> void:
	var canvas := node.duplicate(true)
	canvas.widget = "fixed"
	var states := {}
	for key in ["ground", "idle", "hover", "selected_idle", "selected_hover", "insensitive", "selected_insensitive", "alpha"]:
		if canvas.properties.has(key):
			states[key] = canvas.properties[key]
			canvas.properties.erase(key)
	canvas.properties.erase("cache")
	if canvas.properties.has("auto"):
		var pattern = canvas.properties.auto.get("value")
		if not pattern is String or pattern.count("%s") != 1:
			problem(node, "Image map auto requires a literal pattern with one %s."); return
		for key in ["ground", "idle", "hover", "selected_idle", "selected_hover", "insensitive", "selected_insensitive"]:
			var path: String = pattern.replace("%s", key)
			if not states.has(key) and not ThemeImport.Catalog.resolve(theme_import.assets, path).is_empty(): states[key] = {"type": "Constant", "value": path}
		canvas.properties.erase("auto")
	var ground = states.get("ground", states.get("idle"))
	if ground == null: problem(node, "Image map requires ground or idle artwork."); return
	states["ground"] = ground
	for item in canvas.children:
		if item.get("widget") not in ["hotspot", "hotbar"]: continue
		if item.args.size() != 1 or item.args[0].get("type") not in ["Tuple", "List"] or item.args[0].elts.size() != 4 or not is_literal(item.args[0]):
			problem(item, "Image map regions require a literal (x, y, width, height)."); return
		var rect: Array = theme_import.literal(item.args[0])
		if not rect.all(func(n): return n is int) or rect[2] <= 0 or rect[3] <= 0:
			problem(item, "Image map regions require integer coordinates and positive dimensions."); return
		for i in 4: item.properties.get_or_add(["xpos", "ypos", "xsize", "ysize"][i], item.args[0].elts[i])
		item["map_region"] = Rect2(rect[0], rect[1], rect[2], rect[3])
		item["map_states"] = states
		if item.widget == "hotbar": item.widget = "vbar" if rect[3] > rect[2] else "bar"
	canvas.children.push_front({"type": "SLDisplayable", "widget": "add", "properties": {}, "children": [], "args": [ground], "location": node.location})
	materialize_widget(canvas, parent, root, code, prefix)

func key_expression(value: Dictionary, node: Dictionary) -> String:
	if is_literal(value) and not preload("res://addons/rendot/presentation/native_ui/screen_key.gd").valid(theme_import.literal(value)):
		problem(node, "A keysym must be a string, list of strings or None.")
	return gd(value, node)

func materialize_event(node: Dictionary, parent: Control, root: Control, code: Array[String]) -> void:
	if node.widget == "dismiss":
		if not node.properties.has("action") or node.properties.keys().any(func(key): return key not in ["action", "keysym", "activate_sound"]):
			problem(node, "Dismiss requires an action and optional keysym and activate_sound."); return
		var symbol := key_expression(node.properties.keysym, node) if node.properties.has("keysym") else '"rendot_dismiss"'
		var sound := gd(node.properties.activate_sound, node) if node.properties.has("activate_sound") else "null"
		code.append("\tbind_key(get_node(" + JSON.stringify("." if parent == root else "%" + str(parent.name)) + "), " + symbol + ", " + gd(node.properties.action, node) + ', true, ' + sound + ', "dismiss")')
		return
	if node.widget == "timer":
		if node.args.size() != 1 or not node.properties.has("action"):
			problem(node, "A timer requires a duration and action."); return
		for key in node.properties:
			if key not in ["action", "repeat"]: problem(node, "Timer property requires native conversion: " + str(key))
		var timer := preload("res://addons/rendot/presentation/native_ui/event_timer.gd").new()
		serial += 1
		timer.name = available_name(root, "Timer")
		parent.add_child(timer)
		timer.owner = root
		timer.unique_name_in_owner = true
		code.append("\tget_node(" + JSON.stringify("%" + str(timer.name)) + ").configure(" + gd(node.args[0], node) + ", " + (gd(node.properties.repeat, node) if node.properties.has("repeat") else "false") + ", " + gd(node.properties.action, node) + ", self)")
		return
	if node.widget in ["on", "key"]:
		if node.args.size() != 1 or not node.properties.has("action"):
			problem(node, "A screen event requires one event/key argument and an action."); return
		for key in node.properties:
			if key != "action" and not (node.widget == "key" and key in ["activate_sound", "capture"]): problem(node, "Event property requires native conversion: " + str(key))
		if node.widget == "key":
			var key_owner := parent
			while key_owner != root and not key_owner is BaseButton: key_owner = key_owner.get_parent() as Control
			var capture := gd(node.properties.capture, node) if node.properties.has("capture") else "true"
			var sound := gd(node.properties.activate_sound, node) if node.properties.has("activate_sound") else "null"
			code.append("\tbind_key(get_node(" + JSON.stringify("." if key_owner == root else "%" + str(key_owner.name)) + "), " + key_expression(node.args[0], node) + ", " + gd(node.properties.action, node) + ", " + capture + ", " + sound + ")")
		else:
			if node.args[0].get("type") != "Constant" or node.args[0].get("value") not in ["show", "hide"]:
				problem(node, "Lifecycle event requires native conversion: " + str(node.args[0])); return
			serial += 1
			code.append("\tbind_lifecycle(" + JSON.stringify(str(root.name) + ":" + str(serial)) + ", " + gd(node.args[0], node) + ", " + gd(node.properties.action, node) + ")")
		return

func create_widget(node: Dictionary, prefix: String) -> Dictionary:
	var control: Control
	var range_kind := ""
	var range_properties := {}
	var grid_dimensions: Array = []
	match node.widget:
		"bar", "vbar":
			var value: Dictionary = node.properties.get("value", {"type": "Constant", "value": 0})
			range_kind = "adjustment" if node.properties.has("adjustment") else str(value.func.get("id", "")) if value.get("type") == "Call" else "number" if value.get("type") == "Constant" and (value.get("value") is int or value.get("value") is float) else ""
			if range_kind not in ["StaticValue", "AnimatedValue", "VariableValue", "ScreenVariableValue", "LocalVariableValue", "DictValue", "FieldValue", "Preference", "SetCharacterVolume", "MixerValue", "AudioPositionValue", "XScrollValue", "YScrollValue", "number", "adjustment"]:
				if node.properties.has("range"): range_kind = "number"
				else:
					problem(node, "Bar value requires an explicit native value binding."); return {}
			if range_kind == "adjustment" and node.properties.has("value"): problem(node, "A bar cannot supply both value and adjustment."); return {}
			if range_kind == "SetCharacterVolume":
				var amount: Dictionary = value.args[1] if value.args.size() > 1 else {"type": "Constant", "value": null}
				for option in value.keywords:
					if option.arg == "volume": amount = option.value
				if amount.get("type") != "Constant" or amount.get("value") != null: problem(node, "Character volume Range requires its value to be omitted or None."); return {}
			if value.get("type") == "Call" and range_kind != "number":
				for option in value.keywords:
					if range_kind in ["XScrollValue", "YScrollValue"] and option.arg == "viewport": continue
					if option.arg not in (["mixer", "step", "force_step"] if range_kind == "MixerValue" else ["channel", "update_interval", "adjustable"] if range_kind == "AudioPositionValue" else ["voice_tag", "volume"] if range_kind == "SetCharacterVolume" else ["value", "range", "delay", "old_value"] if range_kind == "AnimatedValue" else ["value", "range"] if range_kind == "StaticValue" else ["range", "min", "max", "offset", "max_is_zero", "step", "force_step", "action"] if range_kind in ["VariableValue", "ScreenVariableValue", "LocalVariableValue", "DictValue", "FieldValue"] else ["range"]): problem(node, "Bar value option requires native conversion: " + str(option.arg))
			var vertical: bool = node.widget == "vbar"
			var bar_properties: Dictionary = style_import.properties(node.widget, node.properties, prefix)
			if bar_properties.has("bar_vertical"):
				if value_type_is_bool(bar_properties.bar_vertical): vertical = bar_properties.bar_vertical.value
			var scroll_value := range_kind in ["adjustment", "XScrollValue", "YScrollValue"]
			var range_style := ("v" if vertical else "") + ("scrollbar" if scroll_value else "slider" if range_kind in ["Preference", "SetCharacterVolume", "MixerValue"] else "bar")
			range_properties = bar_properties if range_style == node.widget else style_import.properties(range_style, node.properties, prefix)
			var passive := range_kind in ["StaticValue", "AnimatedValue", "number"]
			if BarImport.required(range_properties, passive, scroll_value, vertical):
				control = SegmentedBar.new()
				control.default_vertical = node.widget == "vbar"
				control.adjustable = not passive
			elif passive:
				control = ProgressBar.new()
				control.show_percentage = false
				if vertical: control.fill_mode = ProgressBar.FILL_BOTTOM_TO_TOP
			elif scroll_value:
				control = VScrollBar.new() if vertical else HScrollBar.new()
				control.focus_mode = Control.FOCUS_ALL
			else: control = VSlider.new() if vertical else HSlider.new()
			control.custom_minimum_size = Vector2(26, 220) if vertical else Vector2(220, 26)
		"vbox", "hbox", "fixed", "frame", "window", "grid", "side":
			control = NativeContainer.new()
			control.arrangement = {"vbox": NativeContainer.Mode.VERTICAL, "hbox": NativeContainer.Mode.HORIZONTAL, "fixed": NativeContainer.Mode.FIXED, "frame": NativeContainer.Mode.OVERLAY, "window": NativeContainer.Mode.OVERLAY, "grid": NativeContainer.Mode.GRID, "side": NativeContainer.Mode.SIDE}[node.widget]
			control.draw_panel = node.widget in ["frame", "window"]
			if node.widget == "side":
				if node.args.size() != 1: problem(node, "Side requires one positions argument."); control.free(); return {}
				if is_literal(node.args[0]):
					var positions := preload("res://addons/rendot/presentation/native_ui/layout_engine.gd").side_positions(theme_import.literal(node.args[0]))
					if positions.has("error"): problem(node, positions.error); control.free(); return {}
					control.side_positions = positions.positions
			if node.widget == "grid":
				if node.args.size() != 2 or node.args.any(func(value): return value.get("type") == "Constant" and (not value.get("value") is int or value.value <= 0)):
					problem(node, "Grid dimensions require positive integer columns and rows."); control.free(); return {}
				if node.args.all(func(value): return value.get("type") == "Constant"):
					control.columns = node.args[0].value
					control.rows = node.args[1].value
				else: grid_dimensions = node.args
		"transform":
			control = NativeContainer.new()
			control.arrangement = NativeContainer.Mode.OVERLAY
			if node.children.size() != 1: problem(node, "A screen transform requires one child.")
		"drag": control = preload("res://addons/rendot/presentation/native_ui/drag.gd").new()
		"draggroup": control = preload("res://addons/rendot/presentation/native_ui/drag_group.gd").new()
		"nearrect": control = preload("res://addons/rendot/presentation/native_ui/near_rect.gd").new()
		"null", "mousearea": control = Control.new()
		"text", "label":
			control = RichTextLabel.new()
			if node.widget == "label": control.set_meta("rendot_label", true)
			control.bbcode_enabled = true
			control.fit_content = true
			control.scroll_active = false
			# Unconstrained RichTextLabel wrapping requests zero width from a
			# flow container. Keep its natural width until a real bound exists.
			control.autowrap_mode = TextServer.AUTOWRAP_OFF
		"textbutton": control = Button.new()
		"hotspot":
			control = TextureButton.new()
			control.ignore_texture_size = true
			control.stretch_mode = TextureButton.STRETCH_SCALE
		"button", "imagebutton": control = preload("res://addons/rendot/presentation/native_ui/button.gd").new()
		"viewport", "vpgrid": control = ScrollView.new()
		"add":
			if node.args.size() != 1: problem(node, "Image requires one native texture resource."); return {}
			var spec: Dictionary = node.args[0]
			var alias := image_alias(spec)
			if spec.get("type") == "Call" and spec.func.get("type") == "Name" and spec.func.id == "Movie":
				if spec.get("keywords", []).any(func(keyword): return not is_literal(keyword.value)):
					problem(node, "Inline Movie properties require literals; live inputs need a native media binding."); return {}
				var values := preload("res://addons/rendot/editor/native_proxy_import.gd").new()
				for record in source_program.get("native_initialization", []): values.capture(record)
				var reader := preload("res://addons/rendot/editor/native_movie_import.gd").new()
				var descriptor := reader.read(spec, values)
				if not reader.error.is_empty(): problem(node, reader.error); return {}
				var movie := reader.visual(descriptor, source_program, theme_import)
				if movie == null: problem(node, "Movie requires a usable native video stream and complete poster textures."); return {}
				control = movie_slot(movie, node)
			elif spec.get("type") != "Constant" or image_definitions.has(str(spec.get("value", ""))):
				control = Visual.new(); control.compose_placement = true
				if alias.has("movie") and alias.get("native_ready", false):
					var movie := preload("res://addons/rendot/editor/native_movie_import.gd").visual(alias.movie, source_program, theme_import)
					if movie != null:
						control.free()
						control = movie_slot(movie, node)
					theme_import.errors.clear()
				elif alias.get("type") == "Constant" and alias.get("value") is String:
					control.source_texture = theme_import.resource(alias, "texture")
					theme_import.errors.clear()
			elif spec.get("value") is String and str(spec.value).begins_with("#"):
				control = ColorRect.new()
				control.color = Color(str(spec.value))
				node = node.duplicate(true)
				node.properties.merge({"xfill": {"type": "Constant", "value": true}, "yfill": {"type": "Constant", "value": true}}, false)
			else:
				control = TextureRect.new()
				control.texture = theme_import.resource(spec, "texture")
				control.stretch_mode = TextureRect.STRETCH_KEEP
				for error in theme_import.errors: problem(node, error)
				theme_import.errors.clear()
		"input":
			control = preload("res://addons/rendot/presentation/native_ui/input.gd").new()
			control.expand_to_text_length = true
			control.add_theme_constant_override("minimum_character_width", 0)
		_: problem(node, "Widget needs a native converter: " + str(node.widget)); return {}
	return {"control": control, "range_kind": range_kind, "range_properties": range_properties, "grid_dimensions": grid_dimensions}

func bind_widget_actions(node: Dictionary, control: Control, root: Control, reference: String, properties: Dictionary, image_states: Array, code: Array[String]) -> void:
	if control is BaseButton:
		var events: Array[String] = []
		for key in ["hover_sound", "activate_sound", "hovered", "unhovered"]:
			if properties.has(key): events.append(JSON.stringify(key) + ": " + gd(properties[key], node))
		if not events.is_empty(): code.append("\tbind_button_events(" + reference + ", {" + ", ".join(events) + "})")
		var path := data_path(properties.get("action", {}))
		if root.get_meta("import_bindings") and path == root.item_variable + ".action" and not properties.has("sensitive") and not properties.has("selected") and not properties.has("alternate"):
			widget_binding(control, root).action_expression = path
		else:
			var action := gd(properties.action, node) if properties.has("action") else "null"
			var enabled := gd(properties.sensitive, node) if properties.has("sensitive") else "true"
			var selected := gd(properties.selected, node) if properties.has("selected") else "null"
			code.append("\tbind_action(" + reference + ", " + action + ", " + enabled + ", " + selected + ")")
		if properties.has("alternate"):
			var shortcut := key_expression(properties.alternate_keysym, node) if properties.has("alternate_keysym") else "null"
			code.append("\tbind_alternate(" + reference + ", " + gd(properties.alternate, node) + ", " + shortcut + ")")
		if properties.has("keysym"):
			code.append("\tbind_key(" + reference + ", " + key_expression(properties.keysym, node) + ', null, true, null, "primary")')
	if node.widget == "imagebutton": code.append("\t" + reference + ".update_images({" + ", ".join(image_states) + "}, self)")
	if node.widget == "input":
		code.append("\t" + reference + ".configure(" + (gd(properties.value, node) if properties.has("value") else "null") + ", " + (gd(properties.default, node) if properties.has("default") else '\"\"') + ", " + (gd(properties.changed, node) if properties.has("changed") else "null") + ", self)")

func materialize_widget(node: Dictionary, parent: Control, root: Control, code: Array[String], prefix: String) -> void:
	var widget := create_widget(node, prefix)
	if widget.is_empty(): return
	var control: Control = widget.control
	var range_kind: String = widget.range_kind
	var grid_dimensions: Array = widget.grid_dimensions
	var properties: Dictionary = widget.range_properties if not range_kind.is_empty() else style_import.properties(node.widget, node.properties, prefix)
	var child_prefix: String = style_import.literal_string(node.properties.get("style_prefix"), "style prefix", prefix)
	var side := ViewportImport.make_side(self, node, properties, child_prefix, parent, root) if control is ScrollView else null
	var attachment := side if side != null else parent
	var crop_import := preload("res://addons/rendot/editor/native_crop_import.gd").new() if properties.has("at") else null
	var crop_ref := ""
	if crop_import != null and crop_import.parse(properties.at, source_program):
		if not crop_import.error.is_empty(): problem(node, crop_import.error)
		elif side != null: problem(node, "Wrap scrollbars in a frame before applying a crop.")
		else:
			attachment = crop_import.WindowClip.new()
			crop_ref = attach(attachment, parent, root, "Crop")
		properties = properties.duplicate()
		properties.erase("at")
	var reference := attach(control, attachment, root, widget_name(node))
	if side != null: ViewportImport.add_bars(control, side, root)
	if node.widget == "side": code.append("\tif not " + reference + ".configure_side(" + gd(node.args[0], node) + ", self): return")
	if control is Visual and not control.content_path.is_empty(): control.get_node(control.content_path).owner = root
	if not grid_dimensions.is_empty(): code.append("\tif not " + reference + ".configure_grid(" + gd(grid_dimensions[0], node) + ", " + gd(grid_dimensions[1], node) + ", self): return")
	if node.widget == "add" and control is Visual and control.content_path.is_empty():
		var portrait: bool = node.args[0].get("type") == "Call" and node.args[0].func.get("id") == "SideImage"
		var update := reference + (".update_portrait(" if portrait else ".update_value(") + gd(node.args[0], node) + ", self)"
		code.append("\t" + ("if not editor_preview: " if control.source_texture != null else "") + update)
	if node.get("about_field") == "about_team":
		code.append("\tbind_about_team(" + reference + ", context)")
	elif node.has("about_field"):
		code.append("\tif game_settings() != null: update_text(" + reference + ", game_settings()." + str(node.about_field) + ", context)")
	elif node.widget in ["text", "label", "textbutton"] and not node.args.is_empty():
		var caption: Dictionary = node.args[0]
		var path := data_path(caption)
		var substitute: Dictionary = node.properties.get("substitute", {})
		var widget_id = node.properties.get("id", {}).get("value")
		var direct_dialogue: bool = widget_id is String and widget_id == path and path in ["who", "what"] and path in root.parameter_names
		if root.get_meta("import_bindings") and (direct_dialogue or path == root.item_variable + ".caption") and (substitute.is_empty() or value_type_is_bool(substitute)):
			var binding := widget_binding(control, root)
			binding.text_expression = "who or ''" if path == "who" else path
			binding.substitute_text = substitute.get("value", true)
		elif caption.get("type") == "Call" and caption.func.get("id") in ["_", "__", "_p"] and caption.args.size() == 1 and caption.keywords.is_empty() and caption.args[0].get("type") == "Constant":
			control.text = str(caption.args[0].value)
			code.append("\tupdate_caption(" + reference + ", context, " + (gd(node.properties.substitute, node) if node.properties.has("substitute") else "true") + ")")
		elif caption.get("type") == "Constant" and not str(caption.value).contains("[") and not str(caption.value).contains("{"): control.text = str(caption.value)
		else:
			var extra := ", true" if path == root.item_variable + ".caption" else ""
			code.append("\tupdate_text(" + reference + ", " + gd(node.args[0], node) + ", context, " + (gd(node.properties.substitute, node) if node.properties.has("substitute") else "true") + extra + ")")
	if not range_kind.is_empty():
		for axis in 2:
			if properties.has("xsize" if axis == 0 else "ysize") or properties.has("xysize"):
				control.custom_minimum_size[axis] = 0
	var dialogue_style := system_styles(node, root)
	if not dialogue_style.is_empty():
		var role_properties: Dictionary = style_import.resolve_text(dialogue_style[0], control is RichTextLabel)
		properties.merge(role_properties, true)
		properties.merge(node.properties, true)
		properties.erase("style_prefix")
		properties.erase("style")
	if node.widget == "draggroup":
		if properties.has("min_overlap"):
			if is_literal(properties.min_overlap):
				var minimum = theme_import.literal(properties.min_overlap)
				if not minimum is int or minimum < 0: problem(node, "Drag group min_overlap requires a nonnegative integer.")
				else: control.min_overlap = minimum
			else: code.append("\t" + reference + ".configure_overlap(" + gd(properties.min_overlap, node) + ", self)")
			properties.erase("min_overlap")
		for child in node.children:
			if child.type == "SLDisplayable" and child.widget != "drag": problem(child, "A draggroup requires drag children.")
	elif node.widget == "drag":
		var drag = preload("res://addons/rendot/presentation/native_ui/drag.gd")
		var options := PackedStringArray()
		for field in drag.FIELDS + drag.EVENTS + drag.PREDICATES:
			if not properties.has(field): continue
			var argument: Dictionary = properties[field]
			properties.erase(field)
			if argument.get("type") == "Name" and (field in drag.EVENTS or field in drag.PREDICATES or field == "drag_offscreen"):
				var handler := drag_callbacks.bind(argument.id, field, root)
				if not handler.is_empty():
					options.append(JSON.stringify(field) + ": " + handler)
					continue
			if field in drag.FIELDS and is_literal(argument):
				var literal = theme_import.literal(argument)
				var issue: String = drag.option_error(field, literal)
				if not issue.is_empty(): problem(node, issue); continue
				if field not in ["drag_name", "drag_offscreen"]:
					control.set(field, literal)
					continue
			options.append(JSON.stringify(field) + ": " + gd(argument, node))
		code.append("\t" + reference + ".configure({" + ", ".join(options) + "}, self)")
	if node.widget == "nearrect":
		var near = preload("res://addons/rendot/presentation/native_ui/near_rect.gd")
		if not properties.has("rect") and not properties.has("focus"): problem(node, "nearrect requires rect or focus.")
		if node.children.size() != 1: problem(node, "nearrect requires one child.")
		var options := PackedStringArray()
		for field in near.FIELDS:
			if not properties.has(field): continue
			var argument: Dictionary = properties[field]
			if is_literal(argument):
				var literal = theme_import.literal(argument)
				if field == "rect" and not near.valid_rect(literal): problem(node, "Expected a rectangle with four coordinates.")
				if field == "preferred_side" and literal not in near.SIDES: problem(node, "Unknown nearrect side.")
			options.append(JSON.stringify(field) + ": " + gd(argument, node))
			properties.erase(field)
		code.append("\t" + reference + ".configure({" + ", ".join(options) + "}, self)")
	if node.widget == "mousearea":
		if properties.has("area"):
			var area: Dictionary = properties.area
			if area.get("type") not in ["List", "Tuple"] or area.elts.size() != 4:
				problem(node, "Mouse area requires (x, y, width, height).")
			else:
				for axis in 4: properties[["xpos", "ypos", "xsize", "ysize"][axis]] = area.elts[axis]
			properties.erase("area")
		code.append("\tbind_mouse_area(" + reference + ", " + (gd(properties.hovered, node) if properties.has("hovered") else "null") + ", " + (gd(properties.unhovered, node) if properties.has("unhovered") else "null") + ")")
		properties.erase("hovered")
		properties.erase("unhovered")
	if localized_styles.is_empty() or not (control is RichTextLabel or control is Button or control is LineEdit): properties.erase("language")
	elif properties.has("text_language"): properties.language = properties.text_language
	properties.erase("text_language")
	if control is RichTextLabel or control is Button or control is LineEdit:
		for key in ["text_font", "text_size"]:
			if properties.has(key):
				properties[key.trim_prefix("text_")] = properties[key]
				properties.erase(key)
	for key in ["font", "text_font"]:
		if properties.get(key, {}).get("type") == "Constant" and properties[key].get("value") == null: properties.erase(key)
	var ordinary_properties := properties.duplicate()
	var content_children: Array = preload("res://addons/rendot/editor/native_conditional_properties.gd").fold(node.children, properties)
	var styled_node := node.duplicate(true)
	for key in properties:
		if not ordinary_properties.has(key) or properties[key] != ordinary_properties[key]: styled_node.properties[key] = properties[key]
	prepare_system_widget(styled_node, control, root, reference, code)
	control.theme_type_variation = str(root.name) + "_" + str(control.name)
	if control is RichTextLabel:
		for kind in ["ruby", "altruby"]:
			var key: String = kind + "_style"
			if not properties.has(key): continue
			var value: Dictionary = properties[key]
			var style_name := ""
			if value.get("type") == "Attribute" and value.value.get("id") == "style":
				style_name = value.attr
			else: style_name = style_import.literal_string(value, key)
			if not style_name.is_empty():
				theme_import.apply_ruby(root.theme, control.theme_type_variation, kind, style_import.resolve(style_name))
			properties.erase(key)
	for error in style_import.errors: problem(node, error)
	style_import.errors.clear()
	if node.widget in ["viewport", "vpgrid"]:
		var scroll_bindings: Array = ViewportImport.apply(control, properties, node.properties, child_prefix, style_import, root.theme, theme_import)
		for binding in scroll_bindings:
			var entries: Array[String] = []
			for property in binding.properties: entries.append(JSON.stringify(property) + ": " + gd(binding.properties[property], node))
			code.append("\t" + reference + ".update_scrollbar(" + str(binding.axis) + ", {" + ", ".join(entries) + "}, " + str(binding.reserve).to_lower() + ", self)")
	var resource_input := properties.duplicate()
	var foreground_properties := {}
	for key in properties:
		if key == "foreground" or str(key).ends_with("_foreground"):
			if not (control is BaseButton or control is NativeContainer and control.draw_panel):
				problem(node, "Foreground requires a window, frame or button."); continue
			foreground_properties[key] = properties[key]
			resource_input.erase(key)
	if properties.has("font") and not is_literal(properties.font): resource_input.erase("font")
	if control is NativeContainer and control.draw_panel and properties.has("background"):
		var background: Dictionary = properties.background
		var texture_background: bool = background.get("type") == "Constant" and background.get("value") is String and not str(background.value).begins_with("#")
		var computed_background: bool = background.get("type") == "Call" and (background.func.get("id") not in ["Frame", "Solid", "RoundRect"] or not literal_resource(background)) or not background.get("type") in ["Call", "Constant"]
		if preload("res://addons/rendot/editor/style_capture.gd").texture_switch(background, theme_import.assets, image_definitions):
			make_background_variants(background, control, root, code, node)
			resource_input["background"] = {"type": "Constant", "value": null}
		elif texture_background or computed_background and not rounded_background(background):
			if properties.keys().any(func(key): return str(key).ends_with("_background")):
				problem(node, "Computed/image backgrounds combined with state backgrounds require a native visual-state binding.")
			var visual := Visual.new()
			visual.background = true
			visual.set_meta("rendot_background", true)
			var background_ref := attach(visual, control, root, "Background")
			if texture_background and not image_definitions.has(str(background.value)):
				visual.source_texture = theme_import.resource(background, "texture")
				for error in theme_import.errors: problem(node, error)
				theme_import.errors.clear()
			else: code.append("\t" + background_ref + ".update_value(" + gd(background, node) + ", self)")
			resource_input["background"] = {"type": "Constant", "value": null}
	var dynamic_boxes: Array[String] = []
	var box_keys: Array = preload("res://addons/rendot/presentation/native_ui/box_style.gd").BACKGROUNDS + ThemeImport.PADDING
	var bind_boxes := resource_input.keys().any(func(key): return key in box_keys and not literal_resource(resource_input[key]))
	var bound_box_keys: Array = []
	if bind_boxes:
		for key in box_keys:
			if not resource_input.has(key): continue
			dynamic_boxes.append(JSON.stringify(key) + ": " + gd(resource_input[key], node))
			resource_input.erase(key)
			bound_box_keys.append(key)
		code.append("\tupdate_boxes(" + reference + ", {" + ", ".join(dynamic_boxes) + "})")
	var resource_properties: Array = theme_import.apply(control, root.theme, resource_input)
	resource_properties.append_array(foreground_properties.keys())
	resource_properties.append_array(bound_box_keys)
	if not range_kind.is_empty():
		var range_import = preload("res://addons/rendot/editor/native_range_import.gd")
		var vertical_range: bool = control is VSlider or control is VScrollBar or control is ProgressBar and control.fill_mode == ProgressBar.FILL_BOTTOM_TO_TOP
		var skin_keys: Array = range_import.SKIN + ["xsize" if vertical_range else "ysize"]
		if control is SegmentedBar:
			resource_properties.append_array(BarImport.configure(self, control, properties, node, reference, code))
		elif properties.keys().any(func(key): return key in skin_keys and not literal_resource(properties[key])):
			var skin := preload("res://addons/rendot/presentation/native_ui/range_style.gd").new()
			skin.name = "RangeStyle"
			skin.vertical = vertical_range
			control.add_child(skin)
			skin.owner = root
			var skin_values: Array[String] = []
			for key in skin_keys:
				if properties.has(key): skin_values.append(JSON.stringify(key) + ": " + gd(properties[key], node))
			code.append("\t" + reference + ".get_node(\"RangeStyle\").configure({" + ", ".join(skin_values) + "}, self)")
			resource_properties.append_array(range_import.SKIN)
		else: resource_properties.append_array(range_import.apply(control, root.theme, properties, vertical_range, theme_import))
		var binding := preload("res://addons/rendot/presentation/native_ui/adjustment_binding.gd").new() if range_kind == "adjustment" else preload("res://addons/rendot/presentation/native_ui/range_binding.gd").new()
		binding.name = "ValueBinding"
		if range_kind != "adjustment": binding.value_kind = range_kind
		control.add_child(binding)
		binding.owner = root
		var range_value: Dictionary = node.properties.adjustment if range_kind == "adjustment" else node.properties.get("value", {"type": "Constant", "value": 0})
		if range_kind == "number" and properties.has("range"):
			binding.value_kind = "StaticValue"
			range_value = {"type":"Call", "func":{"type":"Name", "id":"StaticValue"}, "args":[range_value, properties.range], "keywords":[]}
		code.append("\t" + reference + ".get_node(\"ValueBinding\").configure(" + gd(range_value, node) + ", self" + (", " + gd(properties.sensitive, node) if range_kind == "adjustment" and properties.has("sensitive") else "") + ")")
	for error in theme_import.errors: problem(node, error)
	theme_import.errors.clear()
	bake_text_colors(control, root.theme, properties, resource_properties)
	var layout := NativeLayout.new()
	layout.name = "Layout"
	var computed_layout: Array[String] = []
	var appearance: Array[String] = []
	var viewport_options: Array[String] = []
	var image_states: Array[String] = []
	var focus_regions: Array[String] = []
	var has_motion := false
	var motion_selection := ""
	var grid_options := ScrollView.GRID_FIELDS
	for property in properties:
		if property in resource_properties: continue
		if not range_kind.is_empty() and property in ["value", "range", "adjustment", "bar_vertical", "bar_invert"]: continue
		if range_kind == "adjustment" and property == "sensitive": continue
		if control is BaseButton and property in ["action", "alternate", "keysym", "alternate_keysym", "sensitive", "selected", "hover_sound", "activate_sound", "hovered", "unhovered"]: continue
		if control is Button and not FocusButton.option(property).is_empty():
			var argument: Dictionary = properties[property]
			if is_literal(argument):
				var issue := FocusButton.option_error(property, theme_import.literal(argument))
				if not issue.is_empty(): problem(node, issue); continue
			if not control is FocusButton: control.set_script(FocusButton)
			var binding := focus_region(control, reference, property, argument, node)
			focus_regions.append(JSON.stringify(property) + ": " + binding)
			continue
		if property == "tooltip" and not (properties[property].get("type") == "Constant" and properties[property].value is String):
			code.append("\tbind_tooltip(" + reference + ", " + gd(properties[property], node) + ")")
			continue
		if property == "default_focus":
			var priority: Dictionary = properties[property]
			if priority.get("type") == "Constant" and priority.value != null and not (priority.value is bool or priority.value is int or priority.value is float):
				problem(node, "default_focus requires a Boolean or a numeric priority.")
			code.append("\tbind_default_focus(" + reference + ", " + gd(priority, node) + ")")
			continue
		if control is BaseButton and property in ["key_events", "hover_key_events"]:
			if value_type_is_bool(properties[property]): control.set_meta("rendot_" + str(property), properties[property].value)
			else: code.append("\t" + reference + ".set_meta(" + JSON.stringify("rendot_" + str(property)) + ", bool(" + gd(properties[property], node) + "))")
			continue
		if node.widget == "input" and property in ["value", "default", "changed"]: continue
		var value: Dictionary = properties[property]
		if property == "alt" and value.get("type") == "Constant":
			if not preload("res://addons/rendot/presentation/accessibility_text.gd").apply(control, value.get("value")): problem(node, "Alternative text requires a string or None.")
			continue
		if property in ["side_xfill", "side_yfill"] and node.widget in ["viewport", "vpgrid"] and value_type_is_bool(value) and value.value:
			continue # Native scroll containers stretch their scrollbar sides.
		if property == "size_group":
			if not (control is BaseButton or node.widget in ["window", "frame"]):
				problem(node, "Size groups require a window, frame or button."); continue
			if is_literal(value):
				var group = theme_import.literal(value)
				if group != null and not group is String: problem(node, "Size group names must be strings or None.")
				else: layout.properties[property] = group
			else: computed_layout.append(JSON.stringify(property) + ": checked_size_group(" + gd(value, node) + ")")
			continue
		if property == "first_spacing" and is_flow(control) or property in ["xspacing", "yspacing"] and node.widget == "grid":
			if value.get("type") == "Constant" and value.value != null and not value.value is int:
				problem(node, property + " requires an integer pixel distance or None.")
				continue
			appearance.append(JSON.stringify(property) + ": " + gd(value, node))
			continue
		if property == "box_reverse" and is_flow(control):
			if value_type_is_bool(value): control.box_reverse = value.value
			else: code.append("\t" + reference + ".box_reverse = bool(" + gd(value, node) + ")")
			continue
		if property == "order_reverse" and node.widget in ["fixed", "hbox", "vbox"]:
			if value_type_is_bool(value): control.order_reverse = value.value
			elif value.get("type") == "Constant": problem(node, "order_reverse requires a boolean.")
			else: code.append("\t" + reference + ".configure_order(" + gd(value, node) + ", self)")
			continue
		if property in ["box_wrap", "box_wrap_spacing"] and is_flow(control):
			if value.get("type") == "Constant":
				if property == "box_wrap" and not value.value is bool or property == "box_wrap_spacing" and not (value.value is int or value.value is float):
					problem(node, "Invalid flow property: " + property)
				else: control.set(property, value.value)
			else: code.append("\t" + reference + ".update_wrap({" + JSON.stringify(property) + ": " + gd(value, node) + "}, self)")
			continue
		if property in TextReveal.KEYS and control is RichTextLabel:
			if control.get_meta("rendot_system_widget", false) or property != "slow_cps": continue
			if value_type_is_bool(value) and not value.value:
				control.set_meta("rendot_instant", true)
				continue
			var typewriter := preload("res://addons/rendot/presentation/native_ui/typewriter.gd").new()
			typewriter.name = "Typewriter"
			control.add_child(typewriter)
			typewriter.owner = root
			var multiplier := gd(properties.slow_cps_multiplier, node) if properties.has("slow_cps_multiplier") else "1.0"
			var abortable := gd(properties.slow_abortable, node) if properties.has("slow_abortable") else "true"
			code.append("\t" + reference + ".get_node(\"Typewriter\").configure(" + gd(value, node) + ", self, " + multiplier + ", " + abortable + ")")
			continue
		if property == "at":
			var motion_import := preload("res://addons/rendot/editor/native_motion_import.gd").new()
			motion_import.program = source_program
			var selection := motion_import.selector(value)
			var inherited := []
			var has_position_tracks := false
			for clip_name in motion_import.library.get_animation_list():
				has_position_tracks = has_position_tracks or motion_import.library.get_animation(clip_name).get_meta("rendot_position_tracks", false)
				for channel in motion_import.library.get_animation(clip_name).get_meta("rendot_inherited_positions", []):
					if channel not in inherited: inherited.append(channel)
			for placement_property in properties:
				var destinations := preload("res://addons/rendot/language/property_conflicts.gd").destinations(placement_property)
				if not destinations.any(func(channel): return channel in inherited or str(channel).split("_")[-1] in inherited): continue
				if not is_literal(properties[placement_property]) or str(placement_property).contains("_"):
					motion_import.errors.append("Animated inherited GUI positions require constant widget placement; computed or state-dependent " + str(placement_property) + " needs native adaptation.")
			if has_position_tracks:
				if control is Visual:
					var supplied_placement := {}
					for placement_property in properties:
						if is_literal(properties[placement_property]): supplied_placement[placement_property] = theme_import.literal(properties[placement_property])
					var supplied_channels := NativeLayout.placement_channels(supplied_placement, false)
					if inherited.any(func(channel): return not supplied_channels.has(channel)):
						motion_import.errors.append("Interpolated inherited image positions require constant widget start coordinates; animated/dynamic child segment-start capture needs adaptation.")
				for placement_property in properties:
					var placement_value: Dictionary = properties[placement_property]
					if str(placement_property).ends_with("rotate") and (placement_value.get("type") != "Constant" or placement_value.get("value") != 0):
						motion_import.errors.append("GUI position tracks over rotated widget bounds require native adaptation: " + str(placement_property))
					if str(placement_property).ends_with("margin"):
						var margins = theme_import.literal(placement_value) if is_literal(placement_value) else null
						if not (margins is int or margins is float) or margins != 0:
							if not margins is Array or margins.size() not in [2, 4] or preload("res://addons/rendot/language/property_conflicts.gd").destinations(placement_property).size() != 4 or not margins.all(func(item): return (item is int or item is float) and item == 0):
								motion_import.errors.append("GUI position tracks wrapping outer widget margins require native adaptation: " + str(placement_property))
			for error in motion_import.errors: problem(node, error)
			for warning in motion_import.warnings:
				var location: Array = node.get("location", ["", 1])
				warnings.append({"severity": "warning", "code": "native-gui-motion", "file": location[0], "line": location[1], "message": warning})
			if motion_import.errors.is_empty():
				var motion := preload("res://addons/rendot/presentation/native_ui/motion.gd").new()
				motion.name = "Motion"
				motion.add_animation_library("", motion_import.library)
				control.add_child(motion)
				motion.owner = root
				motion.prepare_players(root)
				motion_selection = selection
				has_motion = true
			continue
		if property == "foreground" and value.get("type") == "Constant" and value.get("value") == null: continue
		if property == "min_width" and not control is RichTextLabel:
			problem(node, "min_width requires a text widget."); continue
		if property == "text_min_width":
			if not control is Button: problem(node, "text_min_width requires a text button."); continue
			if value.get("type") == "Constant":
				if not value.get("value") is int or value.value < 0: problem(node, "Text minimum width requires non-negative integer pixels.")
				else: layout.properties[property] = value.value
			else: computed_layout.append(JSON.stringify(property) + ": checked_text_minimum(" + gd(value, node) + ")")
			continue
		if property in ["outlines", "text_outlines"]:
			if not (control is RichTextLabel or control is Button or control is LineEdit): problem(node, "Text outlines require a text widget."); continue
			if is_literal(value):
				var resolved := preload("res://addons/rendot/presentation/native_ui/text_outline.gd").resolve(theme_import.literal(value), control is RichTextLabel)
				if resolved.has("error"): problem(node, resolved.error); continue
				for key in resolved.constants: root.theme.set_constant(key, control.theme_type_variation, resolved.constants[key])
				for key in resolved.colors: root.theme.set_color(key, control.theme_type_variation, resolved.colors[key])
				if control is RichTextLabel:
					var base_box: StyleBox = root.theme.get_stylebox("normal", control.theme_type_variation) if root.theme.has_stylebox("normal", control.theme_type_variation) else StyleBoxEmpty.new()
					root.theme.set_stylebox("normal", control.theme_type_variation, preload("res://addons/rendot/presentation/native_ui/text_outline.gd").text_box(base_box, resolved))
			else: appearance.append(JSON.stringify(property) + ": " + gd(value, node))
			continue
		if (control is Slider or control is SegmentedBar) and property == "sensitive":
			if value_type_is_bool(value): control.editable = value.value
			else: code.append("\t" + reference + ".editable = bool(" + gd(value, node) + ")")
			continue
		if property == "substitute" and node.widget in ["text", "label", "textbutton"]: continue
		if control is RichTextLabel and property in Paragraph.KEYS:
			if is_literal(value):
				var issue := Paragraph.error(property, theme_import.literal(value))
				if not issue.is_empty(): problem(node, issue); continue
			if property == "adjust_spacing" and not (value.get("type") == "Constant" and value.get("value") != true):
				var location: Array = node.get("location", ["", 1])
				warnings.append({"severity":"warning", "code":"native-text-layout", "file":location[0], "line":location[1], "message":"adjust_spacing True preserves fractional advances in Godot. Exact Ren'Py scaling at different drawable resolutions may vary."})
			appearance.append(JSON.stringify(property) + ": " + gd(value, node))
			continue
		if property == "adjust_spacing" and value.get("type") == "Constant" and value.get("value") == false: continue
		if node.widget == "imagebutton" and property in ["idle", "hover", "selected_idle", "selected_hover", "insensitive"]:
			if value.get("type") == "Constant" and value.get("value") is String and not image_definitions.has(value.value):
				control.image_states[property] = theme_import.resource(value, "texture")
				for error in theme_import.errors: problem(node, error)
				theme_import.errors.clear()
			else: image_states.append(JSON.stringify(property) + ": " + gd(value, node))
			continue
		if control is ScrollView and (property in ["draggable", "mousewheel", "pagekeys", "arrowkeys", "scrollbars", "xinitial", "yinitial", "child_size", "edgescroll"] or property == "side_spacing" and side != null or node.widget == "vpgrid" and (property == "allow_underfull" or property in grid_options)):
			if is_literal(value):
				var option = theme_import.literal(value)
				var issue := ScrollView.option_error(property, option)
				if not issue.is_empty(): problem(node, issue); continue
				control.options[property] = option
			else: viewport_options.append(JSON.stringify(property) + ": " + gd(value, node))
			continue
		if node.widget in ["viewport", "vpgrid"] and property in ["xadjustment", "yadjustment"]:
			var binding := preload("res://addons/rendot/presentation/native_ui/adjustment_binding.gd").new()
			binding.name = "AdjustmentX" if property == "xadjustment" else "AdjustmentY"
			binding.viewport_axis = 0 if property == "xadjustment" else 1
			control.add_child(binding)
			binding.owner = root
			code.append("\t" + reference + ".get_node(" + JSON.stringify(str(binding.name)) + ").configure(" + gd(value, node) + ", self)")
			continue
		if node.widget == "input" and property in ["length", "allow", "exclude", "mask"]:
			var target_property: String = {"length": "max_length", "allow": "allowed_characters", "exclude": "excluded_characters", "mask": "secret"}[property]
			code.append("\t" + reference + ".update_option(" + JSON.stringify(target_property) + ", " + gd(value, node) + ")")
			continue
		if property == "transpose" and node.widget == "grid":
			if value.get("type") == "Constant": control.transpose = bool(value.value)
			else: code.append("\t" + reference + ".transpose = bool(" + gd(value, node) + ")")
			continue
		if property in Appearance.TEXT_PLACEMENT_KEYS and not (control is Button or node.widget == "label"):
			problem(node, "Text placement requires a button or label: " + property); continue
		if property == "text_yalign" and node.widget != "label":
			problem(node, "Vertical text placement requires a label."); continue
		if property in ["text_xalign", "text_yalign"] and value.get("type") == "Constant" and value.get("value") != null and (not (value.value is int or value.value is float) or float(value.value) not in [0.0, 0.5, 1.0]):
			problem(node, "Native text alignment supports start (0.0), center (0.5) or end (1.0)."); continue
		if (property in Appearance.KEYS or property in Appearance.TEXT_LAYOUT_KEYS or property in Appearance.TEXT_PLACEMENT_KEYS) and not (property in ["size", "color", "spacing"] and value.get("type") == "Constant"):
			text_adaptation(node, property, value)
			appearance.append(JSON.stringify(property) + ": " + gd(value, node))
			continue
		if property in NativeLayout.GEOMETRY or property in NativeLayout.MARGINS:
			if value.get("type") == "NativeCanvasInset":
				layout.set("canvas_width_inset" if property == "xsize" else "canvas_height_inset", value.inset)
				continue
			if is_literal(value): layout.properties[property] = theme_import.literal(value)
			else: computed_layout.append(JSON.stringify(property) + ": " + gd(value, node))
			if control is TextureRect:
				control.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				control.stretch_mode = TextureRect.STRETCH_SCALE
			continue
		if property in ["xfit", "yfit"] and control is NativeContainer:
			if value.get("type") == "Constant": control.fit_content[0 if property == "xfit" else 1] = 1 if value.value else 0
			else: code.append("\t" + reference + ".fit_content[" + ("0" if property == "xfit" else "1") + "] = int(" + gd(value, node) + ")")
			continue
		var property_name: String = {"sensitive": "disabled", "xsize": "custom_minimum_size:x", "ysize": "custom_minimum_size:y", "width": "custom_minimum_size:x", "height": "custom_minimum_size:y", "xpos": "position:x", "ypos": "position:y", "default": "text", "tooltip": "tooltip_text"}.get(property, "")
		if not property_name.is_empty():
			if property in ["xsize", "ysize", "width", "height", "xpos", "ypos"] and (value.type != "Constant" or not value.value is int):
				problem(node, "Relative or computed " + property + " requires a native layout binding.")
				continue
			if value.type == "Constant": control.set_indexed(NodePath(property_name), not value.value if property == "sensitive" else value.value)
			else: code.append("\t" + reference + ".set_indexed(" + JSON.stringify(property_name) + ", " + ("not " if property == "sensitive" else "") + gd(value, node) + ")")
		elif property in ["size", "color", "spacing"] and value.type == "Constant":
			if property == "size":
				for key in ["normal_font_size", "bold_font_size", "italics_font_size", "bold_italics_font_size"] if control is RichTextLabel else ["font_size"]:
					root.theme.set_font_size(key, control.theme_type_variation, int(value.value))
			elif property == "color": root.theme.set_color("default_color" if control is RichTextLabel else "font_color", control.theme_type_variation, Color(str(value.value)))
			else:
				root.theme.set_constant("separation", control.theme_type_variation, int(value.value))
				if node.widget == "grid":
					root.theme.set_constant("h_separation", control.theme_type_variation, int(value.value))
					root.theme.set_constant("v_separation", control.theme_type_variation, int(value.value))
		elif property == "id":
			if value.type == "Constant": control.set_meta("rendot_id", value.value)
			else: code.append("\tset_widget_id(" + reference + ", " + gd(value, node) + ")")
		else: problem(node, "Property requires native conversion: " + str(node.widget) + "." + str(property))
	bind_widget_actions(node, control, root, reference, properties, image_states, code)
	if node.has("map_region"):
		var region := preload("res://addons/rendot/presentation/native_ui/image_map_region.gd").new()
		region.region = node.map_region
		region.name = "ImageMapRegion"
		control.add_child(region)
		region.owner = root
		var entries: Array[String] = []
		for key in node.map_states: entries.append(JSON.stringify(key) + ": " + gd(node.map_states[key], node))
		code.append("\t" + reference + ".get_node(\"ImageMapRegion\").configure({" + ", ".join(entries) + "}, self)")
	if node.get("atl") != null: problem(node, "Widget animation requires an AnimationPlayer or native controller.")
	if control is RichTextLabel:
		var bounds: Control = control
		while bounds != root:
			if bounds.custom_minimum_size.x > 0:
				control.autowrap_mode = TextServer.AUTOWRAP_WORD
				break
			bounds = bounds.get_parent() as Control
	var content := control
	if node.widget in ["viewport", "vpgrid"]:
		content = NativeContainer.new()
		content.arrangement = NativeContainer.Mode.GRID if node.widget == "vpgrid" else NativeContainer.Mode.VIEWPORT
		if node.widget == "vpgrid":
			if not properties.has("cols") and not properties.has("rows"):
				problem(node, "Viewport grid requires cols or rows.")
			elif grid_options.all(func(key): return not properties.has(key) or is_literal(properties[key])):
				var issue := ScrollView.configure_cells(content, control.options)
				if not issue.is_empty(): problem(node, issue)
				for key in grid_options: control.options.erase(key)
		content.name = "Content"
		content.mouse_filter = Control.MOUSE_FILTER_PASS
		control.add_child(content)
		content.owner = root
		if not viewport_options.is_empty(): code.append("\t" + reference + ".update_options({" + ", ".join(viewport_options) + "}, self)")
	for child in content_children: materialize(child, content, root, code, child_prefix)
	if node.widget == "vpgrid" and (properties.has("allow_underfull") or properties.has("rows") and properties.has("cols")):
		code.append("\t" + reference + ".validate_cells(self)")
	if node.widget == "side":
		if is_literal(node.args[0]) and content_children.all(func(child): return child.type == "SLDisplayable") and control.controls().size() != control.side_positions.size(): problem(node, "Side requires one visible child per position.")
		code.append("\tif not " + reference + ".validate_side(self): return")
	if not foreground_properties.is_empty():
		var foreground := preload("res://addons/rendot/presentation/native_ui/foreground.gd").new()
		foreground.set_meta("rendot_decoration", true)
		var foreground_ref := attach(foreground, control, root, "Foreground")
		if foreground_properties.values().all(literal_resource):
			for state in ThemeImport.BOX_STATES:
				for state_prefix in ThemeImport.PREFIXES[state]:
					if foreground_properties.has(state_prefix + "foreground"):
						foreground.state_boxes[state] = theme_import.box(foreground_properties[state_prefix + "foreground"], state)
						break
			for error in theme_import.errors: problem(node, error)
			theme_import.errors.clear()
		else:
			var entries: Array[String] = []
			for key in foreground_properties: entries.append(JSON.stringify(key) + ": " + gd(foreground_properties[key], node))
			code.append("\t" + foreground_ref + ".update_values({" + ", ".join(entries) + "}, self)")
	if not appearance.is_empty(): code.append("\tupdate_appearance(" + reference + ", {" + ", ".join(appearance) + "})")
	if not focus_regions.is_empty():
		code.append("\t" + reference + ".configure_focus_regions({" + ", ".join(focus_regions) + "}, self)")
	if node.widget == "textbutton": seed_button_theme(control, root.theme, properties)
	if node.properties.get("id", {}).get("value") in ["namebox", "window"] and not has_motion and computed_layout.is_empty():
		anchor_dialogue_widget(control, parent, root, layout)
	if has_motion or control is Visual and control.compose_placement or layout.canvas_width_inset >= 0 or layout.canvas_height_inset >= 0 or not layout.properties.is_empty() or not computed_layout.is_empty():
		var target := side if side != null else control
		target.add_child(layout)
		layout.owner = root
		var target_ref := reference + ".get_parent()" if side != null else reference
		if not computed_layout.is_empty(): code.append("\t" + target_ref + ".get_node(\"Layout\").update_values({" + ", ".join(computed_layout) + "})")
	else: layout.free()
	if has_motion: code.append("\t" + reference + ".get_node(\"Motion\").configure(" + motion_selection + ", self)")
	if not crop_ref.is_empty(): crop_import.mount(self, node, attachment, root, code, crop_ref)
	if control is RichTextLabel or control is NativeContainer and control.draw_panel:
		var state_style := preload("res://addons/rendot/presentation/native_ui/state_style.gd").new()
		state_style.name = "StateStyle"
		control.add_child(state_style)
		state_style.owner = root

	for data_type in Theme.DATA_TYPE_MAX:
		if not root.theme.get_theme_item_list(data_type, control.theme_type_variation).is_empty():
			root.theme.set_type_variation(control.theme_type_variation, control.get_class())
			return
	control.theme_type_variation = &""

static func bake_text_colors(control: Control, theme: Theme, properties: Dictionary, handled: Array) -> void:
	var colors := {}
	for key: String in properties:
		if not Appearance.COLORS.has(key.trim_prefix("text_")): continue
		var value: Dictionary = properties[key]
		if value.get("type") != "Constant" or not value.value is String or not Color.html_is_valid(value.value): return
		colors[key] = value.value
	handled.append_array(colors.keys())
	var palette := Appearance.normalized(colors)
	for key in palette:
		var color := Color.html(palette[key])
		if control is RichTextLabel:
			if key in ["color", "idle_color"]: theme.set_color("default_color", control.theme_type_variation, color)
			for state in Appearance.COLORS[key]:
				var suffix: String = {"font_color": "normal", "font_hover_color": "hover", "font_pressed_color": "pressed", "font_hover_pressed_color": "hover_pressed", "font_disabled_color": "disabled", "rendot_selected_disabled_color": "rendot_selected_disabled"}.get(state, "")
				if not suffix.is_empty(): theme.set_color("rendot_text_" + suffix, control.theme_type_variation, color)
		elif control is Button or control is LineEdit:
			for state in Appearance.COLORS[key]: theme.set_color(state, control.theme_type_variation, color)
			if control is LineEdit and key in ["color", "idle_color"]: theme.set_color("font_uneditable_color", control.theme_type_variation, color)

func anchor_dialogue_widget(control: Control, parent: Control, root: Control, layout: Node) -> void:
	if not parent.has_method("controls") or parent.arrangement not in [NativeContainer.Mode.FIXED, NativeContainer.Mode.OVERLAY]: return
	var props: Dictionary = layout.properties
	var width = NativeLayout.dimension(props, 0)
	var height = NativeLayout.dimension(props, 1)
	if not width is int or not height is int: return
	for key in props:
		if key not in NativeLayout.POSITIONS and key not in NativeLayout.POSITION_ALIASES and key not in ["xsize", "ysize", "xysize", "xoffset", "yoffset", "offset"]: return
	var slot := preload("res://addons/rendot/presentation/native_ui/dialogue_widget_slot.gd").new()
	slot.name = str(control.name) + "Area"
	slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var index := control.get_index()
	parent.add_child(slot)
	slot.owner = root
	parent.move_child(slot, index)
	control.owner = null
	control.reparent(slot, false)
	control.owner = root
	var extent := Vector2(width, height)
	for axis in 2:
		var zero := NativeLayout.placement(props, axis, 0, extent[axis])
		var unit := NativeLayout.placement(props, axis, 1, extent[axis])
		var edge := zero.x - zero.y + float(props.get("xoffset" if axis == 0 else "yoffset", 0)) + float(props.get("offset", [0, 0])[axis])
		control.set_anchor(axis, unit.x - zero.x)
		control.set_anchor(axis + 2, unit.x - zero.x)
		control.set_offset(axis, edge)
		control.set_offset(axis + 2, edge + extent[axis])
	layout.properties.clear()

func system_styles(node: Dictionary, root: Control) -> Array:
	var identifier: Dictionary = node.properties.get("id", {})
	var role := str(identifier.get("value", "")) if identifier.get("type") == "Constant" else str(identifier.get("attr", "")).trim_suffix("_id")
	if role not in ["who", "what", "window", "namebox"]: return []
	var mode := "nvl" if identifier.get("type") == "Attribute" else "bubble" if root.screen_name == "bubble" else "say"
	var style_names: Array = ["namebox"] if role == "namebox" else [mode + "_label"] if role == "who" else [mode + "_dialogue", mode + "_thought"] if role == "what" else [mode + "_window"]
	if mode == "bubble": style_names = ["bubble_" + role]
	style_names.append_array(character_style_names.get(role, []))
	if node.properties.has("style") and node.properties.style.get("type") == "Constant": style_names = [node.properties.style.value]
	return style_names

func prepare_system_widget(node: Dictionary, control: Control, root: Control, reference: String, code: Array[String]) -> void:
	var style_names := system_styles(node, root)
	if style_names.is_empty(): return
	if root.widget_style_library == null: root.widget_style_library = preload("res://addons/rendot/presentation/native_ui/style_library.gd").new()
	control.set_meta("rendot_system_widget", true)
	control.set_meta("rendot_preview_style", style_names[0])
	control.set_meta("rendot_scene_style", style_names[0])
	for style_name in style_names:
		if root.widget_style_library.styles.has(style_name): continue
		var values := {}
		var computed_values: Array[String] = []
		var resolved: Dictionary = style_import.resolve_text(style_name, control is RichTextLabel or control is Button or control is LineEdit)
		for key in resolved:
			var value: Dictionary = resolved[key]
			if key in TextReveal.KEYS and control is RichTextLabel:
				computed_values.append(JSON.stringify(key) + ": " + gd(value, node))
				continue
			if key not in NativeLayout.GEOMETRY and key not in NativeLayout.MARGINS and key not in Appearance.KEYS and key not in Appearance.TEXT_LAYOUT_KEYS and not (control is RichTextLabel and key in Paragraph.KEYS) and key not in ThemeImport.PADDING and key not in ["background", "adjust_spacing", "substitute"]:
				problem(node, "System widget style requires native conversion: " + style_name + "." + key); continue
			text_adaptation(node, key, value)
			if key == "adjust_spacing" and not control is RichTextLabel and not (value.get("type") == "Constant" and value.get("value") == false): problem(node, "System widget spacing adjustment requires adaptation: " + style_name); continue
			if key == "language" and localized_styles.is_empty() or value.get("type") == "NativeCanvasInset": continue
			if key in ["font", "text_font"] and value.get("type") == "Constant" and value.get("value") == null: continue
			if key == "background" and preload("res://addons/rendot/editor/style_capture.gd").texture_switch(value, theme_import.assets, image_definitions) and style_name == style_names[0]: continue
			if is_literal(value): values[key] = theme_import.literal(value)
			else: computed_values.append(JSON.stringify(key) + ": " + gd(value, node))
		var alternate: bool = style_name != style_names[0] or character_style_names.values().any(func(names): return style_name in names)
		root.widget_style_library.styles[style_name] = values if alternate else {}
		if not computed_values.is_empty():
			var initializers: Array = root.get_meta("rendot_style_initializers", [])
			initializers.append("\tupdate_style_values(" + JSON.stringify(style_name) + ", {" + ", ".join(computed_values) + "})")
			root.set_meta("rendot_style_initializers", initializers)
	var inline: Array[String] = []
	var authored := {}
	for key in node.properties:
		if key in ["id", "style_prefix", "at", "language", "text_language"]: continue
		if key == "style" or key in TextReveal.KEYS or not is_literal(node.properties[key]):
			inline.append(JSON.stringify(key) + ": " + gd(node.properties[key], node))
		else: authored[key] = theme_import.literal(node.properties[key])
	if not authored.is_empty():
		var widget_style = preload("res://addons/rendot/presentation/native_ui/widget_style.gd")
		var fixed: Dictionary = widget_style.normalized(authored)
		preload("res://addons/rendot/presentation/native_ui/color_states.gd").apply(fixed, fixed.duplicate())
		control.set_meta("rendot_local_style_keys", PackedStringArray(fixed.keys()))
	if not inline.is_empty(): code.append("\tbind_widget_inline(" + reference + ", {" + ", ".join(inline) + "})")

func make_background_variants(expression: Dictionary, control: Control, root: Control, code: Array[String], node: Dictionary) -> void:
	var artwork := Control.new()
	artwork.set_meta("rendot_background", true)
	attach(artwork, control, root, "Background")
	var selection := "background_variant_" + str(serial)
	code.append("\tvar " + selection + " := -1")
	var branches := {}
	for i in range(0, expression.args.size(), 2):
		var condition := preload("res://addons/rendot/language/expression_parser.gd").new()
		var predicate: Dictionary = condition.parse(expression.args[i].value)
		if not condition.error.is_empty(): problem(node, condition.error); return
		var image: Dictionary = expression.args[i + 1]
		var path: Dictionary = image.args[0] if image.type == "Call" else image
		var key := JSON.stringify(image)
		if not branches.has(key):
			var texture := TextureRect.new()
			texture.texture = theme_import.resource(path, "texture")
			if texture.texture == null: texture.free(); return
			var ref := attach(texture, artwork, root, str(path.value).get_file().get_basename().to_pascal_case().validate_node_name())
			var alignment := Vector2.ZERO
			for kw in image.get("keywords", []): alignment[0 if kw.arg == "xalign" else 1] = float(kw.value.value)
			var extent := texture.texture.get_size()
			texture.anchor_left = alignment.x
			texture.anchor_right = alignment.x
			texture.anchor_top = alignment.y
			texture.anchor_bottom = alignment.y
			texture.offset_left = -alignment.x * extent.x
			texture.offset_top = -alignment.y * extent.y
			texture.offset_right = (1.0 - alignment.x) * extent.x
			texture.offset_bottom = (1.0 - alignment.y) * extent.y
			texture.visible = branches.is_empty()
			branches[key] = {"index": branches.size(), "reference": ref}
		code.append("\tif " + selection + " == -1 and (" + gd(predicate, node) + "): " + selection + " = " + str(branches[key].index))
	for branch in branches.values(): code.append("\t" + branch.reference + ".visible = " + selection + " == " + str(branch.index))

func focus_region(control: FocusButton, reference: String, key: String, argument: Dictionary, node: Dictionary) -> String:
	if key.ends_with("focus_rect"): return gd(argument, node)
	var value := argument
	if value.get("type") == "Call" and value.func.get("id") == "Image" and value.args.size() == 1 and value.keywords.is_empty():
		value = value.args[0]
	var alias := image_alias(value)
	if not alias.is_empty() and alias.has("type"): value = alias
	if value.get("type") == "Call" and value.func.get("id") == "Frame" and not value.args.is_empty():
		var source := image_alias(value.args[0])
		if source.has("type"):
			value = value.duplicate(true)
			value.args[0] = source
	# A literal mask is an editable StyleBox. State filename expansion and
	# live property expressions are resolved with the other screen bindings.
	var texture: bool = value.get("type") == "Constant" and value.get("value") is String
	var constructor: bool = value.get("type") == "Call" and value.func.get("id") in ["Frame", "Solid", "RoundRect"]
	if value.get("type") == "Call" and not constructor and literal_resource(value):
		problem(node, "This focus mask requires a native hit-test binding: " + str(value.func.get("id", "call")))
		return "null"
	var path = value.value if texture else value.args[0].get("value") if constructor and not value.args.is_empty() else null
	if (texture or constructor) and literal_resource(value) and not (path is String and path.contains("[prefix_]")):
		var box: StyleBox = theme_import.box(value)
		for error in theme_import.errors: problem(node, error)
		theme_import.errors.clear()
		if box == null: return "null"
		control.focus_boxes[key] = box
		return reference + ".focus_boxes[" + JSON.stringify(key) + "]"
	return gd(value, node)

func image_alias(expression: Dictionary) -> Dictionary:
	var visited := {}
	while expression.get("type") == "Constant" and expression.get("value") is String and image_definitions.has(expression.value):
		var name: String = expression.value
		if visited.has(name): return {}
		visited[name] = true
		var definition: Dictionary = image_definitions[name]
		if definition.has("movie"): return definition
		expression = definition.expression if definition.get("expression") is Dictionary else {}
	return expression if not visited.is_empty() else {}

func movie_slot(movie: Control, source: Dictionary) -> Control:
	if movie.stream != null and movie.start_texture == null:
		var stream_path: String = movie.stream.resource_path
		var key := stream_path + str([movie.side_mask, movie.oversample])
		if not movie_posters.has(key):
			var path := directory.path_join("poster-" + key.sha256_text().left(16) + ".res")
			var texture := preload("res://addons/rendot/editor/ffmpeg_tools.gd").movie_poster(stream_path, path, movie.side_mask, movie.movie_size())
			movie_posters[key] = texture
			if texture != null: written_paths.append(path)
			else:
				var location: Array = source.get("location", ["", 1])
				warnings.append({"severity": "warning", "code": "native-movie-preview", "file": location[0], "line": location[1], "message": "Could not capture the first frame for the editor. Configure FFmpeg or provide a Movie start_image."})
		movie.start_texture = movie_posters[key]
	var slot := Visual.new()
	slot.compose_placement = true
	slot.content_path = NodePath("Movie")
	slot.add_child(movie)
	return slot

func seed_button_theme(button: Control, theme: Theme, properties: Dictionary) -> void:
	var variation := button.theme_type_variation
	var size = preview_defaults.appearance_sample(properties.get("text_size", properties.get("size", {})))
	if size is int and size > 0: theme.set_font_size("font_size", variation, size)
	var color = preview_defaults.appearance_sample(properties.get("text_idle_color", properties.get("idle_color", {})))
	if color is String and Color.html_is_valid(color): theme.set_color("font_color", variation, Color.html(color))
	var font_name = preview_defaults.appearance_sample(properties.get("text_font", properties.get("font", {})))
	if font_name is String:
		var font := theme_import.resource({"type": "Constant", "value": font_name}, "font") as Font
		if font != null: theme.set_font("font", variation, font)
		theme_import.errors.clear()

static func is_flow(control: Control) -> bool:
	return (control is NativeContainer or control is Screen and control.native_layout_enabled) and control.arrangement in [NativeContainer.Mode.HORIZONTAL, NativeContainer.Mode.VERTICAL]

static func is_literal(value: Dictionary) -> bool:
	if value.get("type") == "Constant": return true
	if value.get("type") in ["Tuple", "List"]: return value.elts.all(is_literal)
	return false

# Only materialize data and inert descriptors. A call with literal arguments can
# still be a service, so never invoke a controller or look up game state here.
static func prepare_static_parameter(value: Dictionary) -> bool:
	match value.get("type"):
		"Constant": return true
		"Tuple", "List": return value.elts.all(prepare_static_parameter)
		"Dict": return value.keys.all(func(key): return key.get("type") == "Constant" and key.get("value") is String) and value.values.all(prepare_static_parameter)
		"UnaryOp": return value.op.type in ["UAdd", "USub"] and value.operand.get("type") == "Constant"
		"Call":
			if value.func.get("type") != "Name": return false
			var name: String = value.func.id
			if name not in Code.Names.CONSTRUCTORS or name in preload("res://addons/rendot/language/call_contracts.gd").UNSUPPORTED: return false
			if name in ["Gallery", "MusicRoom", "Character", "Function"] or name in Code.Names.InputValues.KINDS: return false
			if name == "Return":
				if not value.keywords.is_empty():
					if not value.args.is_empty() or value.keywords.size() != 1 or value.keywords[0].arg != "value": return false
					value.args.append(value.keywords[0].value)
					value.keywords.clear()
				# Ren'Py's Return(None) ends a called screen with True.
				if value.args.is_empty() or value.args.size() == 1 and value.args[0].get("type") == "Constant" and value.args[0].get("value") == null:
					value.args = [{"type": "Constant", "value": true}]
			return value.args.all(prepare_static_parameter) and value.keywords.all(func(keyword): return prepare_static_parameter(keyword.value))
	return false

static func rounded_background(value: Dictionary) -> bool:
	if value.get("type") == "IfExp": return rounded_background(value.body) or rounded_background(value.orelse)
	if value.get("type") == "NativeStyleValue": return rounded_background(value.expression)
	return value.get("type") == "Call" and value.func.get("id") == "RoundRect"

static func literal_resource(value: Dictionary) -> bool:
	if is_literal(value): return true
	return value.get("type") == "Call" and value.get("args", []).all(literal_resource) and value.get("keywords", []).all(func(keyword): return literal_resource(keyword.value))

static func value_type_is_bool(value: Dictionary) -> bool:
	return value.get("type") == "Constant" and value.get("value") is bool

static func visual_count(nodes: Array) -> int:
	var count := 0
	for node in nodes:
		if node.type in ["SLBlock", "SLScreen"]: count += visual_count(node.children)
		elif node.type in ["SLIf", "SLShowIf"]:
			var largest := 0
			for entry in node.entries: largest = maxi(largest, visual_count(entry[1].children))
			count += largest
		elif node.type in ["SLUse", "SLFor", "SLTransclude"]: return -10000
		elif node.type == "SLDisplayable" and node.widget not in ["on", "key", "timer"]: count += 1
	return count

func compose(node: Dictionary, parent: Control, root: Control, code: Array[String], prefix: String) -> void:
	var target: String = node.target
	if screen_stack.has(target):
		problem(node, "Recursive screen composition: " + " -> ".join(screen_stack + [target])); return
	var definitions: Array = screen_definitions.get(target, [])
	if definitions.is_empty():
		problem(node, "Included screen has no definition: " + target); return
	var definition: Dictionary = definitions[0]
	if not screen_paths.has(target):
		problem(node, "Invalid included screen name: " + target); return
	var argument_error := preload("res://addons/rendot/runtime/screen_inputs.gd").error(definition.get("parameters", []), node.arguments)
	if not argument_error.is_empty(): problem(node, target + ": " + argument_error); return
	var arguments := {}
	var position := 0
	var parameters: Array = definition.get("parameters", [])
	for argument in node.arguments:
		var key = argument[0]
		if key == null:
			if position >= parameters.size(): problem(node, "Too many positional inputs for screen " + target); return
			key = parameters[position].name
			position += 1
		if arguments.has(key): problem(node, "Duplicate screen input: " + str(key)); return
		if not parameters.any(func(parameter): return parameter.name == key): problem(node, "Unknown screen input: " + str(key)); return
		arguments[key] = gd(argument[1], node)
	for parameter in parameters:
		if parameter.required and not arguments.has(parameter.name): problem(node, "Missing screen input: " + str(parameter.name)); return
	var parent_arrangement: int = parent.arrangement if parent.has_method("controls") else NativeContainer.Mode.OVERLAY
	if parent_arrangement == NativeContainer.Mode.SIDE: parent_arrangement = NativeContainer.Mode.OVERLAY
	# The reusable root's layout changes on the instance. A top-level flow-sensitive
	# statement also bakes its parent's arrangement into its children at import.
	var same_style := prefix.is_empty() or definitions.all(func(d): return d.get("properties", {}).has("style_prefix"))
	var independent_layout: bool = definition.children.all(func(child):
		return child.type in ["SLDefault", "SLPass", "SLPython", "SLDisplayable"] and child.get("properties", {}).get("id", {}).get("value") not in ["namebox", "window"])
	var share := definitions.size() == 1 and definition.get("variant", {}).get("value") == null and same_style and (parent_arrangement == NativeContainer.Mode.FIXED or independent_layout)
	var packed: PackedScene
	if share:
		packed = named_scene(target)
	else:
		var key := target + ":" + prefix + ":" + str(parent_arrangement)
		if not component_scenes.has(key):
			var component_definitions := definitions.duplicate(true)
			for component_definition in component_definitions:
				component_definition["inherited_style_prefix"] = prefix
				component_definition["inherited_arrangement"] = parent_arrangement
			var suffix := str(NativeContainer.Mode.keys()[parent_arrangement]).to_lower()
			if not prefix.is_empty(): suffix += "_" + prefix.validate_filename()
			var stem := reserve_path(str(screen_paths[target]) + "_" + suffix)
			var before := problem_count
			var scene := make_screen_family(component_definitions, stem, target, true)
			component_scenes[key] = scene if scene != null and problem_count == before else null
		packed = component_scenes[key]
	if packed == null:
		problem(node, "Included screen requires adaptation: " + target); return
	var component := packed.instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE) as Control
	if share:
		component.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
		component.arrangement = parent_arrangement
		component.layout_transparent = true
	if node.get("block") != null:
		var content_definition: Dictionary = node.block.duplicate(true)
		content_definition["inherited_style_prefix"] = prefix
		var content_path := reserve_path(str(scene_stack.back()) + "_content")
		component.content_scene = make_scene(content_definition, content_path, content_path.get_file(), false, true)
	var reference := attach(component, parent, root, target.to_pascal_case())
	var entries: Array[String] = []
	for name in arguments: entries.append(JSON.stringify(name) + ": " + arguments[name])
	code.append("\tupdate_component(" + reference + ", {" + ", ".join(entries) + "}, context)")

func preview_samples(definition: Dictionary) -> Dictionary:
	if definition.has("item_preview_inputs"): return definition.item_preview_inputs
	var samples := {}
	var common := {"who": "Guide", "what": "There is a light beyond the trees.", "items": [{"caption": "Follow the path", "action": {"constructor": "NullAction", "args": [], "kwargs": {}}}, {"caption": "Wait here", "action": {"constructor": "NullAction", "args": [], "kwargs": {}}}], "prompt": "Your name?", "message": "Continue?", "yes_action": {"constructor": "NullAction", "args": [], "kwargs": {}}, "no_action": {"constructor": "NullAction", "args": [], "kwargs": {}}, "title": "Menu"}
	for row in common.items: row.merge({"chosen": false, "args": [], "kwargs": {}})
	for parameter in definition.get("parameters", []):
		if parameter.required and common.has(parameter.name): samples[parameter.name] = common[parameter.name]
	var contract = preload("res://addons/rendot/runtime/menu_request.gd")
	var evaluator := preload("res://addons/rendot/language/expressions.gd").new()
	var startup := preload("res://addons/rendot/editor/native_proxy_import.gd").new()
	startup.context = {"config": {"menu_include_disabled": false}}
	for record in source_program.get("native_initialization", []): startup.capture(record)
	for record in source_program.get("native_defaults", []):
		var sample: Dictionary = record.duplicate(true); sample.kind = "define"; startup.capture(sample)
	var include_disabled = startup.context.get("config", {}).get("menu_include_disabled")
	var menu_default: Dictionary = source_program.get("definitions", {}).get("menu", {})
	var default_nvl: bool = menu_default.get("type") == "Name" and menu_default.get("id") == "nvl_menu" or menu_default.get("type") == "Constant" and menu_default.get("value") is String and menu_default.value == "nvl_menu"
	for op in source_program.get("instructions", []):
		if op.op != "menu" or not include_disabled is bool: continue
		if not op.has("set") and not include_disabled and not op.has("arguments") and not op.choices.any(func(choice): return choice.has("arguments")): continue
		var raw: Array = op.get("arguments", [])
		if not raw.all(func(argument): return contract.literal(argument[1])): continue
		var supplied: Dictionary = contract.resolve_arguments(raw, raw.map(func(argument): return evaluator.eval_node(argument[1], {})))
		if supplied.has("error") or not evaluator.error.is_empty(): continue
		var parsed: Dictionary = contract.branch_options(supplied.args, supplied.kwargs, default_nvl)
		if parsed.has("error") or parsed.value.screen != definition.get("name", ""): continue
		var request: Dictionary = parsed.value
		var inputs: Dictionary = contract.screen_arguments(request, definition.get("parameters", []), ["dialogue"] if request.nvl and request.screen == "nvl" else [])
		if inputs.has("error"): continue
		var visited := []
		if op.has("set"):
			evaluator.error = ""
			var path: Array = contract.set_path(op.set, evaluator, startup.context)
			if not evaluator.error.is_empty(): evaluator.error = ""; continue
			var collection: Dictionary = contract.set_collection(path, startup.context)
			if collection.has("error"): continue
			visited = collection.value
		var items := []
		for choice in op.choices:
			if choice.text in visited: continue
			var selectable: bool = not contract.literal(choice.condition) or evaluator.truth(evaluator.eval_node(choice.condition, {}))
			if not selectable and not include_disabled: continue
			var arguments: Array = choice.get("arguments", [])
			if not arguments.all(func(argument): return contract.literal(argument[1])): continue
			var item: Dictionary = contract.resolve_arguments(arguments, arguments.map(func(argument): return evaluator.eval_node(argument[1], {})))
			if item.has("error") or not evaluator.error.is_empty(): continue
			var action = {"constructor": "NullAction", "args": [], "kwargs": {}}
			if not selectable: action = [action, {"constructor": "SensitiveIf", "args": [false], "kwargs": {}}]
			items.append({"caption": choice.text, "action": action, "chosen": false, "args": item.args, "kwargs": item.kwargs})
		if items.is_empty(): continue
		samples.merge(inputs.value, true)
		samples.items = items
		break
	return samples
