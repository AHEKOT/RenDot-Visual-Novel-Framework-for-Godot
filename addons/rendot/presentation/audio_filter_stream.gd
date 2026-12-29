extends AudioStreamPlayer
## One stereo processing pass for adjacent stages without a built-in bus effect.
## The input is muted after capture. Only the processed frames reach the send.
const Feedback = preload("res://addons/rendot/presentation/audio_feedback.gd")
var capture := AudioEffectCapture.new()
var output: AudioStreamGeneratorPlayback
var sections: Feedback

func connect_bus(index: int, send: StringName, chain: Array) -> void:
	var generator := AudioStreamGenerator.new()
	generator.mix_rate = AudioServer.get_mix_rate()
	generator.buffer_length = 0.25
	sections = Feedback.new(chain, generator.mix_rate)
	capture.buffer_length = 0.5
	AudioServer.set_bus_mute(index, true)
	AudioServer.add_bus_effect(index, capture)
	bus = send
	playback_type = AudioServer.PLAYBACK_TYPE_STREAM
	stream = generator
	play()
	output = get_stream_playback()
	# Leave enough frames queued for the mixer between consecutive game frames.
	var padding := PackedVector2Array()
	padding.resize(ceili(generator.mix_rate * 0.04))
	output.push_buffer(padding)

func _process(_delta: float) -> void:
	var paused: bool = get_parent().stream_paused
	if paused != stream_paused: stream_paused = paused
	if paused:
		capture.clear_buffer()
		return
	var count := mini(capture.get_frames_available(), output.get_frames_available())
	if count == 0: return
	var frames := capture.get_buffer(count)
	sections.process(frames)
	output.push_buffer(frames)

func disconnect_bus() -> void:
	set_process(false)
	stop()
	output = null
	queue_free()
