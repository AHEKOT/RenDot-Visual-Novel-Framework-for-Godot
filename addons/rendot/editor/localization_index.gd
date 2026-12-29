@tool
extends RefCounted
## Story flow, branch membership and adjacent text from the compiled story.

const Board = preload("res://addons/rendot/editor/story_board_model.gd")
const Addresses = preload("res://addons/rendot/language/label_addresses.gd")
const Expressions = preload("res://addons/rendot/language/expressions.gd")
const Parser = preload("res://addons/rendot/language/expression_parser.gd")
const Endings = preload("res://addons/rendot/extensions/endings/ending_progress.gd")
const CONTROL_TEXT := {
	"text": "Text",
	"placeholder_text": "Placeholder",
	"tooltip_text": "Tooltip",
	"accessibility_name": "Accessibility name",
	"accessibility_description": "Accessibility description",
}

var entries := {}
var scenes := {}
var story_scenes: Array[String] = []
var story_successors := {}
var program := {}
var assets := {}
var source_hashes := {}
var scene_hashes := {}
var scene_files := {}

func collect(compiled: Dictionary, config: Resource, include_context := true) -> void:
	collect_story(compiled, config, include_context)
	collect_interfaces(config)

func collect_story(compiled: Dictionary, config: Resource, include_context := true) -> void:
	entries.clear()
	scenes.clear()
	scene_hashes.clear()
	scene_files.clear()
	story_successors.clear()
	program = compiled.program
	assets = compiled.get("assets", {})
	source_hashes = program.source_hashes
	var instructions: Array = program.instructions
	var routes := {}
	var scopes := {}
	var dialogue_at := {}
	var options_at := {}
	var names: Dictionary = program.get("literal_names", {}).duplicate()
	if config.characters != null:
		for character in config.characters.characters:
			if character != null: names[character.alias] = character.display_name
	var file := ""
	var label := ""
	for address in instructions.size():
		var op: Dictionary = instructions[address]
		if file != op.file:
			file = op.file
			label = ""
		if op.op == "label": label = op.name
		var scene := file + ":" + label
		scopes[address] = scene
		if include_context and op.op in ["branch", "menu"]:
			add_instruction_routes(routes, address, op, compiled.branch_headers)
		if op.op == "say" and not op.get("story_id", "").is_empty() and not op.text.is_empty():
			var who: String = op.who
			var speaker: String = "Narration" if who.is_empty() else "Continuation" if who == "extend" else str(names.get(who, who))
			var key: String = "dialogue/" + op.story_id
			var entry := add_entry(key, "dialogue", op.text, speaker, scene, file, label, op.line, routes.get(address, []))
			entry.merge({"address": address, "legacy": op.identifier, "who": who})
			dialogue_at[address] = key
		if op.op != "menu": continue
		var ids: Array = op.get("choice_story_ids", [])
		var siblings := []
		for index in ids.size():
			if ids[index].is_empty(): continue
			var choice: Dictionary = op.choices[index]
			var key: String = "choice/" + ids[index]
			var entry := add_entry(key, "choice", choice.text, "Choice", scene, file, label,
				compiled.choice_lines.get(choice.target, op.line), routes.get(address, []))
			entry.merge({"address": address, "target": choice.target, "siblings": siblings})
			siblings.append(key)
		options_at[address] = siblings
	if include_context:
		for entry: Dictionary in entries.values():
			var origin: int = entry.target if entry.kind == "choice" else instructions[entry.address].next
			entry.next = nearest(origin, entry.scene, scopes, dialogue_at, options_at)
			for following: String in entry.next: entries[following].previous.append(entry.id)
		for scene: Dictionary in scenes.values():
			scene.entries.sort_custom(func(left, right): return entries[left].line < entries[right].line)
		order_story_scenes(scopes, config)

static func add_instruction_routes(routes: Dictionary, address: int, op: Dictionary, branch_headers: Dictionary) -> void:
	var options: Array = op.branches.map(func(branch): return branch[1]) if op.op == "branch" else op.choices.map(func(choice): return choice.target)
	for index in options.size():
		var target: int = options[index]
		var end: int = options[index + 1] if index + 1 < options.size() else op.next
		var caption: String = branch_headers.get(target, "Branch") if op.op == "branch" else "Choice · " + excerpt(op.choices[index].text)
		for member in range(target, end): routes.get_or_add(member, []).append({"fork": address, "option": index, "label": caption})

func order_story_scenes(scopes: Dictionary, config: Resource) -> void:
	story_scenes.clear()
	var ordered := ordered_story_labels(config)
	var labels: Dictionary = program.labels
	var included := {}
	for name in ordered:
		var scene: String = scopes.get(labels[name], "")
		if scenes.has(scene) and not included.has(scene):
			story_scenes.append(scene)
			included[scene] = true
	for scene: String in scenes:
		if not included.has(scene): story_scenes.append(scene)

func ordered_story_labels(config: Resource) -> Array[String]:
	var graph := Board.new().build(program, PackedStringArray(), false)
	var targets := {}
	for edge: Dictionary in graph.links:
		if edge.kind != "story": continue
		targets.get_or_add(edge.from, {})[edge.to] = true
		var origin: String = graph.nodes[edge.from].file + ":" + edge.from
		var destination: String = graph.nodes[edge.to].file + ":" + edge.to
		story_successors.get_or_add(origin, []).append({"from": origin, "to": destination, "conditions": edge.captions})
	var labels: Dictionary = program.labels
	var start = labels.find_key(Addresses.address(labels, program.get("label_overrides", {}), "start"))
	if targets.has(start) and not config.story_check_start_variables.is_empty():
		var preferred := preferred_start_targets(graph.links, start, config)
		targets[start] = preferred.merged(targets[start])
	var visited := {}
	var ordered: Array[String] = []
	# Reachable labels come first. Walk through labels with no text as well.
	for root in [start] + graph.nodes.keys():
		if root == null or visited.has(root): continue
		var pending := [[root, false]]
		var finished: Array[String] = []
		while not pending.is_empty():
			var frame: Array = pending.pop_back()
			var name: String = frame[0]
			if frame[1]:
				finished.append(name)
				continue
			if visited.has(name): continue
			visited[name] = true
			pending.append([name, true])
			for target: String in targets.get(name, {}): pending.append([target, false])
		# Reverse finishing order places earlier arms first and shared continuations after them.
		finished.reverse()
		ordered.append_array(finished)
	return ordered

func preferred_start_targets(edges: Array, start: String, config: Resource) -> Dictionary:
	var scope := {"persistent": {}}
	if config.initial_state != null:
		var values: Dictionary = config.initial_state.field_values().groups
		scope = {"persistent": values.profile}.merged(values.constants).merged(values.new_game)
	scope.merge(config.story_check_start_variables, true)
	var evaluator := Expressions.new()
	evaluator.adapter = func(name: String, args: Array, kwargs: Dictionary) -> Dictionary:
		if name == Endings.QUERY and args.size() == 1 and kwargs.is_empty():
			var unlocked: Dictionary = scope.persistent.get("endings", {})
			return {"handled": true, "value": args[0] in config.ending_ids and unlocked.get(args[0], false) == true}
		return {"handled": false}
	var parser := Parser.new()
	var preferred := {}
	for edge: Dictionary in edges:
		if edge.kind != "story" or edge.from != start: continue
		for condition: String in edge.captions:
			var expression := parser.parse(condition)
			if not parser.error.is_empty(): continue
			evaluator.error = ""
			var matches := evaluator.truth(evaluator.eval_node(expression, scope))
			if evaluator.error.is_empty() and matches:
				preferred[edge.to] = true
				break
	return preferred

func add_entry(id: String, kind: String, source: String, speaker: String, scene: String, file: String, label: String, line: int, routes: Array) -> Dictionary:
	var entry := {"id": id, "key": id, "kind": kind, "source": source, "speaker": speaker, "scene": scene,
		"file": file, "line": line, "routes": routes, "previous": [], "next": []}
	entries[id] = entry
	var group: Dictionary = scenes.get_or_add(scene, {"name": scene_name(file, label), "interface": kind == "interface", "entries": [], "routes": {}})
	group.entries.append(id)
	for index in routes.size():
		var path := routes.slice(0, index + 1)
		group.routes[path_key(path)] = path
	return entry

func nearest(start: int, scene: String, scopes: Dictionary, dialogue_at: Dictionary, options_at: Dictionary) -> Array:
	var pending := [start]
	var visited := {}
	var result := []
	while not pending.is_empty():
		var address: int = pending.pop_back()
		if visited.has(address) or scopes.get(address) != scene: continue
		visited[address] = true
		if dialogue_at.has(address):
			result.append(dialogue_at[address])
			continue
		if options_at.has(address) and not options_at[address].is_empty():
			result.append_array(options_at[address])
			continue
		var op: Dictionary = program.instructions[address]
		if op.op in ["jump", "return"]: continue
		if op.op != "branch":
			pending.append(op.next)
			continue
		var targets := []
		var complete := false
		for branch: Array in op.branches:
			targets.append(branch[1])
			var value = branch[0].get("value")
			if branch[0].get("type") == "Constant" and value is bool and value:
				complete = true
				break
		if not complete: targets.append(op.next)
		targets.reverse()
		pending.append_array(targets)
	return result

func collect_interfaces(config: Resource) -> void:
	var placements := {}
	var sources := []
	var file_hashes := {}
	var scene_states := {}
	for scenes in [config.native_screens, config.gui_scenes]:
		for name in scenes: sources.append([name, scenes[name]])
	for registration in sources:
		var name: String = registration[0]
		var scene: PackedScene = registration[1]
		if scene == null or scene.resource_path.is_empty() or scene_hashes.has(scene.resource_path): continue
		var file := scene.resource_path
		if not FileAccess.file_exists(file): continue
		var state := read_scene_state(file, scene_states)
		if state == null: continue
		var captions := {}
		var files := {file: true}
		collect_scene_captions(state, NodePath("."), captions, files, scene_states)
		var paths := PackedStringArray(files.keys())
		paths.sort()
		scene_files[file] = paths
		scene_hashes[file] = scene_hash(file, file_hashes)
		for path: NodePath in captions:
			var record: Dictionary = captions[path]
			if record.disabled: continue
			var node_name := str(path.get_name(path.get_name_count() - 1)) if path.get_name_count() > 0 else str(name)
			for property: String in record.texts:
				var source: String = record.texts[property]
				if source.strip_edges().is_empty(): continue
				# Plain node paths remain the catalog address for the original text field.
				var slot := str(path) if property == "text" else "%s:%s" % [path, property]
				var entry := add_entry(file + ":" + slot, "interface", source, node_name.capitalize(), file, file, str(name), 0, [])
				entry.merge({"node": path, "property": property, "field": field_name(property), "slot": slot})
				entry.key = source
				entry["placements"] = placements.get_or_add(source, [])
				entry.placements.append([file, slot])
				scenes[file].name = str(name).capitalize()

func scene_hash(file: String, file_hashes := {}) -> String:
	var paths: PackedStringArray = scene_files.get(file, PackedStringArray())
	var hashes := PackedStringArray()
	for path in paths:
		if not file_hashes.has(path):
			file_hashes[path] = FileAccess.get_sha256(path) if FileAccess.file_exists(path) else ""
		var hash: String = file_hashes[path]
		if hash.is_empty(): return ""
		hashes.append(hash)
	if hashes.size() == 1: return hashes[0]
	return "\n".join(hashes).sha256_text() if not hashes.is_empty() else ""

func read_scene_state(file: String, scene_states: Dictionary) -> SceneState:
	if not scene_states.has(file):
		var scene := ResourceLoader.load(file, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
		scene_states[file] = scene.get_state() if scene != null else null
	return scene_states[file]

func collect_scene_captions(state: SceneState, prefix: NodePath, captions: Dictionary, files: Dictionary, scene_states: Dictionary) -> void:
	var resource_path := state.get_path()
	var file := resource_path.get_slice("::", 0)
	if not file.is_empty():
		files[file] = true
		if resource_path == file:
			# Read scene edits from disk while reusing cached art needed during import.
			state = read_scene_state(file, scene_states)
			if state == null: return
	var base := state.get_base_scene_state()
	if base != null: collect_scene_captions(base, prefix, captions, files, scene_states)
	for index in state.get_node_count():
		var path := NodePath(str(prefix).path_join(str(state.get_node_path(index))).simplify_path())
		var instance := state.get_node_instance(index)
		if instance != null: collect_scene_captions(instance.get_state(), path, captions, files, scene_states)
		for property in state.get_node_property_count(index):
			var name := state.get_node_property_name(index, property)
			var value = state.get_node_property_value(index, property)
			if name == &"auto_translate_mode":
				captions.get_or_add(path, {"texts": {}, "disabled": false}).disabled = value == Node.AUTO_TRANSLATE_MODE_DISABLED
			elif value is String and (CONTROL_TEXT.has(str(name)) or str(name).begins_with("popup/item_") and str(name).ends_with("/text")):
				captions.get_or_add(path, {"texts": {}, "disabled": false}).texts[str(name)] = value

static func field_name(property: String) -> String:
	if CONTROL_TEXT.has(property): return CONTROL_TEXT[property]
	return "Option %d" % (property.get_slice("/", 1).trim_prefix("item_").to_int() + 1)

static func scene_name(file: String, label: String) -> String:
	var title := label.capitalize() if not label.is_empty() else file.get_file().get_basename().capitalize()
	if file.get_base_dir().get_file() not in ["", "story"]: title = file.get_base_dir().get_file().capitalize() + " / " + title
	return title

static func path_key(routes: Array) -> String:
	return "/".join(routes.map(func(route): return "%d:%d" % [route.fork, route.option]))

static func route_label(routes: Array) -> String:
	return " / ".join(routes.map(func(route): return route.label))

static func route_matches(routes: Array, selected: Array) -> bool:
	for actual: Dictionary in routes:
		for filter: Dictionary in selected:
			if actual.fork == filter.fork and actual.option != filter.option: return false
	return true

static func excerpt(source: String, length := 72) -> String:
	var line := source.replace("\n", " ").strip_edges()
	return line.left(length - 1) + "…" if line.length() > length else line
