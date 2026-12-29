@tool
extends RefCounted
## Registered Godot code. Original scripts from an import are never registered as extensions.
## Keep call results serializable; store game data in runner.variables or runner.persistent.
const BASE_PATH := "res://addons/rendot/runtime/native_extension.gd"

static func script_supported(script: Script) -> bool:
	while script != null:
		if script.resource_path == BASE_PATH: return true
		script = script.get_base_script()
	return false

static func legacy_call_names(script: Script) -> PackedStringArray:
	var inherited := script
	while inherited != null and inherited.resource_path != BASE_PATH:
		if inherited.has_script_method(&"call_names"): return script.new().call_names()
		inherited = inherited.get_base_script()
	return []

func call_names() -> PackedStringArray:
	return []

func initialize(_runner) -> void:
	pass

func invoke(_name: String, _args: Array, _kwargs: Dictionary, _runner) -> Dictionary:
	return {"handled": false}

func create_displayable(_descriptor: Dictionary, _player) -> Control:
	return null

func sample_transform(_descriptor: Dictionary, _elapsed: float, _initial: Dictionary) -> Dictionary:
	return {"handled": false}

func text_effects() -> Array[RichTextEffect]:
	return []

## A handled replacement can specify its visible character count, including zero for markup.
func format_text_tag(_tag: String, _argument: String) -> Dictionary:
	return {"handled": false}

## Opt-in debugger actions. Each entry supplies a description and a read_only flag.
func mcp_debug_actions() -> Dictionary:
	return {}

## Called only on registered extensions in a debug game attached to Godot.
func mcp_debug(_action: String, _arguments: Dictionary, _runner) -> Dictionary:
	return {"error": "The native extension does not implement this debug action."}
