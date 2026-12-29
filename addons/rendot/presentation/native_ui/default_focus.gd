@tool
extends RefCounted
## Resolve priority only after all screen components have refreshed their visibility.
const GROUP := &"rendot_default_focus"
var pointer := false
var pending := false
var previous_id := 0
var previous_priority := 0.0
var previous_interaction = null

func input(event: InputEvent) -> void:
	if event is InputEventMouseButton or event is InputEventScreenTouch or event is InputEventScreenDrag:
		pointer = true
	elif event is InputEventMouseMotion and not event.relative.is_zero_approx():
		pointer = true
	elif event is InputEventKey and event.pressed or event is InputEventJoypadButton and event.pressed or event is InputEventJoypadMotion and absf(event.axis_value) > 0.5:
		pointer = false

func bind_control(view, control: Control, priority) -> void:
	if priority != null and not (priority is bool or priority is int or priority is float and is_finite(priority)):
		view.binding_failure("default_focus requires a Boolean or a numeric priority.")
		return
	if priority == null or float(priority) <= 0:
		if control.is_in_group(GROUP): control.remove_from_group(GROUP)
	else:
		control.set_meta(GROUP, float(priority))
		if not control.is_in_group(GROUP): control.add_to_group(GROUP)
	schedule(view.player)

func schedule(player) -> void:
	if pending: return
	pending = true
	resolve.call_deferred(player)

func resolve(player) -> void:
	pending = false
	if not is_instance_valid(player) or not player.is_inside_tree() or player.is_queued_for_deletion(): return
	if player.modal.visible or is_instance_valid(player.gamepad.overlay): return
	var views := []
	if is_instance_valid(player.gallery_overlay):
		views.append(player.gallery_overlay)
	else:
		for view in player.ordered_screens():
			if not view.is_visible_in_tree() or player.confirmation.active() and view.screen_name != player.confirmation.screen: continue
			views.append(view)
			if view.is_modal: break
	var best: Control
	var priority := 0.0
	var owner: Control = player.get_viewport().gui_get_focus_owner()
	var candidates: Array = player.get_tree().get_nodes_in_group(GROUP)
	# A higher screen wins a tie. Within a screen the last eligible control wins.
	views.reverse()
	for view in views:
		for control: Control in candidates:
			if not view.is_ancestor_of(control) or not control.is_visible_in_tree() or control.focus_mode == Control.FOCUS_NONE: continue
			if control is BaseButton and control.disabled: continue
			if float(control.get_meta(GROUP)) >= priority:
				priority = control.get_meta(GROUP)
				best = control
	var interaction = player.vm.waiting.get("rollback_identifier")
	var chosen := best.get_instance_id() if best != null else 0
	var outside := owner == null or not views.any(func(view): return view.is_ancestor_of(owner))
	if outside and owner != null and player.screen_layer.is_ancestor_of(owner) and player.has_modal_screen():
		owner.release_focus()
	var assign: bool = priority > previous_priority or outside and (chosen != previous_id or interaction != previous_interaction)
	previous_priority = priority
	previous_id = chosen
	previous_interaction = interaction
	if best != null and not pointer and assign and not best.has_focus(): best.grab_focus()
