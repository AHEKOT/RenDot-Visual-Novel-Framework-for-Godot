extends "res://addons/rendot/presentation/story_interaction.gd"

@onready var clock: Timer = $Clock

func begin(payload: Dictionary, state: Dictionary) -> void:
	super.begin(payload, state)
	clock.paused = true
	clock.timeout.connect(func(): completed.emit(null), CONNECT_ONE_SHOT)
	if payload.seconds > 0.0:
		clock.start(maxf(float(state.get("pause_remaining", payload.seconds)), 0.000001))

func capture_state() -> Dictionary:
	return {"pause_remaining": clock.time_left} if request.seconds > 0.0 else {}

func story_wait_unmounted() -> void:
	clock.stop()
