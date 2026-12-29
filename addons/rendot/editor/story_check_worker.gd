extends SceneTree
## Runs compiled RenDot without instantiating the game or loading presentation assets.

const Runner = preload("res://addons/rendot/runtime/program_runner.gd")
const StoryProgram = preload("res://addons/rendot/runtime/story_program.gd")
const BoardModel = preload("res://addons/rendot/editor/story_board_model.gd")
const Random = preload("res://addons/rendot/runtime/story_random.gd")
const Endings = preload("res://addons/rendot/extensions/endings/ending_progress.gd")
const Achievements = preload("res://addons/rendot/extensions/achievements/achievements.gd")
const CGGallery = preload("res://addons/rendot/extensions/gallery/gallery.gd")
const MAX_RUNS := 2048
const MAX_STEPS := 20000

class TextRunner extends Runner:
	var ending_checked: Callable
	var menu_queries := {}
	var evaluating_menu := false
	var menu_expression = null

	func value(node, scope := {}):
		if not evaluating_menu: return super.value(node, scope)
		var previous = menu_expression
		menu_expression = node
		var evaluated = super.value(node, scope)
		menu_expression = previous
		return evaluated

	func call_adapter(name: String, args: Array, kwargs: Dictionary) -> Dictionary:
		if name in preload("res://addons/rendot/extensions/vnccs_flow/state.gd").NAMES: return {"handled": true, "value": null}
		var result := super.call_adapter(name, args, kwargs)
		if name == Endings.QUERY and result.get("value") == true:
			if menu_expression != null: menu_queries.get_or_add(menu_expression, {})[args[0]] = true
			else: ending_checked.call(args[0])
		return result

	func update_stage(_op: Dictionary, _resolved_image := false) -> void:
		pass

	func apply_say_attributes(_speech: Dictionary) -> void:
		pass

	func stage_call(name: String, args: Array, kwargs: Dictionary) -> Dictionary:
		if name in ["stage.queue_transition", "stage.show_layer_at", "stage.show", "stage.hide", "stage.clear", "stage.set_zorder", "stage.set_tag_attributes", "stage.clear_attributes"]:
			return {"handled": true, "value": null}
		if name in ["stage.queued_transition", "stage.ongoing_transition", "stage.showing", "stage.showing_prefix", "stage.at_list", "stage.attributes", "stage.showing_tags",
				"stage.side_image", "stage.has_side_image", "stage.hidden_tags", "stage.zorders", "stage.seen_image"]:
			expressions.fail("Stage query requires presentation state in the text check: " + name)
			return {"handled": true}
		return super.stage_call(name, args, kwargs)

var directory := ""
var program: Dictionary
var settings: Dictionary
var vm: TextRunner
var routes: Array = []
var cursor := 0
var expanded := {}
var profiles := {}
var random_profiles := {}
var visited := {}
var totals := {}
var owners := {}
var covered := {}
var covered_by_label := {}
var endings := {}
var ending_sites := {}
var pending_unlocks := {}
var unlock_events := {}
var checking_flow := false
var issues := {}
var events: Array = []
var steps: Array = []
var evidence := {}
var current := ""
var active := ""
var previous_state := {}
var previous_target := {}
var restarting := false
var last_publish := 0
var reader := BoardModel.new()
var run_item := {}
var decisions: Array = []
var test_route := false

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var args := OS.get_cmdline_user_args()
	var index := args.find("--story-check")
	if index < 0 or args.size() < index + 2:
		quit(2)
		return
	directory = args[index + 1]
	var request_file := FileAccess.open(directory.path_join("story.dat"), FileAccess.READ)
	var request = request_file.get_var(false) if request_file else null
	if not request is Dictionary:
		complete("Cannot read the text check request.")
		return
	settings = request
	var source := StoryProgram.read(settings.program_path)
	if not source.has("instructions") or not source.get("errors", []).is_empty():
		complete("Cannot read the compiled RenDot story.")
		return
	program = source
	for op in program.instructions:
		if op.op == "transition": op.op = "noop"
		op.erase("transition")
		op.erase("screen_transition")
	index_instructions(program.instructions)
	if not program.labels.has("start"):
		complete("The compiled story has no start label.")
		return
	queue_start({}, {})
	for test_case in settings.get("test_cases", []):
		queue_test_case(test_case)
	var target: String = settings.get("target_ending", "")
	while cursor < routes.size() and cursor < MAX_RUNS:
		var item: Dictionary = routes[cursor]
		cursor += 1
		play(item)
		publish()
		if not target.is_empty() and endings.has(target): break
	if cursor >= MAX_RUNS and cursor < routes.size(): issue("Run limit reached. Some queued variations remain.")
	complete()

func queue_start(variables: Dictionary, profile: Dictionary, setup := "") -> void:
	var key := JSON.stringify([variables, profile], "", true, true)
	if profiles.has(key): return
	if routes.size() >= MAX_RUNS:
		issue("Run limit reached. Some test inputs remain.")
		return
	profiles[key] = 1
	routes.append({"profile": profile, "variables": variables, "setup": setup, "test_route": not setup.is_empty(),
		"plan": [], "events": [], "steps": [], "seed": 1, "playthrough": 1})

func queue_test_case(test_case: Dictionary) -> void:
	var name: String = test_case.get("name", "Setup")
	var variables = test_case.get("variables", {})
	var options = test_case.get("persistent_options", {})
	if not variables is Dictionary or not options is Dictionary or not Runner.NativeAPI.state_value_valid([variables, options]):
		issue("Invalid text-check setup: " + name)
		return
	var profiles_to_test := [{}]
	for flag in options:
		var values = options[flag]
		if flag == "endings" or str(flag).begins_with("_rendot_") or not values is Array or values.is_empty():
			issue("Invalid text-check setting: " + str(flag))
			return
		var variants := []
		for profile in profiles_to_test:
			for value in values:
				if variants.size() >= MAX_RUNS:
					issue("Too many combinations in text-check setup: " + name)
					return
				var variant: Dictionary = profile.duplicate()
				variant[flag] = value
				variants.append(variant)
		profiles_to_test = variants
	for profile in profiles_to_test: queue_start(variables, profile, name)

func play(item: Dictionary) -> void:
	run_item = item
	test_route = item.test_route
	decisions = []
	restarting = not item.events.is_empty()
	current = ""
	active = ""
	events = item.events.duplicate(true)
	unlock_events.clear()
	for index in events.size():
		for id in events[index].get("unlocks", {}): unlock_events[id] = index
	checking_flow = false
	steps = item.steps.duplicate(true)
	if item.playthrough == 1 and not item.setup.is_empty():
		var values: Array[String] = []
		for key in item.variables: values.append("%s = %s" % [key, JSON.stringify(item.variables[key])])
		for key in item.profile: values.append("%s = %s" % [key, JSON.stringify(item.profile[key])])
		steps.append({"label": item.setup, "text": ", ".join(values), "playthrough": item.playthrough})
	steps.append({"label": "", "text": "Start", "playthrough": item.playthrough})
	evidence.clear()
	previous_state.clear()
	previous_target = {}
	pending_unlocks.clear()

	vm = TextRunner.new()
	vm.ending_checked = require_unlocked_ending
	vm.stage_layers = settings.stage_layers
	vm.native_image_names = PackedStringArray(settings.native_image_names)
	vm.environment_names = PackedStringArray(settings.environment_names)
	vm.visual_filter_block_ids = PackedStringArray(settings.get("visual_filter_block_ids", []))
	vm.native_settings = settings.native_settings
	vm.menu_screen_route = settings.get("choice_screen", "")
	vm.nvl_menu_screen_route = settings.get("nvl_screen", "")
	vm.dialogue_voice_channel = settings.get("voice_channel", "voice")
	vm.available_assets = program.get("bound_audio", {})
	vm.interaction_definitions = settings.interaction_definitions
	vm.persistent = item.profile.duplicate(true)
	var inputs := {"main_menu": false}.merged(settings.get("start_variables", {}), true)
	inputs.merge(item.variables, true)
	vm.start_variables = inputs.duplicate(true)
	vm.check_random_seed = int(item.seed)
	vm.instruction_observer = observe
	vm.dialogue_observer = dialogue_reached
	vm.random_observer = random_outcome
	vm.finished.connect(finish_playthrough)
	var catalog := Endings.new(PackedStringArray(settings.ending_ids))
	if not catalog.ids.is_empty():
		catalog.unlocking.connect(remember_unlock)
		vm.extensions.append(catalog)
	if settings.get("achievements") is Array:
		var achievement_catalog := Achievements.Catalog.new()
		achievement_catalog.notifications = false
		for data in settings.achievements:
			var entry := Achievements.Entry.new()
			entry.id = data.id
			entry.title = data.id
			entry.target = data.target
			entry.requires = PackedStringArray(data.requires)
			achievement_catalog.entries.append(entry)
		vm.extensions.append(Achievements.new(achievement_catalog))
	if program.has("cg_gallery"): vm.extensions.append(CGGallery.new())
	vm.start(program, "start")
	for _step in MAX_STEPS:
		confirm_unlocks()
		publish()
		if not vm.error.is_empty():
			issue(vm.error)
			return
		if not vm.running: return
		var wait: Dictionary = vm.waiting
		if vm.events.any(func(event): return event.has("action") and action_needs_host(event.action)):
			issue("Native screen action requires a player at " + location(wait))
			return
		match wait.get("op"):
			"say", "pause", "transition", "menu", "video":
				var options := interaction_options(wait)
				if options.is_empty():
					issue("No enabled choice at " + location(wait))
					return
				if options.size() == 1 and options[0].kind == "advance":
					vm.advance()
					continue
				var chosen := select_option(options, wait)
				if chosen.is_empty(): return
				if chosen.kind != "advance":
					steps.append({"label": current, "text": chosen.text, "playthrough": item.playthrough})
				match chosen.kind:
					"advance": vm.advance()
					"choice":
						for id in vm.menu_queries.get(wait.choices[chosen.value].get("condition", {}), {}):
							require_unlocked_ending(id)
						vm.choose(chosen.value)
					"video", "timeout": vm.submit(chosen.value)
					"jump":
						test_route = true
						vm.jump_to(chosen.value, chosen.screen)
			"input":
				issue("Free text input sampled at " + location(wait))
				vm.submit(wait.input_request.default)
			"cg_gallery": vm.submit(null)
			_:
				issue("Native interaction requires a player at " + location(wait))
				return
	issue("Step limit reached near " + location(vm.waiting))

func interaction_options(wait: Dictionary) -> Array:
	var options := []
	match wait.op:
		"video":
			return [{"kind": "video", "key": [wait.id, false], "value": false, "text": "Watch cutscene"},
				{"kind": "video", "key": [wait.id, true], "value": true, "text": "Skip cutscene"}]
		"pause":
			var native_pause: bool = wait.get("native_call", false)
			var can_dismiss: bool = not wait.get("hard", false) and vm.variables.get("_dismiss_pause", true)
			var timed_statement: bool = not native_pause and (wait.seconds > 0 or wait.data.has("duration"))
			if timed_statement or (can_dismiss and not (native_pause and wait.timed and wait.seconds == 0)):
				options.append({"kind": "advance", "key": [wait.id, "advance"]})
			if native_pause and (wait.timed or wait.predict):
				options.append({"kind": "timeout", "key": [wait.id, "timeout"], "value": false, "text": "Wait for timeout" if wait.timed else "Wait for image loading"})
		"menu":
			for index in wait.choices.size():
				var choice: Dictionary = wait.choices[index]
				if choice.get("selectable", true): options.append({"kind": "choice", "key": [wait.id, index], "value": index, "text": choice.text})
		_:
			options.append({"kind": "advance", "key": [wait.id, "advance"]})
	if wait.op == "say" or wait.op == "pause":
		for screen in vm.screens:
			var targets := {}
			for value in vm.screens[screen].locals.values(): collect_jumps(value, targets)
			for target in targets:
				options.append({"kind": "jump", "key": [wait.id, screen, target], "value": target,
					"screen": screen, "text": "Screen action · " + target})
	return options

func collect_jumps(value, targets: Dictionary) -> void:
	if value is Dictionary and value.get("constructor") == "Jump" and value.get("args", []).size() == 1 and value.get("kwargs", {}).is_empty():
		var name = value.args[0]
		if name is String and vm.label_address(name) >= 0: targets[name] = true

func action_needs_host(action) -> bool:
	if action is Array: return action.any(action_needs_host)
	if action is Dictionary and action.get("constructor") == "ShowMenu":
		if settings.get("achievements") is Array and action.get("args") == [Achievements.MENU]: return false
		if vm.program.has("cg_gallery") and action.get("args") == [CGGallery.MENU]: return false
	return not action is Dictionary or action.get("constructor") not in ["Notify", "Play", "Stop", "Queue"]

func select_option(options: Array, wait: Dictionary) -> Dictionary:
	var plan: Array = run_item.plan
	var chosen: Dictionary = options[0]
	if decisions.size() < plan.size():
		var expected: Array = plan[decisions.size()]
		var index := options.find_custom(func(option): return option.key == expected)
		if index < 0:
			issue("Playback changed before a queued choice at " + location(wait))
			return {}
		chosen = options[index]
	else:
		var state := state_key(wait, options)
		if expanded.get(state, INF) <= run_item.playthrough: return {}
		expanded[state] = run_item.playthrough
		for alternative in options.slice(1):
			if routes.size() >= MAX_RUNS:
				issue("Run limit reached. Some queued variations remain.")
				break
			routes.append(run_item.merged({"plan": decisions + [alternative.key]}, true))
	decisions.append(chosen.key)
	return chosen

func state_key(wait: Dictionary, options: Array) -> String:
	return JSON.stringify([wait.get("id", ""), vm.ip, vm.stack, vm.dynamic_scopes, vm.variables, vm.persistent,
		vm.seen, vm.screens, vm.ui_adjustments.state, vm.stage, vm.story_random.state(),
		options.map(func(option): return option.key)], "", true, true).sha256_text()

func index_instructions(instructions: Array) -> void:
	var label := ""
	for op in instructions:
		if op.op == "label": label = op.name
		owners[op.id] = label
		if op.op == "say": totals[label] = int(totals.get(label, 0)) + 1

func observe(op: Dictionary) -> void:
	if op.op == "statement" and op.command == "show screen":
		issue("Native screen choices are outside the text check: " + str(op.data.name))
	confirm_unlocks()
	if current != "":
		capture_changes()
		events.back().values.merge(evidence, true)
		evidence.clear()
	var label: String = owners.get(op.id, current)
	if label != current:
		events.append({"label": label, "values": {}, "restart": restarting, "playthrough": run_item.playthrough})
		restarting = false
		current = label
		visited[label] = true
		active = label
	vm.evaluating_menu = op.op == "menu"
	vm.menu_queries.clear()
	checking_flow = current != "" and op.op in ["branch", "menu", "jump", "call"]
	if checking_flow:
		var referenced := {}
		match op.op:
			"branch":
				for branch in op.branches: reader.collect_reads(branch[0], referenced)
			"menu":
				for choice in op.choices: reader.collect_reads(choice.condition, referenced)
			_:
				reader.collect_reads(op.target, referenced)
		for path in referenced.values(): capture_value(path)
	if current != "" and not evidence.is_empty(): events.back().values.merge(evidence, true)
	evidence.clear()
	previous_target = op.target if op.op in ["set", "augment", "invoke"] else {}
	previous_state = vm.persistent.duplicate(true)

func capture_changes() -> void:
	capture_target(previous_target)
	for key in vm.persistent:
		if str(key).begins_with("_rendot_"): continue
		var value = vm.persistent[key]
		if previous_state.get(key) == value: continue
		if value is Dictionary and previous_state.get(key) is Dictionary:
			for member in value:
				if previous_state[key].get(member) != value[member]:
					note("persistent.%s.%s" % [key, member], value[member])
		else:
			note("persistent." + str(key), value)

func capture_target(target: Dictionary) -> void:
	if target.get("type") in ["Tuple", "List"]:
		for item in target.elts: capture_target(item)
	else:
		capture_value(reader.state_path(target))

func capture_value(path: Array) -> void:
	if path.is_empty(): return
	var value = vm.variables
	for key in path:
		if value is Dictionary and value.has(key): value = value[key]
		elif value is Array and key is int and key >= 0 and key < value.size(): value = value[key]
		else: return
	if value is Dictionary and value.has("native_function"): return
	var name := str(path[0])
	for key in path.slice(1): name += "." + str(key)
	note(name, value)

func note(name: String, value) -> void:
	var display := JSON.stringify(value, "", true, true)
	evidence[name] = display.left(120) + ("…" if display.length() > 120 else "")

func dialogue_reached(op: Dictionary) -> void:
	if covered.has(op.id): return
	covered[op.id] = true
	if owners.has(op.id):
		var label: String = owners[op.id]
		covered_by_label[label] = int(covered_by_label.get(label, 0)) + 1

func random_outcome(method: String, args: Array, kwargs: Dictionary) -> void:
	if method in ["state", "restore"]: return
	if method == "seed" and Random.arguments(method, args, kwargs)[0] != null: return
	# shortcut: sample actual Godot seeds; unbounded native randomness has no finite proof.
	issue("Random outcomes were sampled: random." + method)
	var profile_key := JSON.stringify([run_item.variables, run_item.profile], "", true, true)
	if not random_profiles.has(profile_key):
		random_profiles[profile_key] = true
		for seed in range(2, 9):
			if routes.size() >= MAX_RUNS: break
			routes.append(run_item.merged({"plan": [], "seed": seed}, true))

func remember_unlock(ids: PackedStringArray, runner) -> void:
	if current.is_empty(): return
	var flags: Dictionary = runner.persistent.get("endings", {})
	for id in ids:
		pending_unlocks[id] = pending_unlocks.get(id, false) or flags.get(id) != true

func require_unlocked_ending(id: String) -> void:
	# shortcut: treat successful checks as route evidence, without proving predicates counterfactually.
	if checking_flow and unlock_events.has(id):
		events[unlock_events[id]].get_or_add("route_endings", {})[id] = true

func confirm_unlocks() -> void:
	if pending_unlocks.is_empty(): return
	var flags = vm.persistent.get("endings", {})
	if flags is Dictionary:
		for id in pending_unlocks:
			if flags.get(id) != true: continue
			ending_sites.get_or_add(current, {})[id] = true
			if not pending_unlocks[id]: continue
			events.back().get_or_add("unlocks", {})[id] = true
			unlock_events[id] = events.size() - 1
			var existing: Dictionary = endings.get(id, {})
			if not existing.is_empty():
				if not existing.test_route and test_route: continue
				if existing.test_route == test_route and (existing.playthroughs < run_item.playthrough or
						existing.playthroughs == run_item.playthrough and existing.events.size() <= events.size()): continue
			var path := events.duplicate(true)
			path.back().get_or_add("route_endings", {})[id] = true
			path.back().values["persistent.endings." + id] = "true"
			endings[id] = {"events": path, "steps": steps.duplicate(true), "playthroughs": run_item.playthrough, "test_route": test_route}
	pending_unlocks.clear()

func finish_playthrough() -> void:
	if current.is_empty(): return
	if vm.events.any(func(event): return event.has("action") and action_needs_host(event.action)):
		issue("Native screen action requires a player at " + location(vm.waiting))
		return
	confirm_unlocks()
	capture_changes()
	events.back().values.merge(evidence, true)
	enqueue_restart()

func enqueue_restart() -> void:
	var profile: Dictionary = vm.persistent
	var profile_key := JSON.stringify([run_item.variables, profile], "", true, true)
	var playthrough: int = int(run_item.playthrough) + 1
	if profiles.get(profile_key, INF) <= playthrough: return
	if routes.size() >= MAX_RUNS:
		issue("Run limit reached. Some changed persistent profiles remain.")
		return
	profile = profile.duplicate(true)
	profiles[profile_key] = playthrough
	routes.append(run_item.merged({"profile": profile, "plan": [], "events": events.duplicate(true),
		"steps": steps.duplicate(true), "seed": 1, "playthrough": playthrough, "test_route": test_route}, true))

func location(op: Dictionary) -> String:
	return "%s:%s" % [op.file, op.line] if op.has("file") else (current if not current.is_empty() else "the title screen")

func issue(message: String) -> void:
	issues[message] = true

func publish(done := false) -> void:
	var now := Time.get_ticks_msec()
	if not done and now - last_publish < 200: return
	last_publish = now
	var counts := covered_by_label
	if done:
		counts = {}
		for id in covered:
			if owners.has(id):
				var label: String = owners[id]
				counts[label] = int(counts.get(label, 0)) + 1
	var payload := {"done": done, "active": active, "runs": cursor, "queued": routes.size(),
		"visited": visited, "total": totals, "covered": counts, "endings": endings, "ending_sites": ending_sites,
		"issues": issues.keys()}
	var status := preload("res://addons/rendot/runtime/file_output.gd").publish(directory.path_join("progress.json"), JSON.stringify(payload, "", true, true).to_utf8_buffer())
	if status != OK:
		var problem := "Cannot save story check progress: " + error_string(status)
		issue(problem)
		if done: push_error(problem)
	if done: quit(0 if status == OK else 1)

func complete(message := "") -> void:
	if not message.is_empty(): issue(message)
	publish(true)
