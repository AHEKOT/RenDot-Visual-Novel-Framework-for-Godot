extends RefCounted
## Private sends for one stream. Category and host buses stay untouched.
const Feedback = preload("res://addons/rendot/presentation/audio_feedback.gd")
const FilterStream = preload("res://addons/rendot/presentation/audio_filter_stream.gd")
var routes := {}
var filters := []
var bus: StringName
var destination: StringName
var previous_bus: StringName
var previous: AudioStreamPlayer
var panner: AudioEffectPanner
var elapsed := 0.0
var duration := 0.0

static func effect(item: Dictionary) -> AudioEffect:
	match item.effect:
		"audio_filter.gain", "audio_filter.multiply":
			var amp := AudioEffectAmplify.new()
			if item.effect == "audio_filter.gain": amp.volume_db = item.db
			else: amp.volume_linear = item.multiplier
			return amp
		"audio_filter.wet_dry":
			var mixed := effect(item.filter)
			if mixed is AudioEffectDelay:
				mixed.dry = item.dry
				mixed.tap1_active = item.wet > 0
				if mixed.tap1_active: mixed.tap1_level_db = linear_to_db(item.wet)
			elif mixed is AudioEffectReverb:
				mixed.wet = item.wet
				mixed.dry = item.dry
			return mixed
		"audio_filter.delay":
			var delay := AudioEffectDelay.new()
			delay.dry = 0.0
			delay.tap1_active = true
			delay.tap1_delay_ms = item.delay * 1000.0
			delay.tap1_level_db = 0.0
			delay.tap1_pan = 0.0
			delay.tap2_active = false
			delay.feedback_active = false
			return delay
		"audio_filter.reverb":
			var reverb := AudioEffectReverb.new()
			reverb.room_size = item.resonance
			reverb.damping = exp(-TAU * item.dampening / AudioServer.get_mix_rate())
			reverb.wet = item.wet
			reverb.dry = item.dry
			return reverb
	var result: AudioEffectFilter
	match item.effect:
		"audio_filter.lowpass": result = AudioEffectLowPassFilter.new()
		"audio_filter.highpass": result = AudioEffectHighPassFilter.new()
		"audio_filter.bandpass": result = AudioEffectBandPassFilter.new()
		"audio_filter.notch": result = AudioEffectNotchFilter.new()
		"audio_filter.lowshelf": result = AudioEffectLowShelfFilter.new()
		"audio_filter.highshelf": result = AudioEffectHighShelfFilter.new()
		_: return null
	# Godot 4.8 uses one biquad per step. One stage gives the source's
	# 12 dB/octave low/high-pass response and applies shelf gain once.
	result.db = AudioEffectFilter.FILTER_6DB
	result.cutoff_hz = item.frequency
	if item.has("gain"): result.gain = db_to_linear(item.gain)
	if item.has("q"): result.resonance = item.q / (1.0 + item.q)
	return result

func make_bus(send: StringName) -> StringName:
	var index := AudioServer.bus_count
	AudioServer.add_bus()
	if AudioServer.bus_count == index: return &""
	AudioServer.set_bus_name(index, "RenDotFilter_%d" % get_instance_id())
	AudioServer.set_bus_send(index, send)
	return AudioServer.get_bus_name(index)

func allocate(chain: Array, player: AudioStreamPlayer = null) -> StringName:
	var output := make_bus(destination)
	if output.is_empty(): return &""
	var active := output
	var route := {"output": output, "buses": [output], "streams": []}
	# Sends in Godot point to an earlier bus. Build from the last effect back
	# to the source, keeping built-in effects on the same bus when possible.
	var end := chain.size()
	while end > 0:
		var start := end - 1
		if chain[start].effect in Feedback.CUSTOM:
			while start > 0 and chain[start - 1].effect in Feedback.CUSTOM: start -= 1
			var input := make_bus(active)
			if input.is_empty():
				dispose(route)
				return &""
			var bridge := FilterStream.new()
			player.add_child(bridge)
			bridge.connect_bus(AudioServer.get_bus_index(input), active, chain.slice(start, end))
			route.buses.append(input)
			route.streams.append(bridge)
			active = input
		else:
			AudioServer.add_bus_effect(AudioServer.get_bus_index(active), effect(chain[start]), 0)
		end = start
	routes[active] = route
	return active

func output_index(name: StringName) -> int:
	return AudioServer.get_bus_index(routes[name].output)

# The panner sits after the channel filters. During a filter crossfade both
# branches share its value. A dry stream only needs a bus while panned.
func set_pan(player: AudioStreamPlayer, value: float) -> bool:
	if panner == null and value == 0.0: return true
	if panner == null:
		if bus.is_empty():
			destination = player.bus
			bus = allocate([])
			if bus.is_empty(): return false
			player.bus = bus
		if is_instance_valid(previous) and previous_bus.is_empty():
			previous_bus = allocate([])
			if previous_bus.is_empty(): return false
			previous.bus = previous_bus
		panner = AudioEffectPanner.new()
		for route in [bus, previous_bus]:
			if not route.is_empty(): AudioServer.add_bus_effect(output_index(route), panner)
	panner.pan = value
	if value == 0.0:
		for route in [bus, previous_bus]:
			if route.is_empty(): continue
			var index := output_index(route)
			AudioServer.remove_bus_effect(index, AudioServer.get_bus_effect_count(index) - 1)
		panner = null
		if filters.is_empty():
			player.bus = destination
			remove_bus(bus)
			bus = &""
	return true

func dispose(route: Dictionary) -> void:
	for bridge in route.streams:
		if is_instance_valid(bridge): bridge.disconnect_bus()
	for i in range(route.buses.size() - 1, -1, -1):
		var index := AudioServer.get_bus_index(route.buses[i])
		if index > 0: AudioServer.remove_bus(index)

func remove_bus(name: StringName) -> void:
	if not routes.has(name): return
	dispose(routes[name])
	routes.erase(name)

func finish_blend() -> void:
	if is_instance_valid(previous):
		previous.stop()
		previous.queue_free()
	previous = null
	remove_bus(previous_bus)
	previous_bus = &""

func release() -> void:
	finish_blend()
	remove_bus(bus)
	bus = &""
	filters = []
	panner = null

func update(player: AudioStreamPlayer, chain: Array, seconds: float, reset: bool) -> bool:
	if reset: finish_blend()
	# A restored stream must not inherit a live delay buffer or reverb tail.
	if chain == filters and (not reset or chain.is_empty()): return true
	if not preload("res://addons/rendot/runtime/audio_filters.gd").valid_chain(chain): return false
	if bus.is_empty(): destination = player.bus
	var target: StringName = &""
	if not chain.is_empty() or panner != null:
		target = allocate(chain, player)
		if target.is_empty(): return false
		if panner != null: AudioServer.add_bus_effect(output_index(target), panner)
	finish_blend()
	# Keep the original player's transport, completion signal and queue. Only
	# the fading copy runs on the previous bus, starting at the current cursor.
	if not reset and seconds > 0 and player.playing and not player.stream_paused:
		previous_bus = bus
		previous = AudioStreamPlayer.new()
		previous.stream = player.stream
		previous.bus = player.bus
		previous.pitch_scale = player.pitch_scale
		previous.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
		previous.volume_linear = player.volume_linear
		player.add_child(previous)
		previous.play(player.get_playback_position())
		player.volume_linear = 0.0
		duration = seconds
		elapsed = 0.0
	player.bus = destination if target.is_empty() else target
	if previous == null: remove_bus(bus)
	bus = target
	filters = chain.duplicate(true)
	return true

func mix(player: AudioStreamPlayer, delta: float) -> void:
	if not is_instance_valid(previous): return
	previous.stream_paused = player.stream_paused
	if player.stream_paused: return
	elapsed += delta
	if elapsed >= duration or not player.playing:
		finish_blend()
		return
	var weight := elapsed / duration
	previous.volume_linear = player.volume_linear * (1.0 - weight)
	player.volume_linear *= weight
