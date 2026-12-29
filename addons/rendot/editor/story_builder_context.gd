@tool
extends RefCounted
## Static choices at an insertion point. Never runs the story or instantiates scenes.

const Placement = preload("res://addons/rendot/editor/story_builder_placement.gd")
const Compiler = preload("res://addons/rendot/language/native_compiler.gd")
const Images = preload("res://addons/rendot/runtime/image_attributes.gd")
const NativeCatalogs = preload("res://addons/rendot/editor/native_catalogs.gd")
const StageCalls = preload("res://addons/rendot/runtime/stage_calls.gd")

static func stage_at(view: Dictionary) -> Dictionary:
	var stage := {}
	if view.is_empty() or view.parents.is_empty(): return stage
	var rows: Array = view.rows
	var label_index: int = view.parents[0]
	if Placement.word(rows[label_index]) != "label": return stage
	var row_index := label_index + 1
	while row_index < rows.size() and rows[row_index].line < view.position:
		var row: Dictionary = rows[row_index]
		var command := Placement.word(row)
		if command in ["if", "elif", "else", "menu"] and row_index not in view.parents:
			var end := Placement.after_block(rows, row_index)
			# At a branch join, only unconditional stage facts reach the insertion point.
			for child in range(row_index + 1, end):
				if stage_effect(rows[child].text):
					stage.clear()
					break
			row_index = end
			continue
		if row.text.ends_with(":") and row_index not in view.parents:
			row_index = Placement.after_block(rows, row_index)
		else:
			row_index += 1
		if command in ["call", "jump", "return"] and not row.text.begins_with("call screen "):
			stage.clear()
			continue
		if row.text.begins_with("invoke stage."):
			var call := stage_call(row.text)
			if call.has("command"): apply_stage(stage, call.command, call)
			elif stage_effect(row.text): stage.clear()
			continue
		if command not in ["scene", "show", "hide"] or row.text.begins_with(command + " screen "): continue
		apply_stage(stage, command, stage_statement(row.text, command))
	return stage

static func apply_stage(stage: Dictionary, command: String, statement: Dictionary) -> void:
	var layer: String = statement.layer
	if command == "scene": stage.erase(layer)
	if statement.tag.is_empty():
		if command in ["show", "hide"]: stage.erase(layer)
		return
	var actors: Dictionary = stage.get_or_add(layer, {})
	if command == "hide": actors.erase(statement.tag)
	else: actors[statement.tag] = statement.image

static func stage_effect(text: String) -> bool:
	var command := text.get_slice(" ", 0)
	return command in ["scene", "show", "hide", "call", "jump", "return"] or text.begins_with("invoke stage.show(") or text.begins_with("invoke stage.hide(") or text.begins_with("invoke stage.clear(")

static func stage_call(text: String) -> Dictionary:
	var call := Compiler.Expr.new().parse(Compiler.split_clause(text.trim_prefix("invoke "), "->")[0])
	if call.get("type") != "Call": return {}
	var name := Compiler.Expressions.new().call_name(call.func)
	if name not in ["stage.show", "stage.hide", "stage.clear"]: return {}
	var keywords := {}
	for keyword in call.keywords: keywords[keyword.arg] = keyword.value
	var layer: Dictionary = StageCalls.argument(name, call.args, keywords, "layer", {"type": "Constant", "value": "master"})
	var image := StageCalls.literal_name(StageCalls.argument(name, call.args, keywords, "name", {}))
	var tag: Dictionary = StageCalls.argument(name, call.args, keywords, "tag", {"type": "Constant", "value": null})
	if layer.get("type") != "Constant" or tag.get("type") != "Constant": return {}
	return {"command": "scene" if name == "stage.clear" else name.get_slice(".", 1), "layer": "master" if layer.value == null else str(layer.value), "tag": image.get_slice(" ", 0) if tag.value == null else str(tag.value), "image": image}

static func stage_statement(text: String, command: String) -> Dictionary:
	var tail := text.substr(command.length()).strip_edges().trim_suffix(":")
	var tokens := Compiler.Expr.new().lex(tail)
	var clauses := Compiler.image_clauses(tokens)
	var target := tail.left(clauses[0].start).strip_edges() if not clauses.is_empty() else tail
	var layer := "master"
	var literal: bool = not tokens.is_empty() and tokens[0].get("value") is String
	var caption: bool = command != "hide" and tokens.size() > 1 and tokens[0].text == "text" and tokens[1].get("value") is String
	var computed := target.begins_with("expression ") or literal or caption
	var tag := "text" if caption else "" if computed else target.get_slice(" ", 0)
	for index in clauses.size():
		var clause: Dictionary = clauses[index]
		var end: int = clauses[index + 1].start if index + 1 < clauses.size() else tail.length()
		var value := tail.substr(clause.end, end - clause.end).strip_edges()
		if clause.text == "onlayer": layer = value
		if clause.text == "as": tag = value
	return {"layer": layer, "tag": tag, "image": "" if computed else target}

static func character_binding(index: RefCounted, speaker: String) -> Dictionary:
	var expression := Compiler.Expr.new().parse(speaker.strip_edges())
	if expression.get("type") == "Constant" and expression.get("value") is String: speaker = "name_only"
	var binding := {}
	var seen := {}
	while not speaker.is_empty() and not seen.has(speaker):
		seen[speaker] = true
		var item: Dictionary = index.symbols.get("character", {}).get(speaker, {})
		var properties: Dictionary = item.get("character", {})
		var config: Resource = index.config
		if config != null and config.characters != null and item.get("path") == config.characters.resource_path:
			var character = config.characters.by_alias(speaker)
			if character != null:
				properties = character.dialogue_style_overrides.duplicate()
				properties["base"] = character.inherit_settings_from
				if not character.image_tag.is_empty() or not character.custom_sprite_folder.is_empty() or not character.sprite_name_overrides.is_empty() or (not config.characters.initialization_order.has(speaker) and character.inherit_settings_from.is_empty()):
					properties["image"] = character.stage_tag()
		for key in ["image", "image_layer"]:
			if properties.has(key) and not binding.has(key): binding[key] = properties[key]
		speaker = properties.get("base", "")
	var tag = binding.get("image", "")
	var layer = binding.get("image_layer", "master")
	if not tag is String or not tag.is_valid_identifier() or not layer is String or layer.is_empty(): return {}
	if index.config != null and layer != "transient" and layer not in index.config.stage_layers: return {}
	return {"tag": tag, "layer": layer}

static func image_family(index: RefCounted, tag: String) -> Dictionary:
	var family := {}
	if tag.is_empty(): return family
	var definitions: Dictionary = index.symbols.get("image", {})
	for name: String in definitions:
		if name != tag and not name.begins_with(tag + " "): continue
		var profile = appearance_profile(index, definitions, name)
		family[name] = {"appearance": profile} if profile is Dictionary and Images.Profile.data_error(profile).is_empty() else {}
	return family

static func appearance_profile(index: RefCounted, definitions: Dictionary, name: String):
	var seen := {}
	while definitions.has(name) and not seen.has(name):
		seen[name] = true
		var native: PackedScene = index.config.stage_scenes.get(name) if index.config != null else null
		if native != null: return NativeCatalogs.scene_appearance(native)
		var item: Dictionary = definitions[name]
		if item.has("layered_source"):
			var output := Compiler.new().compile({"appearance.rds": item.layered_source}, [], {}, "rendot-v1", PackedStringArray(definitions.keys()))
			return output.program.images.get(name, {}).get("appearance")
		name = item.get("appearance_source", "")
	return null

static func appearance_attributes(family: Dictionary, prefix: String) -> Array:
	var attributes := {}
	for name: String in family:
		if name != prefix and not name.begins_with(prefix + " "): continue
		for attribute in Images.words(name.substr(prefix.length())):
			attributes[attribute] = true
		for attribute in family[name].get("appearance", {}).get("attributes", []):
			attributes[attribute] = true
	var result := attributes.keys()
	result.sort()
	return result

static func parameter_names(source: String, label := false) -> Array:
	var names := []
	for parameter in Compiler.split_expressions(source):
		if label and parameter == "/":
			names.clear()
			continue
		var name := parameter.get_slice("=", 0).strip_edges()
		if name.is_valid_identifier(): names.append(name)
	return names

static func screen_parameters(scene: PackedScene) -> Array:
	if scene == null: return []
	var state := scene.get_state()
	while state != null and state.get_node_count() > 0:
		for property in state.get_node_property_count(0):
			if state.get_node_property_name(0, property) == &"parameter_names":
				return Array(state.get_node_property_value(0, property))
		state = state.get_base_scene_state()
	return []
