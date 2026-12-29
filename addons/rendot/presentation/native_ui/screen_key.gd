@tool
extends RefCounted
## Match screen-local shortcuts without modifying the project's global InputMap.
const ACTIONS := {
	"dismiss": "vn_advance", "game_menu": "vn_menu", "rollback": "vn_rollback", "rollforward": "vn_rollforward",
	"hide_windows": "vn_hide", "toggle_skip": "vn_skip", "fast_skip": "vn_fast_skip", "skip": "vn_hold_skip",
	"quicksave": "vn_quicksave", "quickload": "vn_quickload",
	"toggle_fullscreen": "vn_fullscreen", "screenshot": "vn_screenshot", "self_voicing": "vn_self_voice",
}
const MODIFIERS := ["keydown", "keyup", "repeat", "any", "anyrepeat", "anymod", "shift", "noshift", "ctrl", "osctrl", "alt", "meta"]
const ALIASES := {
	"RETURN": "ENTER", "BACKQUOTE": "QUOTELEFT", "QUOTE": "APOSTROPHE",
	"LEFTBRACKET": "BRACKETLEFT", "RIGHTBRACKET": "BRACKETRIGHT",
	"PRINTSCREEN": "PRINT", "SCROLLOCK": "SCROLLLOCK", "NUMLOCKCLEAR": "NUMLOCK",
	"KPPLUS": "KPADD", "KPMINUS": "KPSUBTRACT", "ACBACK": "BACK", "EXCLAIM": "EXCLAM",
	"LCTRL": "CTRL", "RCTRL": "CTRL", "LALT": "ALT", "RALT": "ALT",
	"LSHIFT": "SHIFT", "RSHIFT": "SHIFT", "LGUI": "META", "RGUI": "META",
	"LMETA": "META", "RMETA": "META",
}

static func valid(names) -> bool:
	if names == null: return true
	if names is Array: return names.all(func(item): return item is String and not item.is_empty())
	return names is String and not names.is_empty()

static func defaults() -> Dictionary:
	var result := {"toggle_afm": [], "stop_skipping": [], "quit": [], "help": ["K_F1"]}
	for key in ACTIONS: result[key] = [ACTIONS[key]]
	result.dismiss.append("vn_advance_text")
	return result

static func map_error(bindings) -> String:
	if not bindings is Dictionary: return "Key bindings require a dictionary."
	for key in bindings:
		if not key is String or key.is_empty() or not valid(bindings[key]) or bindings[key] == null:
			return "Each binding requires a name and a key string or list of keys."
	return ""

static func matches(event: InputEvent, name: String, bindings := {}, visited := {}) -> bool:
	if event is InputEventAction and event.has_meta("rendot_event_names"):
		return event.pressed and name in event.get_meta("rendot_event_names")
	if bindings.has(name):
		if visited.has(name): return false
		var keys = bindings[name]
		visited[name] = true
		if keys is String: return matches(event, keys, bindings, visited)
		if keys is Array:
			for key in keys:
				if key is String and matches(event, key, bindings, visited): return true
		return false
	if name == "rendot_dismiss": return false
	if name.begins_with("vn_") and InputMap.has_action(name): return event.is_action_pressed(name, false, true)
	if name != "dismiss" and ACTIONS.has(name) and InputMap.has_action(ACTIONS[name]) and event.is_action_pressed(ACTIONS[name], false, true): return true
	match name:
		"game_menu":
			if event is InputEventMouseButton: return event.button_index == MOUSE_BUTTON_RIGHT and event.pressed
			return event is InputEventKey and event.pressed and not event.echo and event.keycode in [KEY_ESCAPE, KEY_MENU, KEY_PAUSE]
		"save_delete": name = "K_DELETE"
		"dismiss", "button_select":
			if event is InputEventMouseButton: return event.button_index == MOUSE_BUTTON_LEFT and not event.pressed
			return event is InputEventKey and event.pressed and not event.echo and (event.keycode in [KEY_ENTER, KEY_KP_ENTER] or name == "dismiss" and event.keycode == KEY_SPACE)
		"button_alternate": name = "mouseup_3"
		"button_ignore", "drag_activate", "viewport_drag_start": name = "mousedown_1"
		"drag_deactivate", "viewport_drag_end": name = "mouseup_1"
		"button_alternate_ignore": name = "mousedown_3"
		"viewport_wheelup", "save_page_prev": name = "mousedown_4"
		"viewport_wheeldown", "save_page_next": name = "mousedown_5"
		"focus_left", "focus_right", "focus_up", "focus_down", "bar_left", "bar_right", "bar_up", "bar_down", "viewport_pageup", "viewport_pagedown": name = "anyrepeat_K_" + name.get_slice("_", 1).to_upper()
		"viewport_leftarrow", "viewport_rightarrow", "viewport_uparrow", "viewport_downarrow": name = "anyrepeat_K_" + name.get_slice("_", 1).trim_suffix("arrow").to_upper()
		"rollback": name = "anyrepeat_K_PAGEUP"
		"rollforward": name = "anyrepeat_K_PAGEDOWN"
		"help": name = "K_F1"
	if not (event is InputEventKey or event is InputEventMouseButton): return false
	var flags := []
	while name.contains("_"):
		var flag := name.get_slice("_", 0)
		if flag not in MODIFIERS: break
		flags.append(flag)
		name = name.substr(flag.length() + 1)
	if not modifiers_match(event, flags): return false
	var down := "keyup" not in flags or "keydown" in flags
	if event is InputEventMouseButton:
		if name.begins_with("mouseup_") and down: down = false
		elif not name.begins_with("mousedown_"): return false
		return event.pressed == down and name.get_slice("_", 1) == str(event.button_index)
	if event.pressed != down or ("repeat" in flags and not event.echo): return false
	if event.echo and not ("repeat" in flags or "any" in flags or "anyrepeat" in flags): return false
	if name.length() == 1 and event.unicode > 0: return String.chr(event.unicode) == name
	var actual := "META" if event.keycode == KEY_META else OS.get_keycode_string(event.keycode).replace(" ", "").to_upper()
	var code := name.trim_prefix("K_").replace("_", "").replace(" ", "").to_upper()
	if code in ["LCTRL", "RCTRL", "LSHIFT", "RSHIFT", "LALT", "RALT", "LGUI", "RGUI", "LMETA", "RMETA"]:
		if event.location != KEY_LOCATION_UNSPECIFIED and (event.location == KEY_LOCATION_LEFT) != code.begins_with("L"): return false
	return not code.is_empty() and actual == ALIASES.get(code, code)

static func modifiers_match(event: InputEventWithModifiers, flags: Array) -> bool:
	var key: int = event.keycode if event is InputEventKey else KEY_NONE
	if "anymod" not in flags:
		var mac := OS.get_name() == "macOS"
		if key != KEY_CTRL and event.ctrl_pressed != ("ctrl" in flags or not mac and "osctrl" in flags): return false
		if key != KEY_ALT and event.alt_pressed != ("alt" in flags or mac and "osctrl" in flags): return false
		if key != KEY_META and event.meta_pressed != ("meta" in flags): return false
	if key != KEY_SHIFT and ("shift" in flags and not event.shift_pressed or "noshift" in flags and event.shift_pressed): return false
	return true
