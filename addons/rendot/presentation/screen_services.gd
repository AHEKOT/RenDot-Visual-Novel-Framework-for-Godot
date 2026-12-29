extends RefCounted
## Queries that need live Godot input or presentation, rather than story state.
const FOCUS_CALLS := ["GetTooltip", "GetFocusRect", "ui.focus_coordinates", "ui.capture_focus", "ui.clear_capture_focus"]
const CALLS := FOCUS_CALLS + ["ui.pointer_position", "renpy.get_mouse_pos"]
var player
var tooltip
var tooltip_screens := []
var last_tooltip
var last_screens := []
var active_id := 0
var active_bounds := []
var using_pointer := false
var focus_rects := {}
var action_source: Control
var update_pending := false
var pointer := Vector2.INF
var held := false

func control_rect(control: Control) -> Array:
	var bounds: Rect2 = player.ui.get_global_transform().affine_inverse() * control.get_global_transform() * Rect2(Vector2.ZERO, control.size)
	return [roundi(bounds.position.x), roundi(bounds.position.y), roundi(bounds.size.x), roundi(bounds.size.y)]

func reset_focus() -> void:
	focus_rects.clear()
	tooltip = null
	tooltip_screens = []
	last_tooltip = null
	last_screens = []
	active_id = 0
	active_bounds = []
	held = false

func focused_control() -> Control:
	if not is_instance_valid(player.ui) or not player.is_inside_tree(): return null
	var viewport: Viewport = player.get_viewport()
	var source := action_source
	if not is_instance_valid(source):
		if player.screen_focus.pointer:
			source = viewport.gui_get_hovered_control()
			while source != null and source.focus_mode == Control.FOCUS_NONE and source.tooltip_text.is_empty() and not source.has_meta("rendot_tooltip"):
				source = source.get_parent() as Control
		else: source = viewport.gui_get_focus_owner()
	if source == null or not player.ui.is_ancestor_of(source) or not source.is_visible_in_tree(): return null
	if source is BaseButton and source.disabled: return null
	return source

func capture(kind: String, key) -> bool:
	if key == null:
		var changed := not focus_rects.is_empty()
		focus_rects.clear()
		return changed
	if kind == "ClearFocus" or kind == "ToggleFocus" and focus_rects.has(key):
		return focus_rects.erase(key)
	var source := focused_control()
	if source == null: return focus_rects.erase(key)
	focus_rects[key] = control_rect(source)
	return true

func focus_changed(control: Control) -> void:
	if not is_instance_valid(player.ui) or not player.ui.is_ancestor_of(control): return
	if not control.focus_exited.is_connected(request_pointer_update):
		control.focus_exited.connect(request_pointer_update)
	request_pointer_update()

func tooltip_changed(control: Control) -> void:
	if active_id == control.get_instance_id(): request_pointer_update()

func input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		held = event.pressed
		if not held: request_pointer_update()
	elif event is InputEventMouseMotion or using_pointer != player.screen_focus.pointer: request_pointer_update()

func invoke(name: String, args: Array, kwargs: Dictionary) -> Dictionary:
	if name in FOCUS_CALLS:
		var problem := preload("res://addons/rendot/language/call_contracts.gd").value_error(name, args, kwargs)
		if not problem.is_empty():
			player.vm.expressions.fail(problem)
			return {"handled": true, "value": null}
	match name:
		"ui.focus_coordinates":
			var source := focused_control()
			return {"handled": true, "value": control_rect(source) if source != null else [null, null, null, null]}
		"ui.capture_focus", "ui.clear_capture_focus":
			var key = args[0] if not args.is_empty() else kwargs.get("name", "default")
			if capture("CaptureFocus" if name == "ui.capture_focus" else "ClearFocus", key):
				player.invalidate_ui(["@pointer"])
			return {"handled": true, "value": null}
		"ui.is_selected", "ui.is_sensitive":
			var actions = preload("res://addons/rendot/presentation/native_ui/action_state.gd")
			return {"handled": true, "value": actions.sensitive(args[0], player) if name == "ui.is_sensitive" else actions.selected(args[0], player)}
		"ui.has_screen":
			return {"handled": true, "value": player.compiled.screens.has(args[0])}
		"ui.get_screen":
			var layer = args[1] if args.size() > 1 else kwargs.get("layer")
			var tag_only = args[2] if args.size() > 2 else kwargs.get("tag_only", false)
			var entry := showing(args[0], layer, tag_only)
			return {"handled": true, "value": entry.get("info")}
		"ui.get_screen_variable", "ui.set_screen_variable":
			var writing := name == "ui.set_screen_variable"
			var index := 2 if writing else 1
			var screen = args[index] if args.size() > index else kwargs.get("screen")
			var layer = args[index + 1] if args.size() > index + 1 else kwargs.get("layer")
			var entry := showing(screen, layer)
			if entry.is_empty() or not args[0] is String:
				player.vm.expressions.fail("A screen variable requires a visible screen and a name.")
				return {"handled": true}
			var locals: Dictionary = entry.state.locals
			if writing:
				var problem := preload("res://addons/rendot/runtime/state_actions.gd").write({"owner": locals, "key": args[0]}, args[1], player.vm.assignment_error)
				if not problem.is_empty(): player.vm.expressions.fail(problem)
				return {"handled": true, "value": null}
			if not locals.has(args[0]): player.vm.expressions.fail("Unknown screen variable: " + str(args[0]))
			return {"handled": true, "value": locals.get(args[0])}
		"GetFocusRect":
			var key = args[0] if not args.is_empty() else kwargs.get("name", "default")
			var rect = focus_rects.get(key)
			return {"handled": true, "value": rect.duplicate() if rect != null else null}
		"GetTooltip":
			var requested = kwargs.get("screen", args[0] if not args.is_empty() else null)
			var last = args[1] if args.size() > 1 else kwargs.get("last", false)
			var screens := last_screens if last else tooltip_screens
			var value = last_tooltip if last else tooltip
			return {"handled": true, "value": value if requested == null or requested in screens else null}
		"ui.pointer_position":
			var position: Vector2 = player.ui.get_local_mouse_position()
			return {"handled": true, "value": [int(position.x), int(position.y)]}
	return {"handled": false}

func showing(request, layer, tag_only := false) -> Dictionary:
	if layer not in [null, "screens"] or request == null: return {}
	var names: Array = request if request is Array else [request]
	var states: Dictionary = player.system_screens.states.duplicate()
	states.merge(player.vm.interaction_state.get("overlay_screens", {}), true)
	states.merge(player.vm.screens, true)
	var views := {}
	for view in player.ordered_screens(): views[view.screen_name] = view
	for by_tag in [true, false]:
		if not by_tag and tag_only: break
		for candidate in names:
			if not candidate is String: continue
			for key in states:
				var state: Dictionary = states[key]
				var tag = state.get("tag")
				if tag == null or tag == "": tag = key
				if (tag if by_tag else key) != candidate: continue
				var order: int = views[key].z_index if views.has(key) else 0
				return {"state": state, "info": {"name": [key], "layer": "screens", "tag": tag, "zorder": order}}
	return {}

func request_pointer_update() -> void:
	if update_pending: return
	update_pending = true
	call_deferred("update_pointer")

func update_pointer() -> void:
	update_pending = false
	if not is_instance_valid(player) or not player.is_inside_tree(): return
	if held: return # A live press or slider drag must keep its receiving Control.
	using_pointer = player.screen_focus.pointer
	var control := focused_control()
	var value
	var screens := []
	var bounds := []
	var id := 0
	if control != null:
		id = control.get_instance_id()
		bounds = control_rect(control)
		if control.has_meta("rendot_tooltip"): value = control.get_meta("rendot_tooltip")
		elif not control.tooltip_text.is_empty(): value = control.tooltip_text
		if not control.tree_exiting.is_connected(request_pointer_update):
			control.tree_exiting.connect(request_pointer_update, CONNECT_ONE_SHOT)
		var view = control
		while view != null and not view.has_meta("rendot_screen"): view = view.get_parent()
		if view != null:
			screens.append(view.get_meta("rendot_screen"))
			var tag = view.state.get("tag", view.screen_tag)
			if tag != null and tag != "": screens.append(tag)
	var position: Vector2 = player.ui.get_local_mouse_position()
	var changed: bool = id != active_id or bounds != active_bounds or screens != tooltip_screens or typeof(value) != typeof(tooltip) or value != tooltip
	if changed:
		active_id = id
		active_bounds = bounds
		tooltip = value
		tooltip_screens = screens
		if value != null:
			last_tooltip = value
			last_screens = screens
			focus_rects.tooltip = bounds
		else: focus_rects.erase("tooltip")
	if changed or position != pointer:
		pointer = position
		player.invalidate_ui(["@pointer"])
