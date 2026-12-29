extends RefCounted
## Serializable input bindings resolve live store paths after save/load and rollback.
const KINDS := ["VariableInputValue", "ScreenVariableInputValue", "LocalVariableInputValue", "DictInputValue", "FieldInputValue"]
var player
static func from_call(kind: String, args: Array, kwargs: Dictionary) -> Dictionary:
	var count := 2 if kind in ["DictInputValue", "FieldInputValue"] else 1
	if args.size() < count or args.size() > count + 2 or kwargs.keys().any(func(key): return key not in ["default", "returnable"]):
		return {"error": "Invalid input binding arguments for " + kind}
	if count == 1 and (not args[0] is String or args[0].is_empty()): return {"error": kind + " requires a variable path."}
	if args.size() > count and kwargs.has("default") or args.size() > count + 1 and kwargs.has("returnable"):
		return {"error": "Duplicate input option for " + kind}
	var enabled = args[count] if args.size() > count else kwargs.get("default", true)
	var returnable = args[count + 1] if args.size() > count + 1 else kwargs.get("returnable", false)
	if not enabled is bool or not returnable is bool: return {"error": "Input default and returnable require Boolean values."}
	var result := {"constructor": "StateInputValue", "args": args.slice(0, count), "kwargs": {}, "enabled": enabled, "default_enabled": enabled, "enter_disables": false}
	if kind != "VariableInputValue": result["binding"] = kind
	if returnable: result["returnable"] = true
	return result

static func descriptor(path: String, enabled := true, enter_disables := false) -> Dictionary:
	return {"constructor": "StateInputValue", "args": [path], "kwargs": {}, "enabled": enabled, "default_enabled": enabled, "enter_disables": enter_disables}
func target(path: String) -> Dictionary:
	var parts := path.trim_prefix("store.").split(".")
	var owner = player.vm.variables
	for index in parts.size() - 1:
		if not owner is Dictionary or not owner.has(parts[index]): player.vm.abort("Missing input store: " + path); return {}
		owner = owner[parts[index]]
	if not owner is Dictionary or not owner.has(parts[-1]): player.vm.abort("Missing input variable: " + path); return {}
	return {"owner": owner, "field": parts[-1]}
func write(path: String, text: String) -> bool:
	var problem := preload("res://addons/rendot/runtime/state_actions.gd").write_binding(player, path, text)
	return problem.is_empty()

func bind(control: LineEdit, value: Dictionary) -> void:
	var path := str(value.args[0])
	var location := target(path)
	if location.is_empty(): return
	control.set_meta("rendot_value", value)
	control.text = str(location.owner[location.field])
	set_enabled(control, value.get("enabled", true))
	control.text_changed.connect(func(text): write(path, text))
	control.text_submitted.connect(func(_text):
		if value.get("enter_disables", false) and write(path, control.text): set_enabled(control, false))
func set_enabled(control: LineEdit, enabled: bool) -> void:
	var descriptor: Dictionary = control.get_meta("rendot_value", {})
	if descriptor.get("constructor") == "StateInputValue": descriptor.enabled = enabled
	set_editable(control, enabled)

func set_editable(control: LineEdit, enabled: bool) -> void:
	control.editable = enabled
	control.mouse_filter = Control.MOUSE_FILTER_STOP if enabled else Control.MOUSE_FILTER_IGNORE
	if enabled and control.is_inside_tree(): control.grab_focus()
	elif not enabled and control.has_focus(): control.release_focus()

func disable_all() -> void:
	var first: LineEdit
	for input in player.screen_layer.find_children("*", "LineEdit", true, false):
		if not input.is_visible_in_tree(): continue
		var descriptor: Dictionary = input.get_meta("rendot_value", {})
		if descriptor.get("constructor") == "StateInputValue":
			descriptor.enabled = descriptor.get("default_enabled", descriptor.get("enabled", true))
			if first == null and descriptor.enabled: first = input
		elif descriptor.get("constructor") != "FilePageNameInputValue": continue
		set_editable(input, false)
	if first != null: set_editable(first, true)

func perform(descriptor: Dictionary, enabled) -> void:
	for input in player.screen_layer.find_children("*", "LineEdit", true, false):
		if input.get_meta("rendot_value", {}) != descriptor: continue
		if descriptor.get("constructor") == "FilePageNameInputValue" and player.page in ["auto", "quick"]: continue
		set_enabled(input, not input.editable if enabled == null else bool(enabled))
