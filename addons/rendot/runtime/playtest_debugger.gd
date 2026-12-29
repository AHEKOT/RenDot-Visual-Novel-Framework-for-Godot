extends Node
## Optional bridge to Godot's native remote debugger. Never present in release runs.
const Data = preload("res://addons/rendot/runtime/debug_data.gd")
const Continuations = preload("res://addons/rendot/runtime/save_continuations.gd")
const StoryProgram = preload("res://addons/rendot/runtime/story_program.gd")
const LiveScript = preload("res://addons/rendot/runtime/live_script.gd")
const NativeExtension = preload("res://addons/rendot/runtime/native_extension.gd")
const Document = preload("res://addons/rendot/language/source_document.gd")
static var instances := {}
var player
var runner
var identifier := ""
var configured := false
var breakpoints := {}
var watches: Array = []
var pause_next := false
var paused := false
var current := {}
var last_data := {}
var current_label := ""
var previous_label := ""
var pump_started := 0
var pump_instructions := 0
var last_pump_instructions := 0
var last_pump_ms := 0.0
var monitor_names := PackedStringArray()
var live_script_request := ""
var stage_sources := {}
var interaction_revision := 0
var mcp_breakpoints := {}

func _ready() -> void:
	runner = player.vm
	identifier = str(player.get_instance_id())
	instances[identifier] = weakref(self)
	if not EngineDebugger.has_capture("rendot"): EngineDebugger.register_message_capture("rendot", dispatch)
	runner.instruction_observer = before_instruction
	runner.stage_observer = stage_changed
	runner.label_entered.connect(enter_label)
	runner.presented.connect(func(wait):
		interaction_revision += 1
		if runner.wait_restored: stage_sources.clear()
		current = wait
		report_boundary("Waiting"))
	runner.finished.connect(report_boundary.bind("Finished"))
	runner.failed.connect(func(_error): report_boundary("Failed"))
	add_monitor("Instructions", func(): return last_pump_instructions)
	add_monitor("Pump ms", func(): return last_pump_ms)
	add_monitor("Rollback checkpoints", func(): return runner.checkpoints.size())
	EngineDebugger.send_message("rendot:hello", [{"player": identifier, "root": player.editable_source_root, "hash": player.compiled.hash,
		"sources": player.compiled.get("source_hashes", {}), "launch_id": str(player.get_meta("rendot_mcp_launch", ""))}])
	set_process(false)

func stage_changed(op: Dictionary, layer: String, key: String, image: String) -> void:
	if key.is_empty():
		for tag in stage_sources.keys():
			if stage_sources[tag].layer == layer: stage_sources.erase(tag)
	elif image.is_empty():
		stage_sources.erase(key)
	else:
		var source: Dictionary = current if str(op.id).begins_with("stage_call/") else op
		stage_sources[key] = {"id": source.get("id", ""), "image": image, "layer": layer}

func _process(_delta: float) -> void:
	if player.busy: return
	set_process(false)
	var request := live_script_request
	live_script_request = ""
	var file := FileAccess.open("res://.godot/" + request, FileAccess.READ)
	var packet = file.get_var() if file != null else null
	var result := {"error": "Saved. The live preview could not read the compiled script."}
	if packet is Dictionary and packet.get("program") is Dictionary and packet.get("edits") is Dictionary:
		result = LiveScript.apply(player, packet.program, packet.edits, stage_sources)
	var response := {"player": identifier, "request": request, "error": result.get("error", ""), "retry": result.get("retry", false)}
	if result.has("sources"):
		interaction_revision += 1
		stage_sources = result.sources
		mcp_breakpoints.clear()
		current = runner.waiting
		response["sources"] = runner.program.source_hashes
		response["warning"] = result.get("warning", "")
	EngineDebugger.send_message("rendot:live_result", [response])
	if result.has("sources"): report("Waiting" if runner.running else "Ready")

func add_monitor(title: String, measure: Callable) -> void:
	var name := "RenDot/%s %s" % [identifier, title]
	Performance.add_custom_monitor(name, measure)
	monitor_names.append(name)

func enter_label(label: String, _abnormal: bool) -> void:
	if label != current_label:
		previous_label = current_label
		current_label = label

func report_boundary(status: String) -> void:
	if pump_instructions > 0:
		last_pump_instructions = pump_instructions
		last_pump_ms = (Time.get_ticks_usec() - pump_started) / 1000.0
		pump_instructions = 0
	report(status)
	if status in ["Finished", "Failed"]:
		current_label = ""
		previous_label = ""

func synchronize() -> void:
	var deadline := Time.get_ticks_msec() + 1000
	while not configured and EngineDebugger.is_active() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame

static func dispatch(message: String, data: Array) -> bool:
	if message != "command": return false
	if data.size() != 3 or not data[0] is String or not data[1] is String: return true
	var reference = instances.get(data[0])
	var instance = reference.get_ref() if reference != null else null
	if instance != null: instance.receive(data[1], data[2])
	return true

func receive(command: String, data) -> void:
	if command == "mcp":
		if data is Dictionary and data.get("request") is int:
			EngineDebugger.send_message("rendot:mcp_result", [{"player": identifier, "request": data.request, "result": mcp_response(data)}])
	elif command == "live_script":
		if data is String and data.begins_with(LiveScript.CACHE_PREFIX) and data == data.get_file() and data.ends_with(".bin"):
			live_script_request = data
			set_process(true)
	elif command == "settings":
		if not data is Dictionary or not data.get("breakpoints") is Dictionary or not data.get("watches") is Array or data.watches.size() > 64: return
		for path in data.watches:
			if not path is String or path.length() > 256: return
		var resolved := {}
		var visited := {}
		var source_matches := {}
		for index in StoryProgram.instruction_count(runner.program):
			var op := StoryProgram.instruction(runner.program, index)
			if op.is_empty(): continue
			var path: String = player.editable_source_root.path_join(op.get("file", "")).simplify_path()
			var lines = data.breakpoints.get(path, [])
			var key := path + ":" + str(op.get("line", 0))
			var source_hash: String = runner.program.get("source_hashes", {}).get(op.get("file", ""), "")
			if not source_matches.has(path): source_matches[path] = source_hash.is_empty() or source_is_current(path, source_hash)
			if not source_matches[path]: continue
			if lines is Array and int(op.get("line", 0)) in lines and not visited.has(key): resolved[index] = true; visited[key] = true
		breakpoints = resolved
		watches = data.watches.duplicate()
		configured = true
		report("Paused" if paused else "Waiting" if not runner.waiting.is_empty() else "Ready")
	elif command in ["continue", "step", "pause", "inspect"]:
		if command != "inspect": pause_next = command != "continue"
		if command == "step" and not paused and runner.running and runner.waiting.get("op") == "say" and not player.busy:
			player.sync_clock()
			runner.advance()
		elif command == "inspect": report("Paused" if paused else "Waiting" if runner.running else "Finished")
	elif command in ["data", "edit_data", "reset_data"] and data is Dictionary:
		var scope = data.get("scope")
		if scope not in ["Persistent", "Story", "Preferences", "Progress"]: return
		if command == "data":
			send_data(scope, data.get("force") == true)
			return
		var key = data.get("key")
		var members = data.get("members", [])
		if not key is String or not data.get("request") is int or not members is Array: return
		var problem := change_data(scope, key, data.get("value"), command == "reset_data", members)
		send_data(scope, true)
		EngineDebugger.send_message("rendot:data_result", [{"player": identifier, "request": data.request, "error": problem}])

static func source_is_current(path: String, expected: String) -> bool:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null: return false
	var size := file.get_length()
	var bytes := file.get_buffer(size)
	if bytes.size() != size: return false
	var decoded := Document.decode_source(bytes)
	return not decoded.is_empty() and decoded.text.sha256_text() == expected

func mcp_response(data: Dictionary) -> Dictionary:
	var action = data.get("action")
	if action == "screenshot":
		if DisplayServer.get_name() == "headless": return {"error": "This playtest has no graphical viewport."}
		var image := get_viewport().get_texture().get_image()
		if image == null or image.is_empty(): return {"error": "The playtest viewport has not rendered yet."}
		var scale := minf(1.0, minf(960.0 / image.get_width(), 540.0 / image.get_height()))
		if scale < 1.0: image.resize(maxi(1, int(image.get_width() * scale)), maxi(1, int(image.get_height() * scale)))
		return {"image_png": image.save_png_to_buffer(), "width": image.get_width(), "height": image.get_height()}
	if action in ["features", "feature"]: return mcp_feature(data)
	if action == "breakpoint":
		var file = data.get("file")
		var line = data.get("line")
		var enabled = data.get("enabled")
		if data.get("read_only") or not file is String or not (line is int or line is float) or line < 1 or floor(line) != line or not enabled is bool:
			return {"error": "Supply a compiled source file, positive line and enabled flag."}
		var address := preload("res://addons/rendot/runtime/debug_launch.gd").instruction_index({"file": file, "line": line}, runner.program)
		var expected: String = runner.program.get("source_hashes", {}).get(file, "")
		if address < 0 or expected.is_empty() or not source_is_current(player.editable_source_root.path_join(file), expected):
			return {"error": "The source line is not executable in this revision."}
		if enabled: mcp_breakpoints[address] = true
		else: mcp_breakpoints.erase(address)
		return {"file": file, "line": line, "enabled": enabled}
	var wait: Dictionary = runner.waiting
	var interaction := "%s:%d" % [identifier, interaction_revision]
	if action in ["advance", "choose"]:
		if data.get("read_only") or paused or not runner.running or player.busy or wait.is_empty():
			return {"error": "The story is not ready for input."}
		if data.get("interaction") != interaction: return {"error": "The interaction changed. Read a fresh snapshot."}
		if action == "choose":
			var index = data.get("index")
			if not (index is int or index is float) or floor(index) != index or not runner.choice_enabled(int(index)):
				return {"error": "Choose a selectable index in the current menu."}
			if player.has_modal_screen(player.system_screens.choice_route()): return {"error": "A modal screen is blocking this choice."}
			deliver_mcp_input.call_deferred(interaction_revision, int(index))
		else:
			if wait.get("op") != "say" or player.has_modal_screen(): return {"error": "This interaction cannot be advanced as dialogue."}
			deliver_mcp_input.call_deferred(interaction_revision, -1)
		return {"requested": action, "interaction": interaction}
	if action != "snapshot": return {"error": "Unknown debug action."}
	var options := []
	var menu: Dictionary = runner.active_menu()
	var choices: Array = menu.get("choices", [])
	for index in mini(choices.size(), 256):
		var choice: Dictionary = choices[index]
		options.append({"index": index, "text": str(player.choice_source(menu, choice)).left(512), "selectable": runner.choice_enabled(index)})
	var values := {}
	var requested_watches := str(data.get("watches", ""))
	var paths := watches if requested_watches.is_empty() else Array(requested_watches.split(",", false))
	if paths.size() > 64 or paths.any(func(path): return str(path).length() > 256): return {"error": "Use at most 64 watch paths of up to 256 characters."}
	for path in paths: values[str(path).strip_edges()] = watch(runner.variables, str(path).strip_edges())
	var frames := []
	for destination in runner.stack.slice(-64):
		var address: int = runner.label_address(destination) if destination is String else int(destination)
		var instruction := StoryProgram.instruction(runner.program, address)
		frames.append({"return_file": instruction.get("file", ""), "return_line": instruction.get("line", 0), "return_to": destination})
	return {"interaction": interaction, "operation": wait.get("op", ""), "instruction": current.get("id", ""),
		"file": current.get("file", ""), "line": current.get("line", 0), "label": current_label, "call_depth": runner.stack.size(), "call_stack": frames,
		"paused": paused, "running": runner.running, "speaker": str(wait.get("who", "")), "text": str(wait.get("text", "")).left(4096),
		"choices": options, "choice_count": choices.size(), "watches": values, "runtime_error": runner.error}

func deliver_mcp_input(revision: int, index: int) -> void:
	if revision != interaction_revision or paused or not runner.running or player.busy: return
	if index < 0: player.advance()
	else: player.choose(index)

func mcp_feature(data: Dictionary) -> Dictionary:
	var actions := {}
	var ambiguous := {}
	for extension in runner.extensions:
		if not extension is NativeExtension: continue
		var declared: Dictionary = extension.mcp_debug_actions()
		for name in declared:
			if not name is String or name.length() > 120 or not declared[name] is Dictionary: continue
			if actions.has(name): ambiguous[name] = true
			actions[name] = {"extension": extension, "description": str(declared[name].get("description", "")).left(512),
				"read_only": declared[name].get("read_only") == true}
	if data.action == "features":
		var names := actions.keys()
		names.sort()
		return {"actions": names.filter(func(name): return not ambiguous.has(name)).slice(0, 100).map(func(name):
			return {"name": name, "description": actions[name].description, "read_only": actions[name].read_only})}
	var name = data.get("feature")
	if not name is String or not actions.has(name) or ambiguous.has(name): return {"error": "Choose a uniquely registered debug feature."}
	var selected: Dictionary = actions[name]
	if data.get("read_only") and not selected.read_only: return {"error": "This feature changes state. Use playtest control."}
	if not selected.read_only and (paused or player.busy): return {"error": "Resume the playtest before changing feature state."}
	var args = data.get("args", {})
	if not args is Dictionary or not runner.NativeAPI.state_value_valid(args) or JSON.stringify(args).length() > 16384:
		return {"error": "Feature arguments must be a JSON object of at most 16 KiB."}
	var result: Dictionary = selected.extension.mcp_debug(name, args, runner)
	if not runner.NativeAPI.state_value_valid(result) or JSON.stringify(result).length() > 65536:
		return {"error": "The extension returned invalid or oversized debug data."}
	return result

func send_data(scope: String, force: bool) -> void:
	var values := {}
	match scope:
		"Story":
			for key in runner.variables:
				if key is String and Data.story_key(key, runner.program):
					var value = runner.variables[key]
					if value is Dictionary and value.has("native_function"): continue
					if Data.Runner.NativeAPI.state_value_valid(value): values[key] = value
		"Persistent":
			values = Data.persistent_values(runner.persistent)
			for key in values.keys():
				if not Data.Runner.NativeAPI.state_value_valid(values[key]): values.erase(key)
		"Preferences":
			values = player.prefs.duplicate()
			values.merge({"auto_read": player.auto_read, "skipping": player.skipping})
		"Progress": values = Data.progress(runner.persistent, runner.seen)
	var packet := {"player": identifier, "scope": scope, "values": values}
	var encoded := var_to_bytes(packet)
	if not force and last_data.get(scope) == encoded: return
	last_data[scope] = encoded
	EngineDebugger.send_message("rendot:data", [packet])

func change_data(scope: String, key: String, value, reset: bool, members := []) -> String:
	if not reset and not Data.Runner.NativeAPI.state_value_valid(value): return "Enter finite serializable data."
	if not members.is_empty():
		if reset or scope not in ["Story", "Persistent"]: return "This action requires a top-level value."
		var store: Dictionary = runner.persistent if scope == "Persistent" else runner.variables
		var updated := Data.replace_member(store.get(key), members, value)
		if updated.has("error"): return updated.error
		value = updated.value
		if not Data.Runner.NativeAPI.state_value_valid(value): return "The resulting value is nested too deeply."
	match scope:
		"Story":
			if reset or not Data.story_key(key, runner.program) or not runner.variables.has(key): return "This story variable is unavailable."
			if runner.variables[key] is Dictionary and runner.variables[key].has("native_function"): return "This name is a native function."
			if not runner.ui_adjustments.references_valid(value, runner.ui_adjustments.state): return "Unknown story adjustment handle."
			var problem: String = runner.assignment_error(runner.variables, key, value)
			if not problem.is_empty(): return problem
			runner.variables[key] = value
			runner.future.clear()
			if player.main_menu: runner.start_variables[key] = value
		"Preferences":
			if key in ["auto_read", "skipping"]:
				if not reset and not value is bool: return "Enter true or false."
				player.set(key, false if reset else value)
			else:
				if not player.prefs.has(key): return "Unknown preference."
				if reset: value = player.preference_defaults[key]
				if key in Data.PREFERENCE_RANGES:
					if not (value is float or value is int) or value < 0 or value > Data.PREFERENCE_RANGES[key]:
						return "Enter a number from 0 to %s." % Data.PREFERENCE_RANGES[key]
					value = float(value)
				elif key == "language":
					if not value is String or not player.language_available(value): return "Use an available language key. An empty string selects the original language."
				elif not value is bool: return "Enter true or false."
				player.prefs[key] = value
				if key == "language": player.apply_language()
			player.source_preferences.sync_context()
			player.apply_volume()
			var result: Error = player.save_profile()
			if result != OK: return "Changed in the game. Cannot save the preference: " + error_string(result)
		"Persistent", "Progress":
			if scope == "Progress" and (not reset or not Data.PROGRESS.has(key)): return "Select a progress category to clear."
			if scope == "Progress" and key == "Read dialogue":
				var result: Error = player.storage.write("profile", {"seen": {}, "seen_version": player.SEEN_VERSION, "page_names": player.page_names})
				if result != OK: return "Cannot reset read dialogue: " + error_string(result)
				runner.seen.clear()
				if runner.waiting.has("seen_before"): runner.waiting.seen_before = false
			else:
				var candidate: Dictionary = runner.persistent.duplicate()
				if scope == "Progress": candidate.erase(Data.PROGRESS[key])
				elif key in Data.PROGRESS.values() and not key.is_empty(): return "Use Progress to reset this value."
				elif reset:
					var keys := Data.profile_keys(candidate, key)
					for name in keys: candidate.erase(name)
					var context: Dictionary = runner.program.defaults.duplicate()
					context.persistent = candidate
					var unavailable := Data.defaults(runner.program, context, runner.initialization_guards, keys)
					if not unavailable.is_empty(): return unavailable.values()[0]
				elif key.is_empty() or not candidate.has(key): return "This persistent variable is unavailable."
				else: candidate[key] = value
				var problem: String = player.write_persistent(candidate)
				if not problem.is_empty(): return problem
				runner.persistent.assign(candidate)
				runner.variables.persistent = runner.persistent
				player.apply_volume()
	if scope in ["Story", "Persistent", "Progress"]: runner.publish_state_changes()
	refresh_game.call_deferred(scope)
	return ""

func refresh_game(scope: String) -> void:
	player.invalidate_ui()
	if scope == "Progress":
		player.build_quick_menu()
		if not player.busy: player.system_screens.prepare(runner.waiting)
	player.refresh_screens()

func before_instruction(op: Dictionary) -> void:
	if not EngineDebugger.is_active(): return
	if pump_instructions == 0: pump_started = Time.get_ticks_usec()
	pump_instructions += 1
	EngineDebugger.line_poll()
	current = op
	if EngineDebugger.is_skipping_breakpoints() or not pause_next and not breakpoints.has(runner.ip) and not mcp_breakpoints.has(runner.ip): return
	pause_next = false
	paused = true
	report("Paused")
	var media := []
	for node in player.find_children("*", "", true, false):
		if node is AudioStreamPlayer or node is AudioStreamPlayer2D or node is AudioStreamPlayer3D:
			media.append([weakref(node), "stream_paused", node.stream_paused]); node.stream_paused = true
		elif node is VideoStreamPlayer:
			media.append([weakref(node), "paused", node.paused]); node.paused = true
	var paused_at := Time.get_ticks_usec()
	EngineDebugger.debug()
	pump_started += Time.get_ticks_usec() - paused_at
	for entry in media:
		var node = entry[0].get_ref()
		if node != null and node.get(entry[1]) == true: node.set(entry[1], entry[2])
	paused = false
	report("Running")

static func watch(scope: Dictionary, path: String) -> Dictionary:
	var value = scope
	for key in path.split("."):
		if key.is_empty(): return {"type": "Error", "value": "Enter a variable path."}
		if value is Dictionary and value.has(key): value = value[key]
		elif value is Array and key.is_valid_int() and key.to_int() >= 0 and key.to_int() < value.size(): value = value[key.to_int()]
		else: return {"type": "Missing", "value": "Unavailable"}
	var description := str(value).left(512) if not value is Dictionary and not value is Array and not value is Object else "Dictionary (%d entries)" % value.size() if value is Dictionary else "Array (%d items)" % value.size() if value is Array else "Native object"
	return {"type": type_string(typeof(value)), "value": description}

func report(status: String) -> void:
	var values := {}
	for path in watches: values[path] = watch(runner.variables, path)
	var instruction: String = current.get("id", "")
	var site := Continuations.source_site(runner.program.get("continuations", {}), instruction)
	var label: String = site.get("label", current_label)
	var from := previous_label if label == current_label and not runner.wait_restored else ""
	EngineDebugger.send_message("rendot:state", [{"player": identifier, "status": status, "file": current.get("file", ""), "line": int(current.get("line", 0)), "instruction": instruction, "operation": current.get("op", ""), "depth": runner.stack.size(), "watches": values, "error": runner.error, "label": label, "from_label": from, "anchor": site.get("anchor", "")}])

func _exit_tree() -> void:
	for name in monitor_names: Performance.remove_custom_monitor(name)
	instances.erase(identifier)
	if runner != null:
		runner.instruction_observer = Callable()
		runner.stage_observer = Callable()
	if instances.is_empty() and EngineDebugger.has_capture("rendot"): EngineDebugger.unregister_message_capture("rendot")
