@tool
extends "res://addons/rendot/presentation/story_interaction.gd"
## A finite Godot timeline owned by an interaction scene.

@export var animation_player: AnimationPlayer
@export var clip: StringName
## Allow the ordinary story advance action to seek to the next marker.
@export var advance_on_input := false
var resume_when_active := false

static func declared_clip(scene: PackedScene) -> String:
	if scene == null: return ""
	var state := scene.get_state()
	var script: Script
	var identifier := ""
	while state != null and state.get_node_count() > 0:
		for property in state.get_node_property_count(0):
			match state.get_node_property_name(0, property):
				&"script":
					if script == null: script = state.get_node_property_value(0, property) as Script
				&"clip":
					if identifier.is_empty(): identifier = str(state.get_node_property_value(0, property))
		state = state.get_base_scene_state()
	return identifier if script == load("res://addons/rendot/presentation/animation_interaction.gd") else ""

func motion() -> Animation:
	if animation_player == null or not animation_player.has_animation(clip): return null
	return animation_player.get_animation(clip)

func begin(payload: Dictionary, state: Dictionary) -> void:
	super.begin(payload, state)
	var animation := motion()
	var position = state.get("position", 0.0)
	if animation == null or animation.loop_mode != Animation.LOOP_NONE or not (position is int or position is float) or not is_finite(float(position)) or position < 0.0 or position > animation.length:
		cancelled.emit()
		return
	animation_player.animation_finished.connect(on_animation_finished)
	animation_player.play(clip)
	animation_player.seek(position, true, true)
	if position == animation.length: on_animation_finished.call_deferred(clip)

func capture_state() -> Dictionary:
	return {"clip": str(clip), "position": animation_player.current_animation_position}

func story_wait_unmounted() -> void:
	if animation_player != null: animation_player.stop(true)

func set_wait_paused(paused: bool) -> void:
	if animation_player == null: return
	if paused and animation_player.is_playing():
		resume_when_active = true
		animation_player.pause()
	elif not paused and resume_when_active:
		resume_when_active = false
		animation_player.play(clip)

func advance_to_marker() -> void:
	var animation := motion()
	if animation == null: return
	var position := animation_player.current_animation_position
	var next := animation.length
	for marker in animation.get_marker_names():
		var time := animation.get_marker_time(marker)
		if time > position: next = minf(next, time)
	if next < animation.length:
		animation_player.seek(next, true, true)
		return
	animation_player.stop(true)
	completed.emit(null)

func on_animation_finished(name: StringName) -> void:
	if name == clip: completed.emit(null)
