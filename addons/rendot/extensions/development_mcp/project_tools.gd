@tool
extends RefCounted

const Model = preload("res://addons/rendot/editor/project_model.gd")
const Service = preload("res://addons/rendot/editor/project_service.gd")
const ScriptTools = preload("res://addons/rendot/extensions/development_mcp/script_tools.gd")
const Tool = preload("res://addons/rendot/extensions/localization_mcp/agent.gd")

const GAME_FIELDS := {"rollback_limit": [1, Model.Config.StoryState.MAX_ROLLBACK_LIMIT, true], "instruction_budget": [100, 1000000, true],
	"auto_forward_voice_delay": [0, 30, false]}
const PLAYBACK_FIELDS := {"music_volume": [0, 1, false], "sound_volume": [0, 1, false], "voice_volume": [0, 1, false],
	"auto_time": [0, 30, false], "text_speed": [0, 200, false], "autosave_slots": [0, 1000, true],
	"quicksave_slots": [0, 1000, true], "wait_for_voice": [], "sustain_voice": [], "voice_enabled": []}
const TOOLKIT := "res://addons/godot_mcp_toolkit/plugin.cfg"

var workspace: Control
var scripts: ScriptTools

func _init(panel: Control, story: ScriptTools) -> void:
	workspace = panel
	scripts = story

static func definitions() -> Array[Dictionary]:
	var string := {"type": "string"}
	var scope := {"enum": ["game", "playback"]}
	return [
		Tool.tool("rendot_project_inspect", "Inspect the registered game, setup status, enabled MCP integrations and game or playback settings.", {"scope": scope}, [], true),
		Tool.tool("rendot_project_create", "Create and register a blank RenDot game in an empty Godot project. Poll project inspect for the result.", {"title": string, "root": string}, ["title"], false),
		Tool.tool("rendot_project_settings", "Update validated RenDot game or playback fields using the settings revision from project inspect.", {"scope": scope, "revision": string, "fields": {"type": "object"}}, ["scope", "revision", "fields"], false),
		Tool.tool("rendot_project_register", "Register a character alias or an existing PackedScene for the RenDot stage or an interaction. Existing entries are protected.", {"kind": {"enum": ["character", "stage_scene", "interaction_scene"]},
			"name": string, "path": string, "display_name": string, "revision": string}, ["kind", "name", "revision"], false),
		Tool.tool("rendot_project_build", "Build and publish the registered game from saved story files.", {}, [], false),
	]

func dispatch(name: String, args: Dictionary) -> Dictionary:
	var path := Model.registration()
	var config := load(path) as Model.Config if not path.is_empty() else null
	if name == "rendot_project_inspect":
		if not args.has("scope"): return inspect(config)
		if config == null: return ScriptTools.problem("NO_GAME", "Register a RenDot game first.")
		return settings(config, str(args.scope))
	if name == "rendot_project_create": return create_game(args)
	if config == null: return ScriptTools.problem("NO_GAME", "Register a RenDot game first.")
	if workspace.job != null: return ScriptTools.problem("BUSY", "Wait for RenDot project setup.")
	match name:
		"rendot_project_settings": return update_settings(config, args)
		"rendot_project_register": return register_resource(config, args)
		"rendot_project_build": return build(config)
	return ScriptTools.problem("UNKNOWN_TOOL", name)

func inspect(config: Resource) -> Dictionary:
	var toolkit := ConfigFile.new()
	var installed := toolkit.load(TOOLKIT) == OK
	var enabled := installed and EditorInterface.is_plugin_enabled("godot_mcp_toolkit")
	var status := {"project": str(ProjectSettings.get_setting("application/config/name")),
		"editor_ready": workspace.ready_for_setup, "setup_running": workspace.job != null, "last_setup": workspace.setup_result,
		"godot_mcp_toolkit": {"installed": installed, "enabled": enabled, "version": toolkit.get_value("plugin", "version", "")}}
	if config != null:
		status["game"] = {"title": config.title, "version": config.version, "registration": config.resource_path, "source_root": config.source_root,
			"asset_root": config.asset_root, "main_scene": config.main_scene, "revision": FileAccess.get_sha256(config.resource_path),
			"characters_revision": FileAccess.get_sha256(config.characters.resource_path) if config.characters != null and FileAccess.file_exists(config.characters.resource_path) else ""}
	if enabled:
		status["tool_routing"] = {"rendot": "RenDot story, game registrations, settings and story playtests",
			"godot_mcp_toolkit": "Generic Godot scenes, nodes, GDScript and runtime inspection. Inspect the active playtest instead of starting a second one."}
	return status

func create_game(args: Dictionary) -> Dictionary:
	if not workspace.ready_for_setup: return ScriptTools.problem("BUSY", "Wait for Godot to finish scanning project resources.")
	var root := str(args.get("root", "res://game"))
	var title := str(args.get("title", "")).strip_edges()
	if not Model.registration().is_empty(): return ScriptTools.problem("GAME_EXISTS", "Create the game in a separate Godot project.")
	if not ScriptTools.project_path(root) or root == "res://" or title.is_empty() or title.length() > 160 or "\n" in title or "\r" in title:
		return ScriptTools.problem("INVALID_PROJECT", "Choose a new project-local game folder and a single-line title of up to 160 characters.")
	if FileAccess.file_exists(root) or DirAccess.dir_exists_absolute(root):
		return ScriptTools.problem("TARGET_EXISTS", "Choose a new game folder.")
	var error: Error = workspace.start_setup({"action": "create", "root": root, "title": title})
	if error != OK: return ScriptTools.problem("SETUP_FAILED", error_string(error))
	return {"status": "creating", "root": root}

func build(config: Resource) -> Dictionary:
	if not scripts.drafts(config).is_empty(): return ScriptTools.problem("UNSAVED_STORY", "Save the changed story revisions before publishing Build.")
	var edits: Dictionary = scripts.completion.saved_story_edits(config)
	var result := Service.new().build_registration(config.resource_path, Service.BuildMode.BUILD, {"editor_tree": true, "edits": edits})
	var report: Dictionary = result.get("report", {})
	if not report.is_empty(): scripts.completion.set_diagnostics(config.source_root, report)
	if result.get("runnable", false): scripts.completion.finish_story_edits(config, edits, true)
	return ScriptTools.diagnostics({"success": result.get("runnable", false), "message": result.get("message", ""), "report": report}, {})

func settings(config: Resource, scope: String) -> Dictionary:
	if scope not in ["game", "playback"]: return ScriptTools.problem("INVALID_SCOPE", "Choose game or playback settings.")
	var target: Resource = config if scope == "game" else config.settings
	if target == null or not FileAccess.file_exists(target.resource_path):
		return ScriptTools.problem("NO_RESOURCE", "Assign a saved settings resource in the Inspector first.")
	var persisted: Resource = ResourceLoader.load(target.resource_path, "", ResourceLoader.CACHE_MODE_IGNORE)
	if persisted == null: return ScriptTools.problem("READ_FAILED", "Cannot load the saved settings.")
	var fields := GAME_FIELDS if scope == "game" else PLAYBACK_FIELDS
	var values := {}
	for key in fields: values[key] = persisted.get(key)
	return {"scope": scope, "path": target.resource_path, "revision": FileAccess.get_sha256(target.resource_path),
		"values": values, "bounds": fields}

func update_settings(config: Resource, args: Dictionary) -> Dictionary:
	var scope := str(args.get("scope"))
	var before := settings(config, scope)
	if before.has("error"): return before
	var fields = args.get("fields")
	if not fields is Dictionary or fields.is_empty(): return ScriptTools.problem("INVALID_SETTINGS", "Provide fields to update.")
	var target: Resource = config if scope == "game" else config.settings
	var copy := writable_copy(target, args.get("revision", ""))
	if copy.has("error"): return copy
	for key: String in fields:
		if not before.bounds.has(key): return ScriptTools.problem("INVALID_SETTINGS", "This field is not editable through MCP: " + key)
		var bounds: Array = before.bounds[key]
		var value = fields[key]
		if bounds.is_empty():
			if not value is bool: return ScriptTools.problem("INVALID_SETTINGS", key + " requires a Boolean.")
		else:
			if not (value is float or value is int) or not is_finite(value) or value < bounds[0] or value > bounds[1] or (bounds[2] and floor(value) != value):
				return ScriptTools.problem("INVALID_SETTINGS", key + " is outside its supported type or range.")
			value = int(value) if bounds[2] else float(value)
		copy.resource.set(key, value)
	var written := save_resource(target, copy.resource, copy.revision)
	if written.has("error"): return written
	return settings(config, scope).merged({"takes_effect": "next_run_or_build"})

func register_resource(config: Resource, args: Dictionary) -> Dictionary:
	var kind := str(args.get("kind"))
	var key := str(args.get("name", "")).strip_edges()
	if kind not in ["character", "stage_scene", "interaction_scene"] or key.is_empty() or key.length() > 120 or not Array(key.split(" ")).all(func(part): return part.is_valid_identifier()):
		return ScriptTools.problem("INVALID_REGISTRATION", "Choose a supported registration kind and identifier.")
	if kind != "stage_scene" and not key.is_valid_identifier():
		return ScriptTools.problem("INVALID_REGISTRATION", "This name must be one identifier.")
	var target: Resource = config.characters if kind == "character" else config
	var copy := writable_copy(target, args.get("revision", ""))
	if copy.has("error"): return copy
	if kind == "character":
		if copy.resource.by_alias(key) != null: return ScriptTools.problem("EXISTS", "The character alias already exists.")
		var character := Model.Config.Characters.Character.new()
		character.alias = key
		character.display_name = str(args.get("display_name", key)).strip_edges().left(160)
		character.resource_name = character.display_name
		copy.resource.characters.append(character)
	else:
		var path := str(args.get("path", ""))
		if not ScriptTools.project_path(path) or path.get_extension() != "tscn" or not ResourceLoader.exists(path, "PackedScene"):
			return ScriptTools.problem("INVALID_SCENE", "Choose an existing project-local .tscn resource.")
		var scenes: Dictionary = copy.resource.stage_scenes if kind == "stage_scene" else copy.resource.interaction_scenes
		if scenes.has(key): return ScriptTools.problem("EXISTS", "This scene name is already registered.")
		var scene := load(path) as PackedScene
		if scene == null: return ScriptTools.problem("INVALID_SCENE", "Godot could not load the scene.")
		if kind == "interaction_scene" and not Service.interaction_scene_valid(scene):
			return ScriptTools.problem("INVALID_SCENE", "Choose a scene whose root script extends StoryInteraction.")
		scenes[key] = scene
	return save_resource(target, copy.resource, copy.revision).merged({"name": key, "kind": kind})

static func writable_copy(target: Resource, revision: String) -> Dictionary:
	if target == null or not ScriptTools.project_path(target.resource_path) or target.resource_path.get_extension() != "tres":
		return ScriptTools.problem("NO_RESOURCE", "Assign a saved project-local .tres resource first.")
	var current := FileAccess.get_sha256(target.resource_path)
	if current.is_empty() or current != revision: return ScriptTools.problem("CONFLICT", "Read the current resource revision before updating.")
	if EditorInterface.is_object_edited(target): return ScriptTools.problem("UNSAVED_RESOURCE", "Resolve the resource's Inspector edits first.")
	var fresh := ResourceLoader.load(target.resource_path, "", ResourceLoader.CACHE_MODE_IGNORE)
	if fresh == null: return ScriptTools.problem("READ_FAILED", "Cannot load the saved resource.")
	return {"resource": fresh, "revision": current}

static func save_resource(target: Resource, candidate: Resource, revision: String) -> Dictionary:
	var path := target.resource_path
	var staged := path.get_base_dir().path_join(".rendot-mcp-%d-%d.tres" % [OS.get_process_id(), Time.get_ticks_usec()])
	var error := ResourceSaver.save(candidate, staged)
	if error == OK:
		var uid := ResourceLoader.get_resource_uid(path)
		if uid != ResourceUID.INVALID_ID: error = ResourceSaver.set_uid(staged, uid)
	if error == OK and (FileAccess.get_sha256(path) != revision or EditorInterface.is_object_edited(target)):
		DirAccess.remove_absolute(staged)
		return ScriptTools.problem("CONFLICT", "The resource changed before it could be saved.")
	if error == OK:
		var service := Service.new()
		var contents := FileAccess.get_file_as_string(staged)
		if contents.is_empty(): error = ERR_FILE_CANT_READ
		else:
			service.publish_build({path: contents}, {path: revision})
			if not service.failures.is_empty(): error = ERR_FILE_CANT_WRITE
	if FileAccess.file_exists(staged): DirAccess.remove_absolute(staged)
	if error != OK: return ScriptTools.problem("WRITE_FAILED", "Could not publish settings: " + error_string(error))
	ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE)
	EditorInterface.get_resource_filesystem().update_file(path)
	return {"path": path, "revision": FileAccess.get_sha256(path)}
