@tool
extends Node
## Binds an authored Godot Range to native preferences or story/screen state.
@export var value_kind := "StaticValue"
const SegmentedBar = preload("res://addons/rendot/presentation/native_ui/segmented_bar.gd")
const State = preload("res://addons/rendot/runtime/state_actions.gd")
const Scroll = preload("res://addons/rendot/presentation/native_ui/scroll.gd")
var scroll_source: Range
var host
var descriptor
var connected := false
var key_step := 1.0
var offset := 0.0
var max_is_zero := false
var hovered := false
var animation_values: Dictionary = {}
var animation_start := 0.0
var animation_elapsed := 0.0
var animation_active := false
var animation_first_frame := false
var position_channel := ""
var position_interval := 0.1
var position_elapsed := 0.0
var seeking := false
var can_seek := false

func configure(value, owner_screen) -> void:
	host = owner_screen
	descriptor = value
	if value_kind != "AudioPositionValue": position_channel = ""
	var control := get_parent() as Range
	if value_kind in ["XScrollValue", "YScrollValue"]:
		if not value is Dictionary or value.get("constructor") != value_kind:
			host.binding_failure("Scroll bar requires " + value_kind + ".")
			return
		var target := Scroll.resolve(control, host, value)
		if target == null: return
		if target != scroll_source:
			target.share(control)
			scroll_source = target
		key_step = Scroll.step(target)
		if control is ScrollBar: control.custom_step = key_step
		update_track()
		return
	if not connected:
		control.value_changed.connect(changed)
		if control is Slider or control is SegmentedBar:
			control.drag_started.connect(func(): seeking = can_seek and value_kind == "AudioPositionValue")
			control.drag_ended.connect(end_seek)
			control.visibility_changed.connect(func(): if not control.is_visible_in_tree(): seeking = false)
		control.mouse_entered.connect(mouse_state.bind(true))
		control.mouse_exited.connect(mouse_state.bind(false))
		control.focus_entered.connect(update_track)
		control.focus_exited.connect(update_track)
		connected = true
	if host.editor_preview and value_kind in ["Preference", "SetCharacterVolume", "MixerValue", "AudioPositionValue"]:
		control.set_value_no_signal(float(control.get_meta("preview_value", control.max_value * 0.5)))
		update_track()
		return
	if host.player == null: return
	var amount
	var maximum
	var minimum := 0.0
	var integer_field := false
	var step
	var force_step := false
	if value_kind == "number":
		amount = value
		maximum = control.max_value
	else:
		if not value is Dictionary or value.get("constructor") != value_kind:
			host.binding_failure("Native bar value does not match its registered binding: " + value_kind); return
		var args: Array = value.get("args", [])
		var kwargs: Dictionary = value.get("kwargs", {})
		if value_kind in ["StaticValue", "AnimatedValue"]:
			var parsed := preload("res://addons/rendot/runtime/bar_value.gd").parse(value_kind, args, kwargs)
			if parsed.has("error"): host.binding_failure(parsed.error); return
			if value_kind == "AnimatedValue" and not host.editor_preview:
				configure_animation(parsed)
				return
			amount = parsed.value
			maximum = parsed.range
		elif value_kind == "AudioPositionValue":
			var options := preload("res://addons/rendot/runtime/mixer_actions.gd").options(value_kind, args, kwargs)
			if options.has("error"): host.binding_failure(options.error); return
			if position_channel != options.get("channel", "music"): seeking = false
			position_channel = options.get("channel", "music")
			position_interval = options.get("update_interval", 0.1)
			can_seek = options.get("adjustable", false) and (control is Slider or control is SegmentedBar)
			if control is Slider or control is SegmentedBar: control.editable = can_seek
			if not can_seek: seeking = false
			if not seeking: update_position()
			return
		elif value_kind in ["Preference", "MixerValue"]:
			var spec: Dictionary = host.player.source_preferences.bar(value)
			amount = spec.value
			minimum = spec.get("minimum", 0.0)
			maximum = spec.maximum
			step = spec.get("step")
			force_step = spec.get("force_step", false)
		elif value_kind == "SetCharacterVolume":
			var voice = preload("res://addons/rendot/runtime/dialogue_voice.gd")
			var issue: String = voice.value_error(value_kind, args, kwargs)
			if not issue.is_empty(): host.binding_failure(issue); return
			if voice.argument(args, kwargs, 1, "volume") != null: host.binding_failure("Character volume Range requires its value to be omitted or None."); return
			amount = voice.volume(host.player.vm.persistent, voice.argument(args, kwargs, 0, "voice_tag")); maximum = 1.0
		else:
			var index := 2 if value_kind in ["DictValue", "FieldValue"] else 1
			if args.size() < index or args.size() > index + 1 or kwargs.keys().any(func(key): return key not in ["range", "min", "max", "offset", "max_is_zero", "step", "force_step", "action"]):
				host.binding_failure("Invalid native bar arguments."); return
			var location := State.binding_location(value_kind, args, host.player, State.binding_locals(value_kind, descriptor, host))
			if location.has("error"): host.binding_failure(location.error); return
			maximum = args[index] if args.size() > index else kwargs.get("range")
			var first = kwargs.get("min", kwargs.get("offset", 0))
			step = kwargs.get("step")
			if not finite(first) or step != null and (not finite(step) or step <= 0):
				host.binding_failure("Bar offset and step must be finite, with a positive step."); return
			if kwargs.has("min") or kwargs.has("max"):
				if not finite(kwargs.get("min")) or not finite(kwargs.get("max")):
					host.binding_failure("Bar minimum and maximum must both be finite."); return
				maximum = kwargs.max - kwargs.min
			offset = float(first)
			max_is_zero = bool(kwargs.get("max_is_zero", false))
			force_step = bool(kwargs.get("force_step", false))
			amount = location.owner[location.key]
			if finite(amount):
				amount -= offset
				if max_is_zero: amount = maximum if amount == 0 else amount - 1
			if value_kind == "VariableValue":
				var field := str(args[0]).trim_prefix("store.")
				integer_field = host.player.vm.program.get("state_schema", {}).get(field, {}).get("type") == TYPE_INT
	if not finite(amount) or not finite(maximum) or maximum <= 0:
		host.binding_failure("Native bar requires a finite value and a positive finite range."); return
	var blocked := control.is_blocking_signals()
	control.set_block_signals(true)
	control.min_value = minimum
	control.max_value = floorf(float(maximum)) if integer_field else float(maximum)
	control.step = 1.0 if integer_field or maximum is int and value_kind != "Preference" else 0.0
	key_step = maxf(1, floorf(float(maximum) / 10)) if maximum is int else float(maximum) / 10.0
	if step != null: key_step = float(step)
	if force_step: control.step = key_step
	control.set_value_no_signal(float(amount))
	control.set_block_signals(blocked)
	update_track()

func configure_animation(values: Dictionary) -> void:
	var control := get_parent() as Range
	if animation_values.is_empty() or animation_values.value != values.value:
		animation_start = float(values.old_value if values.old_value != null else values.value) if animation_values.is_empty() else float(animation_values.value)
		animation_elapsed = 0.0
		animation_first_frame = true
	animation_values = values
	control.min_value = 0.0
	control.max_value = float(values.range)
	control.step = 0.0
	animation_active = values.delay > 0 and animation_start != float(values.value) and animation_elapsed < float(values.delay)
	apply_animation()

func update_position() -> void:
	var control := get_parent() as Range
	var vm = host.player.vm
	var duration: float = vm.channel_call("music.get_duration", [position_channel], {}).value
	var position = vm.channel_call("music.get_pos", [position_channel], {}).value
	var blocked := control.is_blocking_signals()
	control.set_block_signals(true)
	control.min_value = 0.0
	control.step = 0.0
	control.max_value = duration if duration > 0 else 1.0
	key_step = control.max_value / 10.0
	control.set_value_no_signal(position if position != null else 0.0)
	control.set_block_signals(blocked)
	update_track()
	position_elapsed = 0.0

func end_seek(modified: bool) -> void:
	if not seeking: return
	seeking = false
	if modified: changed((get_parent() as Range).value)

func _process(delta: float) -> void:
	if not position_channel.is_empty():
		if seeking or host == null or host.player == null or host.preview or not get_parent().is_visible_in_tree() or not host.player.vm.error.is_empty(): return
		position_elapsed += delta
		if position_elapsed >= position_interval: update_position()
		return
	if not animation_active or host == null or host.editor_preview or host.player == null or not host.player.vm.error.is_empty() or not get_parent().is_visible_in_tree(): return
	if animation_first_frame:
		animation_first_frame = false
		return
	animation_elapsed += delta
	apply_animation()

func apply_animation() -> void:
	if animation_values.is_empty(): return
	var fraction := clampf(animation_elapsed / float(animation_values.delay), 0.0, 1.0) if animation_values.delay > 0 else 1.0
	(get_parent() as Range).set_value_no_signal(lerpf(animation_start, float(animation_values.value), fraction))
	update_track()
	if fraction >= 1.0: animation_active = false

func changed(amount: float) -> void:
	if host == null or host.player == null or host.preview or not descriptor is Dictionary: return
	if value_kind == "AudioPositionValue":
		if can_seek and not seeking: host.player.vm.channel_call("music.seek", [amount, position_channel], {})
		return
	if value_kind in ["Preference", "MixerValue"]: host.player.source_preferences.change_bar(descriptor, amount)
	elif value_kind == "SetCharacterVolume":
		var voice = preload("res://addons/rendot/runtime/dialogue_voice.gd")
		host.player.set_character_voice_preference(voice.argument(descriptor.args, descriptor.kwargs, 0, "voice_tag"), amount)
	elif value_kind in ["VariableValue", "ScreenVariableValue", "LocalVariableValue", "DictValue", "FieldValue"]:
		var control := get_parent() as Range
		if max_is_zero: amount = 0.0 if amount == control.max_value else amount + 1.0
		amount += offset
		var value = int(amount) if value_kind in ["FieldValue", "DictValue", "LocalVariableValue"] and control != null and control.step >= 1 and floor(amount) == amount else amount
		var error := State.update_binding(value_kind, descriptor.args, host.player, State.binding_locals(value_kind, descriptor, host), value)
		if not error.is_empty(): host.binding_failure(error); return
		if descriptor.kwargs.get("action") != null: host.player.screen_action(descriptor.kwargs.action, host.screen_name)

	host.player.invalidate_ui()

func _input(event: InputEvent) -> void:
	var control := get_parent() as Range
	if host == null or host.preview or not control is Slider or not control.editable or not control.has_focus() or not control.is_visible_in_tree(): return
	if not event is InputEventKey or not event.pressed: return
	var positive: bool = event.keycode == (KEY_UP if control is VSlider else KEY_RIGHT)
	var negative: bool = event.keycode == (KEY_DOWN if control is VSlider else KEY_LEFT)
	if not positive and not negative: return
	control.value += key_step * (1 if positive else -1)
	get_viewport().set_input_as_handled()

func update_track() -> void:
	var control := get_parent() as Range
	if control is SegmentedBar: control.arrange(); return
	if not control is Slider: return
	var selected := "native_range_hover" if control.has_focus() or hovered else "native_range_idle"
	if control.has_theme_stylebox(selected):
		var style := control.get_theme_stylebox(selected)
		if control.get_theme_stylebox("slider") != style: control.add_theme_stylebox_override("slider", style)

func mouse_state(inside: bool) -> void:
	hovered = inside
	update_track()

static func finite(value) -> bool:
	return (value is int or value is float) and is_finite(float(value))
