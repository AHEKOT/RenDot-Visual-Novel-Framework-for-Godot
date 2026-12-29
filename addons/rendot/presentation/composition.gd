@tool
extends Control
## Native child actors keep their own appearance and saved state.
const API = preload("res://addons/rendot/language/native_api.gd")

func owners_for(method: String, node: Node = null) -> Array:
	if node == null: node = self
	var result := []
	for child in node.get_children():
		if child.has_method(method): result.append(child)
		else: result.append_array(owners_for(method, child))
	return result

func refresh_story(context: Dictionary) -> String:
	var issue := composition_issue(self)
	if not issue.is_empty(): return issue
	for actor in owners_for("refresh_story"):
		var problem = actor.refresh_story(context)
		if problem is String and not problem.is_empty(): return problem
	return ""

func composition_issue(node: Node) -> String:
	for child in node.get_children():
		var issue: String = child.composition_error() if child.has_method("composition_error") else ""
		if not issue.is_empty(): return str(get_path_to(child)) + ": " + issue
		issue = composition_issue(child)
		if not issue.is_empty(): return issue
	return ""

func capture_actor_state() -> Dictionary:
	var result := {}
	for actor in owners_for("capture_actor_state"): result[str(get_path_to(actor))] = actor.capture_actor_state()
	return result if API.state_value_valid(result) else {}

func restore_actor_state(state: Dictionary) -> bool:
	var actors := {}
	for actor in owners_for("restore_actor_state"): actors[str(get_path_to(actor))] = actor
	if not API.state_value_valid(state) or state.keys().any(func(path): return not actors.has(path) or not state[path] is Dictionary): return false
	for path in state:
		if not actors[path].restore_actor_state(state[path]): return false
	return true
