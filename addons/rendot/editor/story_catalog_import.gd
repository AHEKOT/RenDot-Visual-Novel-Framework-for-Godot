@tool
extends RefCounted

const ProjectSettingsImport = preload("res://addons/rendot/editor/project_setting_import.gd")
const Characters = preload("res://addons/rendot/runtime/character_catalog.gd")
const DialogueEffects = preload("res://addons/rendot/presentation/native_ui/dialogue_effects.gd")
const Transition = preload("res://addons/rendot/runtime/interface_transition.gd")
const State = preload("res://addons/rendot/runtime/state_catalog.gd")
const Expr = preload("res://addons/rendot/language/expression_parser.gd")
const Expressions = preload("res://addons/rendot/language/expressions.gd")
const API = preload("res://addons/rendot/language/native_api.gd")
const Document = preload("res://addons/rendot/language/source_document.gd")

# Only move declarations which can be faithfully edited as native values.
# Untranslated expressions, redefinitions and conditional declarations keep their source ordering.
static func extract(files: Dictionary, origins: Dictionary, program: Dictionary, migration: Dictionary) -> Dictionary:
	var settings := ProjectSettingsImport.Settings.new()
	var characters := Characters.new()
	var state := State.new()
	var scene_reads := gui_reads(files, migration.controllers)
	var records: Array = program.native_initialization + program.native_defaults
	var counts := {}
	var declarations := {}
	# New Ren'Py imports use the SDK's playback defaults. Existing native
	# resources retain their previous defaults when rebuilt.
	settings.skip_delay = 5.0
	settings.auto_forward_after_click = false
	for record in records:
		if record.kind not in ["define", "default"]: continue
		counts[record.name] = int(counts.get(record.name, 0)) + 1
		declarations.get_or_add(record.file, {})[int(record.line)] = record
	for file in files:
		var lines: PackedStringArray = files[file].split("\n")
		for row in Document.rows(files[file]):
			var record: Dictionary = declarations.get(file, {}).get(row.line, {})
			if row.indent != 0 or record.is_empty() or counts[record.name] != 1 or record.has("guards"): continue
			if not row.text.begins_with(record.kind + " ") or record.name.count(".") > 1: continue
			var character := read_character(record.value) if record.kind == "define" and not record.name.contains(".") else null
			var order := int(record.priority)
			if character != null:
				character.alias = record.name
				character.resource_name = record.name
				characters.characters.append(character)
				characters.initialization_order[record.name] = order
			elif record.kind == "define" and place_interface_value(record, settings, migration, scene_reads):
				if record.name.begins_with("config.") or record.name == "gui.about" and (scene_reads.has("about") or scene_reads.has("*")): settings.initialization_order[record.name] = order
			else:
				var node := plain_value(record.value)
				if not is_literal(node): continue
				var evaluator := Expressions.new()
				var value = evaluator.eval_node(node, {})
				if not evaluator.error.is_empty() or not API.state_value_valid(value): continue
				if str(record.name).get_slice(".", 0) in ["config", "preferences", "build", "gui"]:
					if not ProjectSettingsImport.read_literal(record.kind, record.name, value, settings, order, record.origin, migration): continue
				else:
					if record.kind == "define": state.constants[record.name] = value
					elif record.name.begins_with("persistent."): state.profile[record.name.trim_prefix("persistent.")] = value
					else: state.new_game[record.name] = value
					state.initialization_order[record.kind + " " + record.name] = order
			for number in range(row.line - 1, row.end): lines[number] = ""
			if origins.has(file): origins[file].erase(row.line)
		files[file] = "\n".join(lines)
	return {"settings": settings, "characters": characters, "initial_state": state}

static func plain_value(node: Dictionary) -> Dictionary:
	if node.get("type") == "Call" and node.func.get("id") in ["_", "_p", "__"] and node.args.size() == 1 and node.keywords.is_empty() and node.args[0].get("type") == "Constant" and node.args[0].value is String:
		return node.args[0]
	return node

# Check the converted controllers and the remaining story, including text interpolation.
static func gui_reads(files: Dictionary, controllers: Array) -> Dictionary:
	var reads := {}
	var access := RegEx.create_from_string('\\bgui\\.([a-zA-Z_][a-zA-Z_0-9]*)|member_value\\((?:context\\["gui"\\]|read_context\\(context, "gui"\\)), "([a-zA-Z_][a-zA-Z_0-9]*)"\\)')
	var target := RegEx.create_from_string("^(?:define|default)\\s+(?:-?\\d+\\s+)?gui\\.\\w+\\s*=")
	var whole_namespace := RegEx.create_from_string('\\bgui\\s*(?:\\[|$|[),}\\]])')
	var lookup := RegEx.create_from_string('service\\("(?:hasattr|getattr)", \\[(?:context\\["gui"\\]|read_context\\(context, "gui"\\)), "([a-zA-Z_]\\w*)"')
	var source_lookup := RegEx.create_from_string("(?:hasattr|getattr)\\(\\s*gui\\s*,\\s*['\"]([a-zA-Z_]\\w*)['\"]")
	for controller: String in controllers:
		for found in access.search_all(controller): reads[found.get_string(1) + found.get_string(2)] = true
		for found in lookup.search_all(controller): reads[found.get_string(1)] = true
		var remaining := lookup.sub(access.sub(controller, "", true), "", true)
		if remaining.contains('read_context(context, "gui")') or remaining.contains('context["gui"]'): reads["*"] = true
	for content: String in files.values():
		for row in Document.rows(content):
			var expression := target.sub(row.text, "")
			for found in access.search_all(expression): reads[found.get_string(1)] = true
			for found in source_lookup.search_all(expression): reads[found.get_string(1)] = true
			if whole_namespace.search(source_lookup.sub(access.sub(expression, "", true), "", true)): reads["*"] = true
	return reads

static func place_interface_value(record: Dictionary, settings, migration: Dictionary, reads: Dictionary) -> bool:
	var key: String = record.name.get_slice(".", 1)
	var node := plain_value(record.value)
	if record.name.begins_with("gui."):
		if key == "about" and node.get("type") == "Constant" and node.value is String:
			var consumed := reads.has(key) or reads.has("*")
			# A custom About layout may own different credits while other scripts still read gui.about.
			if consumed and not migration.about_content.is_empty() and migration.about_content.about_description != node.value: return false
			if consumed or not migration.has_about_screen: settings.about_description = node.value
			return true
		if key == "text_font":
			var font_node := node
			if node.get("type") == "Call" and Expressions.new().call_name(node.func) == "ui.preference" and node.args.size() == 2:
				font_node = node.args[1]
			if font_node.get("type") == "Constant" and font_node.value is String:
				var resolver := preload("res://addons/rendot/editor/native_theme_import.gd").new()
				resolver.assets = migration.assets
				var font := resolver.resource(font_node, "font") as Font
				if font == null:
					migration.issues.append({"severity": "error", "code": "bundled-font", "file": record.file, "line": record.line, "message": "Missing game font: " + font_node.value})
					return false
				settings.default_font = font
		if key == "language" and node.get("type") == "Constant" or key == "history_allow_tags" or migration.scene_gui_values.has(record.name):
			return not reads.has(key) and not reads.has("*")
		return false
	if record.name == "config.default_language" and node.type == "Constant" and (node.value == null or node.value is String):
		settings.default_language = "" if node.value == null else node.value
		return true
	if not record.name.begins_with("config."): return false
	var dialogue := DialogueEffects.FIELDS.has(key)
	if not dialogue and not settings.MENU_EFFECTS.has(key): return false
	var effect: Transition
	if node.type == "Name" and node.id in ["fade", "dissolve"]:
		effect = Transition.new()
		effect.effect = int(node.id == "fade")
	elif node.type == "Call" and node.func.get("id") == "Dissolve" and node.keywords.is_empty() and node.args.size() == 1 and node.args[0].get("type") == "Constant" and (node.args[0].value is int or node.args[0].value is float) and node.args[0].value >= 0:
		effect = Transition.new()
		effect.seconds = node.args[0].value
	elif node.type != "Constant" or node.value != null: return false
	if dialogue: migration.dialogue_effects.set(DialogueEffects.FIELDS[key], effect)
	else: settings.set(settings.MENU_EFFECTS[key], effect)
	return true

static func is_literal(node: Dictionary) -> bool:
	match node.get("type"):
		"Constant": return true
		"List", "Tuple", "Set": return node.elts.all(is_literal)
		"Dict": return node.keys.all(is_literal) and node.values.all(is_literal)
		"UnaryOp": return node.op in ["UAdd", "USub"] and node.operand.get("type") == "Constant"
	return false

static func read_character(node: Dictionary) -> Characters.Character:
	if node.get("type") != "Call" or node.func != {"type": "Name", "id": "Character"} or node.args.size() > 1: return null
	var display := plain_value(node.args[0]) if not node.args.is_empty() else Expr.constant(null)
	if display.get("type") != "Constant" or not (display.value == null or display.value is String): return null
	var character := Characters.Character.new()
	character.use_parent_name = display.value == null
	if not character.use_parent_name: character.display_name = display.value
	for keyword in node.keywords:
		var key: String = keyword.arg
		if key == "kind" and keyword.value.get("type") == "Name":
			if keyword.value.id == "nvl": character.dialogue_mode = 1
			else: character.inherit_settings_from = keyword.value.id
			continue
		if not is_literal(keyword.value): return null
		var evaluator := Expressions.new()
		var value = evaluator.eval_node(keyword.value, {})
		if not evaluator.error.is_empty() or not API.state_value_valid(value): return null
		if value is String and not value.is_empty() and key in ["color", "who_color", "image", "voice_tag"]:
			match key:
				"color":
					if character.name_color_keyword == "who_color": character.dialogue_style_overrides["color"] = value
					else: character.name_color = value
				"who_color":
					if not character.name_color.is_empty(): character.dialogue_style_overrides["color"] = character.name_color
					character.name_color_keyword = "who_color"
					character.name_color = value
				"image": character.image_tag = value
				"voice_tag": character.voice_tag = value
		else: character.dialogue_style_overrides[key] = value
	return character

static func literal_node(value) -> Dictionary:
	if value is Array: return {"type": "List", "elts": value.map(literal_node)}
	if value is Dictionary:
		return {"type": "Dict", "keys": value.keys().map(func(key): return Expr.constant(str(key))), "values": value.values().map(literal_node)}
	return Expr.constant(value)

static func records(characters: Characters, state: State, issues: Array, settings: ProjectSettingsImport.Settings = null, dialogue: DialogueEffects = null) -> Array:
	var result := []
	var names := {}
	if characters != null:
		for character in characters.characters:
			if character == null or not character.alias.is_valid_identifier() or names.has(character.alias):
				problem(issues, characters.resource_path, "Character aliases must be unique identifiers.")
				continue
			var properties := character.dialogue_style_overrides.duplicate()
			if not character.name_color.is_empty(): properties[character.name_color_keyword] = character.name_color
			if not character.image_tag.is_empty() or not character.custom_sprite_folder.is_empty() or not character.sprite_name_overrides.is_empty() or (not characters.initialization_order.has(character.alias) and character.inherit_settings_from.is_empty()):
				properties["image"] = character.stage_tag()
			if not character.voice_tag.is_empty(): properties["voice_tag"] = character.voice_tag
			if not API.state_value_valid(properties):
				problem(issues, characters.resource_path, "Character properties must be serializable for " + character.alias)
				continue
			var keywords := []
			for key in properties: keywords.append({"type": "keyword", "arg": key, "value": literal_node(properties[key])})
			if not character.inherit_settings_from.is_empty() or character.dialogue_mode == 1:
				var base: String = character.inherit_settings_from if not character.inherit_settings_from.is_empty() else "nvl"
				if not base.is_valid_identifier() or not character.inherit_settings_from.is_empty() and character.dialogue_mode == 1:
					problem(issues, characters.resource_path, "Choose either a base character or NVL mode for " + character.alias)
					continue
				keywords.append({"type": "keyword", "arg": "kind", "value": {"type": "Name", "id": base}})
			var expression := {"type": "Call", "func": {"type": "Name", "id": "Character"}, "args": [Expr.constant(null if character.use_parent_name and (character.display_name.is_empty() or not character.inherit_settings_from.is_empty()) else character.display_name)], "keywords": keywords}
			append_record(result, characters, "define", character.alias, expression, characters.initialization_order.get(character.alias, 0))
			names[character.alias] = true
	if settings != null:
		var defaults := ProjectSettingsImport.Settings.new()
		for key: String in ProjectSettingsImport.FIELDS:
			var field: String = ProjectSettingsImport.FIELDS[key]
			var value = settings.get(field)
			# Player defaults have no statement order or story identity.
			if not settings.initialization_order.has(key) and (value == defaults.get(field) or field in ["skip_delay", "auto_forward_after_click"]): continue
			if field in ["history_entries", "nvl_page_lines"] and value == -1: value = null
			if not ProjectSettingsImport.supported(field, value):
				problem(issues, settings.resource_path, "Invalid setting: " + field)
				continue
			var kind := "default" if key.begins_with("preferences.") else "define"
			append_record(result, settings, kind, key, literal_node(value), settings.initialization_order.get(key, 0))
	if state != null:
		var fields := state.field_values()
		for message in fields.errors: problem(issues, state.resource_path, message)
		for group in ["constants", "new_game", "profile"]:
			var kind := "define" if group == "constants" else "default"
			for key in fields.groups[group]:
				var name: String = "persistent." + key if group == "profile" else key
				var parts := name.split(".")
				var value = fields.groups[group][key]
				if parts.size() > 2 or not Array(parts).all(func(part): return part.is_valid_identifier()) or names.has(name) or not API.state_value_valid(value):
					problem(issues, state.resource_path, "Invalid or duplicate " + kind + " in state catalog: " + name)
					continue
				names[name] = true
				append_record(result, state, kind, name, literal_node(value), state.initialization_order.get(kind + " " + name, 0))
	if settings != null:
		if settings.initialization_order.has("config.default_language"):
			append_record(result, settings, "define", "config.default_language", Expr.constant(null if settings.default_language.is_empty() else settings.default_language), settings.initialization_order["config.default_language"])
		if settings.initialization_order.has("gui.about"):
			append_record(result, settings, "define", "gui.about", Expr.constant(settings.about_description), settings.initialization_order["gui.about"])
		for key in settings.MENU_EFFECTS.keys() + DialogueEffects.FIELDS.keys():
			var name: String = "config." + key
			var effect: Transition
			if settings.MENU_EFFECTS.has(key): effect = settings.get(settings.MENU_EFFECTS[key])
			elif dialogue != null: effect = dialogue.get(DialogueEffects.FIELDS[key])
			if effect != null or settings.initialization_order.has(name):
				append_record(result, settings, "define", name, effect.expression() if effect != null else Expr.constant(null), settings.initialization_order.get(name, 0))
	return result

static func append_record(result: Array, resource: Resource, kind: String, name: String, value: Dictionary, order: int) -> void:
	var path := resource.resource_path.get_file()
	if path.is_empty(): path = "characters.tres" if resource is Characters else "config.tres" if resource is ProjectSettingsImport.Settings else "state.tres"
	var origin := {"file": path, "line": result.size() + 1}
	result.append({"kind": kind, "name": name, "value": value, "priority": order, "origin": origin, "file": path, "line": result.size() + 1, "sequence": result.size()})

static func problem(issues: Array, path: String, message: String) -> void:
	issues.append({"file": path, "line": 1, "message": message, "severity": "error", "code": "story-catalog"})
