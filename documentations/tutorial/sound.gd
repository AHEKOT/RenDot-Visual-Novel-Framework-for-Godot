extends "res://addons/rendot/presentation/audio_mixer.gd"
## Only the lesson the reader started owns live players. Keep its runner
## between clicks so that clocks, completed clips and queue callbacks agree.
const Runner = preload("res://addons/rendot/runtime/program_runner.gd")
const Method = preload("res://addons/rendot/runtime/story_method.gd")
var active: Runner
var lesson := ""
var turn := 0
var problem := ""

const TRANSPORT := ["Play", "Next", "Stop"]

class ListeningRoom extends RefCounted:
	var vm: Runner
	var mixer

	func sync_audio() -> void:
		if vm == mixer.active: mixer.apply_sound()

func press(runner: Runner, index: int) -> void:
	var host := ListeningRoom.new()
	host.vm = runner
	host.mixer = self
	var panel := preload("res://playlist.gd").new()
	for command in TRANSPORT:
		var button := Button.new()
		button.name = command
		panel.add_child(button)
	panel.attach(host)
	panel.get_child(index).pressed.emit()
	panel.free()

class Door extends RefCounted:
	static func next_bell() -> String:
		return "bell.mp3"

func _ready() -> void:
	failed.connect(func(message): problem = message)
	configure(null, category_buses, master_bus)
	playback_changed.connect(func(channel):
		if active != null and active.fill_audio_queue(channel): apply_sound()
	)

func silence(id: String) -> void:
	if lesson != id: return
	active = null
	lesson = ""
	stop_all()

func prepare(vm: Runner, request: Dictionary, settings: Resource) -> void:
	var method := Method.new()
	method.call_name = "door.next_bell"
	method.target_script = Door
	method.method = &"next_bell"
	vm.story_methods[method.call_name] = {"signature":method.signature(), "target":method.bind_to(self)}
	if not request.has("ticket"): return
	if not request.get("listen", false):
		silence(request.id)
		return
	silence(lesson)
	problem = ""
	active = vm
	vm.player_preferences = {"main_volume": 0.7}
	if settings != null:
		for key in ["music_volume", "sound_volume", "voice_volume"]:
			vm.player_preferences[key] = settings.get(key)
	lesson = request.id
	turn = request.steps.size()
	vm.presentation_calls = present_audio

func apply_sound() -> void:
	if not active.running:
		silence(lesson)
		return
	channel_mixers = active.channel_mixers
	channel_levels = active.audio_levels
	voice_preferences = active.persistent
	sync(active.audio, active.player_preferences)

func present_audio(name: String, args: Array, _kwargs: Dictionary) -> Dictionary:
	if name == "rendot.play_effect":
		channel_mixers = active.channel_mixers
		channel_levels = active.audio_levels
		apply_preferences(active.player_preferences)
		play_effect(args[0], active.audio_filters.get("audio", []))
		return {"handled":true}
	if name == "rendot.filter_effects":
		filter_effects(args[0], args[1])
		return {"handled":true}
	if name == "rendot.audio_category": return {"handled":true, "available":category_buses.has(args[0])}
	if name == "rendot.audio_pump":
		apply_sound()
		sync_clock()
		return {"handled":true}
	if name in ["rendot.audio_clock", "rendot.seek"]:
		var player: AudioChannel = players.get(args[0])
		if player == null or player.command_serial != args[1]: return {"handled":false}
		if name == "rendot.audio_clock":
			return {"handled":true, "position":playback_position(args[0]), "duration":player.stream.get_length() if player.stream else player.clip.get("to",0.0)}
		if player.stream_paused and player.stream != null: player.paused_seek = args[2]
		elif player.playing: player.seek(args[2])
		return {"handled":true}
	return {"handled":false}

## Compare a steady 1 kHz tone with this lesson's actual all-pass section.
## Keep the test signal off the sound card. Discard startup transients.
func phase_trace(chain: Array) -> Dictionary:
	var signal_in := PackedVector2Array()
	const PERIOD := 48
	const START := 96 * PERIOD
	for i in START + 2 * PERIOD + 1:
		signal_in.append(Vector2.ONE * sin(TAU * i / PERIOD))
	var frames := signal_in.duplicate()
	preload("res://addons/rendot/presentation/audio_feedback.gd").new(chain, 48000.0).process(frames)
	var trace := {"original":[], "filtered":[]}
	for i in range(START, frames.size()):
		trace.original.append(signal_in[i].x)
		trace.filtered.append(frames[i].x)
	return trace
