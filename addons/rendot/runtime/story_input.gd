extends RefCounted
## Cooperative gate for host controllers that poll Godot's global Input state.
const OWNER := &"rendot_story_input_owner"

static func allowed(node: Node) -> bool:
	if not is_instance_valid(node): return false
	while node != null:
		if node.has_meta(OWNER): return false
		node = node.get_parent()
	return true
