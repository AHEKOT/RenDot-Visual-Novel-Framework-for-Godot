extends "res://addons/rendot/presentation/story_interaction.gd"

@onready var video: VideoStreamPlayer = $Video

func begin(payload: Dictionary, state: Dictionary) -> void:
	video.stream = payload.stream
	video.bus = payload.bus
	video.volume = payload.volume
	video.finished.connect(func(): completed.emit(false), CONNECT_ONE_SHOT)
	video.play()
	video.stream_position = float(state.get("video_position", 0.0))

func capture_state() -> Dictionary:
	return {"video_position": video.stream_position}

func story_wait_unmounted() -> void:
	video.stop()
