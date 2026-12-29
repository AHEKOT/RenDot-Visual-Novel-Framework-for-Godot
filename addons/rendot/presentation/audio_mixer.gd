extends Node
## Independent channels with serial commands, queues, envelopes, and restorable clocks.
const Clip = preload("res://addons/rendot/runtime/audio_clip.gd")
const AudioChannel = preload("res://addons/rendot/presentation/audio_channel.gd")
const DefaultChannel = preload("res://addons/rendot/presentation/audio_channel.tscn")
const DialogueVoice = preload("res://addons/rendot/runtime/dialogue_voice.gd")
var assets: Dictionary = {}
var bound_audio: Dictionary = {}
var localized_audio_files: Dictionary = {}
var localized_audio: Callable
var records: Dictionary = {}
var channel_levels: Dictionary = {}
var preferences: Dictionary = {}
var voice_preferences: Dictionary = {}
var players: Dictionary = {}
var outgoing: Array = []
var effects: Array[AudioChannel] = []
var channel_mixers: Dictionary = {"music": "music", "sound": "sound", "voice": "voice", "movie": "music"}
var channel_scenes: Dictionary[String, PackedScene] = {}
signal failed(message: String)
signal playback_changed(channel: String)

var category_buses: Dictionary = {"music": "Music", "sound": "Sound", "voice": "Voice"}
var master_bus: StringName = &"RenDot"
var bus_defaults: Dictionary = {}
var bus_applied: Dictionary = {}
var buses_ready := false
var use_bus_preferences := true

func configure(layout: AudioBusLayout, categories: Dictionary, master: StringName, bus_preferences := true) -> void:
	restore_bus_preferences()
	install_buses(layout if layout else preload("res://addons/rendot/templates/game/audio/buses.tres"))
	use_bus_preferences = bus_preferences
	category_buses = categories.duplicate()
	master_bus = master
	bus_defaults.clear()
	for bus_name in category_buses.values() + [master_bus]:
		var index := AudioServer.get_bus_index(bus_name)
		if index < 0:
			failed.emit("Audio bus is missing from the game layout: " + str(bus_name))
			continue
		bus_defaults[str(bus_name)] = {"db": AudioServer.get_bus_volume_db(index), "mute": AudioServer.is_bus_mute(index)}
	buses_ready = true

func install_buses(layout: AudioBusLayout) -> void:
	# A story can live inside a larger game. Existing project buses, including
	# Master, keep their routing, effects and mix; only missing buses are added.
	for property in layout.get_property_list():
		var path: String = property.name
		if not path.begins_with("bus/") or not path.ends_with("/name"): continue
		var bus_name: StringName = layout.get(path)
		if AudioServer.get_bus_index(bus_name) >= 0: continue
		var prefix := path.trim_suffix("name")
		AudioServer.add_bus()
		var index := AudioServer.bus_count - 1
		AudioServer.set_bus_name(index, bus_name)
		AudioServer.set_bus_send(index, layout.get(prefix + "send"))
		AudioServer.set_bus_volume_db(index, layout.get(prefix + "volume_db"))
		AudioServer.set_bus_mute(index, layout.get(prefix + "mute"))
		AudioServer.set_bus_solo(index, layout.get(prefix + "solo"))
		AudioServer.set_bus_bypass_effects(index, layout.get(prefix + "bypass_fx"))
		for effect_property in layout.get_property_list():
			var effect_path: String = effect_property.name
			if not effect_path.begins_with(prefix + "effect/") or not effect_path.ends_with("/effect"): continue
			AudioServer.add_bus_effect(index, layout.get(effect_path))
			AudioServer.set_bus_effect_enabled(index, AudioServer.get_bus_effect_count(index) - 1, layout.get(effect_path.trim_suffix("effect") + "enabled"))

func restore_bus_preferences() -> void:
	for bus_name in bus_applied:
		var index := AudioServer.get_bus_index(bus_name)
		if index < 0: continue
		var applied: Dictionary = bus_applied[bus_name]
		var defaults: Dictionary = bus_defaults[bus_name]
		# Preserve changes made by the host after the story applied its mix.
		if is_equal_approx(AudioServer.get_bus_volume_db(index), applied.db): AudioServer.set_bus_volume_db(index, defaults.db)
		if AudioServer.is_bus_mute(index) == applied.mute: AudioServer.set_bus_mute(index, defaults.mute)
	bus_applied.clear()

func bus_for_channel(channel: String) -> StringName:
	var category: String = str(channel_mixers.get(channel, "sound"))
	if category == "sfx": category = "sound"
	return StringName(category_buses.get(category, "Sound"))

func channel_active(channel: String) -> bool:
	var player: AudioChannel = players.get(channel)
	if is_instance_valid(player):
		if player.playing or player.start_delay > 0: return true
		if player.clip.has("silence") and records.has(channel) and not records[channel].get("completed", false) and not records[channel].get("stopped", false): return true
	for item in outgoing:
		if item.get("channel", "") == channel and is_instance_valid(item.player) and item.player.playing: return true
	return false

func apply_preferences(prefs: Dictionary) -> void:
	preferences = prefs
	if not buses_ready or not use_bus_preferences: return
	set_bus_preference(master_bus, clampf(float(prefs.get("main_volume", 1.0)), 0, 1), prefs.get("mute", false))
	for category in category_buses:
		set_bus_preference(category_buses[category], clampf(float(prefs.get(category + "_volume", 1.0)), 0, 1), prefs.get(category + "_mute", false))

func set_bus_preference(bus_name: StringName, volume: float, muted: bool) -> void:
	var index := AudioServer.get_bus_index(bus_name)
	var key := str(bus_name)
	if index < 0 or not bus_defaults.has(key): return
	var defaults: Dictionary = bus_defaults[key]
	var previous: Dictionary = bus_applied.get(key, defaults)
	var current_db := AudioServer.get_bus_volume_db(index)
	var current_mute := AudioServer.is_bus_mute(index)
	if not is_equal_approx(current_db, previous.db): defaults.db = current_db
	if current_mute != previous.mute: defaults.mute = current_mute
	AudioServer.set_bus_volume_db(index, float(defaults.db) + linear_to_db(maxf(volume, 0.000001)))
	AudioServer.set_bus_mute(index, bool(defaults.mute) or muted or volume <= 0)
	bus_applied[key] = {"db": AudioServer.get_bus_volume_db(index), "mute": AudioServer.is_bus_mute(index)}

func source_path(file: String) -> String:
	var path: String = bound_audio.get(file, localized_audio_files.get(file, ""))
	return preload("res://addons/rendot/runtime/asset_catalog.gd").resolve_audio(assets, file) if path.is_empty() else path

func set_stream(player: AudioChannel, path: String) -> bool:
	var stream = load(path)
	if not stream is AudioStream:
		failed.emit("Unsupported audio resource: " + path)
		return false
	player.stream = stream.duplicate()
	player.stream_source = path
	if player.stream is AudioStreamOggVorbis or player.stream is AudioStreamMP3: player.stream.loop = false
	elif player.stream is AudioStreamWAV: player.stream.loop_mode = AudioStreamWAV.LOOP_DISABLED
	return true

# A transient effect may overlap the preceding one and never enters saved channel state.
func play_effect(clip: Dictionary, filters: Array = []) -> void:
	var path := source_path(clip.file)
	if path.is_empty(): failed.emit("Missing audio: " + str(clip.file)); return
	if localized_audio.is_valid(): path = localized_audio.call(path)
	if path.is_empty(): return
	var effect := AudioChannel.new()
	if not set_stream(effect, path):
		effect.free()
		return
	effect.bus = bus_for_channel("audio") if buses_ready else &"Master"
	effect.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
	effect.clip = clip
	effect.volume_linear = float(clip.get("volume", 1.0)) * volume_for_channel("audio")
	add_child(effect)
	if not effect.set_filters(filters):
		effect.queue_free()
		failed.emit("Cannot allocate an audio filter bus.")
		return
	apply_pan(effect, "audio")
	effects.append(effect)
	var start: float = clip.get("from", 0.0)
	if clip.has("sync") and channel_active(clip.sync): start = playback_position(clip.sync)
	effect.play(start)

func filter_effects(filters: Array, duration: float) -> void:
	for effect in effects:
		if not effect.set_filters(filters, duration): failed.emit("Cannot allocate an audio filter bus.")

func stop_effects() -> void:
	for effect in effects:
		effect.stop()
		effect.queue_free()
	effects.clear()

func sync(state: Dictionary, prefs: Dictionary, force := false) -> void:
	if not preload("res://addons/rendot/runtime/dialogue_voice.gd").preferences_valid(voice_preferences): failed.emit("Invalid character voice preference data."); return
	if force:
		stop_effects()
		for item in outgoing:
			if is_instance_valid(item.player): item.player.stop(); item.player.queue_free()
		outgoing.clear()
	records = state
	apply_preferences(prefs)
	for channel in players.keys():
		if not records.has(channel):
			players[channel].queue_free()
			players.erase(channel)
	for channel in records:
		var spec: Dictionary = records[channel]
		if spec.get("stopped", false) and (force or spec.get("fadeout") == null or float(spec.fadeout) <= 0):
			stop_channel(channel)
			continue
		if buses_ready and AudioServer.get_bus_index(bus_for_channel(channel)) < 0:
			failed.emit("Missing audio bus for channel: " + str(channel)); continue
		var player: AudioChannel = players.get(channel)
		if spec.get("completed", false):
			if player != null and (force or player.command_serial != spec.serial): stop_channel(channel)
			elif player != null and player.filter_route != null and player.filter_route.filters != spec.get("filter_chain", []):
				player.set_filters([])
			continue
		var path := ""
		var clip := {}
		if not spec.get("stopped", false) and (force or player == null or player.command_serial != spec.serial):
			var skipped := 0
			while true:
				clip = Clip.parse(spec.asset)
				if clip.has("error"):
					failed.emit(clip.error)
					break
				if clip.has("silence"): break
				path = source_path(clip.file)
				var source := path
				if not path.is_empty() and localized_audio.is_valid(): path = localized_audio.call(path)
				if not path.is_empty() and ResourceLoader.exists(path): break
				if source.is_empty() or not path.is_empty():
					push_error("Missing audio: " + str(spec.asset))
				path = ""
				stop_channel(channel)
				player = null
				# A looping playlist may have no tracks in the selected language.
				skipped += 1
				if skipped < spec.get("playlist", []).size() and advance_track(spec): continue
				var queue: Array = spec.get("queue", [])
				if queue.is_empty():
					spec["completed"] = true
					spec.position = 0.0
					break
				spec = queue.pop_front()
				spec.queue = queue
				records[channel] = spec
				skipped = 0
			if path.is_empty() and not clip.has("silence"): continue
		var delay := 0.0
		if player != null and player.playing and not force and not spec.get("stopped", false) and player.command_serial != spec.serial:
			delay = float(spec.get("fadeout")) if spec.get("fadeout") != null else 0.0
			if delay > 0:
				player.name = "Fading_%d" % player.get_instance_id()
				var volume := player.envelope_volume * player.character_gain if channel_levels.has(channel) or not use_bus_preferences else player.volume_linear
				outgoing.append({"channel": channel, "player": player, "duration": delay, "time": 0.0, "volume": volume})
				player = null
		if player == null:
			var scene: PackedScene = channel_scenes.get(channel, DefaultChannel)
			var node := scene.instantiate() if scene != null else null
			if not node is AudioChannel:
				if node != null: node.free()
				failed.emit("Audio channel scene must inherit AudioChannel: " + channel)
				continue
			player = node
			player.name = "Channel_" + channel.validate_node_name()
			player.autoplay = false
			player.bus = bus_for_channel(channel) if buses_ready else &"Master"
			player.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
			players[channel] = player
			add_child(player)
			player.finished.connect(finished.bind(channel, player))
		var changed: bool = force or player.command_serial != spec.serial
		if changed and player.filter_route != null: player.filter_route.finish_blend()
		var blend: float = 0.0 if changed else spec.get("filter_duration", 0.0)
		if not spec.get("stopped", false) and not player.set_filters(spec.get("filter_chain", []), blend, force):
			failed.emit("Cannot allocate an audio filter bus for " + channel)
			continue
		if changed:
			player.tail_elapsed = 0.0
			player.command_serial = spec.serial
			player.paused_seek = -1.0
			if spec.get("stopped", false):
				player.fade_start = player.envelope_volume
				player.fade_elapsed = 0.0
			else:
				player.clip = clip
				if not spec.get("started", false) and spec.get("position", 0) == 0 and (clip.has("from") or clip.has("sync")):
					var start: float = clip.get("from", 0.0)
					if clip.has("sync") and records.has(clip.sync) and channel_active(clip.sync):
						start = playback_position(clip.sync)
					spec.position = start
					spec["started"] = true
				if clip.has("silence"):
					player.stop()
					player.stream = null
					player.stream_source = ""
				elif player.stream != null and player.stream_source == path:
					player.stop()
				elif not set_stream(player, path): continue
				player.fade_elapsed = maxf(0.0, float(spec.get("position", 0)) - float(clip.get("from", 0.0)))
				player.start_delay = delay
				if delay <= 0 and not clip.has("silence"): player.play(float(spec.get("position", 0)))
		if changed or spec.has("paused"):
			player.stream_paused = spec.get("paused", false)
			if changed and player.stream_paused and player.stream != null:
				player.paused_seek = spec.get("position", 0.0)
			elif not player.stream_paused and player.paused_seek >= 0:
				if player.start_delay <= 0 and not spec.get("stopped", false): player.seek(player.paused_seek)
				player.paused_seek = -1.0
	_process(0)

func advance_track(spec: Dictionary) -> bool:
	var playlist: Array = spec.get("playlist", [])
	var next_track: int = spec.get("track", 0) + 1
	if playlist.size() <= 1 or next_track >= playlist.size() and (not spec.loop or not spec.queue.is_empty()): return false
	spec.track = next_track % playlist.size()
	spec.asset = playlist[spec.track]
	spec.position = 0.0
	spec.fadein = 0.0
	spec.erase("started")
	return true

func finished(channel: String, source: AudioChannel) -> void:
	if not records.has(channel) or players.get(channel) != source: return
	var spec: Dictionary = records[channel]
	if spec.get("stopped", false): return
	if advance_track(spec):
		source.command_serial = -1
		sync(records, preferences)
	elif not spec.get("queue", []).is_empty():
		var queue: Array = spec.queue
		var next: Dictionary = queue.pop_front()
		next.queue = queue
		records[channel] = next
		sync(records, preferences)
	elif spec.get("loop", false):
		spec.position = source.clip.get("loop", source.clip.get("from", 0.0))
		if not source.clip.has("silence"): source.play(spec.position)
	else:
		spec["completed"] = true
		spec.position = 0.0
	playback_changed.emit(channel)

func apply_pan(player: AudioChannel, channel: String) -> void:
	if not channel_levels.has(channel) and (player.filter_route == null or player.filter_route.panner == null): return
	var levels: Dictionary = channel_levels.get(channel, {})
	if not player.set_pan(levels.pan.value if levels.has("pan") else 0.0):
		failed.emit("Cannot allocate an audio panner for " + channel)

func _process(delta: float) -> void:
	# Advance each ramp once, even when a channel has multiple active streams.
	if delta > 0 and not channel_levels.is_empty():
		for levels in channel_levels.values():
			for level in levels.values():
				if level.remaining <= 0: continue
				level.value = lerpf(level.value, level.target, minf(1.0, delta / level.remaining))
				level.remaining = maxf(0.0, level.remaining - delta)
	for index in range(effects.size() - 1, -1, -1):
		var effect := effects[index]
		if not effect.playing or effect.clip.has("to") and effect.get_playback_position() >= effect.clip.to:
			effect.stop()
			if effect.draining(delta): continue
			effect.queue_free()
			effects.remove_at(index)
		else:
			apply_pan(effect, "audio")
			effect.volume_linear = float(effect.clip.get("volume", 1.0)) * volume_for_channel("audio")
			if effect.filter_route != null: effect.filter_route.mix(effect, delta)
	for item in outgoing.duplicate():
		if not is_instance_valid(item.player):
			outgoing.erase(item)
			continue
		item.time += delta
		if item.player.filter_route != null: item.player.filter_route.finish_blend()
		apply_pan(item.player, item.channel)
		var preference_gain := volume_for_channel(item.channel)
		item.player.volume_linear = item.volume * preference_gain * (1.0 - clampf(item.time / item.duration, 0, 1))
		if item.time >= item.duration:
			item.player.stop()
			item.player.queue_free()
			outgoing.erase(item)
	var ended := []
	for channel in players:
		if not records.has(channel): continue
		var player: AudioChannel = players[channel]
		var spec: Dictionary = records[channel]
		if spec.get("completed", false):
			player.stop()
			if player.filter_route != null and not player.draining(delta): player.set_filters([])
			continue
		player.character_gain = DialogueVoice.gain(voice_preferences, spec.voice_tag) if spec.has("voice_tag") else 1.0
		apply_pan(player, channel)
		player.step(delta, spec, player.character_gain * volume_for_channel(channel))
		if spec.get("stopped", false) and player.gain <= 0.0 and player.filter_route != null:
			player.set_filters([])
		if player.filter_route != null: player.filter_route.mix(player, delta)
		if delta <= 0 or player.start_delay > 0 or player.stream_paused or spec.get("paused", false) or spec.get("stopped", false): continue
		if player.clip.has("to") and playback_position(channel) >= player.clip.to:
			player.stop()
			ended.append([channel, player])
	for item in ended: finished(item[0], item[1])

func volume_for_channel(channel: String) -> float:
	# Movie players routed through the same buses need only their local envelope.
	var gain := 1.0
	if channel_levels.has(channel) and channel_levels[channel].has("volume"): gain = channel_levels[channel].volume.value
	if buses_ready and use_bus_preferences: return gain
	var category := str(channel_mixers.get(channel, "sound"))
	if category == "sfx": category = "sound"
	if preferences.get("mute", false) or preferences.get(category + "_mute", false): return 0.0
	return gain * clampf(float(preferences.get("main_volume", 1.0)), 0, 1) * clampf(float(preferences.get(category + "_volume", 1.0)), 0, 1)

func playback_position(channel: String) -> float:
	var player: AudioChannel = players.get(channel)
	if player == null or player.start_delay > 0 or player.clip.has("silence"):
		return records.get(channel, {}).get("position", 0.0)
	# Godot reports the last mixed frame until the paused stream resumes.
	return player.paused_seek if player.paused_seek >= 0 else player.get_playback_position()

func sync_clock() -> void:
	for channel in players:
		if records.has(channel) and players[channel].command_serial == records[channel].get("serial") and not records[channel].get("completed", false):
			records[channel].position = playback_position(channel)

func stop_channel(channel: String) -> void:
	var player: AudioChannel = players.get(channel)
	if is_instance_valid(player):
		player.stop()
		player.stream = null
		player.queue_free()
	players.erase(channel)
	for item in outgoing.duplicate():
		if item.channel != channel: continue
		if is_instance_valid(item.player):
			item.player.stop()
			item.player.stream = null
			item.player.queue_free()
		outgoing.erase(item)

func stop_all() -> void:
	stop_effects()
	for player in players.values():
		if is_instance_valid(player): player.stop(); player.queue_free()
	for item in outgoing:
		if is_instance_valid(item.player): item.player.stop(); item.player.queue_free()
	players.clear()
	outgoing.clear()
	records = {}

func _exit_tree() -> void:
	stop_effects()
	restore_bus_preferences()
	for player in players.values():
		if is_instance_valid(player): player.stop()
	for item in outgoing:
		if is_instance_valid(item.player): item.player.stop()
