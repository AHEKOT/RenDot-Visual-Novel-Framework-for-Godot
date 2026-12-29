@tool
extends Control
## Base for authored PackedScenes. Controllers update existing nodes through refresh().
const PlaybackSettings = preload("res://addons/rendot/runtime/playback_settings.gd")
const TextBreaks = preload("res://addons/rendot/presentation/native_ui/text_breaks.gd")
const ScreenKey = preload("res://addons/rendot/presentation/native_ui/screen_key.gd")
const HISTORY_INPUT := "_history_list"
const Operations = preload("res://addons/rendot/language/value_operations.gd")
@export var screen_name := ""
## Resolution of save screenshots. Individual thumbnail controls own their display sizes.
@export var save_thumbnail_size := preload("res://addons/rendot/presentation/native_ui/file_slots_panel.gd").DEFAULT_THUMBNAIL_SIZE
@export var dialogue_effects := preload("res://addons/rendot/presentation/native_ui/dialogue_effects.gd").new()
@export var continuous_bindings := false
@export var pointer_bindings := false
@export var imported_style_bindings := true
var _refresh_pending := false

func invalidate(changed_roots: Array = []) -> void:
	if _refresh_pending or not is_inside_tree(): return
	if changed_roots == ["@pointer"] and not pointer_bindings and not find_children("*", "Control", true, false).any(func(node): return node.has_method("refresh_shared") and node.get("pointer_bindings") == true): return
	if not changed_roots.is_empty() and "@pointer" not in changed_roots and not binding_inputs.is_empty() and not binding_inputs.any(func(path): return not path.is_empty() and path[0] in changed_roots) and not find_children("*", "Node", true, false).any(func(node): return node.has_method("refresh_binding") or node.has_method("refresh_shared") and node.binding_inputs.any(func(path): return not path.is_empty() and path[0] in changed_roots)): return
	_refresh_pending = true
	call_deferred("flush_bindings")

func flush_bindings() -> void:
	_refresh_pending = false
	if not retiring and is_visible_in_tree(): refresh_context()

@export var editor_preview_inputs: Dictionary = {}
@export var binding_inputs: Array = []
@export var item_variable := "item"
@export var parameter_names: PackedStringArray = []
@export var parameter_defaults: Dictionary = {}
@export var required_parameters: PackedStringArray = []
@export var screen_tag := ""
@export var is_modal := false
@export var content_scene: PackedScene
var content_context: Dictionary = {}
var content_host
var player
var local_state: Dictionary = {}
var local_scope := ""
var scope: Dictionary = {}
var preview := false
var editor_preview := false
var hide_actions: Array = []
var state: Dictionary = {}
var _actions: Dictionary = {}
var _keys: Array = []
var _alternates: Array = []
var _mouse_areas: Array = []
const EngineLayout = preload("res://addons/rendot/presentation/native_ui/layout_engine.gd")
@export var native_layout_enabled := false
@export_enum("Fixed", "Overlay", "Horizontal", "Vertical", "Grid") var arrangement := 0
@export var fit_content := Vector2i.ZERO
@export var columns := 1
@export var rows := 0
@export var transpose := false
@export var box_reverse := false
@export var order_reverse := false:
	set(value):
		if order_reverse == value: return
		order_reverse = value
		if is_inside_tree(): preload("res://addons/rendot/presentation/native_ui/child_order.gd").apply(self)
@export var draw_panel := false
@export var fill_available := false
@export var layout_transparent := false
@export var spacing := Vector2(-1, -1)
@export var widget_style_library: Resource
var _style_updates: Dictionary = {}
var retiring := false
var _audio_effects := {}
var _active_audio_effects := {}

func controls() -> Array: return EngineLayout.controls(self)
func fills_axis(axis: int) -> bool: return native_layout_enabled and EngineLayout.fills_axis(self, axis)
func separation() -> Vector2: return EngineLayout.separation(self)
func insets() -> Vector4: return EngineLayout.insets(self)
func _get_minimum_size() -> Vector2: return EngineLayout._get_minimum_size(self) if native_layout_enabled else Vector2.ZERO
func _notification(what: int) -> void:
	if what == NOTIFICATION_READY: preload("res://addons/rendot/presentation/native_ui/child_order.gd").apply(self, bool(get_meta("rendot_reversed_children", false)) if layout_transparent else false)
	if native_layout_enabled: EngineLayout.notify_layout(self, what)

func setup(owner_player, registered_name: String, view_state: Dictionary) -> void:
	player = owner_player
	screen_name = registered_name
	state = view_state
	local_state = view_state.get_or_add("locals", {})
	preview = view_state.get("preview", false)
	set_meta("rendot_screen", screen_name)
	mouse_filter = Control.MOUSE_FILTER_STOP if is_modal else Control.MOUSE_FILTER_IGNORE
	if player != null and anchor_left == anchor_right and anchor_top == anchor_bottom: size = player.design_size
	if player != null and player.has_signal("ui_invalidated") and not player.ui_invalidated.is_connected(invalidate): player.ui_invalidated.connect(invalidate)
	refresh_context()

func refresh_context() -> void:
	if player == null or not player.vm.error.is_empty(): return
	var context: Dictionary = player.vm.variables.duplicate()
	context.merge(player.screen_context(), true)
	context.merge(parameter_defaults, false)
	context.merge(local_state, true)
	refresh(context)

func refresh(context: Dictionary) -> void:
	# Screen evaluation owns its locals; assignments must not mutate story state.
	# Copy name bindings, retaining game dictionaries used by SetDict/SetField.
	# Generated assignments can only target local names, never those dictionaries.
	var bindings := context.duplicate()
	if player != null and not editor_preview: player.file_actions.with_slot_cache(refresh_shared.bind(bindings))
	else: refresh_shared(bindings)

func refresh_shared(context: Dictionary) -> void:
	_active_audio_effects.clear()
	_keys.clear()
	_alternates.clear()
	_mouse_areas.clear()
	hide_actions.clear()
	if editor_preview and not get_meta("rendot_checked_inputs", false) and not validate_preview_inputs(context): return
	if binding_inputs.any(func(path): return not path.is_empty() and path[0] == HISTORY_INPUT):
		read_context(context, HISTORY_INPUT)
	_update_bindings(context)
	refresh_control_bindings(self, context)
	if not preview and player != null and player.has_method("localize_native_captions"): player.localize_native_captions(self)
	for key in _audio_effects.keys():
		if not _active_audio_effects.has(key): _audio_effects.erase(key)
	if player != null and not player.vm.error.is_empty(): return
	if native_layout_enabled:
		if is_class("Container"): call("queue_sort")
		else: EngineLayout.notify_layout(self, Container.NOTIFICATION_SORT_CHILDREN)
	scope = context.duplicate()
	if player != null: player.bind_movies(self, state.get_or_add("media_clocks", {}), "")
	if player != null and player.has_method("refresh_dynamic_displayables"): player.refresh_dynamic_displayables(self)
	collect_component_hide_actions(self)
	if imported_style_bindings: _sync_widget_styles()
	if player != null and player.has_method("localize_tree"): player.localize_tree(self)
	_sync_reading_controls()

func refresh_control_bindings(parent: Node, context: Dictionary) -> void:
	for child in parent.get_children():
		if child.has_method("refresh_shared"): continue
		if child.has_method("refresh_binding"): child.refresh_binding(context, self)
		if player != null and not player.vm.error.is_empty(): return
		refresh_control_bindings(child, context)

func collect_component_hide_actions(parent: Node) -> void:
	for child in parent.get_children():
		if child.has_method("refresh_shared") and child.has_method("bind_lifecycle"): hide_actions.append_array(child.hide_actions)
		else: collect_component_hide_actions(child)

func default_local(context: Dictionary, key: String, initial: Callable) -> void:
	if not local_scope.is_empty(): state.get_or_add("component_locals", {})[local_scope] = local_state
	if not local_state.has(key): local_state[key] = initial.call()
	context[key] = local_state[key]

func write_drag_value(key: String, value) -> bool:
	if player == null or preview or editor_preview: return false
	if not preload("res://addons/rendot/language/native_api.gd").state_value_valid(value):
		binding_failure("A drag callback can store only serializable values.")
		return false
	player.screen_action({"constructor": "SetVariable", "args": [key, value], "kwargs": {}}, screen_name)
	return player.vm.error.is_empty()

func bind_mouse_area(control: Control, entered, exited) -> void:
	_mouse_areas.append({"owner": control, "entered": entered, "exited": exited})

func bind_tooltip(control: Control, value) -> void:
	var previous = control.get_meta("rendot_tooltip", control.tooltip_text)
	control.tooltip_text = value if value is String else ""
	if value == null or value is String:
		if control.has_meta("rendot_tooltip"): control.remove_meta("rendot_tooltip")
	else: control.set_meta("rendot_tooltip", value)
	if player != null and not preview and not editor_preview and (typeof(previous) != typeof(value) or previous != value):
		player.screen_services.tooltip_changed(control)

func bind_default_focus(control: Control, priority) -> void:
	if player != null and not preview and not editor_preview: player.screen_focus.bind_control(self, control, priority)

func bind_key(owner_control: Control, names, descriptor, capture = true, activate_sound = null, mode := "key") -> void:
	if names == null: return
	if not ScreenKey.valid(names) or not capture is bool:
		binding_failure("Screen keys need a string or list of strings and a Boolean capture flag.")
		return
	if names is String and names == "rendot_dismiss": mode = "dismiss"
	_keys.append({"owner": owner_control, "names": names if names is Array else [names], "action": descriptor,
			"screen": self, "sequence": _keys.size(), "mode": mode, "capture": capture, "sound": activate_sound})

func screen_audio_effect(identifier: String, service_name: String, arguments: Array, keywords: Dictionary) -> void:
	if preview or Engine.is_editor_hint() or player == null or not player.vm.error.is_empty(): return
	if service_name not in ["audio.play_effect", "sound.play", "sound.stop", "music.play", "music.stop"]:
		binding_failure("Unsupported native screen audio effect: " + service_name); return
	_active_audio_effects[identifier] = true
	var signature := JSON.stringify([service_name, arguments, keywords, player.vm.waiting.get("id", ""), player.vm.restore_revision, player.epoch])
	if _audio_effects.get(identifier) == signature: return
	_audio_effects[identifier] = signature
	service(service_name, arguments, keywords)
	if player.vm.error.is_empty(): player.sync_audio()

func bind_button_events(control: BaseButton, events: Dictionary) -> void:
	control.set_meta("rendot_button_events", events)
	var enter := _button_event.bind(control, "hovered")
	var leave := _button_event.bind(control, "unhovered")
	if not control.mouse_entered.is_connected(enter): control.mouse_entered.connect(enter)
	if not control.focus_entered.is_connected(enter): control.focus_entered.connect(enter)
	if not control.mouse_exited.is_connected(leave): control.mouse_exited.connect(leave)
	if not control.focus_exited.is_connected(leave): control.focus_exited.connect(leave)

func _button_event(control: BaseButton, event: String) -> void:
	if not control.has_meta("rendot_button_events"): return
	if event == "unhovered" and (control.disabled or not control.is_visible_in_tree()):
		control.set_meta("rendot_button_active", false)
		return
	if player == null or preview or editor_preview or Engine.is_editor_hint() or control.disabled or not control.is_visible_in_tree(): return
	if not _actions.has(control.get_instance_id()) or player.vm.inherited_context_screen(screen_name): return
	# Mouse clicks also give the button keyboard focus. Enter and leave once
	# for the combined focus state, even if the bindings refresh in between.
	if event != "activate":
		var entering := event == "hovered"
		if not entering and (control.has_focus() or control.is_hovered()): return
		if control.get_meta("rendot_button_active", false) == entering: return
		control.set_meta("rendot_button_active", entering)
	var events: Dictionary = control.get_meta("rendot_button_events")
	var sound = events.get("activate_sound" if event == "activate" else "hover_sound")
	if event != "unhovered" and sound != null:
		service("audio.play_effect", [sound], {})
		if not player.vm.error.is_empty(): return
		player.sync_audio()
	if events.get(event) != null: player.screen_action(events[event], screen_name, control)

func bind_alternate(control: BaseButton, descriptor, shortcut = null) -> void:
	if shortcut != null: bind_key(control, shortcut, descriptor, true, null, "alternate")
	_alternates.append({"owner": control, "action": descriptor, "screen": self, "sequence": _alternates.size()})

func bind_lifecycle(identifier: String, event: String, descriptor) -> void:
	if event == "hide": hide_actions.append(descriptor); return
	if event != "show" or player == null or preview: return
	var seen: Dictionary = state.get_or_add("native_show_events", {})
	var event_key := str(get_path()) + ":" + identifier
	if not seen.has(event_key):
		seen[event_key] = true
		player.call_deferred("screen_action", descriptor, screen_name)

func bind_item(value, context: Dictionary) -> bool:
	context[item_variable] = value
	return true

func scope_key(component: Node) -> String:
	var clock_owner: Node = self
	var ancestor := get_parent()
	while ancestor != null:
		if ancestor.has_method("refresh_shared") and is_same(ancestor.state, state): clock_owner = ancestor
		ancestor = ancestor.get_parent()
	return str(component.get_meta("rendot_state_id", clock_owner.get_path_to(component)))

func clock_state(section: String, component: Node, initial: Dictionary) -> Dictionary:
	var clocks: Dictionary = state.get_or_add(section, {})
	return clocks.get_or_add(scope_key(component), initial)

func update_component(component: Control, arguments: Dictionary, context: Dictionary) -> void:
	component.player = player
	component.screen_name = screen_name
	component.preview = preview
	component.editor_preview = editor_preview
	component.state = state
	component.local_scope = scope_key(component)
	component.local_state = state.get("component_locals", {}).get(component.local_scope, {})
	component.set_process(false)
	component.content_context = context.duplicate()
	component.content_host = self
	var nested := context.duplicate()
	nested.merge(component.parameter_defaults, true)
	nested.merge(arguments, true)
	component.refresh_shared(nested)

func update_content_slot(slot: Control) -> void:
	slot.update_content(content_scene, content_context, content_host)

var collection_limits := {}

func collection_value(context: Dictionary, kind: String, clauses: Array, project: Callable, option: Callable):
	var failed := func(): return player != null and not player.vm.error.is_empty()
	var result := preload("res://addons/rendot/language/collection_query.gd").evaluate(context, kind, clauses, project, option, failed, collection_limits)
	return binding_failure(result.error) if result.has("error") else result.get("value")

func binding_failure(message: String):
	if player != null:
		if player.vm.error.is_empty(): player.vm.abort("Native UI binding: " + message)
	else: push_error("Native UI binding: " + message)
	return null

func binary_value(operator: String, left, right):
	if player != null and not player.vm.error.is_empty(): return null
	var result = preload("res://addons/rendot/language/value_operations.gd").binary(operator, left, right)
	return binding_failure(result.error) if result.has("error") else result.value

func compare_value(operator: String, left, right):
	if player != null and not player.vm.error.is_empty(): return null
	var result := Operations.comparison(operator, left, right)
	return binding_failure(result.error) if result.has("error") else result.value

func unary_value(operator: String, value):
	if player != null and not player.vm.error.is_empty(): return null
	var result = preload("res://addons/rendot/language/value_operations.gd").unary(operator, value)
	return binding_failure(result.error) if result.has("error") else result.value

func checked_size_group(value):
	if value == null or value is String: return value
	return binding_failure("Size group names must be strings or None.")

func member_value(value, member: String):
	if preload("res://addons/rendot/runtime/ui_adjustments.gd").handle(value): return service("ui.adjustment_get", [value, member], {})
	return value[member] if value is Dictionary and value.has(member) else binding_failure("Missing attribute: " + member)

func item_value(value, key):
	if player != null and not player.vm.error.is_empty(): return null
	var result := Operations.subscript(value, key)
	return binding_failure(result.error) if result.has("error") else result.value

func read_context(context: Dictionary, key: String):
	if key == HISTORY_INPUT and not context.has(key) and player != null and player.has_method("screen_history"):
		context[key] = player.screen_history()
	return context[key] if context.has(key) else binding_failure("Missing screen input: " + key)

func value_method(receiver, method: String, args: Array, kwargs: Dictionary = {}):
	if method == "change":
		if not preload("res://addons/rendot/runtime/ui_adjustments.gd").handle(receiver): return binding_failure("change requires a native adjustment.")
		if editor_preview: return binding_failure("Adjustment changes require a preview sample instead of a gameplay call.")
		return service("ui.adjustment_change", [receiver] + args, kwargs)
	const Gallery = preload("res://addons/rendot/runtime/gallery.gd")
	if method in Gallery.QUERIES:
		if editor_preview: return {"get_sensitive": false, "get_fraction": "0/0"}.get(method)
		if not receiver is Dictionary or receiver.get("constructor") != "Gallery": return binding_failure("Gallery query requires a native gallery instance.")
		if player == null: return null
		return Gallery.invoke(method, receiver, args, kwargs, player.vm, true)
	if method in ["Toggle", "Enable", "Disable"]:
		if args.is_empty() and kwargs.is_empty() and receiver is Dictionary and receiver.get("constructor") in ["FilePageNameInputValue", "StateInputValue"]:
			return {"constructor": "InputValueEnabled", "args": [receiver, null if method == "Toggle" else method == "Enable"], "kwargs": {}}
		return binding_failure("Input-value methods take no arguments and require a native input descriptor.")
	var result := Operations.value_method(receiver, method, args, kwargs)
	return binding_failure(result.error) if result.has("error") else result.value

func _update_bindings(_context: Dictionary) -> void:
	pass

func _process(_delta: float) -> void:
	if continuous_bindings and not retiring and not Engine.is_editor_hint() and player != null and is_visible_in_tree(): refresh_context()

func begin_hide() -> bool:
	if retiring: return true
	var duration := 0.0
	var active_motion := []
	for component in find_children("*", "Node", true, false):
		if component.get_script() == preload("res://addons/rendot/presentation/native_ui/motion.gd"):
			var seconds: float = component.begin_hide()
			if seconds > 0: active_motion.append(component); duration = maxf(duration, seconds)
	if duration <= 0: return false
	retiring = true
	set_meta("rendot_retiring", true)
	set_process(false)
	for component in [self] + find_children("*", "Node", true, false):
		if component not in active_motion: component.set_process(false)
		if component is Timer: component.stop()
		if component is Control:
			component.mouse_filter = Control.MOUSE_FILTER_IGNORE
			component.focus_mode = Control.FOCUS_NONE
	get_tree().create_timer(duration).timeout.connect(queue_free)
	return true

func bind_action(control: BaseButton, descriptor, enabled := true, selected_override = null) -> void:
	_actions[control.get_instance_id()] = descriptor
	var action_state := preload("res://addons/rendot/presentation/native_ui/action_state.gd")
	var disabled: bool = not enabled or not action_state.sensitive(descriptor, null if editor_preview else player, state, self)
	if control.disabled != disabled: control.disabled = disabled
	# Reassigning BaseButton interaction properties resets an in-progress
	# pointer press. Live binding refresh must preserve that engine state.
	if not control.toggle_mode: control.toggle_mode = true
	var selected: bool = action_state.selected(descriptor, null if editor_preview else player, state) if selected_override == null else bool(selected_override)
	if control.button_pressed != selected: control.set_pressed_no_signal(selected)
	var disabled_box := "rendot_selected_disabled" if control.button_pressed else "rendot_disabled"
	preload("res://addons/rendot/presentation/native_ui/appearance.gd").update_disabled_color(control)
	if control.has_theme_stylebox(disabled_box): control.add_theme_stylebox_override("disabled", control.get_theme_stylebox(disabled_box))
	var callback := _dispatch.bind(control)
	if not control.pressed.is_connected(callback): control.pressed.connect(callback)
	var speech := _speak_control.bind(control)
	if not control.focus_entered.is_connected(speech): control.focus_entered.connect(speech)
	if not control.mouse_entered.is_connected(speech): control.mouse_entered.connect(speech)

func _speak_control(control: Control) -> void:
	if player != null and not preview: player.speak_control(control)

func unbind_action(control: BaseButton) -> void:
	_actions.erase(control.get_instance_id())
	var callback := _dispatch.bind(control)
	if control.pressed.is_connected(callback): control.pressed.disconnect(callback)

func _dispatch(control: BaseButton) -> void:
	if player != null and not preview:
		_button_event(control, "activate")
		if player.vm.error.is_empty(): player.screen_action(_actions.get(control.get_instance_id()), screen_name, control)

func text_value(value, context: Dictionary, substitute := true, control: Control = null, translate := true) -> String:
	if player == null: return str(value)
	# Overlay bindings must not replace the active dialogue's reveal/wait plan.
	var plan: Array = player.reading_plan
	var auto_read: bool = player.reading_auto
	var rendered: String = player.format_text(str(value), context, substitute, control, translate)
	player.reading_plan = plan
	player.reading_auto = auto_read
	return rendered

func update_text(control: Control, value, context: Dictionary, substitute := true, item_caption := false) -> void:
	var choice: bool = item_caption and state.get("system", false) and context.get(item_variable) is Dictionary and context[item_variable].has("chosen")
	if not choice and state.get("captured_dialogue", false) and preload("res://addons/rendot/presentation/system_screens.gd").captured_text(value, state.locals):
		substitute = false
	var rendered: String = player.button_caption(str(value), context, control, substitute, not choice) if control is Button and player != null else text_value(value, context, substitute, control, not choice)
	if control is RichTextLabel and control.has_meta("rendot_paragraph"):
		preload("res://addons/rendot/presentation/native_ui/paragraph_style.gd").set_content(control, rendered)
	elif control is Button and TextBreaks.caption(control) == rendered: return
	elif control.text != rendered: control.text = rendered

func update_appearance(control: Control, properties: Dictionary) -> void:
	if not imported_style_bindings: return
	control.set_meta("rendot_bound_appearance", properties)
	if control.has_meta("rendot_widget_style"): return
	preload("res://addons/rendot/presentation/native_ui/appearance.gd").apply(control, properties, self)

func update_style_values(style_name: String, properties: Dictionary) -> void:
	_style_updates[style_name] = properties

func checked_text_minimum(value):
	if value != null and (not value is int or value < 0):
		return binding_failure("Text minimum width requires non-negative integer pixels.")
	return value

func update_boxes(control: Control, properties: Dictionary) -> void:
	if not imported_style_bindings: return
	preload("res://addons/rendot/presentation/native_ui/box_style.gd").apply(control, properties, self)

func bind_widget_inline(control: Control, properties: Dictionary) -> void:
	control.set_meta("rendot_inline_properties", properties)

func _sync_widget_styles() -> void:
	if widget_style_library == null or player == null: return
	for control in find_children("*", "Control", true, false):
		if not control.has_meta("rendot_system_widget"): continue
		var owner_screen := control.get_parent()
		while owner_screen != null and not owner_screen.has_method("refresh_shared"): owner_screen = owner_screen.get_parent()
		if owner_screen != self: continue
		var identifier := str(control.get_meta("rendot_id", ""))
		var supplied: Dictionary = state.get("widget_properties", {}).get(identifier, {})
		if supplied.is_empty() and editor_preview and control.has_meta("rendot_preview_style"):
			supplied = {"style": control.get_meta("rendot_preview_style")}
		if supplied.is_empty(): continue
		var inline: Dictionary = control.get_meta("rendot_inline_properties", {})
		var style_name := str(inline.get("style", supplied.get("style", "")))
		if not widget_style_library.styles.has(style_name): binding_failure("Unregistered system widget style: " + style_name); return
		var widget_style = preload("res://addons/rendot/presentation/native_ui/widget_style.gd")
		var values: Dictionary = {} if style_name == control.get_meta("rendot_scene_style", "") else widget_style.normalized(widget_style_library.styles[style_name])
		values.merge(widget_style.normalized(_style_updates.get(style_name, {})), true)
		for layer in [supplied, inline]:
			var own: Dictionary = widget_style.normalized(layer)
			values.merge(own, true)
			preload("res://addons/rendot/presentation/native_ui/color_states.gd").apply(values, own)
		var local: PackedStringArray = control.get_meta("rendot_local_style_keys", PackedStringArray())
		for key in local: values.erase(key)
		# Unlike a theme override, paragraph layout is a live binding. Keep it
		# when a character supplies a style for the same text widget.
		if control is RichTextLabel or control is Button:
			var bound := widget_style.normalized(control.get_meta("rendot_bound_appearance", {}))
			for key in bound:
				if key not in ["layout", "textalign", "text_align"] and key not in widget_style.Appearance.Paragraph.KEYS: continue
				if key in local or style_name == control.get_meta("rendot_scene_style", "") and not values.has(key):
					values[key] = bound[key]
		widget_style.apply(control, values, self)

func localized_style(style_name: String, property: String, fallback: Callable):
	if player == null or not player.has_method("localized_style_value") or not player.language_styles.get(style_name, {}).has(property): return fallback.call()
	var value = player.localized_style_value(style_name, property)
	return value if value != null else fallback.call()

func style_value(style_name: String, property: String, preview_value: Callable):
	if player == null or editor_preview: return preview_value.call()
	var values: Dictionary = player.vm.initialized_styles.get(style_name, {}).get("properties", {})
	if not values.has(property): return binding_failure("Missing initialized style value: " + style_name + "." + property)
	return values[property]

func style_bag_member(value, keys: Array, inherited: Callable):
	if not value is Dictionary: return binding_failure("GUI properties must be a dictionary.")
	for key in keys:
		if value.has(key): return value[key]
	return inherited.call()

func style_block(style_name: String, identifier: String) -> Dictionary:
	if player == null or editor_preview: return {}
	return player.vm.initialized_styles.get(style_name, {}).get("properties", {}).get(identifier, {})

func style_branch(value, index: int):
	if value is Array: return value[index]
	if value is Dictionary and value.get("constructor") in ["ConditionSwitch", "ShowingSwitch"]: return value.args[index * 2 + 1]
	# Editor previews evaluate their selected branch directly.
	if player == null or editor_preview: return value
	return binding_failure("Invalid initialized conditional artwork.")

func set_widget_id(control: Control, identifier) -> void:
	control.set_meta("rendot_id", str(identifier))

func _sync_reading_controls() -> void:
	if player == null or preview: return
	var current: String = state.get("current_text_id", "")
	for control in find_children("*", "RichTextLabel", true, false):
		player.configure_text_links(control)
		var active: bool = control.is_visible_in_tree() and not current.is_empty() and str(control.get_meta("rendot_id", "")) == current
		if active:
			player.system_screens.register_reading_text(control)
			control.set_meta("rendot_reading_bound", true)
			var options: Dictionary = control.get_meta("rendot_widget_style", {})
			if control.get_meta("rendot_instant", false): options = options.merged({"slow_cps":false}, true)
			player.reading.apply_style(options)
			player.reading.tick(0)
			control.visible_characters = int(player.reading.visible)
		elif control.get_meta("rendot_reading_bound", false):
			player.system_screens.current_texts.erase(control)
			control.visible_characters = -1
			control.remove_meta("rendot_reading_bound")

func service(service_name: String, args: Array = [], kwargs: Dictionary = {}):
	if player != null and not player.vm.error.is_empty(): return null
	if service_name.begins_with("gallery.") and service_name.get_slice(".", 1) in preload("res://addons/rendot/runtime/gallery.gd").NAVIGATION:
		if local_state.get("gallery") is Dictionary and local_state.gallery.get("constructor") == "Gallery":
			if editor_preview or player == null: return null
			return preload("res://addons/rendot/runtime/gallery.gd").navigation(service_name.get_slice(".", 1), args, kwargs, player.vm)
	if Operations.BUILTIN_ARITIES.has(service_name):
		var result := Operations.builtin(service_name, args, kwargs)
		return binding_failure(result.error) if result.has("error") else result.value
	var inputs = preload("res://addons/rendot/presentation/input_values.gd")
	if service_name in inputs.KINDS:
		var binding: Dictionary = inputs.from_call(service_name, args, kwargs)
		if binding.has("error"): return binding_failure(binding.error)
		if service_name == "LocalVariableInputValue" and not local_scope.is_empty(): binding["local_scope"] = local_scope
		return binding
	match service_name:
		"_", "__", "_p":
			if args.size() != 1 or not kwargs.is_empty(): return binding_failure("Invalid arguments for " + service_name + ".")
			return player.translated(str(args[0])) if player != null else args[0]
	if service_name in preload("res://addons/rendot/language/expressions.gd").CONSTRUCTORS and service_name != "ui.adjustment":
		var arguments_error := preload("res://addons/rendot/language/call_contracts.gd").value_error(service_name, args, kwargs)
		if not arguments_error.is_empty(): return binding_failure(arguments_error)
		var contracts = preload("res://addons/rendot/language/call_contracts.gd")
		if contracts.COMPOSITIONS.has(service_name): return contracts.composition_descriptor(service_name, args, kwargs)
		var action := {"constructor": service_name, "args": args, "kwargs": kwargs}
		if (service_name.ends_with("LocalVariable") or service_name == "LocalVariableValue") and not local_scope.is_empty():
			state.get_or_add("component_locals", {})[local_scope] = local_state
			action["local_scope"] = local_scope
		return action
	if player != null:
		player.vm.expressions.error = ""
		if service_name in ["ui.is_sensitive", "ui.is_selected"] and args.size() == 1 and kwargs.is_empty():
			var actions = preload("res://addons/rendot/presentation/native_ui/action_state.gd")
			return actions.sensitive(args[0], player, state, self) if service_name == "ui.is_sensitive" else actions.selected(args[0], player, state)
		if service_name in ["ui.get_screen_variable", "ui.set_screen_variable"] and not kwargs.has("screen") and args.size() == (1 if service_name == "ui.get_screen_variable" else 2):
			kwargs = kwargs.duplicate()
			kwargs["screen"] = screen_name
		var result: Dictionary = player.vm.call_adapter(service_name, args, kwargs)
		if not player.vm.expressions.error.is_empty(): return binding_failure(player.vm.expressions.error)
		if result.get("handled", false): return result.get("value")
		player.vm.abort("Unknown native UI service: " + service_name)
	return null

func component_bindings(field: String) -> Array:
	var bindings: Array = get(field).duplicate()
	for child in find_children("*", "Control", true, false):
		if child.has_method("bind_key") and child.is_visible_in_tree() and not child.preview and not child.retiring: bindings.append_array(child.get(field))
	return bindings

func ordered_bindings(field: String) -> Array:
	var bindings := component_bindings(field).filter(func(binding): return is_instance_valid(binding.owner))
	bindings.sort_custom(func(left, right): return left.sequence > right.sequence if left.owner == right.owner else left.owner.is_greater_than(right.owner))
	return bindings

func handle_key(event: InputEvent) -> bool:
	if player == null or preview or not is_visible_in_tree(): return false
	if event is InputEventMouseMotion:
		for binding in component_bindings("_mouse_areas"):
			var control: Control = binding.owner
			if not is_instance_valid(control) or not control.is_visible_in_tree(): continue
			var point: Vector2 = control.get_global_transform_with_canvas().affine_inverse() * event.position
			var inside := Rect2(Vector2.ZERO, control.size).has_point(point)
			if inside == control.get_meta("rendot_pointer_inside", false): continue
			control.set_meta("rendot_pointer_inside", inside)
			var action = binding.entered if inside else binding.exited
			if action != null: player.screen_action(action, screen_name, control)
		return false
	if not (event is InputEventKey or event is InputEventMouseButton or event is InputEventJoypadButton or event is InputEventAction): return false
	var keys := ordered_bindings("_keys")
	var bindings: Dictionary = player.vm.variables.get("config", {}).get("keymap", {})
	var dismiss: bool = ScreenKey.matches(event, "dismiss", bindings) if bindings.has("dismiss") else event.is_action_pressed("vn_advance") or event.is_action_pressed("vn_advance_text")
	var dismissal := {}
	for binding in keys:
		if binding.mode != "dismiss" or not binding.owner.is_visible_in_tree(): continue
		if binding.names.any(func(name): return dismiss if name == "rendot_dismiss" else ScreenKey.matches(event, name, bindings)):
			dismissal = binding
			break
	if dismiss or not dismissal.is_empty():
		var focused := get_viewport().gui_get_focus_owner()
		var hovered := get_viewport().gui_get_hovered_control() if event is InputEventMouseButton else focused
		var interactive := false
		while hovered != null:
			if hovered is BaseButton or hovered is LineEdit or hovered is Range or hovered is ScrollContainer or hovered.has_method("resolve_drag_position"): interactive = true; break
			hovered = hovered.get_parent_control()
		if not interactive:
			var completed := false
			for component in find_children("*", "Node", true, false):
				if component.get_script() == preload("res://addons/rendot/presentation/native_ui/typewriter.gd"):
					completed = component.finish_reveal() or completed
			if completed: get_viewport().set_input_as_handled(); return true
			if not dismissal.is_empty():
				get_viewport().set_input_as_handled()
				dismissal.screen.run_key_action(dismissal)
				return true
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
		var hovered := get_viewport().gui_get_hovered_control()
		for binding in ordered_bindings("_alternates"):
			var button: BaseButton = binding.owner
			if not is_instance_valid(button) or not button.is_visible_in_tree() or button.disabled or hovered == null: continue
			if hovered != button and not button.is_ancestor_of(hovered): continue
			if not preload("res://addons/rendot/presentation/native_ui/action_state.gd").sensitive(binding.action, player, binding.screen.state, binding.screen): continue
			get_viewport().set_input_as_handled()
			if not event.pressed:
				binding.screen._button_event(button, "activate")
				player.screen_action(binding.action, binding.screen.screen_name, button)
			return true
	for binding in keys:
		if binding.mode == "dismiss" or not is_instance_valid(binding.owner): continue
		var control: Control = binding.owner
		if not control.is_visible_in_tree() or not binding.names.any(func(name): return ScreenKey.matches(event, name, bindings)): continue
		if control is BaseButton:
			if control.disabled: continue
			if binding.mode == "key":
				# Nested key statements obey button focus. Direct shortcuts do not.
				var focused: bool = control.has_focus() or control.is_hovered()
				if not control.get_meta("rendot_hover_key_events" if focused else "rendot_key_events", focused): continue
			elif binding.mode == "primary":
				if binding.screen._actions.get(control.get_instance_id()) == null: continue
				get_viewport().set_input_as_handled()
				binding.screen._dispatch(control)
				return true
			elif binding.mode == "alternate":
				if binding.action == null or not preload("res://addons/rendot/presentation/native_ui/action_state.gd").sensitive(binding.action, player, binding.screen.state, binding.screen): continue
				get_viewport().set_input_as_handled()
				binding.screen._button_event(control, "activate")
				if player.vm.error.is_empty(): player.screen_action(binding.action, binding.screen.screen_name, control)
				return true
		var before = player.vm.waiting.get("id")
		var viewport := get_viewport()
		binding.screen.run_key_action(binding)
		if binding.capture or player.vm.waiting.get("id") != before or not player.vm.error.is_empty() or not is_visible_in_tree() or is_queued_for_deletion():
			viewport.set_input_as_handled()
			return true
	return false

func run_key_action(binding: Dictionary) -> void:
	if binding.sound != null:
		service("audio.play_effect", [binding.sound], {})
		if not player.vm.error.is_empty(): return
		player.sync_audio()
	player.screen_action(binding.action, screen_name)

func capture_context() -> Dictionary:
	var result := {}
	for node in find_children("*", "Control", true, false):
		if node is ScrollContainer: result[str(node.get_meta("rendot_state_id", get_path_to(node)))] = {"scroll": [node.scroll_horizontal, node.scroll_vertical]}
		elif node is LineEdit: result[str(node.get_meta("rendot_state_id", get_path_to(node)))] = {"text": node.text, "caret": node.caret_column}
	return result

func restore_context(context: Dictionary) -> void:
	for path in context:
		var node := get_node_or_null(path)
		for candidate in find_children("*", "Control", true, false):
			if str(candidate.get_meta("rendot_state_id", "")) == path: node = candidate; break
		if node is ScrollContainer and context[path].has("scroll"):
			if node.get_script() == preload("res://addons/rendot/presentation/native_ui/viewport.gd"): node.initialized = true
			node.scroll_horizontal = int(context[path].scroll[0])
			node.scroll_vertical = int(context[path].scroll[1])
		elif node is LineEdit and context[path].has("text"):
			node.text = context[path].text
			node.caret_column = int(context[path].caret)

func validate_preview_inputs(context: Dictionary) -> bool:
	var missing: Array[String] = []
	for path in binding_inputs:
		var value = context
		for key in path:
			if preload("res://addons/rendot/runtime/ui_adjustments.gd").handle(value):
				var member: Dictionary = player.vm.ui_adjustments.get_member(value, key)
				if member.has("error"):
					missing.append(".".join(path)); break
				value = member.value
				continue
			if not value is Dictionary or not value.has(key):
				missing.append(".".join(path))
				break
			value = value[key]
	if missing.is_empty(): return true
	binding_failure("Preview inputs missing for " + name + ": " + ", ".join(missing))
	return false

func update_caption(control: Control, context: Dictionary, substitute := true) -> void:
	if not control.has_meta("rendot_authored_caption"): control.set_meta("rendot_authored_caption", TextBreaks.caption(control) if control is Button else control.text)
	var caption: String = control.get_meta("rendot_authored_caption")
	update_text(control, player.translated(caption) if player != null else caption, context, substitute)

static func apply_catalog_captions(screen: Control, captions: Dictionary, lookup: Callable) -> void:
	var applied: Dictionary = screen.get_meta(&"rendot_localized_captions", {})
	if captions.is_empty() and applied.is_empty(): return
	for slot: String in applied.keys():
		if captions.get(slot) == applied[slot].source: continue
		var control := screen.get_node_or_null(NodePath(slot.get_slice(":", 0)))
		var property := slot.get_slice(":", 1) if ":" in slot else "text"
		if control != null:
			var current: Variant = TextBreaks.caption(control) if control is Button and property == "text" else control.get(property)
			if current == applied[slot].last: control.set(property, applied[slot].source)
		applied.erase(slot)
	for slot: String in captions:
		var control := screen.get_node_or_null(NodePath(slot.get_slice(":", 0))) as Control
		if control == null or control.get_auto_translate_mode() == Node.AUTO_TRANSLATE_MODE_DISABLED: continue
		var property := slot.get_slice(":", 1) if ":" in slot else "text"
		var source: String = captions[slot]
		var current: Variant = TextBreaks.caption(control) if control is Button and property == "text" else control.get(property)
		if not current is String or current != source and current != applied.get(slot, {}).get("last"): continue
		var value := str(lookup.call(source))
		if value.is_empty(): value = source
		if current != value: control.set(property, value)
		applied[slot] = {"source": source, "last": value}
	screen.set_meta(&"rendot_localized_captions", applied)


func bind_about_credits(description: RichTextLabel, heading: RichTextLabel, team: Container, context: Dictionary) -> void:
	var settings := game_settings()
	if settings == null: return
	update_text(description, settings.about_description, context)
	update_text(heading, settings.about_team_heading, context)
	bind_about_team(team, context)

func bind_about_team(team: Container, context: Dictionary) -> void:
	var settings := game_settings()
	if settings == null: return
	var rows := team.get_children().filter(func(child): return child is RichTextLabel)
	if rows.is_empty(): return
	var template := rows[0] as RichTextLabel
	var count := settings.about_team.size()
	while rows.size() > maxi(count, 1):
		var extra: Control = rows.pop_back()
		team.remove_child(extra)
		extra.queue_free()
	template.visible = count > 0
	for i in count:
		if i == rows.size():
			var row := template.duplicate() as RichTextLabel
			row.unique_name_in_owner = false
			row.name = "Credit%d" % (i + 1)
			team.add_child(row)
			rows.append(row)
		update_text(rows[i], settings.about_team[i], context)

func game_settings() -> PlaybackSettings:
	if player != null and player.game_config != null: return player.game_config.settings
	var path := scene_file_path.get_base_dir()
	while path.begins_with("res://") and path != "res://":
		var settings_path := path.path_join("config.tres")
		if ResourceLoader.exists(settings_path):
			var settings := load(settings_path) as PlaybackSettings
			if settings != null: return settings
		path = path.get_base_dir()
	return null

func _validate_property(property: Dictionary) -> void:
	if property.name == &"dialogue_effects" and screen_name != "say":
		property.usage &= ~(PROPERTY_USAGE_EDITOR | PROPERTY_USAGE_STORAGE)
	if property.name == &"save_thumbnail_size" and screen_name != "save":
		property.usage &= ~PROPERTY_USAGE_EDITOR
