@tool
extends RefCounted
## Locate missing texture appearances without running the story or writing its files.
const Assets = preload("res://addons/rendot/runtime/asset_catalog.gd")
const Attributes = preload("res://addons/rendot/runtime/image_attributes.gd")
const Addresses = preload("res://addons/rendot/language/label_addresses.gd")
const Calls = preload("res://addons/rendot/runtime/stage_calls.gd")
const Expressions = preload("res://addons/rendot/language/expressions.gd")
const LocalizationIndex = preload("res://addons/rendot/editor/localization_index.gd")
const Project = preload("res://addons/rendot/editor/project_service.gd")
const TextTags = preload("res://addons/rendot/extensions/text_decorators/syntax.gd")
const SAFE_NAME := "^[A-Za-z0-9_ -]+$"

var config: Resource
var actor: Resource
var tag: String
var program: Dictionary
var code: Array
var sources := {}
var routes := {}
var scopes := {}
var arrivals := {}
var images := {}
var side_images := {}
var invalid := {}
var costumes := {}
var speakers := {}
var entries := {}
var names := {}
var expressions := Expressions.new()
var reference_groups := {}
var reference_links := {}
var track_references := false
var include_existing := false
var include_sides := false
var portraits := {}
var existing := {}
var declared_sources := {}

func load_story(game: Resource, alias: String, remote_costumes: Array, compiled := {}) -> String:
	config = game
	actor = game.characters.by_alias(alias) if game != null and game.characters != null else null
	if actor == null: return "Choose a RenDot character."
	tag = actor.stage_tag()
	if compiled.is_empty(): compiled = Project.new().build_registration(game.resource_path, Project.BuildMode.SPRITES)
	if not compiled.success: return compiled.message
	index_story(game, compiled, tag, alias, remote_costumes)
	return ""

func index_story(game: Resource, compiled: Dictionary, character_tag: String, alias := "", remote_costumes := []) -> void:
	config = game
	tag = character_tag
	actor = game.characters.by_alias(alias) if game.characters != null else null
	program = compiled.program
	code = program.instructions
	for file in compiled.sources:
		sources[file] = compiled.sources[file].split("\n")
	images = program.images.duplicate()
	var automatic := Assets.image_names(compiled.assets)
	for name in automatic: images.get_or_add(name, {})
	for name in game.stage_scenes: images.get_or_add(name, {})
	for name in program.get("native_appearances", {}): images[name] = {"appearance": program.native_appearances[name]}
	for name in images:
		if (name == tag or name.begins_with(tag + " ")) and resolves_to_side(name, compiled.assets):
			side_images[name] = true
	invalid = compiled.conflicts.duplicate()
	for name in program.images:
		var expression := Project.literal_image_reference(program.images[name].get("expression"))
		if not expression.is_empty() and not images.has(expression) and Assets.resolve(compiled.assets, expression).is_empty():
			images.erase(name)
			invalid[name] = true
		elif include_existing:
			# Keep ownership across the whole cast before narrowing the index to this tag.
			var path := texture_path(name, compiled.assets)
			if not path.is_empty(): declared_sources[path] = "" if declared_sources.has(path) else name
	if include_existing and game.characters != null and not declared_sources.is_empty():
		var tags := {}
		for character in game.characters.characters:
			if character != null: tags[character.stage_tag()] = true
		for name in automatic:
			if program.images.has(name) or not tags.has(name.trim_prefix("side ").get_slice(" ", 0)): continue
			var path := texture_path(name, compiled.assets)
			if not declared_sources.has(path): continue
			# A file in the actor's folder also gets a short name. Count that
			# name as another owner only when the story actually selects it.
			if declared_sources[path].begins_with(tag + " ") and name == tag + " " + path.get_file().get_basename().to_lower(): continue
			declared_sources[path] = ""
	for name in images.keys():
		if include_sides and portrait_name(name):
			portraits[name] = images[name]
			var path := texture_path(name, compiled.assets)
			if not path.is_empty() and is_side_asset(path): existing[name] = path
		if name != tag and not name.begins_with(tag + " "): images.erase(name)
	for costume in remote_costumes:
		if costume is String and not costume.is_empty() and not is_side_asset(costume): costumes[costume.to_lower()] = true
	var root := sprites_root(game)
	var owned: Dictionary = game.characters.sprite_sources(root, compiled.assets.values()).get(actor, {}) if actor != null else {}
	for paths in owned.values():
		for path: String in paths:
			if is_side_asset(path): continue
			var folders := path.trim_prefix(root + "/").get_base_dir().split("/", false)
			var stem := path.get_file().get_basename().to_lower()
			if folders.size() >= 4 and folders[1].nocasecmp_to("Sprites") == 0:
				costumes[folders[2].to_lower()] = true
			elif stem.begins_with(tag + " ") and stem.count(" ") >= 2:
				costumes[stem.get_slice(" ", stem.count(" "))] = true
	names = program.get("literal_names", {}).duplicate()
	if game.characters != null:
		for character in game.characters.characters:
			if character != null: names[character.alias] = character.display_name if not character.display_name.is_empty() else character.alias
	for speaker in program.definitions:
		var binding := Calls.character_binding(program.definitions, speaker)
		if binding.get("tag") == tag: speakers[speaker] = binding.layer
	if not alias.is_empty(): speakers.get_or_add(alias, "master")
	if track_references or include_existing: find_source_costumes()
	if include_existing:
		# Flow can alias a numbered sprite to a rig pose. Keep the original texture
		# identifier for the Connector, including inherited dialogue attributes.
		if not Attributes.flow_profile(images, tag).is_empty(): images.erase(tag)
		for image: String in images:
			var path := texture_path(image, compiled.assets)
			if not path.is_empty() and not is_side_asset(path): existing[image] = path
	locate(compiled.branch_headers)

# A character can bind a story ID to a differently named texture.
func unique_sprite_source(id: String, path: String) -> bool:
	if existing.get(id) != path or not entries.has(id) or is_side_asset(path) != portrait_name(id): return false
	if not path.begins_with(sprites_root(config) + "/"): return false
	if declared_sources.get(path, id) != id: return false
	for other in entries:
		if other != id and existing.get(other) == path: return false
	return true

func portrait_name(id: String) -> bool:
	return id == "side " + tag or id.begins_with("side " + tag + " ")

func texture_path(name: String, assets: Dictionary) -> String:
	var seen := {}
	while not name.is_empty() and not seen.has(name):
		if config.stage_scenes.has(name): return ""
		if not program.images.has(name): return Assets.resolve(assets, name)
		seen[name] = true
		name = Project.literal_image_reference(program.images[name].get("expression"))
	return ""

func resolves_to_side(name: String, assets: Dictionary) -> bool:
	var seen := {}
	while not name.is_empty() and not seen.has(name):
		if is_side_asset(name): return true
		seen[name] = true
		if not program.images.has(name): return is_side_asset(Assets.resolve(assets, name))
		name = Project.literal_image_reference(program.images[name].get("expression"))
	return false

static func is_side_asset(name: String) -> bool:
	var path := name.replace("\\", "/").to_lower()
	var stem := path.get_file().get_basename()
	return "/sides/" in "/" + path + "/" or stem == "side" or stem.begins_with("side ")

func find_source_costumes() -> void:
	for op: Dictionary in code:
		var image := str(op.get("image", ""))
		if op.get("image_expression") is Dictionary: image = Calls.literal_name(op.image_expression)
		if op.op == "invoke" and expressions.call_name(op.call.func) == "stage.show":
			image = Calls.literal_name(Calls.argument("stage.show", op.call.args, keywords(op.call), "name", {}))
		elif op.op not in ["show", "scene"]: continue
		if not image.begins_with(tag + " "): continue
		var parts := Attributes.words(image.trim_prefix(tag))
		if parts.size() < 2: continue
		var emotion := str(parts[-2])
		var outfit := str(parts[-1])
		if emotion != emotion.rstrip("0123456789") and outfit.is_valid_identifier() and not side_images.has(image) and not is_side_asset(outfit):
			costumes[outfit.to_lower()] = true

func locate(branch_headers: Dictionary) -> void:
	var heads := {}
	var referenced := {}
	var scope := -1
	var file := ""
	for address in code.size():
		var op: Dictionary = code[address]
		if file != op.file:
			file = op.file
			scope = address
			heads[address] = true
		if op.op == "label": scope = address
		scopes[address] = scope
		if op.op in ["branch", "menu"]:
			LocalizationIndex.add_instruction_routes(routes, address, op, branch_headers)
		if op.op in ["jump", "call"]:
			var destination := transfer_address(op)
			if destination >= 0:
				referenced[destination] = true
				arrivals.get_or_add(destination, []).append(address)
	for label in program.labels:
		var address: int = program.labels[label]
		if not referenced.has(address) or label in ["start", "splashscreen", "before_main_menu"]: heads[address] = true

	var pending := []
	for address in heads: pending.append([address, {}, []])
	var seen := {}
	var cursor := 0
	while cursor < pending.size():
		var state: Array = pending[cursor]
		cursor += 1
		var address: int = state[0]
		if address < 0 or address >= code.size(): continue
		var stage: Dictionary = state[1]
		var stack: Array = state[2]
		var visits: Dictionary = seen.get_or_add(address, {})
		var key := JSON.stringify([stage, stack])
		if visits.has(key): continue
		if visits.size() >= 32:
			if track_references: block_pending_references(stage)
			key = "unknown"
			if visits.has(key): continue
			stage = {}
			stack = []
		visits[key] = true
		var op: Dictionary = code[address]
		stage = visit(address, op, stage)
		match op.op:
			"branch", "menu":
				var arms: Array = op.branches if op.op == "branch" else op.choices
				var guaranteed := false
				for arm in arms:
					var condition: Variant = (arm[0] if op.op == "branch" else arm.condition).get("value")
					if condition is bool and not condition: continue
					pending.append([arm[1] if op.op == "branch" else arm.target, stage, stack])
					if condition is bool and condition:
						guaranteed = true
						if op.op == "branch": break
				if guaranteed and not op.has("set"): continue
			"jump", "call":
				var destination := transfer_address(op)
				if track_references and (destination < 0 or (op.op == "call" and (stack.size() >= 12 or op.next in stack))):
					block_pending_references(stage)
				if op.op == "jump" or (destination >= 0 and stack.size() < 12 and op.next not in stack):
					pending.append([destination, stage, stack + [op.next] if op.op == "call" else stack])
					continue
				stage = {}
			"return":
				if not stack.is_empty(): pending.append([stack.back(), stage, stack.slice(0, -1)])
				continue
		pending.append([op.next, stage, stack])
	if not track_references:
		for address in code.size():
			if not seen.has(address): visit(address, code[address], {})
	for entry: Dictionary in entries.values(): entry.uses.sort()

func transfer_address(op: Dictionary) -> int:
	var target = op.get("target", {}).get("value")
	if target is String and target.begins_with("."): target = str(op.get("global_label", "")) + target
	return Addresses.address(program.labels, program.get("label_overrides", {}), target)

func visit(address: int, op: Dictionary, stage: Dictionary) -> Dictionary:
	if op.op == "say" and speakers.has(op.who):
		var layer: String = speakers[op.who]
		var current: String = stage.get(layer, "")
		var persistent: Array = op.get("attributes", [])
		var temporary: Array = op.get("temporary_attributes", [])
		if current.is_empty():
			if include_sides and not stage.has("!" + layer):
				var key := "#" + layer
				var prior: String = stage.get(key, "")
				var next := portrait_request(persistent, prior)
				record_portrait(address, portrait_request(temporary, next))
				if next != prior: return stage.merged({key: next}, true)
			if track_references:
				# One source line may change a full sprite on one route and a side portrait on another.
				if not persistent.is_empty(): record_reference(address, "dialogue", persistent, "")
				if not temporary.is_empty(): record_reference(address, "temporary", temporary, "")
			return stage
		var appearance := request(address, persistent, current, "dialogue") if not persistent.is_empty() else current
		var spoken := request(address, temporary, appearance, "temporary") if not temporary.is_empty() else appearance
		if include_sides and not config.side_image_only_not_showing:
			record_portrait(address, Attributes.side(portraits, "side", Attributes.words(spoken)).image)
		if track_references and stage.get("@" + layer, -1) >= 0:
			var origin := reference_id(stage["@" + layer], "stage")
			link_first_dialogue(origin, reference_id(address, "dialogue"), current, appearance)
			link_first_dialogue(origin, reference_id(address, "temporary"), appearance, spoken)
			return stage.merged({layer: appearance, "@" + layer: -1}, true)
		return stage.merged({layer: appearance}, true) if appearance != current else stage

	var action: String = op.op
	var name := str(op.get("image", ""))
	var layer := str(op.get("layer", "master") if op.get("layer") != null else "master")
	var target := str(op.get("tag", "") if op.get("tag") != null else "")
	if action == "invoke":
		var invocation: Dictionary = op.call
		var service := expressions.call_name(invocation.func)
		if service not in ["stage.show", "stage.hide", "stage.clear"]: return stage
		action = service.get_slice(".", 1)
		var args := keywords(invocation)
		name = Calls.literal_name(Calls.argument(service, invocation.args, args, "name", {}))
		layer = str(Calls.argument(service, invocation.args, args, "layer", {}).get("value", "master"))
		target = str(Calls.argument(service, invocation.args, args, "tag", {}).get("value", ""))
	elif op.get("image_expression") is Dictionary:
		name = Calls.literal_name(op.image_expression)
	if target.is_empty(): target = name.get_slice(" ", 0)
	if include_sides:
		if action in ["show", "scene"] and portrait_name(name): record_portrait(address, name)
		if action in ["scene", "clear"] or (action in ["hide", "show"] and target == tag):
			stage = stage.duplicate()
			stage.erase("#" + layer)
			# A portrait shown as the speaker still occupies the stage tag.
			stage.erase("!" + layer)
			if action in ["show", "scene"] and target == tag and (side_images.has(name) or is_side_asset(name)):
				stage["!" + layer] = true
	if track_references and action == "show" and name.is_empty() and target.is_empty(): block_pending_references(stage, layer)
	if action in ["show", "scene"] and (name == tag or name.begins_with(tag + " ")):
		var current: String = stage.get(layer, "") if action != "scene" and target == tag else ""
		var appearance := request(address, Attributes.words(name.trim_prefix(tag)), current)
		if target == tag:
			var update := {layer: appearance}
			if track_references:
				update["@" + layer] = address if not appearance.is_empty() else -1
				if layer not in speakers.values(): block_reference(address)
			return stage.merged(update, true)
		if track_references: block_reference(address)
	if action in ["scene", "clear"] or (action in ["hide", "show"] and target == tag):
		return stage.merged({layer: "", "@" + layer: -1} if track_references else {layer: ""}, true)
	return stage

func portrait_request(attributes: Array, prior: String) -> String:
	var family := "side " + tag
	if attributes.is_empty(): return prior if not prior.is_empty() else (family if portraits.has(family) else "")
	var requested := family + " " + " ".join(attributes)
	var match_image: String = Attributes.select(portraits, requested, prior, false).image
	if not match_image.is_empty(): return match_image
	# Keep an omitted costume when the new expression has no texture yet.
	var changes := Attributes.changes(Attributes.words(prior).slice(2), attributes)
	var parts: Array = changes.required
	if parts.size() == 1 and prior.count(" ") >= 2:
		var outfit := prior.get_slice(" ", prior.count(" "))
		if (prior.count(" ") >= 3 or costumes.has(outfit.to_lower())) and outfit in changes.optional and outfit not in parts:
			parts.append(outfit)
	return " ".join([family] + parts)

func record_portrait(address: int, name: String) -> void:
	if not portrait_name(name) or not safe_name(name) or invalid.has(name): return
	# Only static, independently addressable side textures can be published.
	if portraits.has(name) and not existing.has(name): return
	if not Attributes.appearance(portraits, name).is_empty(): return
	var parts := Attributes.words(name).slice(2)
	if parts.is_empty() and not existing.has(name): return
	var outfit := str(parts.pop_back()) if parts.size() > 1 or (parts.size() == 1 and costumes.has(str(parts[0]).to_lower())) else "default"
	var expression := str(parts.pop_back()) if not parts.is_empty() else "neutral"
	var emotion := expression.rstrip("0123456789")
	if emotion.is_empty() or is_side_asset(outfit): return
	var entry: Dictionary = entries.get_or_add(name, {
		"name": name, "side": true, "costume": outfit, "emotion": emotion,
		"pose_variant": "", "expression_modifiers": parts, "uses": [],
	})
	if address not in entry.uses: entry.uses.append(address)

func request(address: int, attributes: Array, current: String, kind := "stage") -> String:
	var requested := tag + (" " + " ".join(attributes) if not attributes.is_empty() else "")
	var choice := Attributes.select(images, requested, current)
	if is_side_asset(requested) or side_images.has(requested) or side_images.has(choice.image):
		if track_references and not attributes.is_empty(): record_reference(address, kind, attributes, "")
		return ""
	if not choice.image.is_empty():
		if include_existing and existing.has(choice.image):
			var path: String = existing[choice.image]
			if declared_sources.get(path, choice.image) != choice.image: declared_sources[path] = ""
			var resolved := Attributes.words(str(choice.image).trim_prefix(tag))
			if resolved.size() >= 2 and costumes.has(str(resolved[-1]).to_lower()):
				add_entry(address, choice.image, resolved)
		if track_references and not attributes.is_empty(): record_reference(address, kind, attributes, str(choice.image))
		return choice.image
	var parts := Attributes.changes([], attributes).required as Array
	var inherited := Attributes.words(current.trim_prefix(tag))
	var outfit := ""
	if parts.size() >= 2:
		var candidate := str(parts.back())
		var previous := str(parts[-2])
		if costumes.has(candidate.to_lower()) or previous.rstrip("0123456789") != previous:
			outfit = candidate
	if outfit.is_empty() and inherited.size() >= 2 and costumes.has(str(inherited.back()).to_lower()) and "-" + str(inherited.back()) not in attributes:
		outfit = str(inherited.back())
		parts.append(outfit)
	if outfit.is_empty() or is_side_asset(outfit) or parts.size() < 2:
		if track_references and not attributes.is_empty(): record_reference(address, kind, attributes, "")
		return requested
	var name := tag + " " + " ".join(parts)
	var expression := str(parts[-2])
	var emotion := expression.rstrip("0123456789")
	if emotion.is_empty() or invalid.has(name) or invalid.has(requested) or not choice.error.is_empty() or not safe_name(name):
		if track_references and not attributes.is_empty(): record_reference(address, kind, attributes, "")
		return requested
	if track_references:
		record_reference(address, kind, attributes, name)
		return name
	add_entry(address, name, parts)
	return name

func add_entry(address: int, name: String, parts: Array) -> void:
	var outfit := str(parts[-1])
	var expression := str(parts[-2])
	var emotion := expression.rstrip("0123456789")
	var entry: Dictionary = entries.get_or_add(name, {
		"name": name, "costume": outfit, "emotion": emotion, "pose_variant": expression.trim_prefix(emotion),
		"expression_modifiers": parts.slice(0, -2), "uses": [],
	})
	if address not in entry.uses: entry.uses.append(address)

func record_reference(address: int, kind: String, attributes: Array, image: String) -> void:
	var id := reference_id(address, kind)
	var group: Dictionary = reference_groups.get_or_add(id, {"address": address, "kind": kind, "images": {}, "unknown": false})
	var parts := Attributes.words(image.trim_prefix(tag))
	if parts.size() < 2 or invalid.has(image) or config.stage_scenes.has(image) or not Attributes.appearance(images, image).is_empty():
		group.unknown = true
		return
	var costume := str(parts[-1])
	var attribute := str(parts[-2])
	if attribute not in attributes or (not costumes.has(costume.to_lower()) and attribute.rstrip("0123456789") == attribute):
		group.unknown = true
		return
	if group.has("attribute") and group.attribute != attribute:
		group.unknown = true
		return
	group["attribute"] = attribute
	group.images[image] = costume

func link_first_dialogue(origin: String, dialogue: String, before: String, after: String) -> void:
	if not reference_groups.get(dialogue, {}).has("attribute") and before == after: return
	reference_links.get_or_add(origin, {})[dialogue] = true
	reference_links.get_or_add(dialogue, {})[origin] = true

func block_pending_references(stage: Dictionary, layer := "") -> void:
	for key: String in stage:
		if key.begins_with("@") and stage[key] >= 0 and (layer.is_empty() or key == "@" + layer):
			block_reference(stage[key])

func block_reference(address: int) -> void:
	var group: Dictionary = reference_groups.get_or_add(reference_id(address, "stage"), {"address": address, "kind": "stage", "images": {}})
	group["unknown"] = true

static func reference_id(address: int, kind: String) -> String:
	return "%d:%s" % [address, kind]

func context(entry: Dictionary, occurrence: int) -> Dictionary:
	var address: int = entry.uses[occurrence]
	var scope: int = scopes[address]
	return {
		"file": code[address].file, "label": code[scope].get("name", ""), "line": source_line(code[address]),
		"branch": route_names(address), "events": scene_events(address),
		"possible_arrivals": arrivals.get(scope, []).slice(0, 8).map(func(origin: int) -> Dictionary:
			return {"file": code[origin].file, "label": code[scopes[origin]].get("name", ""),
				"branch": route_names(origin), "events": scene_events(origin, 8, 0)}),
	}

func route_names(address: int) -> Array:
	return routes.get(address, []).map(func(route): return route.label)

func scene_events(address: int, before := 24, after := 16, dialogue := Callable()) -> Array:
	var scope: int = scopes[address]
	var route: Array = routes.get(address, [])
	var events := []
	for direction: int in [-1, 1]:
		var limit := before if direction == -1 else after
		var index := address + direction
		var added := 0
		while index >= 0 and index < code.size() and scopes[index] == scope and added < limit:
			var candidate: Array = routes.get(index, [])
			var event := event_at(index, dialogue) if candidate.all(func(step): return step in route) else {}
			if not event.is_empty():
				if direction < 0: events.push_front(event)
				else: events.append(event)
				added += 1
			index += direction
		if direction < 0:
			var anchor := event_at(address, dialogue)
			anchor["sprite_here"] = true
			events.append(anchor)
	return events

func event_at(address: int, dialogue := Callable()) -> Dictionary:
	var op: Dictionary = code[address]
	var line := source_line(op)
	if dialogue.is_valid(): return dialogue.call(op) if op.op == "say" else {}
	if op.op == "say":
		var speaker: String = op.who
		return {"line": line, "speaker": names.get(speaker, speaker) if not speaker.is_empty() else "Narration",
			"text": TextTags.tags.sub(str(op.text).replace("{{", "\u0004"), "", true).replace("\u0004", "{").left(1500)}
	if op.op not in ["show", "scene", "hide", "invoke", "menu", "jump", "call", "return"]: return {}
	var lines: PackedStringArray = sources.get(op.file, PackedStringArray())
	if line < 1 or line > lines.size(): return {}
	if op.op == "invoke" and not expressions.call_name(op.call.func).begins_with("stage."): return {}
	if op.op == "menu":
		return {"line": line, "choices": op.choices.map(func(choice): return str(choice.text).left(300))}
	var last := mini(int(op.line), mini(lines.size(), line + 5))
	return {"line": line, "stage": "\n".join(lines.slice(line - 1, last)).strip_edges().left(1500)}

func source_line(op: Dictionary) -> int:
	var line := int(op.line)
	if op.op in ["show", "scene"] and op.get("atl") != null:
		var lines: PackedStringArray = sources.get(op.file, PackedStringArray())
		for number in range(mini(line, lines.size()), 0, -1):
			var source := lines[number - 1].strip_edges()
			if source.begins_with(str(op.op) + " ") or source == str(op.op) + ":": return number
	return line

func is_current() -> bool:
	if Project.source_files(config).size() != program.source_hashes.size(): return false
	for file: String in program.source_hashes:
		if FileAccess.get_file_as_string(config.source_root.path_join(file)).sha256_text() != program.source_hashes[file]: return false
	return true

static func keywords(call: Dictionary) -> Dictionary:
	var result := {}
	for argument in call.get("keywords", []): result[argument.arg] = argument.value
	return result

static func sprites_root(game: Resource) -> String:
	return str(game.asset_root).path_join("sprites").trim_suffix("/")

static func safe_name(value: String) -> bool:
	return value.length() <= 180 and RegEx.create_from_string(SAFE_NAME).search(value) != null
