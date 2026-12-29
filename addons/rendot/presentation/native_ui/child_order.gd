@tool
extends RefCounted
## Keep logical layout order independent from native drawing and input order.
const REVERSED := &"rendot_reversed_children"

static func eligible(node: Node) -> bool:
	return node is Control and not node.get_meta("rendot_background", false) and not node.get_meta("rendot_decoration", false) and not node.get_meta("rendot_repeat_anchor", false)

static func children(node: Node) -> Array:
	var ordered: Array = node.get_children()
	if node.get_meta(REVERSED, false): ordered = reversed_controls(ordered)
	return ordered

static func reversed_controls(nodes: Array) -> Array:
	var controls: Array = nodes.filter(eligible)
	var result := nodes.duplicate()
	for index in result.size():
		if eligible(result[index]): result[index] = controls.pop_back()
	return result

static func set_children(node: Node, ordered: Array) -> void:
	for index in ordered.size():
		if ordered[index].get_index() != index: node.move_child(ordered[index], index)

static func add_child(node: Node, child: Node) -> void:
	var ordered := children(node)
	ordered.append(child)
	node.add_child(child)
	if node.get_meta(REVERSED, false): set_children(node, reversed_controls(ordered))
	apply(child, bool(node.get_meta(REVERSED, false)) if child.has_method("controls") and child.get("layout_transparent") == true else false)

static func move_child(node: Node, child: Node, index: int) -> void:
	if not node.get_meta(REVERSED, false) and child.get_parent() == node and child.get_index() == index: return
	var ordered := children(node)
	if ordered.find(child) == index: return
	ordered.erase(child)
	ordered.insert(mini(index, ordered.size()), child)
	set_children(node, reversed_controls(ordered) if node.get_meta(REVERSED, false) else ordered)

static func apply(node: Node, inherited := false) -> void:
	var container := node.has_method("controls")
	var transparent: bool = container and node.get("layout_transparent") == true
	var reverse: bool = inherited if transparent else container and node.get("order_reverse") == true
	for child in children(node):
		apply(child, reverse if child.has_method("controls") and child.get("layout_transparent") == true else false)
	if reverse != bool(node.get_meta(REVERSED, false)):
		var ordered: Array = reversed_controls(node.get_children())
		node.set_meta(REVERSED, reverse)
		set_children(node, ordered)
