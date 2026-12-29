@tool
extends RefCounted
## Extracts only declarative, pure values at conversion time. Never starts a game.
const Data = preload("res://addons/rendot/presentation/native_ui/preview_data.gd")
const Expressions = preload("res://addons/rendot/language/expressions.gd")
const Properties = preload("res://addons/rendot/runtime/gui_properties.gd")
var context: Dictionary
var evaluator := Expressions.new()
var adjustments := preload("res://addons/rendot/runtime/ui_adjustments.gd").new()
var notes: PackedStringArray = []
var gui_preferences: Dictionary = {}

func create(program: Dictionary, assets: Dictionary) -> Resource:
	context = {"gui": {}, "config": {"name": "Visual Novel", "version": "1.0", "has_sound": true, "has_music": true, "has_voice": true, "has_autosave": true, "has_quicksave": true, "has_sync": preload("res://addons/rendot/runtime/program_runner.gd").BUILTIN_CONFIG.has_sync, "sample_sound": null, "sample_voice": null}, "preferences": {"language": null}, "persistent": {}, "audio": {}, "build": {}, "main_menu": true, "quick_menu": true, "_in_replay": null, "_game_menu_screen": "save", "_rollback": true, "_history_list": [], "renpy": {"version_string": "", "version_only": "", "license": ""}, "nvl": "nvl", "nvl_menu": "nvl_menu"}
	evaluator.adapter = pure_service
	var guards := {}
	for record in program.get("native_initialization", []) + program.get("native_defaults", []):
		if record.get("guards", []).any(func(key): return not guards.get(key, false)): continue
		evaluator.error = ""
		match record.get("kind"):
			"branch": guards[record.branch_id] = not record.previous.any(func(key): return guards.get(key, false)) and evaluator.truth(evaluator.eval_node(record.test, context))
			"define", "default":
				var value = evaluator.eval_node(record.value, context)
				if evaluator.error.is_empty(): assign_name(record.name, value)
			"set":
				var value = evaluator.eval_node(record.value, context)
				if evaluator.error.is_empty(): evaluator.assign(record.target, value, context)
			"augment": evaluator.augment(record.target, record.operator, record.value, context)
			"call", "invoke":
				var expression: Dictionary = record.get("call", record.get("value", {}))
				var name := evaluator.call_name(expression.get("func", {}))
				if name in ["gui.init", "ui.configure_canvas"]:
					var args: Array = expression.get("args", [])
					if args.size() >= 2:
						var width = evaluator.eval_node(args[0], context)
						var height = evaluator.eval_node(args[1], context)
						if evaluator.error.is_empty(): context.config.merge({"screen_width": width, "screen_height": height})
				# Other initialization calls deliberately do not run in the editor.
		if not evaluator.error.is_empty(): notes.append(str(record.get("name", record.get("kind", "Value"))) + ": " + evaluator.error)
	var result := Data.new()
	result.canvas_size = Vector2i(context.config.get("screen_width", 1280), context.config.get("screen_height", 720))
	result.context = context
	result.adjustments = adjustments.state.duplicate(true)
	result.assets = assets.duplicate(true)
	# Resolve declarative image aliases now; never retain a source AST for preview.
	for name in program.get("images", {}):
		var definition = program.images[name]
		if not definition is Dictionary: continue
		if definition.has("frame_animation") and definition.get("native_ready", false):
			var animation: Dictionary = definition.frame_animation
			for frames in [animation] + animation.get("parallel_clips", []):
				if not frames.get("frame_tracks", true): continue
				var first := 0
				while first < frames.delays.size() - 1 and frames.delays[first] == 0: first += 1
				result.images[name] = frames.frames[first]
				break
			continue
		evaluator.error = ""
		var value = evaluator.eval_node(definition.get("expression", definition), context)
		if evaluator.error.is_empty(): result.images[name] = value
	result.notes = notes
	return result

func sample(node: Dictionary) -> Dictionary:
	evaluator.error = ""
	var value = evaluator.eval_node(node, context)
	return {"value": value} if evaluator.error.is_empty() else {}

func appearance_sample(node: Dictionary):
	if node.get("type") == "LocalizedStyle": return appearance_sample(node.fallback)
	if node.get("type") == "NativeStyleValue": return appearance_sample(node.expression)
	if node.get("type") == "IfExp":
		var condition := sample(node.test)
		return null if condition.is_empty() else appearance_sample(node.body if evaluator.truth(condition.value) else node.orelse)
	# Style bags and runtime bindings may require a native preview sample.
	var captured := sample(node)
	return captured.get("value")

func assign_name(path: String, value) -> void:
	var parts := path.split(".")
	var owner := context
	for index in parts.size() - 1:
		if not owner.get(parts[index]) is Dictionary: owner[parts[index]] = {}
		owner = owner[parts[index]]
	owner[parts[-1]] = value

func pure_service(name: String, args: Array, kwargs: Dictionary) -> Dictionary:
	name = preload("res://addons/rendot/language/native_api.gd").canonical_name(name)
	if name in ["ui.adjustment", "ui.adjustment_get"]:
		var result: Dictionary = adjustments.create(args, kwargs) if name == "ui.adjustment" else adjustments.get_member(args[0], str(args[1]))
		if result.has("error"): evaluator.fail(result.error)
		return {"handled": true, "value": result.get("value")}
	if name == "platform.variant" and not args.is_empty():
		var variants: Array = args[0] if args[0] is Array else [args[0]]
		return {"handled": true, "value": variants.any(func(variant): return variant in ["pc", "large"])}
	if name == "ui.preference":
		var key = args[0] if not args.is_empty() else kwargs.get("name")
		if not key is String or args.size() > 2: return {"handled": false}
		if args.size() == 2: gui_preferences[key] = args[1]
		elif kwargs.has("default"): gui_preferences[key] = kwargs.default
		if gui_preferences.has(key): return {"handled": true, "value": gui_preferences[key]}
	if name in ["ui.text_properties", "ui.button_text_properties", "ui.button_properties"]:
		var button := name == "ui.button_properties"
		var error := Properties.arguments_error(button, args, kwargs)
		if not error.is_empty(): evaluator.fail(error); return {"handled": true}
		var kind = args[0] if not args.is_empty() else kwargs.get("kind")
		return {"handled": true, "value": Properties.button_properties(context.gui, kind) if button else Properties.text_properties(context.gui, kind, args[1] if args.size() > 1 else kwargs.get("accent", false), context.config.get("gui_text_position_properties", true))}
	return {"handled": false}
