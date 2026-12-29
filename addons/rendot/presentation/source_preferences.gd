extends RefCounted
## One preference mapping for source screens and native reading/audio controls.
const VOICING := {"self voicing": "speech", "screenreader voicing": "screenreader", "clipboard voicing": "clipboard"}
const Mixers = preload("res://addons/rendot/runtime/mixer_actions.gd")
const BARS := {"text speed": "text_speed", "auto-forward time": "auto_time"}
const SWITCHES := {"auto-forward after click": "afm_after_click", "wait for voice": "wait_voice", "voice sustain": "voice_sustain", "skip": "skip_unseen", "after choices": "skip_after_choices", "transitions": "transitions"}
var player

func sync_context() -> void:
	var context: Dictionary = player.prefs.duplicate()
	context["self_voicing"] = false if not player.self_voicing else true if player.prefs.voicing_mode == "speech" else player.prefs.voicing_mode
	context["text_cps"] = player.prefs.text_speed
	context["afm_time"] = player.prefs.auto_time
	context["afm_enable"] = player.auto_read
	context["using_afm_enable"] = player.vm.variables.get("config", {}).get("default_afm_enable", false) != null
	context["fullscreen"] = DisplayServer.window_get_mode() in [DisplayServer.WINDOW_MODE_FULLSCREEN, DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN]
	player.vm.player_preferences = context
	player.vm.variables.get_or_add("preferences", {}).merge(context, true)

func mixer_name(name: String, suffix: String) -> String:
	if not name.begins_with("mixer "): name = name.to_lower()
	if not name.ends_with(suffix): return ""
	var id := name.trim_suffix(suffix).trim_prefix("mixer ")
	return id if id == "main" or player.mixer.category_buses.has(Mixers.category(id)) else ""

func mixer_options(action: Dictionary) -> Dictionary:
	if action.get("constructor", "Preference") != "Preference":
		return Mixers.options(action.constructor, action.args, action.get("kwargs", {}))
	if action.args.size() < 2: return {}
	var name := str(action.args[0])
	var value = action.args[1]
	var id := mixer_name(name, " volume")
	if not id.is_empty(): return Mixers.options("SetMixer", [id, value], {})
	if value is String: value = value.to_lower()
	if value not in ["enable", "disable", "toggle"]: return {}
	id = mixer_name(name, " mute")
	if id.is_empty() and name.to_lower() != "all mute": return {}
	var ids = player.mixer.category_buses.keys() + ["main"] if name.to_lower() == "all mute" else id
	return {"mixer": ids} if value == "toggle" else {"mixer": ids, "mute": value == "enable"}

func mixer_selected(options: Dictionary) -> bool:
	if options.has("channel"):
		return player.vm.audio.get(options.channel, {}).get("paused", false) == (options.get("value") is String or options.get("value", true))
	if options.has("volume"): return is_equal_approx(Mixers.gain(player.prefs, player.vm.variables.config, options.mixer), options.volume)
	return Mixers.muted(player.prefs, options.mixer, options.get("mute", true))

func bar(descriptor: Dictionary) -> Dictionary:
	var id := ""
	var settings := {}
	if descriptor.get("constructor") == "MixerValue":
		settings = Mixers.options("MixerValue", descriptor.args, descriptor.kwargs)
		if settings.has("error"): player.vm.abort(settings.error); return {"maximum": 1.0, "value": 0.0, "key": ""}
		id = settings.mixer
	elif not descriptor.args.is_empty():
		id = mixer_name(str(descriptor.args[0]), " volume")
	if not id.is_empty():
		var config: Dictionary = player.vm.variables.config
		var volume := Mixers.gain(player.prefs, config, id)
		var quadratic: bool = config.get("quadratic_volumes", false)
		var maximum := 1.0 if quadratic else float(config.get("volume_db_range", 40.0))
		var value := sqrt(volume) if quadratic else maxf(0, linear_to_db(volume) + maximum) if volume > 0 else 0.0
		if descriptor.kwargs.has("range"):
			maximum = float(descriptor.kwargs.range)
			value = volume * maximum
		return {"maximum": maximum, "value": value, "mixer": id, "step": settings.get("step"), "force_step": settings.get("force_step", false)}
	var name := str(descriptor.args[0]).to_lower() if not descriptor.args.is_empty() else ""
	if not BARS.has(name):
		player.vm.abort("Unsupported preference bar: " + name)
		return {"maximum": 1.0, "value": 0.0, "key": ""}
	var maximum := float(descriptor.kwargs.get("range", 200.0 if name == "text speed" else 30.0 if name == "auto-forward time" else 1.0))
	if maximum <= 0:
		player.vm.abort("Preference bar range must be positive.")
		maximum = 1.0
	var key: String = BARS[name]
	var value := float(player.prefs[key])
	if value == 0 and key == "text_speed": value = maximum
	return {"maximum": maximum, "minimum": minf(1.0, maximum * 0.5) if key == "text_speed" else 0.0, "value": value, "key": key}

func change_bar(descriptor: Dictionary, amount: float) -> void:
	var spec := bar(descriptor)
	if spec.has("mixer"):
		var config: Dictionary = player.vm.variables.config
		var volume := 0.0
		if amount > 0:
			if descriptor.kwargs.has("range"): volume = amount / spec.maximum
			elif config.get("quadratic_volumes", false): volume = amount * amount
			else: volume = db_to_linear(amount - spec.maximum)
		Mixers.set_gain(player.prefs, config, spec.mixer, clampf(volume, 0, 1))
		changed()
		return
	if spec.key.is_empty(): return
	player.prefs[spec.key] = 0.0 if spec.key == "text_speed" and amount >= spec.maximum else clampf(amount, spec.minimum, spec.maximum)
	changed()

func changed() -> void:
	sync_context()
	player.apply_volume()
	player.save_profile()

func perform(action: Dictionary) -> bool:
	var options := mixer_options(action)
	if options.has("error"): player.vm.abort(options.error); return false
	if not options.is_empty():
		if options.has("channel"):
			var value = options.get("value", true)
			if value is String: value = not mixer_selected(options)
			player.vm.channel_call("music.set_pause", [value, options.channel], {})
			player.sync_audio()
			return true
		if options.has("volume"): Mixers.set_gain(player.prefs, player.vm.variables.config, options.mixer, options.volume)
		else: Mixers.set_mute(player.prefs, player.vm.variables.config, options.mixer, options.get("mute", not mixer_selected(options)))
		changed()
		return true
	var name := str(action.args[0]).to_lower() if not action.args.is_empty() else ""
	var value = action.args[1] if action.args.size() > 1 else null
	if name == "self voicing voice" and (value is String or value == null):
		player.prefs.voicing_voice = "" if value == null else value
		changed()
		return true
	if value is String: value = value.to_lower()
	if name in VOICING:
		if not player.self_voicing_enabled: return false
		if value not in ["enable", "disable", "toggle"]: return unsupported(name, value)
		var disable: bool = value == "disable" or value == "toggle" and player.prefs.voicing_mode == VOICING[name]
		player.set_voicing("" if disable else VOICING[name])
	elif name == "self voicing speed" and (value is float or value is int) and is_finite(float(value)):
		player.prefs.voicing_speed = clampf(value, 0.1, 10.0)
	elif name in BARS and (value is float or value is int):
		player.prefs[BARS[name]] = maxf(0, float(value))
	elif name in SWITCHES:
		var key: String = SWITCHES[name]
		var on := ["enable"]
		var off := ["disable"]
		if name == "skip": on = ["all", "all messages"]; off = ["seen", "seen messages"]
		elif name == "after choices": on = ["keep", "keep skipping", "skip"]; off = ["stop", "stop skipping"]
		elif name == "transitions": on = ["all"]; off = ["none"]
		if value == "toggle": player.prefs[key] = not player.prefs.get(key, false)
		elif value in on: player.prefs[key] = true
		elif value in off: player.prefs[key] = false
		else: return unsupported(name, value)
	elif name == "display":
		var fullscreen: bool = player.vm.variables.preferences.get("fullscreen", false)
		if value == "toggle": fullscreen = not fullscreen
		elif value == "fullscreen": fullscreen = true
		elif value in ["window", "any window"]: fullscreen = false
		else: return unsupported(name, value)
		player.set_window_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED)
	elif name == "auto-forward":
		if value == "toggle": player.auto_read = not player.auto_read
		elif value in ["enable", "disable"]: player.auto_read = value == "enable"
		else: return unsupported(name, value)
		player.prefs.afm_enable = player.auto_read
		player.elapsed = 0
	elif name == "begin skipping":
		if not player.skip_sensitive(): return false
		player.skipping = true
	else: return unsupported(name, value)
	changed()
	return true

func unsupported(name: String, value) -> bool:
	player.vm.abort("Unsupported preference action: %s (%s)." % [name, value])
	return false

func selected(action) -> bool:
	if action is Dictionary and action.has("constructor"):
		if action.constructor in ["SetMixer", "SetMute", "ToggleMute", "PauseAudio", "Preference"]:
			var options := mixer_options(action)
			if not options.is_empty(): return not options.has("error") and mixer_selected(options)
		if action.constructor == "ShowMenu": return not action.args.is_empty() and player.current_menu_screen() == str(action.args[0])
		if action.constructor == "FilePage": return not action.args.is_empty() and player.page == str(action.args[0])
		if action.constructor == "SelectedIf": return not action.args.is_empty() and player.vm.expressions.truth(action.args[0])
	if not action is Dictionary or action.get("constructor") != "Preference" or action.args.is_empty(): return false
	var name := str(action.args[0]).to_lower()
	var value = action.args[1] if action.args.size() > 1 else null
	var current
	if name in VOICING:
		if value == "disable": return not player.self_voicing
		return player.self_voicing and player.prefs.voicing_mode == VOICING[name]
	if name == "self voicing speed": return player.prefs.voicing_speed == value
	if name == "self voicing voice": return player.prefs.voicing_voice == ("" if value == null else value)
	if name in BARS: current = player.prefs[BARS[name]]
	elif name in SWITCHES: current = player.prefs.get(SWITCHES[name], false)
	elif name == "display": current = player.vm.variables.preferences.fullscreen
	elif name == "auto-forward": current = player.auto_read
	else: return false
	if value is String:
		value = value.to_lower()
		if value in ["toggle", "enable", "all", "all messages", "keep", "keep skipping", "skip", "fullscreen"]: return bool(current)
		if value in ["disable", "none", "seen", "seen messages", "stop", "stop skipping", "window", "any window"]: return not bool(current)
	return current == value
