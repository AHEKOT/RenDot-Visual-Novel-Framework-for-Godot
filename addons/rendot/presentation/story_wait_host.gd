extends Control
## Mounts the view for a serializable story wait and relays its result.

const Interaction = preload("res://addons/rendot/presentation/story_interaction.gd")
const AnimationInteraction = preload("res://addons/rendot/presentation/animation_interaction.gd")

class Request extends RefCounted:
	var scene: PackedScene
	var token: String
	var payload: Dictionary
	var state: Dictionary
	var version := -1
	var view_size := Vector2.ZERO
	var animation := false

signal resolved(token: String, result: Variant, cancelled: bool)

var active: Interaction
var token := ""
var previous_focus: Control

func mount(request: Request) -> String:
	var instance := request.scene.instantiate()
	var view := instance as Interaction
	if view == null or request.animation and not view is AnimationInteraction:
		if instance != null: instance.free()
		return "Expected an Animation Interaction scene." if request.animation else "Interaction scenes must extend StoryInteraction."
	if request.version >= 0 and request.version != view.state_version:
		view.free()
		return "Interaction state version does not match its scene."
	clear()
	get_parent().move_child(self, get_parent().get_child_count() - 1)
	previous_focus = get_viewport().gui_get_focus_owner()
	active = view
	token = request.token
	view.completed.connect(func(result): finish(view, result, false))
	view.cancelled.connect(func(): finish(view, null, true))
	add_child(view)
	if request.view_size != Vector2.ZERO: view.size = request.view_size
	view.begin(request.payload, request.state)
	return ""

func matches(expected: String) -> bool:
	return is_instance_valid(active) and token == expected

func track(expected: String) -> void:
	if token == expected: return
	clear()
	token = expected

func tracks(expected: String) -> bool:
	return not token.is_empty() and token == expected

func reply(result: Variant, cancelled := false) -> void:
	if not token.is_empty(): resolved.emit(token, result, cancelled)

func finish(view: Interaction, result: Variant, cancelled: bool) -> void:
	if active == view: reply(result, cancelled)

func clear() -> void:
	var view := active
	active = null
	token = ""
	if is_instance_valid(view):
		var focus := get_viewport().gui_get_focus_owner()
		var restore_focus := focus != null and (focus == view or view.is_ancestor_of(focus))
		view.hide()
		view.story_wait_unmounted()
		view.queue_free()
		if restore_focus and is_instance_valid(previous_focus) and previous_focus.is_visible_in_tree():
			previous_focus.grab_focus()
	previous_focus = null
