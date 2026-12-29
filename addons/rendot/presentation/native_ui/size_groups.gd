@tool
extends Node
## Shared minimum widths for visible windows and buttons in one viewport.
var members: Array[WeakRef] = []

static func attach(layout: Node) -> void:
	var viewport := layout.get_viewport()
	var coordinator := viewport.get_node_or_null("_RenDotSizeGroups")
	if coordinator == null:
		coordinator = load("res://addons/rendot/presentation/native_ui/size_groups.gd").new()
		coordinator.name = "_RenDotSizeGroups"
		viewport.add_child(coordinator)
	if not coordinator.members.any(func(reference): return reference.get_ref() == layout): coordinator.members.append(weakref(layout))
	coordinator.set_process(true)

func _process(_delta: float) -> void:
	var widths := {}
	var alive: Array[WeakRef] = []
	for reference in members:
		var layout = reference.get_ref()
		if layout == null or not layout.is_inside_tree() or layout.get_viewport() != get_parent(): continue
		alive.append(reference)
		var control := layout.get_parent() as Control
		var group = layout.properties.get("size_group")
		if group is String and not group.is_empty() and control.is_visible_in_tree():
			widths[group] = maxf(widths.get(group, 0), layout.unscaled_natural(control, false).x)
	members = alive
	for reference in members:
		var layout = reference.get_ref()
		var group = layout.properties.get("size_group")
		var width: float = widths.get(group, 0) if group is String else 0
		if not is_equal_approx(layout.group_minimum, width):
			layout.group_minimum = width
			layout.invalidate()
	if members.is_empty(): set_process(false)
