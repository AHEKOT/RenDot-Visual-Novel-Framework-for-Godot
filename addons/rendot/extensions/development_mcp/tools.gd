@tool
extends RefCounted
## Editor-side RenDot authoring and playtest tools on the existing MCP endpoint.
const Scripts = preload("res://addons/rendot/extensions/development_mcp/script_tools.gd")
const Projects = preload("res://addons/rendot/extensions/development_mcp/project_tools.gd")
const Playtests = preload("res://addons/rendot/extensions/development_mcp/playtest_tools.gd")
const INSTRUCTIONS := "Use RenDot tools for .rds, RenDot registrations, Build and story debugging. Read the current revision and preview edits before applying. Save explicitly before Build or launching a test. If Godot MCP Toolkit is installed, use its tools for generic Godot scenes, nodes, and GDScript. Inspect an existing playtest before starting another."

var scripts: Scripts
var projects: Projects
var playtests: Playtests
var schemas := {}

func _init(workspace: Control, completion: RefCounted, debugger: EditorDebuggerPlugin) -> void:
	scripts = Scripts.new(completion)
	projects = Projects.new(workspace, scripts)
	playtests = Playtests.new(debugger, workspace, scripts)
	for definition in definitions(): schemas[definition.name] = definition.inputSchema

static func definitions() -> Array[Dictionary]:
	return Scripts.definitions() + Projects.definitions() + Playtests.definitions()

static func supports(name: String) -> bool:
	return name.begins_with("rendot_script_") or name.begins_with("rendot_project_") 		or name.begins_with("rendot_playtest_") or name.begins_with("rendot_story_check_")

func dispatch(name: String, args: Dictionary) -> Dictionary:
	var schema: Dictionary = schemas.get(name, {})
	if schema.is_empty(): return Scripts.problem("UNKNOWN_TOOL", name)
	for key in schema.required:
		if not args.has(key): return Scripts.problem("INVALID_ARGUMENTS", "Missing " + key + ".")
	for key in args:
		if not schema.properties.has(key) or not argument_matches(args[key], schema.properties[key]):
			return Scripts.problem("INVALID_ARGUMENTS", "Invalid " + key + ".")
	await projects.workspace.get_tree().process_frame
	if name.begins_with("rendot_script_"): return scripts.dispatch(name, args)
	if name.begins_with("rendot_project_"): return projects.dispatch(name, args)
	return await playtests.dispatch(name, args)

static func argument_matches(value, property: Dictionary) -> bool:
	if property.has("enum"): return value in property.enum
	match property.get("type"):
		"string": return value is String
		"integer": return (value is int or value is float) and is_finite(value) and floor(value) == value and abs(value) <= 2147483647
		"object": return value is Dictionary
		"boolean": return value is bool
	return false
