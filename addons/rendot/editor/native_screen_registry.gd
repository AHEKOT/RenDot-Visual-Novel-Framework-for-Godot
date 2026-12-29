@tool
extends RefCounted
## Shared native registration validation for Build and migration preflight.
const Screen = preload("res://addons/rendot/presentation/native_ui/screen.gd")
const VariantScreen = preload("res://addons/rendot/presentation/native_ui/variant_screen.gd")
const Inputs = preload("res://addons/rendot/runtime/screen_inputs.gd")
const Parser = preload("res://addons/rendot/language/expression_parser.gd")
const API = preload("res://addons/rendot/language/native_api.gd")
const Catalogs = preload("res://addons/rendot/editor/native_catalogs.gd")
const GuiScene = preload("res://addons/rendot/presentation/native_ui/gui_scene.gd")
const Binding = preload("res://addons/rendot/presentation/native_ui/control_binding.gd")
const Visual = preload("res://addons/rendot/presentation/native_ui/visual.gd")

static func issue(path: String, line: int, message: String) -> Dictionary:
	return {"file": path, "line": line, "code": "native-screen", "message": message, "severity": "error"}

# Imported screen expressions use literal service names. Check the live
# controller on every Build, including edits made after the source is gone.
static func check_services(nodes: Dictionary, path: String, services: PackedStringArray, result: Dictionary) -> void:
	const Expressions = preload("res://addons/rendot/language/expressions.gd")
	const FileActions = preload("res://addons/rendot/presentation/file_actions.gd")
	const ScreenServices = preload("res://addons/rendot/presentation/screen_services.gd")
	const InputsAPI = preload("res://addons/rendot/presentation/input_values.gd")
	var checked := {}
	for node: String in nodes:
		var properties: Dictionary = nodes[node]
		if not properties.get("metadata/rendot_checked_inputs", false): continue
		var script = properties.get("script")
		if not script is GDScript or script.get_base_script() != Screen or checked.has(script): continue
		checked[script] = true
		if "service" not in script.source_code: continue
		var tokens := Parser.new().lex(script.source_code)
		var missing := {}
		for i in range(tokens.size() - 3):
			if tokens[i].kind != "name" or tokens[i].text != "service" or tokens[i+1].text != "(": continue
			if i > 0 and tokens[i-1].text == ".": continue
			if tokens[i+3].text not in [",", ")"]: continue
			var value = tokens[i+2].get("value")
			if not value is String or value in services or value in missing: continue
			if value in Expressions.BUILTIN_ARITIES or value in Expressions.CONSTRUCTORS or value in InputsAPI.KINDS: continue
			if value in FileActions.CALLS or value in ScreenServices.CALLS or value in ["_", "__", "_p", "SideImage", "GamepadExists"]: continue
			if value.count(".") == 1:
				var owner: String = value.get_slice(".", 0)
				var method: String = value.get_slice(".", 1)
				var definition: Dictionary = result.program.definitions.get(owner, {})
				var kind := Expressions.new().call_name(definition.func) if definition.get("type") == "Call" else ""
				if (owner == "gallery" or kind == "Gallery") and method in Expressions.Gallery.NAVIGATION: continue
				if kind == "MusicRoom" and method in Expressions.MusicRoom.METHODS: continue
			missing[value] = true
			result.issues.append(issue(path, 1, "Screen %s requires a native service: %s" % [node, value]))

static func bind(config: Resource, result: Dictionary, services = null) -> void:
	result.program["authoring_profile"] = "rendot-v1"
	if not config.gui_menu_selection.strip_edges().is_empty():
		var parser := Parser.new()
		parser.parse(config.gui_menu_selection)
		if not parser.error.is_empty(): result.issues.append(issue(config.resource_path, 1, "GUI menu selection: " + parser.error))
	if not config.gui_scenes.is_empty():
		for group in config.gui_menu_scenes:
			if not config.gui_scenes.has(group):
				result.issues.append(issue(config.resource_path, 1, "GUI menu scene is not registered: " + group))
	var documents := {}
	for group: String in config.gui_scenes:
		var packed: PackedScene = config.gui_scenes[group]
		if group.is_empty() or packed == null or not packed.can_instantiate():
			result.issues.append(issue(config.resource_path, 1, "Assign an instantiable GUI scene to " + group))
			continue
		var nodes := Catalogs.scene_nodes(packed.get_state())
		if not Catalogs.script_derives(nodes.get(".", {}).get("script"), GuiScene):
			result.issues.append(issue(packed.resource_path, 1, "GUI scene root must use the GUI scene script."))
			continue
		documents[group] = nodes
		if services != null: check_services(nodes, packed.resource_path, services, result)
		for node: String in nodes:
			var templates: Dictionary = nodes[node].get("metadata/" + str(GuiScene.TEMPLATES), {})
			for template in templates.values():
				for target: NodePath in template.values() if template is Dictionary else [template]:
					if not nodes.has(resolve_path(node, target)):
						result.issues.append(issue(packed.resource_path, 1, "Missing GUI template %s in %s." % [target, node]))
	var catalog: Dictionary = config.screen_catalog()
	for screen_name: String in catalog:
		var choices: Dictionary = catalog[screen_name]
		var shared := choices.keys().filter(func(group): return group not in config.gui_menu_scenes)
		if shared.size() > 1:
			result.issues.append(issue(config.resource_path, 1, "Multiple shared GUI modules use the route " + screen_name))
			continue
		var preferred: Dictionary = config.screen_source(screen_name, null, catalog)
		var signature := {}
		for group: String in choices:
			var source: Dictionary = choices[group]
			var packed: PackedScene = source.scene
			var path := packed.resource_path if packed != null else config.resource_path
			var nodes: Dictionary = documents.get(group, {})
			var screen_path := resolve_node_path(nodes, ".", source.path, ".")
			if group.is_empty() and packed != null and packed.can_instantiate():
				nodes = Catalogs.scene_nodes(packed.get_state())
				if services != null: check_services(nodes, path, services, result)
				screen_path = "."
			var screen: Dictionary = nodes.get(screen_path, {})
			if screen_name.is_empty() or not Catalogs.script_derives(screen.get("script"), Screen):
				result.issues.append(issue(path, 1, "Route %s must refer to a NativeScreen module." % screen_name))
				continue
			var before: int = result.issues.size()
			for message in binding_errors(nodes, screen_path): result.issues.append(issue(path, 1, message))
			var contract := screen_contract(screen)
			if Catalogs.script_derives(screen.script, VariantScreen):
				for message in variant_errors(nodes, screen_path, contract): result.issues.append(issue(path, 1, message))
			if signature.is_empty(): signature = contract
			elif signature != contract: result.issues.append(issue(path, 1, "All alternatives for %s must use the same parameters, defaults and tag." % screen_name))
			if source == preferred and result.issues.size() == before:
				register_screen(result, screen_name, path, contract.names, contract.required, contract.defaults, contract.tag)
				var hints: Dictionary = screen.get("metadata/rendot_prediction", {})
				if not hints.is_empty() and result.program.screens.has(screen_name):
					result.program.get_or_add("screen_prediction", {})[screen_name] = hints
	if result.program.get("bubble_dialogue", false) and not result.program.screens.has("bubble"):
		result.issues.append(issue(config.resource_path, 1, "Register a bubble(who, what) screen."))
	for op in result.program.instructions:
		if op.op == "statement" and op.get("command") in ["show screen", "hide screen"] and op.data.name == "notify" and not result.program.screens.has("notify"):
			if op.command == "hide screen":
				op.command = "dismiss_notice"
				continue
			if op.arguments.size() == 1 and op.arguments[0][0] in [null, "message"]:
				op.command = "notify"
				continue
		if op.op == "invoke" and preload("res://addons/rendot/language/expressions.gd").new().call_name(op.call.func) == "story.menu": audit_menu(config, result, op)
		if op.op == "menu" and (op.has("set") or result.program.definitions.get("config.menu_include_disabled", {}).get("value") == true or op.has("arguments") or op.choices.any(func(choice): return choice.has("arguments"))): audit_branch_menu(config, result, op)
		if op.op != "statement" or op.get("command") not in ["show screen", "call screen"]: continue
		if op.data.has("expression"): continue # Resolved against the same registry when the command runs.
		if not result.program.screens.has(op.data.name):
			result.issues.append(issue(op.file, op.line, "Register the native screen before Build: " + str(op.data.name))); continue
		var argument_error := Inputs.error(result.program.screens[op.data.name][0].parameters, op.arguments)
		if not argument_error.is_empty(): result.issues.append(issue(op.file, op.line, str(op.data.name) + ": " + argument_error))
	for screen_name in config.gui_screen_routes.values() + Array(config.overlay_scenes):
		if not str(screen_name).is_empty() and not result.program.screens.has(screen_name): result.issues.append(issue(config.resource_path, 1, "Screen route has no valid native registration: " + str(screen_name)))

static func resolve_path(base: String, path: NodePath) -> String:
	if path.is_empty() or path.is_absolute() or path.get_subname_count() != 0: return ""
	var resolved := base.path_join(str(path)).simplify_path().trim_prefix("./")
	return "." if resolved.is_empty() else resolved

static func scene_value(properties: Dictionary, key: String, fallback) -> Variant:
	if properties.has(key): return properties[key]
	var script: Script = properties.get("script")
	var value = script.get_property_default_value(key) if script != null else null
	return fallback if value == null else value

static func screen_contract(properties: Dictionary) -> Dictionary:
	# Script reflection can return an Array for a PackedStringArray default.
	return {"names": PackedStringArray(scene_value(properties, "parameter_names", PackedStringArray())),
		"required": PackedStringArray(scene_value(properties, "required_parameters", PackedStringArray())),
		"defaults": scene_value(properties, "parameter_defaults", {}),
		"tag": scene_value(properties, "screen_tag", "")}

static func node_owner(nodes: Dictionary, path: String, screen_path: String) -> String:
	var properties: Dictionary = nodes.get(path, {})
	var scope: NodePath = properties.get("metadata/" + str(GuiScene.SCOPE), NodePath())
	if not scope.is_empty(): return resolve_path(path, scope)
	var owner: String = properties.get("@owner", screen_path)
	return owner if screen_path == "." or owner == screen_path or owner.begins_with(screen_path + "/") else screen_path

static func resolve_node_path(nodes: Dictionary, path: String, target: NodePath, screen_path: String) -> String:
	if target.is_empty() or target.is_absolute() or target.get_subname_count() != 0: return ""
	for index in target.get_name_count():
		var part := str(target.get_name(index))
		if not part.begins_with("%"):
			path = resolve_path(path, NodePath(part))
			if not nodes.has(path): return ""
			continue
		var owner := node_owner(nodes, path, screen_path)
		var found := ""
		for candidate: String in nodes:
			if screen_path != "." and not candidate.begins_with(screen_path + "/"): continue
			if candidate.get_file() != part.substr(1): continue
			var properties: Dictionary = nodes[candidate]
			if not properties.get("unique_name_in_owner", false) and not properties.get("metadata/" + str(GuiScene.UNIQUE), false): continue
			if node_owner(nodes, candidate, screen_path) in [path, owner]:
				found = candidate
				break
		if found.is_empty(): return ""
		path = found
	return path

static func binding_errors(nodes: Dictionary, screen_path: String) -> Array[String]:
	var errors: Array[String] = []
	var prefix := "" if screen_path == "." else screen_path + "/"
	for path: String in nodes:
		if path == screen_path or not path.begins_with(prefix): continue
		var binding: Dictionary = nodes[path]
		if not Catalogs.script_derives(binding.get("script"), Binding): continue
		var parent := path.get_base_dir()
		if parent.is_empty(): parent = "."
		var owner := parent
		while owner != screen_path and not Catalogs.script_derives(nodes.get(owner, {}).get("script"), Screen):
			owner = owner.get_base_dir()
			if owner.is_empty(): owner = "."
		var parsed := Binding.parse_sources(Binding.FIELDS.map(func(field): return scene_value(binding, field, "")))
		var label := path.get_file() + ": "
		if parsed.has("error"): errors.append(label + parsed.error)
		var target: NodePath = scene_value(binding, "target", NodePath())
		var control := parent if target.is_empty() else resolve_node_path(nodes, path, target, screen_path)
		var properties: Dictionary = nodes.get(control, {})
		if not ClassDB.is_parent_class(properties.get("@type", &"Node"), &"Control"):
			errors.append(label + "Choose a Control target or attach the binding to a Control.")
		elif scene_value(binding, "side_image", false) and not Catalogs.script_derives(properties.get("script"), Visual):
			errors.append(label + "Side Image requires a native Visual target.")
		if not properties.is_empty() and owner != "." and control != owner and not control.begins_with(owner + "/"):
			errors.append(label + "Choose a target inside the owning NativeScreen.")
	return errors

static func register_screen(result: Dictionary, name: String, path: String, names: PackedStringArray, required: PackedStringArray, defaults: Dictionary, tag: String) -> void:
	var before: int = result.issues.size()
	var parameters := []
	for parameter in names:
		if not parameter.is_valid_identifier() or parameters.any(func(input): return input.name == parameter):
			result.issues.append(issue(path, 1, "Screen parameter names must be unique identifiers: " + parameter))
		parameters.append({"name": parameter, "required": parameter in required, "default": Parser.constant(defaults.get(parameter))})
	for parameter in required:
		if parameter not in names: result.issues.append(issue(path, 1, "Required parameter has no declaration: " + parameter))
	for parameter in defaults:
		if parameter not in names or parameter in required:
			result.issues.append(issue(path, 1, "Default requires an optional declared parameter: " + str(parameter)))
		elif not API.state_value_valid(defaults[parameter]):
			result.issues.append(issue(path, 1, "Screen input default must be serializable: " + str(parameter)))
	if result.issues.size() == before:
		result.program.screens[name] = [{"native_scene": path, "parameters": parameters, "tag": tag if not tag.is_empty() else null, "variant": {"type": "Constant", "value": null}}]

static func audit_menu(config: Resource, result: Dictionary, op: Dictionary) -> void:
	var contract = preload("res://addons/rendot/runtime/menu_request.gd")
	var options := {}
	for keyword in op.call.keywords: options[keyword.arg] = keyword.value
	if options.has("screen") and not contract.literal(options.screen): return
	var evaluator := preload("res://addons/rendot/language/expressions.gd").new()
	var requested = evaluator.eval_node(options.screen, {}) if options.has("screen") else "choice"
	if not evaluator.error.is_empty() or not requested is String or requested.is_empty(): result.issues.append(issue(op.file, op.line, "Menu screen requires a nonempty name.")); return
	var captured := {"items": [["Choice", 1]], "screen": requested}
	for key in ["type", "interact", "args", "kwargs", "_args", "_kwargs"]:
		if not options.has(key): continue
		if not contract.literal(options[key]): return
		captured[key] = evaluator.eval_node(options[key], {})
		if not evaluator.error.is_empty(): result.issues.append(issue(op.file, op.line, evaluator.error)); return
	var parsed: Dictionary = contract.parse([], captured)
	if parsed.has("error"): result.issues.append(issue(op.file, op.line, parsed.error)); return
	var name: String = contract.screen_route(parsed.value, config.screen_route("choice"), config.screen_route("nvl"), result.program.screens)
	var role := "nvl" if contract.page_menu(parsed.value) else "choice"
	if not result.program.screens.has(name) and name != role: result.issues.append(issue(op.file, op.line, "Register the native menu screen before Build: " + name)); return
	var parameters: Array = result.program.screens[name][0].parameters if result.program.screens.has(name) else contract.fallback_parameters(role)
	var arguments: Dictionary = contract.screen_arguments(parsed.value, parameters)
	if arguments.has("error"): result.issues.append(issue(op.file, op.line, name + ": " + arguments.error))

static func audit_branch_menu(config: Resource, result: Dictionary, op: Dictionary) -> void:
	var contract = preload("res://addons/rendot/runtime/menu_request.gd")
	var evaluator := preload("res://addons/rendot/language/expressions.gd").new()
	var raw: Array = op.get("arguments", [])
	var values := []
	var known := true
	var named := {}
	for argument in raw:
		if not contract.literal(argument[1]): known = false; values.append(null); continue
		var value = evaluator.eval_node(argument[1], {})
		if not evaluator.error.is_empty(): result.issues.append(issue(op.file, op.line, evaluator.error)); return
		values.append(value)
		if argument[0] in ["screen", "nvl"]: named[argument[0]] = value
		elif argument[0] == "**" and value is Dictionary: named.merge(value)
	var default_nvl := false
	if result.program.definitions.has("menu"):
		var definition: Dictionary = result.program.definitions.menu
		if definition.get("type") == "Name" and definition.get("id") == "nvl_menu": default_nvl = true
		elif definition.get("type") == "Constant": default_nvl = definition.get("value") is String and definition.value == "nvl_menu"
		elif not named.has("screen") and not named.has("nvl"): return
	var supplied: Dictionary = contract.resolve_arguments(raw, values) if known else {"args": [], "kwargs": named}
	if supplied.has("error"): result.issues.append(issue(op.file, op.line, supplied.error)); return
	if not known and not named.has("screen"): return
	var parsed: Dictionary = contract.branch_options(supplied.args, supplied.kwargs, default_nvl)
	if parsed.has("error"): result.issues.append(issue(op.file, op.line, parsed.error)); return
	var request: Dictionary = parsed.value
	var route: Dictionary = contract.branch_route(request, config.screen_route("choice"), config.screen_route("nvl"), result.program.screens)
	var name: String = route.name
	var role: String = route.role
	if not result.program.screens.has(name) and name != role: result.issues.append(issue(op.file, op.line, "Register the native menu screen before Build: " + name)); return
	if not known: return
	var parameters: Array = result.program.screens[name][0].parameters if result.program.screens.has(name) else contract.fallback_parameters(role)
	var inputs: Dictionary = contract.screen_arguments(request, parameters, ["dialogue"] if role == "nvl" else [])
	if inputs.has("error"): result.issues.append(issue(op.file, op.line, name + ": " + inputs.error))
	for choice in op.choices:
		var arguments: Array = choice.get("arguments", [])
		if not arguments.all(func(argument): return contract.literal(argument[1])): continue
		var item: Dictionary = contract.resolve_arguments(arguments, arguments.map(func(argument): return evaluator.eval_node(argument[1], {})))
		if item.has("error"): result.issues.append(issue(op.file, op.line, item.error))

static func variant_errors(nodes: Dictionary, path: String, contract: Dictionary) -> Array[String]:
	var errors: Array[String] = []
	var variants: Dictionary = scene_value(nodes[path], "variants", {})
	var parent_path := "" if path == "." else path
	var template_folder := ""
	for child: String in nodes:
		if child == path or child.get_base_dir() != parent_path: continue
		var templates: Dictionary = nodes[child].get("metadata/" + str(GuiScene.TEMPLATES), {})
		if templates.has("variants"):
			variants = templates.variants
			template_folder = child
			break
	if variants.is_empty(): errors.append("Assign at least one native screen variant.")
	for name: String in variants:
		var variant = variants[name]
		var view: Dictionary
		if variant is NodePath: view = nodes.get(resolve_path(template_folder, variant), {})
		elif variant is PackedScene and variant.can_instantiate(): view = Catalogs.scene_nodes(variant.get_state()).get(".", {})
		else:
			errors.append("Assign an instantiable PackedScene to variant " + name); continue
		if not Catalogs.script_derives(view.get("script"), Screen) or Catalogs.script_derives(view.get("script"), VariantScreen):
			errors.append("Variant roots must inherit NativeScreen and must not be another variant selector: " + name)
		elif screen_contract(view) != contract: errors.append("Variant " + name + " must match its selector's parameters, defaults and tag.")
	return errors
