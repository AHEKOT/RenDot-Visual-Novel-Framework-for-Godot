@tool
extends Button
## A source button's child displayable contributes to its clickable rectangle.
## Decorative child controls remain mouse-transparent; Button owns the activation.
func _init() -> void:
	child_entered_tree.connect(watch_child)
	resized.connect(layout_content)
func watch_child(child: Node) -> void:
	if not child is Control: return
	child.minimum_size_changed.connect(func(): update_minimum_size(); call_deferred("layout_content"))
	update_minimum_size()
	call_deferred("layout_content")
func _get_minimum_size() -> Vector2:
	var minimum := Vector2.ZERO
	for child in get_children():
		if child is Control and child.visible: minimum = minimum.max(child.get_combined_minimum_size())
	return minimum
func layout_content() -> void:
	# Built-in Button sizing takes precedence over Control's virtual minimum.
	# Publish the child extent explicitly so parent Containers see the hit area.
	var extent := Vector2.ZERO
	for child in get_children():
		if child is Control and child.visible: extent = extent.max(child.get_combined_minimum_size())
	custom_minimum_size = custom_minimum_size.max(extent)
	for child in get_children():
		if child is Control:
			child.size = size.max(child.get_combined_minimum_size())
