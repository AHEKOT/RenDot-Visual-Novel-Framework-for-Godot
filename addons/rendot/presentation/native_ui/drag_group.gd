@tool
extends "res://addons/rendot/presentation/native_ui/container.gd"
## A shared coordinate system for draggable controls and drop targets.
@export_range(0, 10000000, 1, "or_greater") var min_overlap := 0

func configure_overlap(value, screen) -> void:
	if not value is int or value < 0:
		screen.binding_failure("Drag group min_overlap requires a nonnegative integer.")
		return
	min_overlap = value

func get_child_by_name(identifier):
	for child in controls():
		if child.has_method("resolve_drag_position") and is_same(child.drag_name, identifier): return child
	return null

func drop_target(members: Array, pointer: Vector2, mouse_drop: bool):
	var best
	var area := 0.0
	for target in controls():
		if not target.has_method("resolve_drag_position") or target in members or not target.droppable: continue
		var bounds := Rect2(target.position, target.size)
		if mouse_drop:
			if bounds.has_point(pointer) and target.allows_drop(members): return target
			continue
		var overlap := 0.0
		for member in members:
			overlap = maxf(overlap, bounds.intersection(Rect2(member.position, member.size)).get_area())
		if overlap > 0 and overlap >= min_overlap and overlap >= area and target.allows_drop(members):
			best = target
			area = overlap
	return best
