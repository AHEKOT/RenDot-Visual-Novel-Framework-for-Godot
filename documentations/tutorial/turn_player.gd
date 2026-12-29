extends "res://picture_player.gd"
## A live stage inside one example's viewport. Give transition tracks their
## usual template nodes and clocks, without starting a game or opening saves.
const Iris = preload("res://iris.svg")
const Interface = preload("res://addons/rendot/templates/game/gui/game_ui.tscn")
var previous: Dictionary
var effect: Dictionary
var requests: Dictionary
var playing := true
var target := ""

func prepare(runner, portraits: Dictionary, gallery: Dictionary, area: Vector2, start: Dictionary, transition: Dictionary) -> void:
	bind_stage(runner, portraits, gallery, area)
	previous = start
	effect = transition.get("spec",{})
	requests = transition.get("requests",{})
	target = transition.get("target","")
	prefs.transitions = true
	game_config = GameConfig.new()
	game_config.stage_scenes["sheet_left"] = preload("res://sheet_left.tscn")
	game_config.stage_scenes["sheet_right"] = preload("res://sheet_right.tscn")
	assets["iris.svg"] = Iris.resource_path
	asset_root = "res:/"
	size = area
	var shell := Interface.instantiate()
	shell.get_node("Audio").free()
	for child in shell.get_children():
		if child.name == &"Stage": continue
		child.process_mode = Node.PROCESS_MODE_DISABLED
		if child is CanvasItem: child.hide()
	add_child(shell)

func _ready() -> void:
	set_process(false)
	set_process_input(false)
	set_process_unhandled_input(false)
	stage_view = stage_root
	screen_layer = Control.new()
	screen_layer.size = design_size
	screen_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(screen_layer)
	for node in [stage_root,stage_backdrop,background_slot,sprite_layer]:
		node.size = design_size
	draw_stage(previous)
	if not requests.is_empty():
		vm.presentation_calls = presentation_call
		draw_queued_transitions(requests, epoch)
		if not ongoing_transitions.is_empty(): await tween.finished
	elif target.is_empty():
		await run_transition(effect, vm.stage, epoch)
	else:
		await run_target_transition({"spec":effect, "target":target, "stage":vm.stage}, epoch)
	playing = false

func readout() -> String:
	if not vm.variables.has("pending_effect"): return ""
	var active = vm.call_adapter("stage.ongoing_transition", ["master"], {}).value
	var pending = vm.variables.pending_effect
	return "Queued at the call · %s     Playing now · %s" % [
		"None" if pending == null else TransitionTrack.Compound.kind(pending),
		"None" if active == null else TransitionTrack.Compound.kind(active)]

# This preview owns no game profile, mixer or persistent data.
func _exit_tree() -> void:
	cancel_transition()
	texture_cache.clear()
