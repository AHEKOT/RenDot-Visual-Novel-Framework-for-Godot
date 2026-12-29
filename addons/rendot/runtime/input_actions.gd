@tool
extends RefCounted
## Defaults are installed only for missing actions. Project InputMap edits win.
const KEYS := {"vn_advance": [KEY_ENTER], "vn_advance_text": [KEY_SPACE], "vn_menu": [KEY_ESCAPE], "vn_rollback": [KEY_PAGEUP], "vn_rollforward": [KEY_PAGEDOWN], "vn_hide": [KEY_H], "vn_skip": [KEY_TAB], "vn_fast_skip": [KEY_PERIOD], "vn_hold_skip": [KEY_CTRL], "vn_quicksave": [KEY_F5], "vn_quickload": [KEY_F9], "vn_fullscreen": [KEY_F11], "vn_screenshot": [KEY_S], "vn_self_voice": [KEY_V]}
const MOUSE := {"vn_advance": MOUSE_BUTTON_LEFT, "vn_menu": MOUSE_BUTTON_RIGHT, "vn_hide": MOUSE_BUTTON_MIDDLE, "vn_rollback": MOUSE_BUTTON_WHEEL_UP, "vn_rollforward": MOUSE_BUTTON_WHEEL_DOWN}
const JOYPAD := {"vn_advance": [JOY_BUTTON_A], "vn_menu": [JOY_BUTTON_B, JOY_BUTTON_START], "vn_hide": [JOY_BUTTON_Y], "vn_rollback": [JOY_BUTTON_LEFT_SHOULDER], "vn_rollforward": [JOY_BUTTON_RIGHT_SHOULDER]}

static func install(persist := false) -> void:
	for action in KEYS:
		if ProjectSettings.has_setting("input/" + action): continue
		if InputMap.has_action(action) and not persist: continue
		var events := default_events(action)
		if not InputMap.has_action(action): InputMap.add_action(action)
		for event in events:
			if not InputMap.action_has_event(action, event): InputMap.action_add_event(action, event)
		if persist: ProjectSettings.set_setting("input/" + action, {"deadzone": 0.5, "events": events})
	if persist: ProjectSettings.save()

static func default_events(action: String) -> Array[InputEvent]:
	var events: Array[InputEvent] = []
	for key in KEYS[action]:
		var event := InputEventKey.new()
		event.keycode = key
		if action == "vn_fast_skip": event.shift_pressed = true
		events.append(event)
	if MOUSE.has(action):
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE[action]
		events.append(event)
	for button in JOYPAD.get(action, []):
		var event := InputEventJoypadButton.new()
		event.button_index = button
		events.append(event)
	return events
