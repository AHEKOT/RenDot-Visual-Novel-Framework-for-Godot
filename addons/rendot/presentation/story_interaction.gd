@tool
extends Control
## Base for game-owned resumable interactions. Persist data, never coroutine stacks.
signal completed(value)
signal cancelled
const DEFAULT_STATE_VERSION := 1
@export var state_version := DEFAULT_STATE_VERSION
var request: Dictionary = {}
var restored_state: Dictionary = {}

func begin(payload: Dictionary, state: Dictionary) -> void:
	request = payload.duplicate(true)
	restored_state = state.duplicate(true)

func capture_state() -> Dictionary:
	return restored_state.duplicate(true)

func story_wait_unmounted() -> void:
	pass
