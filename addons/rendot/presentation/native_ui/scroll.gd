@tool
extends RefCounted
## Only the active native screen owns the widget ID namespace.
const Calls = preload("res://addons/rendot/runtime/scroll_values.gd")

static func screen_for(source: Node, name: String) -> Node:
	var screen: Node
	while is_instance_valid(source):
		if source.has_method("bind_action") and "screen_name" in source:
			if source.screen_name != name: break
			screen = source
		source = source.get_parent()
	return screen

static func find(screen: Node, id: String, before: Control = null) -> Control:
	if screen == null: return null
	for widget in screen.find_children("*", "Control", true, false):
		if widget == before: break
		if widget.get_meta("rendot_id", "") != id or widget.is_queued_for_deletion(): continue
		if screen_for(widget, screen.screen_name) == screen: return widget
	return null

static func resolve(control: Range, host, value: Dictionary) -> Range:
	var id: String = value.args[0] if not value.args.is_empty() else value.kwargs.viewport
	var target := find(screen_for(host, host.screen_name), id, control)
	if not target is ScrollContainer:
		host.binding_failure("%s requires an earlier viewport or vpgrid with id '%s' on this screen." % [value.constructor, id])
		return null
	return target.get_h_scroll_bar() if value.constructor == "XScrollValue" else target.get_v_scroll_bar()

static func axis(widget: Control, direction: String) -> Range:
	if widget is ScrollContainer:
		if direction.begins_with("horizontal "): return widget.get_h_scroll_bar()
		if direction.begins_with("vertical "): return widget.get_v_scroll_bar()
	elif widget is Range and direction in ["increase", "decrease"]: return widget
	return null

static func limits(bar: Range) -> int:
	return int(bar.value > bar.min_value) + 2 * int(bar.value < bar.max_value - bar.page)

static func sensitive(action: Dictionary, host) -> bool:
	if host == null: return false
	var options := Calls.options(action.args, action.kwargs)
	var screen := screen_for(host, host.screen_name)
	var bar := axis(find(screen, options.id), options.direction)
	if bar == null: return false
	if not bar.has_meta("rendot_scroll_limits"):
		bar.set_meta("rendot_scroll_limits", limits(bar))
		var refresh := func(_amount = null):
			if not is_instance_valid(screen) or not is_instance_valid(bar): return
			var available := limits(bar)
			if available == bar.get_meta("rendot_scroll_limits"): return
			bar.set_meta("rendot_scroll_limits", available)
			screen.invalidate()
		bar.changed.connect(refresh)
		bar.value_changed.connect(refresh)
	return bool(limits(bar) & (2 if options.direction.ends_with("increase") else 1))

static func step(bar: Range) -> float:
	if bar is ScrollBar and bar.custom_step > 0: return bar.custom_step
	var binding := bar.get_node_or_null("ValueBinding")
	if binding != null and "key_step" in binding: return binding.key_step
	return bar.page / 10.0 if bar.page > 0 else maxf(bar.step, 1.0)

static func action_screen(player, name: String) -> Node:
	var screen := screen_for(player.screen_services.action_source, name)
	if screen == null:
		for candidate in player.ordered_screens():
			if candidate.screen_name == name:
				return candidate
	return screen

static func perform(player, action: Dictionary, name: String) -> void:
	var issue := Calls.value_error("Scroll", action.args, action.kwargs)
	if not issue.is_empty():
		player.vm.abort(issue)
		return
	var options := Calls.options(action.args, action.kwargs)
	var screen := action_screen(player, name)
	var widget := find(screen, options.id)
	if widget == null: return
	var bar := axis(widget, options.direction)
	if bar == null:
		player.vm.abort("Scroll direction does not match widget '" + options.id + "'.")
		return
	var distance: float = float(options.amount) if not options.amount is String else step(bar) if options.amount == "step" else bar.page
	if options.direction.ends_with("decrease"): distance = -distance
	var goal := clampf(bar.value + distance, bar.min_value, maxf(bar.min_value, bar.max_value - bar.page))
	if bar.has_meta("rendot_scroll_animation"):
		var old := bar.get_meta("rendot_scroll_animation") as Tween
		if old != null and old.is_valid(): old.kill()
		bar.remove_meta("rendot_scroll_animation")
	if options.delay > 0 and bar.is_inside_tree():
		var tween := bar.create_tween()
		tween.tween_property(bar, "value", goal, float(options.delay))
		bar.set_meta("rendot_scroll_animation", tween)
	else:
		bar.value = goal
