extends RefCounted

const StoryProgram = preload("res://addons/rendot/runtime/story_program.gd")
## Explicit debug entry points. Never edits the compiled artifact on disk.
const API = preload("res://addons/rendot/language/native_api.gd")
const ENTRY := "__rendot_debug_entry"
const KEYS := ["label", "screen", "file", "line", "instruction", "args", "kwargs", "arguments", "variables", "persistent", "skip", "main_menu"]

static func read_request(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null: return {"error": "Cannot read debug launch file: " + path}
	if file.get_length() > 1024 * 1024: return {"error": "Debug launch file exceeds 1 MiB."}
	var data = preload("res://addons/rendot/runtime/json_numbers.gd").parse_request(file.get_as_text())
	if data == null: return {"error": "Debug launch must be a JSON object with supported numbers: " + path}
	return {"request": data}

static func command_line(arguments: PackedStringArray) -> Dictionary:
	const PREFIX := "--rendot-debug="
	var paths := []
	for argument in arguments:
		if argument.begins_with(PREFIX): paths.append(argument.trim_prefix(PREFIX))
	if paths.is_empty(): return {}
	if paths.size() != 1: return {"error": "Supply one --rendot-debug=<file> option."}
	return read_request(paths[0])

static func validate(request: Dictionary, program: Dictionary, debug_build: bool, check_targets := true) -> String:
	if not debug_build: return "Debug entry points are disabled in release builds."
	for key in request:
		if key not in KEYS: return "Unknown debug launch field: " + str(key)
	if not API.state_value_valid(request): return "Debug state must contain finite JSON values with string keys."
	var targets := 0
	for key in ["label", "screen", "file", "instruction"]:
		if request.has(key):
			targets += 1
			if not request[key] is String or request[key].is_empty(): return "Debug " + key + " must be a nonempty string."
	if targets != 1: return "Choose exactly one debug label, screen, file/line or instruction ID."
	if request.has("line") != request.has("file"): return "A debug source location requires both file and line."
	if request.has("line") and (not request.line is int and not request.line is float or float(request.line) != floorf(float(request.line)) or request.line < 1): return "Debug source line must be a positive integer."
	for key in ["arguments", "kwargs", "variables", "persistent"]:
		if request.has(key) and not request[key] is Dictionary: return "Debug " + key + " must be an object."
	if request.has("args") and not request.args is Array: return "Debug args must be an array."
	if (request.has("args") or request.has("kwargs")) and not request.has("label"): return "Label args and kwargs apply only to label entry points."
	for key in ["skip", "main_menu"]:
		if request.has(key) and not request[key] is bool: return "Debug " + key + " must be true or false."
	if (request.has("arguments") or request.has("main_menu")) and not request.has("screen"): return "Arguments and main_menu apply only to screen entry points."
	for name in request.get("variables", {}):
		if not name.is_valid_identifier() or name in ["persistent", "store", "config", "gui", "renpy", "preferences"]: return "Invalid or reserved debug variable: " + name
	for group in ["variables", "persistent"]:
		for key in request.get(group, {}):
			var field: String = ("persistent." if group == "persistent" else "") + key
			var schema: Dictionary = program.get("state_schema", {}).get(field, {})
			if not schema.is_empty() and not preload("res://addons/rendot/runtime/state_field.gd").accepts(schema, request[group][key]):
				return "Invalid value type for story state field: " + field
	if not check_targets: return ""
	if not program.get("errors", []).is_empty(): return "Build and resolve blocking issues before using a debug entry point."
	if request.has("label") and preload("res://addons/rendot/language/label_addresses.gd").address(program.get("labels", {}), program.get("label_overrides", {}), request.label) < 0: return "Unknown debug label: " + request.label
	if request.has("screen"):
		var definitions: Array = program.get("screens", {}).get(request.screen, [])
		if definitions.is_empty(): return "Unknown debug screen: " + request.screen
		for definition in definitions:
			var error := preload("res://addons/rendot/runtime/screen_inputs.gd").error(definition.get("parameters", []), screen_arguments(request))
			if not error.is_empty(): return error
	if request.has("file") or request.has("instruction"):
		if instruction_index(request, program) < 0: return "No executable instruction matches the exact debug source location or ID."
	return ""

static func instruction_index(request: Dictionary, program: Dictionary) -> int:
	for index in StoryProgram.instruction_count(program):
		var op := StoryProgram.instruction(program, index)
		if request.has("instruction") and op.get("id") == request.instruction: return index
		if request.has("file") and op.get("file") == request.file and int(op.get("line", 0)) == int(request.line): return index
	return -1

static func screen_arguments(request: Dictionary) -> Array:
	var arguments := []
	for key in request.get("arguments", {}): arguments.append([key, {"type": "Constant", "value": request.arguments[key]}])
	return arguments

static func prepare(request: Dictionary, program: Dictionary) -> Dictionary:
	var result := program.duplicate(true)
	if result.has("instruction_source"):
		result.instructions = StoryProgram.materialize(program)
		result.erase("instruction_source")
	var label: String = request.get("label", ENTRY)
	if request.has("screen"):
		result.labels[ENTRY] = result.instructions.size()
		result.instructions.append({"op": "statement", "command": "call screen", "data": {"name": request.screen}, "arguments": screen_arguments(request), "screen_transition": null, "id": "rendot-debug-screen", "next": result.instructions.size() + 1, "file": "<debug>", "line": 1})
		result.instructions.append({"op": "return", "value": null, "id": "rendot-debug-return", "next": -1, "file": "<debug>", "line": 2})
	elif not request.has("label"): result.labels[ENTRY] = instruction_index(request, program)
	result["debug_launch"] = request.duplicate(true)
	result.hash = StoryProgram.fingerprint(result)
	return {"program": result, "label": label}
