extends RefCounted
## Per-game controller bindings over Godot's platform mappings. No global InputMap mutation.
const KEYS := {"Confirm": KEY_ENTER, "Back / Menu": KEY_ESCAPE, "Rollback": KEY_PAGEUP, "Roll forward": KEY_PAGEDOWN, "Hide interface": KEY_H, "Up": KEY_UP, "Down": KEY_DOWN, "Left": KEY_LEFT, "Right": KEY_RIGHT}
const ACTIONS := {"Confirm": "ui_accept", "Back / Menu": "vn_menu", "Rollback": "vn_rollback", "Roll forward": "vn_rollforward", "Hide interface": "vn_hide", "Up": "ui_up", "Down": "ui_down", "Left": "ui_left", "Right": "ui_right"}
const DEFAULT_BUTTONS := [JOY_BUTTON_A, JOY_BUTTON_B, JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER, JOY_BUTTON_Y, JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT]
var player
var profiles: Dictionary = {}
var device_provider: Callable = connected_devices
var overlay: Control
var panel: VBoxContainer
var status: Label
var buttons: Dictionary = {}
var pending: Dictionary = {}
var selected: Dictionary = {}
var capture := ""
var axis_pressed: Dictionary = {}
var old_focus: Control

func connected_devices() -> Array:
	var devices := []
	for id in Input.get_connected_joypads():
		devices.append({"id": id, "name": Input.get_joy_name(id), "guid": Input.get_joy_guid(id)})
	return devices

func initialize() -> void:
	var stored = player.storage.read("controllers").get("profiles", {})
	profiles = stored if stored is Dictionary else {}
	for key in profiles.keys():
		if not valid_profile(profiles[key]): profiles.erase(key)

func valid_profile(profile) -> bool:
	if not profile is Dictionary or not profile.get("bindings") is Dictionary or not profile.get("deadzone") is float: return false
	if profile.deadzone < 0.1 or profile.deadzone > 0.9: return false
	for key in profile.bindings:
		var spec = profile.bindings[key]
		if key not in KEYS or not spec is Dictionary: return false
		if spec.get("kind") == "button":
			if int(spec.get("index", -1)) not in range(128): return false
		elif spec.get("kind") == "axis":
			if int(spec.get("index", -1)) not in range(64) or spec.get("direction") not in [-1, 1]: return false
		else: return false
	return true

func defaults() -> Dictionary:
	var bindings := {}
	for index in KEYS.size(): bindings[KEYS.keys()[index]] = {"kind": "button", "index": DEFAULT_BUTTONS[index]}
	return {"deadzone": 0.5, "bindings": bindings}

func open() -> void:
	if is_instance_valid(overlay): return
	old_focus = player.get_viewport().gui_get_focus_owner()
	overlay = Control.new()
	overlay.size = player.design_size
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	player.ui.add_child(overlay)
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.85)
	shade.size = overlay.size
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(shade)
	var scale_factor: float = minf(player.design_size.x / 1280.0, player.design_size.y / 720.0)
	var frame := PanelContainer.new()
	frame.position = Vector2((player.design_size.x - 780 * scale_factor) / 2, 20 * scale_factor)
	frame.custom_minimum_size = Vector2(780, 660) * scale_factor
	frame.add_theme_constant_override("panel", 16)
	overlay.add_child(frame)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]: margin.add_theme_constant_override("margin_" + side, int(16 * scale_factor))
	frame.add_child(margin)
	panel = VBoxContainer.new()
	panel.add_theme_constant_override("separation", int(8 * scale_factor))
	margin.add_child(panel)
	var title := Label.new()
	title.text = "Controller setup"
	panel.add_child(title)
	var choices := OptionButton.new()
	panel.add_child(choices)
	var devices: Array = device_provider.call()
	for device in devices:
		choices.add_item(str(device.name))
		choices.set_item_metadata(choices.item_count - 1, device)
	choices.item_selected.connect(func(index): select_device(choices.get_item_metadata(index)))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", int(20 * scale_factor))
	grid.add_theme_constant_override("v_separation", int(4 * scale_factor))
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.y = 320 * scale_factor
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.add_child(scroll)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(grid)
	for key in KEYS:
		var label := Label.new()
		label.text = key
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(label)
		var button := Button.new()
		button.custom_minimum_size = Vector2(320, 44) * scale_factor
		button.pressed.connect(func(): capture = key; status.text = "Press a button or move an axis for: " + key)
		grid.add_child(button)
		buttons[key] = button
	var deadzone_row := HBoxContainer.new()
	panel.add_child(deadzone_row)
	var deadzone_label := Label.new()
	deadzone_label.text = "Axis threshold"
	deadzone_row.add_child(deadzone_label)
	var deadzone := HSlider.new()
	deadzone.min_value = 0.1
	deadzone.max_value = 0.9
	deadzone.step = 0.05
	deadzone.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	deadzone_row.add_child(deadzone)
	deadzone.value_changed.connect(func(value): pending.deadzone = value)
	choices.item_selected.connect(func(_index): deadzone.set_value_no_signal(pending.get("deadzone", 0.5)))
	status = Label.new()
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	panel.add_child(status)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", int(12 * scale_factor))
	panel.add_child(row)
	for key in ["Save", "Cancel", "Reset"]:
		var button := Button.new()
		button.text = key
		button.custom_minimum_size = Vector2(140, 44) * scale_factor
		row.add_child(button)
		button.disabled = devices.is_empty() and key != "Cancel"
		if key == "Save": button.pressed.connect(save)
		elif key == "Cancel": button.pressed.connect(close)
		else: button.pressed.connect(func(): pending = defaults(); update_buttons(); deadzone.set_value_no_signal(0.5))
	for node in panel.find_children("*", "Control", true, false): node.add_theme_font_size_override("font_size", int(20 * scale_factor))
	if devices.is_empty():
		choices.disabled = true
		deadzone.editable = false
		status.text = "No controller connected. Close this screen, connect a controller and try again."
		for button in buttons.values(): button.disabled = true
	else:
		select_device(devices[0])
		deadzone.set_value_no_signal(pending.deadzone)
	row.get_child(1).grab_focus()

func select_device(device: Dictionary) -> void:
	selected = device
	pending = profiles.get(str(device.guid), defaults()).duplicate(true)
	capture = ""
	status.text = "Select a binding to change it. Save applies it to this game's profile."
	update_buttons()

func update_buttons() -> void:
	for key in buttons:
		var spec: Dictionary = pending.bindings.get(key, {})
		buttons[key].text = "Unassigned" if spec.is_empty() else "Button %d" % spec.index if spec.kind == "button" else "Axis %d %s" % [spec.index, "+" if spec.direction > 0 else "-"]

func save() -> void:
	if selected.is_empty() or not valid_profile(pending): return
	if str(selected.guid).is_empty():
		status.text = "This platform did not provide a stable controller identifier. These bindings cannot be saved."
		return
	var updated := profiles.duplicate(true)
	updated[str(selected.guid)] = pending.duplicate(true)
	if player.storage.write("controllers", {"profiles": updated}) != OK:
		status.text = "Could not save controller settings."
		return
	profiles = updated
	close()

func close() -> void:
	capture = ""
	buttons.clear()
	axis_pressed.clear()
	if is_instance_valid(overlay): overlay.get_parent().remove_child(overlay); overlay.queue_free()
	overlay = null
	if is_instance_valid(old_focus) and old_focus.is_visible_in_tree(): old_focus.grab_focus()

func input(event: InputEvent) -> bool:
	if is_instance_valid(overlay):
		if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
			if capture.is_empty(): close()
			else: capture = ""; status.text = "Binding change cancelled."
			return true
		if event is InputEventJoypadButton or event is InputEventJoypadMotion:
			if not capture.is_empty() and event.device == selected.get("id"):
				var spec := event_binding(event, float(pending.get("deadzone", 0.5)))
				if not spec.is_empty():
					for key in pending.bindings.keys():
						if pending.bindings[key] == spec: pending.bindings.erase(key)
					pending.bindings[capture] = spec
					capture = ""
					status.text = "Binding changed. Save to apply or Cancel to discard."
					update_buttons()
			return true
		return false
	if not (event is InputEventJoypadButton or event is InputEventJoypadMotion): return false
	for device in device_provider.call():
		if device.id != event.device or not profiles.has(str(device.guid)): continue
		var profile: Dictionary = profiles[str(device.guid)]
		for key in profile.bindings:
			var spec: Dictionary = profile.bindings[key]
			var pressed := false
			if event is InputEventJoypadButton and spec.kind == "button" and event.button_index == spec.index: pressed = event.pressed
			elif event is InputEventJoypadMotion and spec.kind == "axis" and event.axis == spec.index:
				pressed = event.axis_value * spec.direction >= profile.deadzone
				var token: String = str(device.id) + "/" + str(key)
				if pressed == axis_pressed.get(token, false): continue
				axis_pressed[token] = pressed
			else: continue
			var translated := InputEventAction.new()
			translated.action = ACTIONS[key]
			translated.pressed = pressed
			player.get_viewport().call_deferred("push_input", translated, true)
		return true
	return false

func event_binding(event: InputEvent, threshold: float) -> Dictionary:
	if event is InputEventJoypadButton and event.pressed: return {"kind": "button", "index": int(event.button_index)}
	if event is InputEventJoypadMotion and absf(event.axis_value) >= threshold: return {"kind": "axis", "index": int(event.axis), "direction": 1 if event.axis_value > 0 else -1}
	return {}
