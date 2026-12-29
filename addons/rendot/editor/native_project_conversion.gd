@tool
extends RefCounted
## Publish native resources during setup of a new game.
const Catalog = preload("res://addons/rendot/runtime/asset_catalog.gd")
const StoryCatalogImport = preload("res://addons/rendot/editor/story_catalog_import.gd")
const NativeExtension = preload("res://addons/rendot/runtime/native_extension.gd")
const Compiler = preload("res://addons/rendot/language/native_compiler.gd")
const SourceImport = preload("res://addons/rendot/editor/native_source_import.gd")
const GUIImport = preload("res://addons/rendot/editor/native_gui_import.gd")
const Document = preload("res://addons/rendot/language/source_document.gd")
const Records = preload("res://addons/rendot/editor/record_import.gd")
const PersistentHelpers = preload("res://addons/rendot/editor/persistent_helper_import.gd")

# Source games may rely on the SDK's common bubble definitions. Supply
# missing defaults on import only, leaving authored screens and groups intact.
func prepare_bubbles(sources: Dictionary, origins: Dictionary, config: Resource) -> Array:
	var issues := []
	var owner := ""
	var has_screen: bool = config.native_screens.has("bubble")
	var has_groups := false
	var groups := RegEx.create_from_string(r"^(define|default)\s+bubble\.properties\s*=")
	var declaration := RegEx.create_from_string(r"(?s)^define\s+([A-Za-z_]\w*)\s*=\s*(Character\s*\(.*\))$")
	for path in sources:
		if "bubble" not in sources[path]: continue
		var lines: PackedStringArray = sources[path].split("\n")
		for row in Document.rows(sources[path]):
			if row.indent != 0: continue
			var text: String = row.text
			if text.begins_with("screen bubble(") or text.begins_with("screen bubble "): has_screen = true
			if groups.search(text): has_groups = true
			if "bubble" not in text: continue
			var match_result := declaration.search(text)
			if match_result == null: continue
			var parser := SourceImport.Expr.new()
			var call := parser.parse(match_result.get_string(2))
			if not parser.error.is_empty() or call.get("type") != "Call" or call.func.get("id") != "Character": continue
			if not call.keywords.any(func(option): return option.arg == "kind" and option.value.get("id") == "bubble"): continue
			owner = path
			if call.keywords.any(func(option): return option.arg == "image"): continue
			var tag := match_result.get_string(1)
			var origin: Dictionary = origins.get(path, {}).get(row.line, {})
			issues.append({"severity": "warning", "code": "bubble-image", "file": origin.get("file", path), "line": origin.get("line", row.line),
				"message": "Missing bubble image tag. Using the character identifier " + tag + "."})
			var last: String = lines[row.end - 1]
			var final_line := text.get_slice("\n", text.count("\n"))
			var closing := last.find(final_line) + final_line.length() - 1
			lines[row.end - 1] = last.insert(closing, ("" if text.trim_suffix(")").strip_edges().ends_with(",") else ", ") + 'image="' + tag + '"')
		sources[path] = "\n".join(lines)
	if not owner.is_empty():
		if not has_groups: sources[owner] += '\ndefine bubble.properties = {"default": {}}\n'
		if not has_screen:
			sources[owner] += """
screen bubble(who, what):
    window:
        id "window"
        background Solid("#151827ed")
        vbox:
            text who id "who"
            text what id "what"
"""
	return issues

func load_bubble_placements(path: String, state: Resource) -> String:
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary: return "Speech bubble placements require a JSON object."
	var bubble = preload("res://addons/rendot/runtime/speech_bubble.gd")
	var placements := {}
	for key in data:
		var row = data[key]
		var error := bubble.line_error(row)
		if not error.is_empty(): return str(key) + ": " + error
		var values := {}
		if row.has("area"): values.area = row.area.map(func(n): return int(n))
		if row.has("properties"): values.properties = row.properties
		if not values.is_empty(): placements[key] = values
	if not placements.is_empty():
		if state.constants.has(bubble.AREAS): return "Duplicate bubble placement table."
		state.constants[bubble.AREAS] = placements
	return ""

func convert(service, config: Resource, sources: Dictionary, origins: Dictionary, assets: Dictionary, bubbles := "", tables := {}, font_inputs := {}) -> Dictionary:
	var root := config.resource_path.get_base_dir()
	var destination := root.path_join("gui/screens")
	if not FileAccess.file_exists(root.path_join(".rendot-import-incomplete")):
		return service.failure("Import requires a new game directory.")
	var filter_aliases := preload("res://addons/rendot/editor/audio_filter_import.gd").aliases(sources)
	var native_calls := PackedStringArray()
	for script in config.native_extensions:
		if NativeExtension.script_supported(script):
			var unresolved := []
			var declared := preload("res://addons/rendot/editor/extension_names.gd").extension_names(script, unresolved)
			native_calls.append_array(PackedStringArray(declared) if unresolved.is_empty() else NativeExtension.legacy_call_names(script))
	var helpers := PersistentHelpers.scan(sources, native_calls)
	var helper_script: GDScript
	if not helpers.rules.is_empty():
		helper_script = PersistentHelpers.extension(helpers.rules)
		if helper_script != null: native_calls.append_array(PackedStringArray(helpers.rules.keys()))
	var helper_locations: Dictionary = helpers.locations if helper_script != null else {}
	var records := Records.scan(sources, native_calls)
	for path in records.button_locations: helper_locations.get_or_add(path, {}).merge(records.button_locations[path])
	var factory: GDScript
	if not records.schemas.is_empty():
		factory = Records.extension(records.schemas)
		if factory != null:
			native_calls.append_array(PackedStringArray(records.schemas.keys()))
			for path in records.locations: helper_locations.get_or_add(path, {}).merge(records.locations[path])
	var functions := preload("res://addons/rendot/editor/function_import.gd").scan(sources, native_calls)
	if functions.script != null:
		native_calls.append_array(PackedStringArray(functions.signatures.keys()))
		for path in functions.locations: helper_locations.get_or_add(path, {}).merge(functions.locations[path])
		for path in functions.regex_edits:
			var lines: PackedStringArray = sources[path].split("\n")
			for row in functions.regex_edits[path]:
				lines[row.line-1] = " ".repeat(row.indent) + "pass"
				for i in range(row.line, row.end): lines[i] = ""
			sources[path] = "\n".join(lines)
		for path in functions.early:
			var lines: PackedStringArray = sources[path].split("\n")
			for line in functions.early[path]: lines[line-1] = "init python:"
			sources[path] = "\n".join(lines)
	for path in sources:
		for block in Document.blocks(sources[path]):
			var origin: Dictionary = origins.get(path, {}).get(int(block.line), {})
			if origin.is_empty(): continue
			for row in Document.rows(block.text):
				var location := origin.duplicate()
				location.line = int(origin.line) + int(row.line) - 1
				origins[path].get_or_add(int(block.line) + int(row.line) - 1, location)
	var bitmaps := preload("res://addons/rendot/editor/bitmap_font_import.gd").new()
	bitmaps.convert(sources, assets, config.asset_root, font_inputs)
	var font_groups := preload("res://addons/rendot/editor/font_group_import.gd").new()
	font_groups.convert(sources, assets, config.asset_root)
	var cursors := preload("res://addons/rendot/editor/cursor_import.gd").new()
	config.mouse_cursors = cursors.convert(sources, assets)
	config.portrait_transitions = preload("res://addons/rendot/editor/portrait_motion_import.gd").convert(sources)
	var bubble_issues := prepare_bubbles(sources, origins, config)
	var methods: Dictionary = config.story_method_catalog(native_calls)
	var parsed := Compiler.new().compile_sources(sources, {
		"native_calls": native_calls, "origins": origins, "profile": "renpy-source-v1",
		"automatic_images": service.automatic_image_names(assets),
		"button_actions": records.buttons,
		"record_schemas": records.schemas if factory != null else {},
		"function_signatures": functions.signatures if functions.script != null else {},
	})
	var math_calls: Dictionary = parsed.program.get("math_calls", {})
	var math_extension: GDScript
	if not math_calls.is_empty():
		for name in math_calls:
			if name in native_calls: return service.failure("Math import conflicts with a registered extension: " + name)
		math_extension = GDScript.new()
		math_extension.source_code = '@tool\nextends "res://addons/rendot/runtime/math_functions.gd"\n\nconst FUNCTIONS := ' + var_to_str(math_calls) + '\n\nfunc bindings() -> Dictionary:\n\treturn FUNCTIONS\n\nfunc call_names() -> PackedStringArray:\n\treturn PackedStringArray(' + JSON.stringify(math_calls.keys()) + ')\n'
		if math_extension.reload() != OK: return service.failure("Cannot register imported math functions.")
		native_calls.append_array(PackedStringArray(math_calls.keys()))
	preload("res://addons/rendot/editor/native_catalogs.gd").bind_appearances(config, parsed)
	var gui_import := GUIImport.new()
	var languages: Array = config.translation_catalogs.keys()
	languages.sort()
	for language in languages:
		var catalog: Translation = config.translation_catalogs[language]
		gui_import.localized_gui.merge(catalog.get_meta(&"rendot_gui", {}))
		var styles: Dictionary = catalog.get_meta(&"rendot_styles", {})
		for name in styles:
			gui_import.localized_styles.get_or_add(name, {}).merge(styles[name])
			for value in styles[name].values():
				if value is Dictionary and value.has("gui"): gui_import.localized_gui[value.gui] = true
	if sources.values().any(func(text): return text.contains("drag:") or text.contains("drag ")):
		gui_import.drag_callbacks.collect(sources)
	gui_import.collect_inline_styles(sources)
	var gui := gui_import.convert(parsed.program, destination, assets)
	for path in gui_import.drag_callbacks.locations:
		for line in gui_import.drag_callbacks.locations[path]:
			helper_locations.get_or_add(path, {})[line] = "drag:" + str(gui_import.drag_callbacks.locations[path][line])
	var image_transforms := {}
	for name in config.stage_scenes:
		if parsed.program.images.get(name, {}).has("frame_animation"):
			var published := preload("res://addons/rendot/editor/native_catalogs.gd").published_transforms(config.stage_scenes[name])
			var expected: Array = parsed.program.images[name].frame_animation.get("named_transforms", [])
			if expected.all(func(transform): return transform in published): image_transforms[name] = published
	var source_import := SourceImport.new()
	for issue in cursors.issues: source_import.unsupported.get_or_add(issue.file, {})[issue.line] = true
	source_import.image_assets = assets
	source_import.asset_root = config.asset_root
	source_import.call_aliases.merge(filter_aliases)
	for issue in parsed.issues:
		if issue.code in ["declaration", "statement"] and str(issue.message).begins_with("Unsupported "):
			source_import.unsupported.get_or_add(issue.file, {})[int(issue.line)] = true
	source_import.scene_style_properties = gui.get("scene_style_properties", {})
	var translated := source_import.convert(sources, parsed.program, origins, gui.get("transforms", []), image_transforms, helper_locations, config.stage_scenes.keys())
	var issues: Array = parsed.issues.filter(func(issue): return issue.severity == "error" and not compatibility_property_limit(issue) and not (issue.code == "python-call" and not str(issue.file).begins_with("../gui/")))
	issues = issues.filter(func(issue): return issue.code != "custom-python" or not helper_locations.get(issue.file, {}).has(issue.line))
	issues.append_array(bubble_issues)
	issues.append_array(font_groups.issues)
	issues.append_array(bitmaps.issues)
	issues.append_array(cursors.issues)
	issues.append_array(translated.issues)
	if source_import.uses_platform_request:
		config.interaction_scenes.get_or_add("platform_request", preload("res://addons/rendot/presentation/platform_request.tscn"))
	issues.append_array(gui.issues)
	for problem in methods.errors: issues.append(service.diagnostic(config.resource_path, 1, "story-method", problem, "error"))
	var native_sources: Dictionary = translated.files
	var asset_aliases := {}
	var native_assets: Dictionary = service.asset_index(config, root).assets
	for alias in assets:
		var path: String = assets[alias]
		if path.begins_with(config.asset_root + "/") and Catalog.resolve(native_assets, alias) != path:
			asset_aliases[alias] = path.trim_prefix(root + "/")
	preload("res://addons/rendot/editor/static_image_import.gd").extract(native_sources, parsed.program, assets, asset_aliases, root)
	for path in native_sources.keys():
		var content: String = native_sources[path]
		if not Document.has_script_payload(content):
			translated.origins.erase(path)
			if path == Document.INTRO_PATH.get_file():
				var intro_source: String = sources.get(path, "")
				native_sources[path] = intro_source if not intro_source.strip_edges().is_empty() and Document.rows(intro_source).is_empty() else service.INTRO_COMMENT
			else: native_sources.erase(path)
			continue
		var target: String = path
		if path.begins_with("../gui/"):
			target = "initialization/gui/" + path.trim_prefix("../gui/").get_basename() + ".init.rds"
		elif path.get_extension() in ["rpy", "rpym"]:
			target = path.get_basename() + ".rds"
		if target == path: continue
		if native_sources.has(target): issues.append(service.diagnostic(path, 1, "migration-collision", "Native declaration target already exists: " + target, "error"))
		else:
			native_sources[target] = content
			translated.origins[target] = translated.origins.get(path, {})
		native_sources.erase(path)
		translated.origins.erase(path)
	var checked_names: PackedStringArray = service.automatic_image_names(native_assets)
	checked_names.append_array(PackedStringArray(asset_aliases.keys()))
	if translated.settings.has("achievements"):
		native_calls.append_array(preload("res://addons/rendot/extensions/achievements/achievements.gd").names())
	var checked := Compiler.new().compile(native_sources, native_calls, translated.origins, "rendot-v1", checked_names, methods.methods)
	var migration := {
		"reads": StoryCatalogImport.ProjectSettingsImport.source_reads(sources), "init_reads": StoryCatalogImport.ProjectSettingsImport.reads_before_declaration(checked.program.native_initialization),
		"has_about_screen": parsed.program.get("screens", {}).has("about"), "about_content": gui.get("about_content", {}),
		"scene_gui_values": gui.get("scene_gui_values", {}), "controllers": gui.artifacts.filter(func(artifact): return artifact.has("controller")).map(func(artifact): return artifact.controller),
		"dialogue_effects": StoryCatalogImport.DialogueEffects.new(),
		"issues": [], "registration": translated.settings, "assets": assets, "project_icon": "", "thumbnail_dimensions": {}
	}
	var initialization := ordered_initialization(checked.program)
	var story_catalogs := StoryCatalogImport.extract(native_sources, translated.origins, checked.program, migration)
	story_catalogs.initial_state.constants.merge(tables)
	if parsed.program.get("bubble_dialogue", false) and not bubbles.is_empty() and FileAccess.file_exists(bubbles):
		var problem := load_bubble_placements(bubbles, story_catalogs.initial_state)
		if not problem.is_empty(): issues.append(service.diagnostic("bubble.json", 1, "bubble-dialogue", problem, "error"))
	for field in gui.get("about_content", {}): story_catalogs.settings.set(field, gui.about_content[field])
	for path in native_sources.keys():
		if path != Document.INTRO_PATH.get_file() and not Document.has_script_payload(native_sources[path]):
			native_sources.erase(path)
			translated.origins.erase(path)
	for path in native_sources: native_sources[path] = use_native_order(native_sources[path], initialization.get(path, {}))
	var merged_scenes: Dictionary = config.native_screens.duplicate()
	for screen_name in gui.scenes:
		if merged_scenes.has(screen_name): issues.append(service.diagnostic(config.resource_path, 1, "migration-collision", "Authored native screen is already registered: " + str(screen_name), "error"))
		else: merged_scenes[screen_name] = gui.scenes[screen_name]
	if not gui.issues.any(func(issue): return issue.code == "gui-destination"):
		issues.append_array(service.install_starter_screens(config, merged_scenes, parsed.program.screens.keys(), destination))
	var validation_config: Resource = config.duplicate(true)
	if translated.settings.has("stage_layers"): validation_config.stage_layers = translated.settings.stage_layers
	validation_config.native_screens.assign(merged_scenes)
	preload("res://addons/rendot/editor/native_screen_registry.gd").bind(validation_config, checked)
	preload("res://addons/rendot/editor/native_catalogs.gd").bind_appearances(validation_config, checked)
	checked.issues.append_array(preload("res://addons/rendot/runtime/stage_calls.gd").registry_issues(checked.program, validation_config.stage_layers, validation_config.stage_scenes))
	issues.append_array(checked.issues.filter(func(issue): return issue.severity == "error"))
	var thumbnail_scene := ""
	if not migration.thumbnail_dimensions.is_empty():
		var owner := merged_scenes.get("save") as PackedScene
		if owner != null and (owner.resource_path.begins_with(destination + "/") or owner.resource_path.begins_with(root + "/")) and owner.resource_path.get_extension() == "tscn":
			thumbnail_scene = owner.resource_path
		else:
			var location: Array = parsed.program.screens.get("save", [{}])[0].get("location", [config.resource_path, 1])
			migration.issues.append(service.diagnostic(location[0], location[1], "save-thumbnail", "Set save_thumbnail_size on the adapted save screen to the source dimensions: " + str(migration.thumbnail_dimensions), "error"))
	var dialogue_scene := ""
	if StoryCatalogImport.DialogueEffects.FIELDS.keys().any(func(key): return story_catalogs.settings.initialization_order.has("config." + key)):
		var say_route: String = config.gui_screen_routes.get("say", "say")
		var owner := merged_scenes.get(say_route) as PackedScene
		if owner != null and (owner.resource_path.begins_with(destination + "/") or owner.resource_path.begins_with(root + "/")) and owner.resource_path.get_extension() == "tscn":
			dialogue_scene = owner.resource_path
		else:
			var location: Array = parsed.program.screens.get(say_route, [{}])[0].get("location", [config.resource_path, 1])
			migration.issues.append(service.diagnostic(location[0], location[1], "dialogue-effects", "Assign the source window transitions to the adapted dialogue scene.", "error"))
	var warnings: Array = parsed.issues.filter(func(issue): return issue.severity != "error" and issue.code != "system-screen")
	warnings.append_array(gui.get("warnings", []))
	issues.append_array(migration.issues)
	issues.append_array(warnings)
	if gui.issues.any(func(issue): return issue.code == "gui-destination"):
		return service.failure(gui.issues[0].message)
	if not dialogue_scene.is_empty():
		var text := with_dialogue_effects(FileAccess.get_file_as_string(dialogue_scene), migration.dialogue_effects)
		if text.is_empty(): return service.failure("Cannot locate the dialogue scene root: " + dialogue_scene)
		service.write_text(dialogue_scene, text)
		ResourceLoader.load(dialogue_scene, "PackedScene", ResourceLoader.CACHE_MODE_REPLACE)
	if not thumbnail_scene.is_empty():
		var text := with_thumbnail_size(thumbnail_scene, migration.thumbnail_dimensions)
		if text.is_empty(): return service.failure("Cannot locate the save scene root: " + thumbnail_scene)
		service.write_text(thumbnail_scene, text)
		ResourceLoader.load(thumbnail_scene, "PackedScene", ResourceLoader.CACHE_MODE_REPLACE)
	for relative in native_sources:
		service.write_text(config.source_root.path_join(relative), native_cutscenes(native_sources[relative], assets, config.asset_root))
	if not service.failures.is_empty(): return service.failure("\n".join(service.failures))
	for file in ["settings", "characters", "initial_state"]:
		var resource: Resource = story_catalogs[file]
		var target := root.path_join({"settings": "config.tres", "characters": "characters.tres", "initial_state": "state.tres"}[file])
		var status := ResourceSaver.save(resource, target)
		if status != OK: return service.failure("Cannot save " + target + ": " + error_string(status))
		resource.take_over_path(target)
		config.set(file, resource)
	var gui_error: String = service.publish_gui(config, merged_scenes, destination, parsed.program.screens)
	if not gui_error.is_empty(): return service.failure(gui_error)
	if parsed.program.screens.has("main_menu") and not merged_scenes.has("main_menu"):
		config.gui_screen_routes.get_or_add("main_menu", "main_menu")
	if helper_script != null: config.native_extensions.append(helper_script)
	if factory != null: config.native_extensions.append(factory)
	if functions.script != null: config.native_extensions.append(functions.script)
	if math_extension != null: config.native_extensions.append(math_extension)
	for property in translated.settings:
		if property == "audio_channel_mixers": config.audio_channel_mixers.merge(translated.settings[property], true)
		elif property == "audio_channel_loops": config.audio_channel_loops.assign(translated.settings[property])
		elif property == "design_size": config.design_size = Vector2(translated.settings[property][0], translated.settings[property][1]); config.use_source_canvas = false
		else: config.set(property, translated.settings[property])
	var entry := preload("res://addons/rendot/language/label_addresses.gd").address(checked.program.labels, checked.program.label_overrides, "start")
	if entry >= 0:
		config.entry_script = config.source_root.path_join(checked.program.instructions[entry].file)
	return {"success": true, "issues": issues, "asset_aliases": asset_aliases, "project_icon": migration.project_icon, "version": translated.settings.get("version", "")}

static func compatibility_property_limit(issue: Dictionary) -> bool:
	return issue.get("code") == "screen-property" and str(issue.get("message", "")).begins_with("Screen/style property requires native implementation or adaptation:")

static func ordered_initialization(program: Dictionary) -> Dictionary:
	# Write the original execution order into native priorities before dropping provenance.
	var records: Array = program.native_initialization + program.native_defaults
	records.sort_custom(preload("res://addons/rendot/language/initialization.gd").earlier)
	var locations := {}
	for index in records.size():
		var record: Dictionary = records[index]
		record.priority = index + 1
		locations.get_or_add(record.file, {})[int(record.line)] = record.priority
	return locations

static func use_native_order(source: String, locations: Dictionary) -> String:
	if locations.is_empty(): return source
	var result := ""
	for block in Document.blocks(source):
		var priority := 0
		for row in Document.rows(block.text):
			priority = locations.get(int(block.line) + int(row.line) - 1, 0)
			if priority != 0: break
		if priority == 0:
			result += block.text
		elif block.header.begins_with("initialize "):
			result += "initialize %d:\n" % priority + block.text.substr(block.text.find("\n") + 1)
		else:
			result += "initialize %d:\n" % priority
			var lines: PackedStringArray = block.text.trim_suffix("\n").split("\n")
			for row in Document.rows(block.text):
				lines[row.line - 1] = "    " + lines[row.line - 1]
			result += "\n".join(lines) + "\n"
	return result

static func native_cutscenes(source: String, assets: Dictionary, asset_root: String) -> String:
	var literal := RegEx.create_from_string("(?m)^(\\h*invoke media\\.cutscene\\(\\h*)([\"'])([^\"'\\r\\n]+)\\2")
	var matches := literal.search_all(source)
	matches.reverse()
	for found in matches:
		var path := Catalog.resolve(assets, found.get_string(3))
		if not path.begins_with(asset_root + "/") or path.get_extension().to_lower() != "ogv": continue
		source = source.substr(0, found.get_start(2)) + JSON.stringify(path.trim_prefix(asset_root + "/")) + source.substr(found.get_end())
	return source

static func with_dialogue_effects(text: String, effects) -> String:
	var lines := text.split("\n")
	var root := -1
	var first_resource := -1
	for i in lines.size():
		if lines[i].begins_with("[sub_resource") and first_resource < 0: first_resource = i
		if lines[i].begins_with("[node "):
			root = i
			break
	if root < 0: return ""
	if first_resource < 0: first_resource = root
	var prefix := "ImportedDialogue"
	while text.contains('id="' + prefix): prefix += "_"
	var header := '[ext_resource type="Script" path="res://addons/rendot/runtime/interface_transition.gd" id="%sEffect"]\n[ext_resource type="Script" path="res://addons/rendot/presentation/native_ui/dialogue_effects.gd" id="%sScript"]\n' % [prefix, prefix]
	var resources := ""
	var properties := ""
	for field in effects.FIELDS.values():
		var effect = effects.get(field)
		if effect == null: continue
		resources += '[sub_resource type="Resource" id="%s%s"]\nscript = ExtResource("%sEffect")\neffect = %d\nseconds = %s\n\n' % [prefix, field, prefix, effect.effect, var_to_str(effect.seconds)]
		properties += '%s = SubResource("%s%s")\n' % [field, prefix, field]
	resources += '[sub_resource type="Resource" id="%sSettings"]\nscript = ExtResource("%sScript")\n' % [prefix, prefix] + properties
	var index := root + 1
	while index < lines.size() and not lines[index].begins_with("["):
		if lines[index].begins_with("dialogue_effects ="): lines.remove_at(index); continue
		index += 1
	lines.insert(index, 'dialogue_effects = SubResource("%sSettings")' % prefix)
	lines.insert(root, resources)
	lines.insert(first_resource, header)
	return "\n".join(lines)

static func with_thumbnail_size(path: String, dimensions: Dictionary) -> String:
	# Keep user-authored nodes and scripts inert while editing the root property.
	if path.get_extension() != "tscn": return ""
	var scene := ResourceLoader.load(path, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	if scene == null: return ""
	var size := preload("res://addons/rendot/presentation/native_ui/file_slots_panel.gd").capture_size(scene)
	size = Vector2i(dimensions.get("width", size.x), dimensions.get("height", size.y)).clampi(1, 8192)
	var lines := FileAccess.get_file_as_string(path).split("\n")
	var in_root := false
	var index := 0
	while index < lines.size():
		if not in_root:
			in_root = lines[index].begins_with("[node ")
		elif lines[index].begins_with("save_thumbnail_size ="):
			lines.remove_at(index)
			break
		elif lines[index].begins_with("["): break
		index += 1
	if not in_root: return ""
	lines.insert(index, "save_thumbnail_size = Vector2i(%d, %d)" % [size.x, size.y])
	return "\n".join(lines)
