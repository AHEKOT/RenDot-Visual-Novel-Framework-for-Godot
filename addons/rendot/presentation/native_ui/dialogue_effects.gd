@tool
class_name RenDotDialogueEffects
extends Resource

const Transition = preload("res://addons/rendot/runtime/interface_transition.gd")
const FIELDS := {"window_show_transition": "show_window", "window_hide_transition": "hide_window", "adv_nvl_transition": "enter_nvl", "nvl_adv_transition": "leave_nvl"}
@export var show_window: Transition
@export var hide_window: Transition
@export var enter_nvl: Transition
@export var leave_nvl: Transition

static func from_scene(scene: PackedScene) -> RenDotDialogueEffects:
	var state := scene.get_state() if scene != null else null
	while state != null and state.get_node_count() > 0:
		for index in state.get_node_property_count(0):
			if state.get_node_property_name(0, index) == &"dialogue_effects":
				return state.get_node_property_value(0, index)
		state = state.get_base_scene_state()
	return null
