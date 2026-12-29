extends RefCounted
## Derived presentation state for explicitly routed source system screens.
## Story, choices, and NVL history remain owned by the runner and its snapshots.
var player
var states: Dictionary = {}
var current_texts: Array[RichTextLabel] = []

func route(role: String) -> String:
	if player.game_config == null: return ""
	if role == "input" and player.vm.waiting.get("op") == "input":
		if player.vm.waiting.get("input_request", {}).get("multiline", false): return ""
		var requested: String = player.vm.waiting.get("input_request", {}).get("screen", "input")
		if requested != "input": return requested if player.compiled.screens.has(requested) else ""
	var menu: Dictionary = player.vm.waiting.get("choice_overlay", player.vm.waiting)
	if menu.has("menu_screen") and role == menu.get("menu_role", "choice"):
		return menu.menu_screen if player.compiled.screens.has(menu.menu_screen) else ""
	var name: String = player.game_config.screen_route(role)
	if role == "nvl" and combined_menu(menu): name = preload("res://addons/rendot/language/menu_contract.gd").page_route(name, player.compiled.screens)
	return name if player.compiled.screens.has(name) else ""

func combined_menu(wait: Dictionary) -> bool:
	return wait.get("op") == "menu" and wait.get("nvl", false) and wait.get("menu_role", "choice" if wait.has("menu_request") else "nvl") == "nvl"

func choice_route() -> String:
	return route("nvl" if combined_menu(player.vm.waiting) else "choice")

func prepare(wait: Dictionary, authored_wait := false) -> void:
	states.clear()
	if player.main_menu or not player.menu_screen_return.is_empty(): return
	if ["say", "bubble", "nvl", "choice", "quick_menu", "input"].all(func(role): return route(role).is_empty()): return
	if wait.get("op") == "input" and not route("input").is_empty():
		var arguments: Dictionary = wait.get("input_request", {}).get("screen_arguments", {}).duplicate()
		arguments.prompt = wait.text
		mount("input", arguments)
		player.input_panel.hide()
		player.dialogue.hide()
	var options := []
	var menu: Dictionary = wait.get("choice_overlay", wait)
	for index in menu.get("choices", []).size() if menu.get("op") == "menu" else 0:
		var choice: Dictionary = menu.choices[index]
		options.append({"caption": player.choice_source(menu, choice), "action": {"constructor": "RenDotChoose", "args": [index], "kwargs": {}} if not menu.has("menu_request") or choice.get("selectable", true) else null, "chosen": player.vm.menu_choice_chosen(index), "args": choice.get("args", []).duplicate(true), "kwargs": choice.get("kwargs", {}).duplicate(true)})
	var window: Dictionary = player.vm.window_snapshot()
	var windows := {} if authored_wait else window_states(window, wait, options if combined_menu(wait) else [])
	for name in windows:
		var derived: Dictionary = windows[name]
		var state: Dictionary = player.vm.interaction_state.get_or_add("system_screens", {}).get_or_add(name, {"locals": {}})
		state.locals.merge(derived.locals, true)
		for key in derived:
			if key != "locals": state[key] = derived[key]
		states[name] = state
	if window.mode == "nvl" and not route("nvl").is_empty():
		player.nvl_text.hide()
		player.nvl_background.hide()
		player.dialogue.hide()
		if wait.get("nvl", false) and (combined_menu(wait) or not route("choice").is_empty()): player.choices.hide()
	elif window.mode == "adv" and not windows.is_empty(): player.dialogue.hide()
	if menu.get("op") == "menu" and (not authored_wait or wait.has("choice_overlay")) and not combined_menu(wait) and not route("choice").is_empty():
		var arguments: Dictionary = menu.get("menu_arguments", {}).duplicate(true)
		arguments.items = options
		mount("choice", arguments)
		player.choices.hide()
	if not route("quick_menu").is_empty() and not player.overlays_suppressed():
		mount("quick_menu", {})
		player.quick.hide()

func window_states(window: Dictionary, wait := {}, options := []) -> Dictionary:
	# Derive transition frames without mounting screens or changing saved locals.
	var result := {}
	if window.get("mode") == "nvl" and not route("nvl").is_empty():
		var entries := []
		var styles := {}
		for index in window.nvl.size():
			var entry: Dictionary = window.nvl[index]
			var data := dialogue(entry, "nvl", "_" + str(index))
			data.current = index == window.nvl.size() - 1 and wait.get("op") == "say"
			styles.merge(data.styles)
			data.erase("styles")
			entries.append(data)
		var current := str(entries.back().what_id) if not entries.is_empty() and wait.get("op") == "say" else ""
		var locals: Dictionary = wait.get("menu_arguments", {}).duplicate(true) if combined_menu(wait) else {}
		locals.merge({"dialogue": entries, "items": options}, true)
		result[route("nvl")] = {"locals": locals, "widget_properties": styles, "current_text_id": current, "system": true, "captured_dialogue": true}
	elif window.get("mode") == "adv":
		var entry: Dictionary = wait if wait.get("op") == "say" else window.caption
		var mode := "bubble" if entry.has("bubble") else "say"
		var screen := route(mode)
		if screen.is_empty(): return result
		var data := dialogue(entry, mode)
		result[screen] = {"locals": {"who": data.who, "what": data.what}, "widget_properties": data.styles, "current_text_id": "what" if wait.get("op") == "say" else "", "system": true, "captured_dialogue": true}
	return result

func dialogue(entry: Dictionary, mode: String, suffix := "") -> Dictionary:
	var character: Dictionary = player.dialogue_character(entry)
	var props: Dictionary = character.get("properties", {})
	if mode == "bubble":
		props = props.merged(preload("res://addons/rendot/runtime/speech_bubble.gd").properties(entry.bubble, player.design_size), true)
	var record: Dictionary = player.history_record(entry)
	var who = null if record.who.is_empty() else record.who
	var what: String = record.what
	var styles := {}
	var parts: Array = player.vm.variables.config.get("character_id_prefixes", ["window", "who", "what"])
	if player.game_config != null and "namebox" not in parts: parts = parts + ["namebox"]
	for part in parts:
		var base: String = mode + "_" + ("label" if part == "who" else ("thought" if who == null else "dialogue") if part == "what" else "window")
		var values := {"style": base}
		if part not in ["window", "who", "what"]: values.style = part
		if mode == "bubble": values.style = "bubble_" + part
		for key in props:
			if key.begins_with(part + "_"): values[key.substr(part.length() + 1)] = props[key]
		if part == "who" and (mode != "bubble" or not values.has("color") and props.has("color")): values["color"] = character.get("color", "#ffffff")
		styles[part + suffix] = values
	return {"who": who, "what": what, "who_id": "who" + suffix, "what_id": "what" + suffix, "window_id": "window" + suffix, "styles": styles}

static func captured_text(value, locals: Dictionary) -> bool:
	if value is not String: return false
	if is_same(locals.get("what"), value) or is_same(locals.get("who"), value): return true
	var rows = locals.get("dialogue")
	if rows is Array:
		for row in rows:
			if row is Dictionary and (is_same(row.get("what"), value) or is_same(row.get("who"), value)): return true
	return false

func mount(role: String, locals: Dictionary, properties := {}, current := "") -> void:
	var name := route(role)
	var state: Dictionary = player.vm.interaction_state.get_or_add("system_screens", {}).get_or_add(name, {"locals": {}})
	state.locals.merge(locals, true)
	state.merge({"widget_properties": properties, "current_text_id": current, "system": true}, true)
	states[name] = state

func register_reading_text(label: RichTextLabel) -> void:
	label.visible_characters_behavior = TextServer.VC_CHARS_AFTER_SHAPING
	if label not in current_texts: current_texts.append(label)

func reading_changed() -> void:
	for label in current_texts:
		if not is_instance_valid(label): continue
		label.visible_characters = -1 if label.get_meta("rendot_instant", false) and not label.get_meta("rendot_reading_bound", false) else int(player.reading.visible)
