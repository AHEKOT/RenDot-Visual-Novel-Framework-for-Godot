extends RefCounted

const StoryProgram = preload("res://addons/rendot/runtime/story_program.gd")
## Predict texture dependencies without executing scenario code or constructing visuals.
const Attributes = preload("res://addons/rendot/runtime/image_attributes.gd")
const Stage = preload("res://addons/rendot/runtime/stage_state.gd")
const Catalog = preload("res://addons/rendot/runtime/asset_catalog.gd")
const TEXTURES := ["png", "jpeg", "jpg", "webp", "svg", "bmp", "tga", "avif", "dds", "ktx", "tres", "res"]
var program: Dictionary
var runner
var assets: Dictionary
var paths: Array[String] = []
var known_paths := {}
var visited_images := {}
var visible_images := {}
var upcoming_worlds: Array[Dictionary] = []

# Store the expanded selection as story data. A later stop can remove one
# member of a previous wildcard, and rollback can restore that selection.
static func update_requests(vm, args: Array, enable: bool) -> String:
	var selected := {}
	var visuals := []
	var stage_calls = preload("res://addons/rendot/runtime/stage_calls.gd")
	for item in vm.variables.get("_predict_set", []):
		if item is String: selected[request_key(item, vm.available_assets)] = item
		else: visuals.append(item)
	for item in args:
		if not stage_calls.visual_error(item).is_empty(): return "Prediction requires image names, paths or native displayables."
		if item is Dictionary:
			if enable and item not in visuals: visuals.append(item.duplicate(true))
			elif not enable: visuals.erase(item)
			continue
		var pattern: String = stage_calls.image_name(item) if item is Array else item
		var matches := [pattern]
		if "*" in pattern:
			matches.clear()
			var files := "." in pattern
			for name: String in (vm.available_assets if files else vm.image_catalog):
				if files and ("://" in name or name.get_extension().to_lower() not in TEXTURES): continue
				if name.match(pattern): matches.append(name)
		for name in matches:
			var key := request_key(name, vm.available_assets)
			if enable: selected[key] = name
			else: selected.erase(key)
	vm.variables["_predict_set"] = selected.values() + visuals
	return ""

static func request_key(name: String, manifest: Dictionary) -> String:
	if name.get_extension().to_lower() in TEXTURES:
		var path := Catalog.resolve(manifest, name)
		if not path.is_empty(): return path
	return name

static func update_screen(vm, args: Array, kwargs: Dictionary, enable: bool) -> String:
	var name = args[0] if not args.is_empty() else kwargs.get("_screen_name" if enable else "name")
	if not name is String or name.is_empty(): return "Screen prediction requires a screen name."
	var requests: Dictionary = vm.variables.get("_predict_screen", {}).duplicate()
	if enable:
		var inputs := kwargs.duplicate(true)
		inputs.erase("_screen_name")
		var definitions: Array = vm.program.screens.get(name, [])
		if definitions.is_empty(): return ""
		var parameters: Array = definitions[0].parameters
		for index in mini(args.size() - 1, parameters.size()):
			inputs[parameters[index].name] = args[index + 1]
		if not preload("res://addons/rendot/language/native_api.gd").state_value_valid(inputs): return "Screen prediction requires serializable inputs."
		requests[name] = inputs
	else:
		requests.erase(name)
	vm.variables["_predict_screen"] = requests
	return ""

func collect_screen(name: String, inputs: Dictionary) -> void:
	var definitions: Array = program.screens.get(name, [])
	var hints: Dictionary = program.get("screen_prediction", {}).get(name, {})
	if definitions.is_empty() or hints.is_empty(): return
	for variant in runner.active_variants() + [""]:
		if not hints.has(variant): continue
		var dependencies: Dictionary = hints[variant]
		for image in dependencies.get("images", []): collect(image)
		var scope := inputs.duplicate()
		for parameter in definitions[0].parameters:
			if not parameter.required: scope.get_or_add(parameter.name, literal(parameter.default))
		for key: String in dependencies.get("inputs", []):
			var parts := key.split(".")
			var source = scope.get(parts[0], runner.variables.get(parts[0]))
			for index in range(1, parts.size()):
				source = source.get(parts[index]) if source is Dictionary else null
			collect(source)
		break

func stage_paths(vm, manifest: Dictionary, transitions: bool) -> Array[String]:
	program = vm.program
	runner = vm
	assets = manifest
	collect_stage(vm.stage)
	if transitions:
		for step in vm.transitions:
			if step.has("stage"): collect_stage(step.stage)
	return paths

func collect_stage(state: Dictionary) -> void:
	# The same indicator can select different artwork in transition snapshots.
	visited_images.clear()
	visible_images = state.get("sprites", {}).duplicate()
	if not state.get("background_tag", "").is_empty(): visible_images[state.background_tag] = state.background
	var overrides: Dictionary = state.get("visual_overrides", {})
	collect(overrides.get(state.get("background_tag", ""), state.get("background", "")))
	for tag in state.get("sprites", {}): collect(overrides.get(tag, state.sprites[tag]))

func upcoming(vm, manifest: Dictionary, limit: int) -> Array[String]:
	program = vm.program
	runner = vm
	assets = manifest
	var shown: Dictionary = vm.stage.sprites.duplicate()
	if not vm.stage.get("background_tag", "").is_empty(): shown[vm.stage.background_tag] = vm.stage.background
	visible_images = shown
	for item in vm.variables.get("_predict_set", []): collect(item)
	var screens: Dictionary = vm.variables.get("_predict_screen", {})
	for name in screens: collect_screen(name, screens[name])
	var sticky: Dictionary = vm.stage.get("sticky_tags", {}).duplicate()
	if not vm.waiting.is_empty():
		for key in shown.keys():
			var layer := Stage.layer(vm.stage, key)
			if layer in vm.variables.config.transient_layers or vm.stage.get("transient_tags", {}).has(key):
				shown.erase(key)
				var tag := str(key).get_slice("::", 1) if str(key).contains("::") else str(key)
				if sticky.get(tag) == layer: sticky.erase(tag)
	var pending := []
	if vm.waiting.get("op") == "menu":
		for choice in vm.waiting.get("choices", []):
			var target = choice.get("target")
			if choice.get("selectable", true) and (target is int or target is float):
				pending.append({"address": int(target), "shown": shown.duplicate(), "sticky": sticky.duplicate(), "stack": vm.stack.duplicate()})
	if pending.is_empty(): pending.append({"address": vm.ip, "shown": shown, "sticky": sticky, "stack": vm.stack.duplicate()})
	for start in pending: start["world"] = vm.stage.get("world3d", {}).get("world", "")
	var visited := {}
	var remaining := limit
	while remaining > 0:
		if pending.is_empty(): break
		var state: Dictionary = pending.pop_front()
		visible_images = state.shown
		var address: int = state.address
		if address < 0 or address >= StoryProgram.instruction_count(program) or visited.has(address): continue
		visited[address] = true
		remaining -= 1
		var op := StoryProgram.instruction(program, address, true)
		if op.is_empty():
			if program.has("world_shots"):
				for i in range(address, address + remaining + 1):
					var planned: Dictionary = program.world_shots.get(str(i), {})
					if planned.is_empty(): continue
					if not planned.world.is_empty(): state.world = planned.world
					upcoming_worlds.append({"world": state.world, "view": planned.view})
					break
			for path in StoryProgram.media_for_address(program, address):
				if paths.size() >= mini(4, limit): break
				if path.get_extension().to_lower() in TEXTURES and ResourceLoader.exists(path, "Texture2D"): add_path(path)
			continue
		var next := int(op.get("next", address + 1))
		match op.op:
			"statement":
				if op.get("command") in ["scene3d", "camera3d"]:
					if op.command == "scene3d": state.world = op.data.world
					upcoming_worlds.append({"world": state.world, "view": op.data.view})
				if op.get("command") in ["show screen", "call screen"] and program.get("screen_prediction", {}).has(op.data.get("name", "")):
					var parameters: Array = program.screens[op.data.name][0].parameters
					var inputs := {}
					var position := 0
					for argument in op.get("arguments", []):
						var key = argument[0]
						if key == null:
							if position >= parameters.size(): break
							key = parameters[position].name
							position += 1
						inputs[key] = literal(argument[1])
					collect_screen(op.data.name, inputs)
			"show", "scene", "hide":
				predict_stage(op, state.shown, state.sticky)
				if op.get("atl") is Dictionary: collect_atl(op.atl, 0)
			"say":
				var character: Dictionary = program.characters.get(op.get("who", ""), {}).get("properties", {})
				var tag: String = str(character.get("image", ""))
				if not tag.is_empty():
					var key := Stage.key(tag, str(character.get("image_layer", Stage.default_layer(vm.variables.config, state.sticky, tag))))
					var current: String = state.shown.get(key, "")
					var permanent := predict_attributes(current, tag, op.get("attributes", []))
					var temporary: Array = op.get("temporary_attributes", [])
					var speaking = vm.variables.config.get("speaking_attribute")
					if speaking is String and op.get("interact", true): temporary = [speaking] + temporary
					predict_attributes(permanent, tag, temporary)
					if not current.is_empty():
						state.shown[key] = permanent
					else:
						var prior := str(vm.character_attributes.get(key, tag))
						var side := Attributes.side(runner.images_for("side"), "side", Attributes.words(prior))
						if not side.image.is_empty(): collect(side.image)
			"branch", "menu":
				var targets: Array = op.branches.map(func(branch): return branch[1]) if op.op == "branch" else op.choices.map(func(choice): return choice.target)
				for target in targets:
					pending.append({"address": target, "world": state.world, "shown": state.shown.duplicate(), "sticky": state.sticky.duplicate(), "stack": state.stack.duplicate()})
			"jump", "call":
				var label = literal(op.target)
				if not label is String: continue
				if label.begins_with("."): label = op.get("global_label", "") + label
				if op.op == "call": state.stack.append(next)
				next = vm.label_address(label)
			"return":
				if state.stack.is_empty(): continue
				var target = state.stack.pop_back()
				next = vm.label_address(target) if target is String else int(target)
		state.address = next
		pending.append(state)
	return paths

func predict_stage(op: Dictionary, shown: Dictionary, sticky: Dictionary) -> void:
	var layer := Stage.op_layer(runner.variables.config, sticky, op)
	if op.op == "scene":
		for tag in sticky.keys():
			if sticky[tag] == layer: sticky.erase(tag)
		for key in shown.keys():
			if (key.get_slice("::", 0) if key.contains("::") else "master") == layer: shown.erase(key)
	if op.get("image_expression") != null:
		var name = literal(op.image_expression)
		if not name is String:
			collect_expression(op.image_expression, 0)
			return
		collect(name)
		var tag: String = op.tag if op.get("tag") != null else name.get_slice(" ", 0)
		shown[Stage.key(tag, layer)] = name
		if layer in runner.variables.config.sticky_layers: sticky[tag] = layer
	elif not str(op.get("image", "")).is_empty():
		var tag: String = op.tag if op.get("tag") != null else op.image.get_slice(" ", 0)
		var key := Stage.key(tag, layer)
		if op.op == "hide":
			shown.erase(key)
			if sticky.get(tag) == layer: sticky.erase(tag)
			return
		if layer in runner.variables.config.sticky_layers: sticky[tag] = layer
		var selected := Attributes.select(runner.images_for(op.image), op.image, shown.get(key, ""))
		var name: String = selected.image if not selected.image.is_empty() else op.image
		shown[key] = name
		collect(name)

func predict_attributes(current: String, tag: String, attributes: Array) -> String:
	if attributes.is_empty(): return current
	var requested := (current.get_slice(" ", 0) if not current.is_empty() else "side " + tag) + " " + " ".join(attributes)
	var selected := Attributes.select(runner.images_for(requested), requested, current if not current.is_empty() else "side " + tag)
	if selected.image.is_empty(): return current
	collect(selected.image)
	return selected.image if not current.is_empty() else ""

static func literal(expression):
	return expression.get("value") if expression is Dictionary and expression.get("type") == "Constant" else null

func add_path(path: String) -> void:
	if known_paths.has(path): return
	known_paths[path] = true
	paths.append(path)

func collect(specification, depth := 0) -> void:
	if depth > 24: return
	if specification is Dictionary and specification.has("constructor"):
		for argument in specification.get("args", []): collect(argument, depth + 1)
		for option in specification.get("kwargs", {}).values(): collect(option, depth + 1)
		return
	if not specification is String or visited_images.has(specification): return
	visited_images[specification] = true
	var appearance := Attributes.appearance(runner.images_for(specification), specification)
	var definition: Dictionary = program.images.get(appearance.get("name", specification), {})
	if definition.is_empty():
		var path := Catalog.resolve(assets, specification)
		if path.get_extension().to_lower() in TEXTURES: add_path(path)
	elif definition.has("proxy"):
		var suffix := " ".join(appearance.get("attributes", []))
		collect(definition.proxy.target + (" " + suffix if not suffix.is_empty() else ""), depth + 1)
	elif definition.has("appearance"):
		var profile: Dictionary = definition.appearance
		var choice := Attributes.Profile.choose(profile, appearance.get("attributes", []), [])
		if not choice.matches: return
		var visible := Attributes.Profile.visible_attributes(profile, choice.attributes)
		for entry in definition.parts:
			for part in entry.get("conditions", [entry]):
				if part.attribute.is_empty() or part.attribute in visible: collect(literal(part.image), depth + 1)
	elif definition.has("composition"):
		collect_composition(definition.composition, depth + 1)
	elif definition.has("frame_animation"):
		for clip in [definition.frame_animation] + definition.frame_animation.get("parallel_clips", []):
			for frame in clip.frames: collect(frame, depth + 1)
	elif definition.has("movie"):
		for key in ["start_image", "image"]: collect(definition.movie.get(key), depth + 1)
	elif definition.get("expression") != null:
		collect_expression(definition.expression, depth + 1)
	elif definition.get("atl") != null:
		collect_atl(definition.atl, depth + 1)

func collect_composition(tree: Dictionary, depth: int) -> void:
	if depth > 24: return
	collect(tree.get("name", tree.get("filename")), depth + 1)
	if tree.has("visual"): collect_composition(tree.visual, depth + 1)
	for part in tree.get("parts", []): collect_composition(part.visual, depth + 1)

# Use literal image prefixes for preloading. Never run story conditions in the predictor.
func collect_switch(node: Dictionary, depth: int) -> void:
	var layer := "master"
	var predict_all: bool = runner.variables.config.get("conditionswitch_predict_all", false) == true
	for kw in node.get("keywords", []):
		if kw.arg == "layer": layer = kw.value.value if literal(kw.value) is String else ""
		if kw.arg == "predict_all":
			if kw.value.get("type") != "Constant": predict_all = true
			elif literal(kw.value) is bool: predict_all = kw.value.value
	if layer.is_empty(): predict_all = true
	for i in range(0, node.args.size() - 1, 2):
		var test: Dictionary = node.args[i]
		if not predict_all:
			if test.get("type") == "Constant" and test.get("value") == null: pass
			elif node.func.id == "ShowingSwitch":
				var name := preload("res://addons/rendot/runtime/stage_calls.gd").literal_name(test)
				if name.is_empty(): predict_all = true
				else:
					var key := Stage.key(name.get_slice(" ", 0), layer)
					if not Attributes.showing_prefix(visible_images.get(key, ""), name): continue
			elif literal(test) is bool:
				if not test.value: continue
			else: predict_all = true
		collect_expression(node.args[i + 1], depth + 1)
		if not predict_all: break

func collect_expression(expression, depth: int) -> void:
	if depth > 24: return
	if expression is Array:
		for item in expression: collect_expression(item, depth + 1)
	elif expression is Dictionary:
		if expression.get("type") == "Call" and expression.func.get("id") in ["ShowingSwitch", "ConditionSwitch"]: collect_switch(expression, depth)
		elif expression.get("type") == "Constant": collect(expression.get("value"), depth + 1)
		else:
			for key in ["args", "elts", "body", "orelse"]: collect_expression(expression.get(key), depth + 1)
			for keyword in expression.get("keywords", []): collect_expression(keyword.value, depth + 1)

func collect_atl(block: Dictionary, depth: int) -> void:
	if depth > 24: return
	var fields: Dictionary = block.get("fields", {})
	for pair in fields.get("expressions", []):
		collect_expression(program.get("expressions", {}).get(pair[0]), depth + 1)
	for statement in fields.get("statements", []) + fields.get("blocks", []) + fields.get("handlers", {}).values():
		collect_atl(statement, depth + 1)
