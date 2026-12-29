extends Control
## Re-evaluate source conditions at interaction boundaries, preserving unchanged children.
var player
var descriptor: Dictionary
var depth := 0
var missing_kind: StringName
var selected = null
var initialized := false
var preview := false
func _ready() -> void:
	if not preview: player.vm.presented.connect(on_interaction)
func on_interaction(_waiting: Dictionary) -> void:
	refresh()
func refresh() -> void:
	if preview: return
	var next = player.select_condition(descriptor)
	if initialized and next == selected: return
	initialized = true
	selected = next
	for child in get_children(): remove_child(child); child.queue_free()
	var visual: Control = player.displayable(selected, depth + 1, missing_kind)
	if visual == null: return
	add_child(visual)
	size = visual.size
	mouse_filter = Control.MOUSE_FILTER_IGNORE
