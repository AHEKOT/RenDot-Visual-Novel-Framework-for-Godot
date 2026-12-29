@tool
class_name RenDotStoryMethod
extends Resource
## Explicit mapping from a RenDot name to a synchronous Godot method.
const API = preload("res://addons/rendot/language/native_api.gd")
const VALUE_TYPES := [TYPE_NIL, TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_STRING, TYPE_ARRAY, TYPE_DICTIONARY]

@export var call_name := ""
@export var target_script: Script
## Leave empty for a static query or a registered NativeExtension instance.
@export var target_path: NodePath
@export var method: StringName
@export_enum("Query", "Command") var mode := 0

static func catalog(bindings: Array, reserved := PackedStringArray(), extensions: Array = []) -> Dictionary:
	var methods := {}
	var errors := PackedStringArray()
	for binding in bindings:
		if binding == null:
			errors.append("Assign a Story Method resource.")
			continue
		var name: String = binding.call_name
		var signature: Dictionary = binding.signature()
		if not name.contains(".") or not qualified_name(name) or name.begins_with("renpy.") or name in reserved or name in API.names() or methods.has(name):
			errors.append("Invalid or duplicate story method name: " + name)
		elif signature.is_empty():
			errors.append("Assign a synchronous method with serializable parameter and return types for " + name + ".")
		elif binding.target_path.is_empty() and not signature.get("static", false) and extensions.count(binding.target_script) != 1:
			errors.append("Assign a node path, a static query, or one registered native extension for " + name + ".")
		else:
			methods[name] = signature
	return {"methods": methods, "errors": errors}

static func qualified_name(name: String) -> bool:
	return Array(name.split(".")).all(func(part): return part.is_valid_identifier())

func valid_path() -> bool:
	return target_path.is_empty() or (not target_path.is_absolute() and target_path.get_subname_count() == 0
		and ".." not in target_path.get_concatenated_names().split("/"))

func signature() -> Dictionary:
	if target_script == null or not valid_path() or method.is_empty() or str(method).begins_with("_") or mode not in [0, 1]: return {}
	var script := target_script
	while script != null:
		for info in script.get_script_method_list():
			if info.name != String(method): continue
			if info.flags & METHOD_FLAG_VARARG or not value_type(info["return"]) or not API.state_value_valid(info.default_args): return {}
			if not info.args.all(value_type): return {}
			var result := {"command": mode == 1, "args": info.args.map(func(arg): return {"name": arg.name, "type": arg.type}), "defaults": info.default_args, "return_type": info["return"].type}
			if info.flags & METHOD_FLAG_STATIC:
				if mode != 0 or not target_path.is_empty(): return {}
				result["static"] = true
			return result
		script = script.get_base_script()
	return {}

func bind_to(root: Node, extensions: Array = []) -> Callable:
	if target_path.is_empty():
		if signature().get("static", false): return Callable(target_script, method)
		for extension in extensions:
			if extension.get_script() == target_script and extension.has_method(method): return Callable(extension, method)
		return Callable()
	if not valid_path(): return Callable()
	var target := root.get_node_or_null(target_path)
	if target == null or (target != root and not root.is_ancestor_of(target)) or not target.is_node_ready() or target.get_script() != target_script or not target.has_method(method): return Callable()
	return Callable(target, method)

static func value_type(info: Dictionary) -> bool:
	return info.type in VALUE_TYPES and (info.type not in [TYPE_ARRAY, TYPE_DICTIONARY] or info.hint_string.is_empty())

static func fingerprint(methods: Dictionary) -> String:
	return "" if methods.is_empty() else JSON.stringify(methods, "", true, true).sha256_text()

static func arguments(signature: Dictionary, args: Array, named: Dictionary, check_types := true) -> Dictionary:
	var parameters: Array = signature.args
	var first_default: int = parameters.size() - signature.defaults.size()
	if args.size() > parameters.size(): return {"error": "Too many positional arguments."}
	var values := args.duplicate()
	var unused := named.duplicate()
	for i in parameters.size():
		var parameter: Dictionary = parameters[i]
		if i < args.size():
			if named.has(parameter.name): return {"error": "Argument supplied twice: " + parameter.name}
		elif unused.has(parameter.name):
			values.append(unused[parameter.name])
			unused.erase(parameter.name)
		elif i >= first_default:
			values.append(signature.defaults[i - first_default])
		else: return {"error": "Missing argument: " + parameter.name}
		if check_types and not accepts(parameter.type, values[i]):
			return {"error": "%s requires %s." % [parameter.name, type_string(parameter.type)]}
	if not unused.is_empty(): return {"error": "Unknown named argument: " + str(unused.keys()[0])}
	return {"values": values}

static func accepts(type: int, value) -> bool:
	return API.state_value_valid(value) and (type == TYPE_NIL or typeof(value) == type or type == TYPE_FLOAT and value is int)

static func detach(value):
	return value.duplicate(true) if value is Array or value is Dictionary else value
