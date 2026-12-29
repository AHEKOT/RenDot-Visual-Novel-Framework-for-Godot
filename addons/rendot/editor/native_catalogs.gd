@tool
extends RefCounted
## One-time publication of authored engine resources. Build never regenerates them.
const Profile = preload("res://addons/rendot/presentation/appearance_profile.gd")
const LayeredActor = preload("res://addons/rendot/presentation/layered_actor.gd")
const Part = preload("res://addons/rendot/presentation/appearance_part.gd")
const Proxy = preload("res://addons/rendot/presentation/layered_actor_proxy.gd")
const ProxyImport = preload("res://addons/rendot/editor/native_proxy_import.gd")
const DialogueTranslation = preload("res://addons/rendot/runtime/dialogue_translation.gd")
const LOCALES := {"english": "en", "russian": "ru", "french": "fr", "spanish": "es", "german": "de", "italian": "it", "japanese": "ja", "korean": "ko", "schinese": "zh_CN", "tchinese": "zh_TW", "portuguese": "pt", "ukrainian": "uk", "polish": "pl", "turkish": "tr", "indonesian": "id"}

static func published_transforms(scene: PackedScene) -> Array:
	return state_transforms(scene.get_state())

static func state_transforms(state: SceneState) -> Array:
	var names := state_transforms(state.get_base_scene_state()) if state.get_base_scene_state() else []
	for node in state.get_node_count():
		for property in state.get_node_property_count(node):
			var property_name := str(state.get_node_property_name(node, property))
			if property_name != "libraries" and not property_name.begins_with("libraries/"): continue
			var value = state.get_node_property_value(node, property)
			if not value is AnimationLibrary and not value is Dictionary: continue
			for library in [value] if value is AnimationLibrary else value.values():
				for clip in library.get_animation_list():
					var animation: Animation = library.get_animation(clip)
					for name in [str(animation.get_meta("rendot_transform", ""))] + animation.get_meta("rendot_included_transforms", []):
						if not str(name).is_empty() and name not in names: names.append(name)
	return names

static func translations(catalogs: Dictionary) -> Dictionary[String, Translation]:
	var result: Dictionary[String, Translation] = {}
	for language in catalogs:
		var source: Dictionary = catalogs[language]
		var resource := Translation.new()
		var locale := TranslationServer.standardize_locale(language)
		resource.locale = LOCALES.get(language, locale if locale.get_slice("_", 0) in TranslationServer.get_all_languages() else "en")
		var strings: Dictionary = source.get("strings", source)
		for key in strings:
			if strings[key] is String: resource.add_message(key, strings[key])
		# Keep ordered dialogue segments, speaker overrides and language-specific GUI settings.
		for field in ["dialogue", "gui", "window_title", "assignments", "styles", "media_files", "media_aliases", "dialogue_voice", "dialogue_commands"]:
			if source.has(field) and (source[field] is String or not source[field].is_empty()):
				var value = source[field]
				if field == "dialogue" and value is Dictionary:
					value = value.duplicate()
					for id in value:
						if not value[id] is Array: continue
						var sequence := DialogueTranslation.new()
						sequence.resource_name = str(id)
						sequence.segments.assign(value[id])
						value[id] = sequence
				resource.set_meta("rendot_" + str(field), value)
		result[language] = resource
	return result

static func runtime_translations(catalogs: Dictionary) -> Dictionary:
	var result := {}
	for language in catalogs:
		var resource: Translation = catalogs[language]
		if resource == null: continue
		var data := {"strings": {}, "dialogue": {}}
		for key in resource.get_message_list(): data.strings[key] = str(resource.get_message(key))
		for field in ["dialogue", "gui", "window_title", "assignments", "styles"]:
			if resource.has_meta("rendot_" + str(field)): data[field] = resource.get_meta("rendot_" + str(field))
		if data.dialogue is Dictionary:
			data.dialogue = data.dialogue.duplicate()
			for id in data.dialogue:
				if data.dialogue[id] is DialogueTranslation:
					data.dialogue[id] = data.dialogue[id].segments
		result[language] = data
	return result

static func scene_appearance(scene: PackedScene, sources: Dictionary = {}, depth := 0):
	var state := scene.get_state()
	return state_appearance(state, sources, depth)

static func state_appearance(state: SceneState, sources: Dictionary = {}, depth := 0):
	if depth > 32: return null
	if script_derives(actor_script(state), Proxy):
		var source := proxy_source(state, sources)
		if source.is_empty(): return null
		if source.has("profile"): return source.profile
		return scene_appearance(source.scene, sources, depth + 1)
	for index in state.get_node_property_count(0):
		if state.get_node_property_name(0, index) == &"appearance":
			var profile = state.get_node_property_value(0, index)
			if profile is Resource and profile.get_script() == Profile: return profile.data()
	return state_appearance(state.get_base_scene_state(), sources, depth) if state.get_base_scene_state() else null

static func proxy_source(state: SceneState, sources: Dictionary = {}) -> Dictionary:
	var props := ProxyImport.root_properties(state)
	var path = props.get("source_actor", NodePath("Source"))
	if not path is NodePath or path.is_absolute() or path.get_subname_count() > 0 or Array(str(path).split("/")).any(func(part): return part in ["..", ".", ""]): return {}
	for node in state.get_node_count():
		if str(state.get_node_path(node)).trim_prefix("./") != str(path): continue
		var scene := state.get_node_instance(node)
		if scene == null: return {}
		var result := {"scene": sources.get(scene.resource_path, scene), "path": str(path)}
		result["script"] = actor_script(result.scene.get_state())
		for index in state.get_node_property_count(node):
			if state.get_node_property_name(node, index) == &"script": result.script = state.get_node_property_value(node, index)
			if state.get_node_property_name(node, index) != &"appearance": continue
			var profile = state.get_node_property_value(node, index)
			result["profile"] = profile.data() if profile is Resource and profile.get_script() == Profile else null
		return result
	return proxy_source(state.get_base_scene_state(), sources) if state.get_base_scene_state() else {}

static func script_derives(script, base: Script) -> bool:
	if not script is Script: return false
	return script == base or script_derives(script.get_base_script(), base)

static func actor_script(state: SceneState):
	for property in state.get_node_property_count(0):
		if state.get_node_property_name(0, property) == &"script": return state.get_node_property_value(0, property)
	return actor_script(state.get_base_scene_state()) if state.get_base_scene_state() else null

static func part_error(state: SceneState, profile: Dictionary, root_path := ".") -> String:
	var nested := []
	var nodes := scene_nodes(state)
	for path in nodes:
		if root_path != "." and path != root_path and not path.begins_with(root_path + "/"): continue
		if nested.any(func(parent): return path.begins_with(parent + "/")): continue
		var properties: Dictionary = nodes[path]
		var script = properties.get("script")
		if path != root_path and script_derives(script, LayeredActor): nested.append(path); continue
		var part := script_derives(script, Part)
		var attribute = properties.get("attribute", "")
		var condition = properties.get("when_expression", "")
		if part and (not attribute is String or not attribute.is_empty() and attribute not in profile.get("attributes", [])): return "Appearance Part uses an unknown attribute: " + str(attribute)
		if part:
			if not condition is String: return "Appearance conditions require text."
			var problem := Part.condition_error(condition)
			if not problem.is_empty(): return problem
	return ""

static func scene_nodes(state: SceneState, depth := 0) -> Dictionary:
	if state == null or depth > 32: return {}
	var result := scene_nodes(state.get_base_scene_state(), depth + 1)
	for node in state.get_node_count():
		var path := str(state.get_node_path(node)).trim_prefix("./")
		var instance := state.get_node_instance(node)
		if instance:
			var children := scene_nodes(instance.get_state(), depth + 1)
			for child_path in children:
				var child: String = path if child_path == "." else child_path if path == "." else path + "/" + child_path
				var inherited: Dictionary = children[child_path]
				if path != "." and inherited.has("@owner"):
					var owner: String = inherited["@owner"]
					inherited["@owner"] = path if owner == "." else path.path_join(owner)
				result[child] = inherited.merged(result.get(child, {}), true)
		var properties: Dictionary = result.get(path, {})
		var type := state.get_node_type(node)
		if not type.is_empty() and not properties.has("@type"): properties["@type"] = type
		var owner := state.get_node_owner_path(node)
		if not owner.is_empty(): properties["@owner"] = str(owner).trim_prefix("./")
		for index in state.get_node_property_count(node): properties[str(state.get_node_property_name(node, index))] = state.get_node_property_value(node, index)
		result[path] = properties
	return result

static func appearance_error(scene: PackedScene, sources: Dictionary = {}, depth := 0, selected_profile = null) -> String:
	if depth > 32: return "Native proxy dependencies must be acyclic and at most 32 links deep."
	var state := scene.get_state()
	var script = actor_script(state)
	if not script_derives(script, LayeredActor) or not script.can_instantiate(): return "Assign a valid Layered Actor script to the appearance scene root."
	var profile = scene_appearance(scene, sources) if selected_profile == null else selected_profile
	if not profile is Dictionary: return "Proxy Source Actor must reference a complete native Layered Actor scene instance."
	var error := Profile.data_error(profile)
	if error.is_empty(): error = part_error(state, profile)
	if not error.is_empty(): return error
	if script_derives(script, Proxy):
		var source := proxy_source(state, sources)
		if source.is_empty() or not script_derives(source.script, LayeredActor) or not source.script.can_instantiate(): return "Proxy Source Actor must reference a complete native Layered Actor scene instance."
		error = part_error(state, profile, source.path)
		if not error.is_empty(): return error
		return appearance_error(source.scene, sources, depth + 1, source.get("profile"))
	return ""

static func appearance_dependency_paths(scene: PackedScene) -> PackedStringArray:
	# Preflight reads native scene rules and controllers through scene instances.
	# Pin those dependencies without constructing authored gameplay nodes.
	var paths := PackedStringArray()
	var pending: Array[String] = [scene.resource_path]
	var visited := {}
	while not pending.is_empty():
		var path: String = pending.pop_back()
		if path.is_empty() or path.contains("::") or visited.has(path): continue
		visited[path] = true
		if not FileAccess.file_exists(path): continue
		paths.append(path)
		for dependency in ResourceLoader.get_dependencies(path):
			var target: String = str(dependency).split("::")[-1]
			if target.get_extension() in ["tscn", "scn", "tres", "res", "gd"]: pending.append(target)
			elif FileAccess.file_exists(target) and target not in paths: paths.append(target)
	return paths

static func bind_appearances(config: Resource, result: Dictionary) -> void:
	var profiles := {}
	var sources := {}
	for scene in config.stage_scenes.values():
		if scene and not scene.resource_path.is_empty(): sources[scene.resource_path] = scene
	for name in config.stage_scenes:
		if config.stage_scenes[name] == null:
			result.issues.append({"file": config.resource_path, "line": 1, "code": "native-stage-scene", "severity": "warning", "message": "Missing PackedScene for stage image: " + str(name)})
			continue
		var profile = scene_appearance(config.stage_scenes[name], sources)
		var script = actor_script(config.stage_scenes[name].get_state())
		if profile == null:
			if script_derives(script, Proxy): result.issues.append({"file": config.stage_scenes[name].resource_path, "line": 1, "code": "native-appearance", "severity": "error", "message": "Proxy Source Actor must reference a complete native Layered Actor scene instance."})
			continue
		var error := appearance_error(config.stage_scenes[name], sources)
		if not error.is_empty(): result.issues.append({"file": config.stage_scenes[name].resource_path, "line": 1, "code": "native-appearance", "severity": "error", "message": error})
		else:
			const FlowActor = preload("res://addons/rendot/extensions/vnccs_flow/actor.gd")
			if script_derives(script, FlowActor):
				var props := ProxyImport.root_properties(config.stage_scenes[name].get_state())
				const Flow = preload("res://addons/rendot/extensions/vnccs_flow/state.gd")
				for costume in props.variants:
					error = Flow.preset_error(props.variants[costume])
					if not error.is_empty():
						result.issues.append({"file": config.stage_scenes[name].resource_path, "line": 1, "code": "native-appearance", "severity": "error", "message": str(costume) + " / " + error})
				error = Flow.configure(profile, props.variants, props.get("aliases", {}), name)
				if not error.is_empty():
					result.issues.append({"file": config.stage_scenes[name].resource_path, "line": 1, "code": "native-appearance", "severity": "error", "message": error})
				var family: String = props.get("side_image", "")
				if not family.is_empty():
					var aliases: Dictionary = props.get("side_emotions", {})
					error = Flow.portrait_error(family, props.get("portrait_size", FlowActor.DEFAULT_PORTRAIT_SIZE), aliases, profile)
					if profiles.has(family) or config.stage_scenes.has(family): error = "Duplicate Flow portrait " + family
					if not error.is_empty():
						result.issues.append({"file": config.stage_scenes[name].resource_path, "line": 1, "code": "native-appearance", "severity": "error", "message": error})
					else:
						profiles[family] = profile.merged({"flow_actor": name, "speaker": family.get_slice(" ", 1), "aliases": profile.aliases.merged(aliases, true)}, true)
						profile["flow_side"] = family
			profiles[name] = profile
	if not profiles.is_empty(): result.program["native_appearances"] = profiles

static func prepare_audio_layout(config: Resource) -> void:
	# Newly imported source channels become explicit native category routing.
	if config.audio_bus_layout:
		var index := 0
		while config.audio_bus_layout.get("bus/%d/name" % index) != null: index += 1
		for channel in config.audio_channel_mixers:
			var category := str(config.audio_channel_mixers[channel])
			if category == "sfx": config.audio_channel_mixers[channel] = "sound"; continue
			if config.audio_category_buses.has(category): continue
			var bus_name := "RenDot " + category
			config.audio_category_buses[category] = bus_name
			config.audio_bus_layout.set("bus/%d/name" % index, StringName(bus_name))
			config.audio_bus_layout.set("bus/%d/send" % index, config.audio_master_bus)
			index += 1

static func publish(config: Resource) -> Error:
	prepare_audio_layout(config)
	if config.audio_bus_layout:
		var audio_error := ResourceSaver.save(config.audio_bus_layout, config.audio_bus_layout.resource_path)
		if audio_error != OK: return audio_error
	return OK

static func publish_translations(config: Resource, root: String, catalogs: Dictionary) -> Error:
	var directory := root.path_join("localization")
	if not catalogs.is_empty():
		var error := DirAccess.make_dir_recursive_absolute(directory)
		if error != OK: return error
		var converted := translations(catalogs)
		var filenames := {}
		for language: String in converted:
			if config.translation_catalogs.has(language): continue
			var stem := "default" if language.is_empty() else language.validate_filename()
			# The source language and a language named "default" are separate catalogs.
			if filenames.has(stem.to_lower()): stem += "-" + language.sha256_text().left(12)
			filenames[stem.to_lower()] = true
			var path := directory.path_join(stem + ".tres")
			if FileAccess.file_exists(path): return ERR_ALREADY_EXISTS
			var resource: Translation = converted[language]
			error = ResourceSaver.save(resource, path)
			if error != OK: return error
			resource.take_over_path(path)
			config.translation_catalogs[language] = resource
	return OK
