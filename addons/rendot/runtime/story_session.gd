class_name RenDotStorySession
extends Node
## Optional entry/exit controller for a story embedded in an ordinary Godot game.
const API = preload("res://addons/rendot/language/native_api.gd")
const Player = preload("res://addons/rendot/runtime/program_player.gd")
const StoryInput = preload("res://addons/rendot/runtime/story_input.gd")
const LEASE := &"rendot_story_session_owner"
const INPUT_CALLBACKS := {
	"set_process_input": "is_processing_input",
	"set_process_unhandled_input": "is_processing_unhandled_input",
	"set_process_unhandled_key_input": "is_processing_unhandled_key_input",
	"set_process_shortcut_input": "is_processing_shortcut_input",
}
@export_node_path("Control") var player_path: NodePath
@export var paused_roots: Array[NodePath] = []
@export var input_roots: Array[NodePath] = []
@export var hidden_roots: Array[NodePath] = []
signal entered(label: String)
signal exited(outcome: Dictionary)
var player: Player
var active: Ticket
var _active_player: Player
var _paused: Dictionary = {}
var _input: Dictionary = {}
var _claimed: Dictionary = {}
var _hidden: Array = []
var _roots: Array[Node] = []
var _input_roots: Array[Node] = []
var _focus: WeakRef
var _completing := false

class Ticket extends RefCounted:
	signal finished(outcome: Dictionary)
	var done := false
	var outcome: Dictionary = {}
	func resolve(status: String, value = null, error := "") -> void:
		if done: return
		done = true
		outcome = {"status": status, "value": value, "error": error}
		finished.emit(outcome.duplicate(true))
	func wait() -> Dictionary:
		if not done: await finished
		return outcome.duplicate(true)

func begin(label: String, args: Array = [], kwargs: Dictionary = {}, variables: Dictionary = {}, context: Dictionary = {}) -> Ticket:
	var ticket := Ticket.new()
	var problem := _entry_error(label, args, kwargs, variables)
	if not problem.is_empty(): ticket.resolve("failed", null, problem); return ticket
	var paused: Array[Node] = []
	var inputs: Array[Node] = []
	var paused_seen := {}
	var input_seen := {}
	var hidden: Array[CanvasItem] = []
	for path in paused_roots:
		var node := get_node_or_null(path)
		if node == null or node == self or node.is_ancestor_of(self) or node == player or node.is_ancestor_of(player) or player.is_ancestor_of(node):
			ticket.resolve("failed", null, "Paused roots must exist and exclude the session and story player."); return ticket
		_collect(node, paused, paused_seen)
	for path in input_roots:
		var node := get_node_or_null(path)
		if node == null or node == self or node.is_ancestor_of(self) or node == player or node.is_ancestor_of(player) or player.is_ancestor_of(node):
			ticket.resolve("failed", null, "Input roots must exist and exclude the session and story player."); return ticket
		_collect(node, inputs, input_seen)
	for path in hidden_roots:
		var node := get_node_or_null(path) as CanvasItem
		if node == null or node == player or node.is_ancestor_of(player) or player.is_ancestor_of(node):
			ticket.resolve("failed", null, "Hidden roots must be CanvasItems outside the story player."); return ticket
		if node not in hidden: hidden.append(node)
	var requested := paused + inputs + hidden
	for node in requested:
		if node.has_meta(LEASE) or node.has_meta(StoryInput.OWNER): ticket.resolve("failed", null, "A requested world node belongs to another story session."); return ticket
	active = ticket
	var session_player := player
	_active_player = session_player
	_claim(session_player)
	# Focus and visibility signals can start another session synchronously.
	for node in requested: _claim(node)
	session_player.tree_exiting.connect(_player_exiting)
	var focused := session_player.get_viewport().gui_get_focus_owner()
	_focus = weakref(focused) if focused != null else null
	_roots.assign(paused_roots.map(func(path): return get_node(path)))
	_input_roots.assign(input_roots.map(func(path): return get_node(path)))
	get_tree().node_added.connect(_node_added)
	if focused != null: focused.release_focus()
	if active != ticket: return ticket
	for node in paused:
		if not is_instance_valid(node) or not node.is_inside_tree(): continue
		_pause(node)
		if active != ticket: return ticket
	for node in inputs:
		if not is_instance_valid(node) or not node.is_inside_tree(): continue
		_block_input(node)
		if active != ticket: return ticket
	for node in hidden:
		if not is_instance_valid(node) or not node.is_inside_tree(): continue
		_hidden.append({"node": weakref(node), "visible": node.visible})
		node.hide()
		if active != ticket: return ticket
	session_player.story_ended.connect(_story_ended)
	session_player.vm.failed.connect(_failed)
	session_player.exit_requested.connect(cancel)
	session_player.vm.start_variables = variables.duplicate(true)
	session_player.vm.host_context = context.duplicate()
	# Start after the triggering input event has finished dispatching.
	get_viewport().set_input_as_handled()
	call_deferred("_start", ticket, label, args.duplicate(true), kwargs.duplicate(true))
	return ticket

func run(label: String, args: Array = [], kwargs: Dictionary = {}, variables: Dictionary = {}, context: Dictionary = {}) -> Dictionary:
	return await begin(label, args, kwargs, variables, context).wait()

func cancel() -> bool:
	if active == null: return false
	_complete("cancelled", null, "", true)
	return true

func _entry_error(label: String, args: Array, kwargs: Dictionary, variables: Dictionary) -> String:
	if active != null or _completing: return "A story session is already active."
	if not is_inside_tree(): return "Add the story session to the scene tree before entering."
	if not is_instance_valid(player): player = get_node_or_null(player_path) as Player
	if player == null or not player.is_inside_tree() or not player.is_node_ready() or not player.embedded: return "Story sessions require a ready embedded ProgramPlayer."
	if player.has_meta(LEASE): return "The story player belongs to another story session."
	if player.vm.running or player._story_active: return "The story player is already running."
	if not player.compiled.get("errors", []).is_empty(): return "Resolve the story's build errors before entering."
	if player.vm.label_address(label) < 0: return "Unknown story entry label: " + label
	if not API.state_value_valid([args, kwargs, variables]): return "Story arguments and variables require finite serializable data. Use context for native objects."
	for key in variables:
		if not key.is_valid_identifier() or key in ["persistent", "store", "config", "gui", "renpy", "preferences", "main_menu", "_return"]: return "Invalid or reserved story entry variable: " + key
		var problem: String = player.vm.assignment_error(player.vm.variables, key, variables[key])
		if not problem.is_empty(): return problem
	return ""

func _collect(node: Node, collected: Array[Node], seen: Dictionary) -> void:
	var id := node.get_instance_id()
	if seen.has(id): return
	seen[id] = true
	collected.append(node)
	for child in node.get_children(true): _collect(child, collected, seen)

func _claim(node: Node) -> void:
	if _claimed.has(node.get_instance_id()): return
	_claimed[node.get_instance_id()] = weakref(node)
	node.set_meta(LEASE, get_instance_id())

func _pause(node: Node) -> void:
	if _paused.has(node.get_instance_id()): return
	var record := {"node": weakref(node)}
	_paused[node.get_instance_id()] = record
	_claim(node)
	if node.is_node_ready(): _apply_pause(record.node, active)
	else:
		record["ready"] = _apply_pause.bind(record.node, active)
		node.ready.connect(record.ready, CONNECT_ONE_SHOT)

func _apply_pause(reference: WeakRef, ticket: Ticket) -> void:
	var node: Node = reference.get_ref()
	if node == null or active != ticket: return
	var record: Dictionary = _paused[node.get_instance_id()]
	record["mode"] = node.process_mode
	if node is RigidBody2D or node is RigidBody3D:
		record["freeze"] = node.freeze
		node.freeze = true
	if active == ticket: node.process_mode = Node.PROCESS_MODE_DISABLED

func _block_input(node: Node) -> void:
	if _input.has(node.get_instance_id()): return
	var record := {"node": weakref(node)}
	_input[node.get_instance_id()] = record
	_claim(node)
	node.set_meta(StoryInput.OWNER, get_instance_id())
	if node.is_node_ready(): _apply_input(record.node, active)
	else:
		# Godot automatically enables overridden input callbacks immediately before Ready.
		record["ready"] = _apply_input.bind(record.node, active)
		node.ready.connect(record.ready, CONNECT_ONE_SHOT)

func _apply_input(reference: WeakRef, ticket: Ticket) -> void:
	var node: Node = reference.get_ref()
	if node == null or active != ticket: return
	var record: Dictionary = _input[node.get_instance_id()]
	record["callbacks"] = {}
	for setter in INPUT_CALLBACKS: record.callbacks[setter] = node.call(INPUT_CALLBACKS[setter])
	record["properties"] = {}
	var applied := {}
	if node is Control: applied = {"mouse_filter": Control.MOUSE_FILTER_IGNORE, "focus_mode": Control.FOCUS_NONE}
	elif node is CollisionObject2D: applied = {"input_pickable": false}
	elif node is CollisionObject3D: applied = {"input_ray_pickable": false}
	record["applied"] = applied
	for property in applied: record.properties[property] = node.get(property)
	for setter in INPUT_CALLBACKS:
		node.call(setter, false)
		if active != ticket: return
	for property in applied:
		node.set(property, applied[property])
		if active != ticket: return

func _node_added(node: Node) -> void:
	if active == null: return
	var pause_node := _roots.any(func(root_node): return is_instance_valid(root_node) and root_node.is_ancestor_of(node))
	var input_node := _input_roots.any(func(root_node): return is_instance_valid(root_node) and root_node.is_ancestor_of(node))
	if not pause_node and not input_node: return
	if node.get_meta(LEASE, get_instance_id()) != get_instance_id() or node.get_meta(StoryInput.OWNER, get_instance_id()) != get_instance_id():
		_failed("A node entering the controlled world belongs to another story session."); return
	var ticket := active
	if pause_node: _pause(node)
	if input_node and active == ticket: _block_input(node)

func _start(ticket: Ticket, label: String, args: Array, kwargs: Dictionary) -> void:
	if active != ticket: return
	entered.emit(label)
	if active == ticket: _active_player.start_game(label, args, kwargs)

func _story_ended(value) -> void:
	if active != null: _complete("completed", value)

func _failed(message: String) -> void:
	if active != null: _complete("failed", null, message, true)

func _player_exiting() -> void:
	if active != null: _complete("cancelled", null, "Story player left the scene tree.", false)

func _complete(status: String, value = null, error := "", stop_player := false) -> void:
	var ticket := active
	_completing = true
	active = null
	var session_player := _active_player
	_active_player = null
	if get_tree() != null and get_tree().node_added.is_connected(_node_added): get_tree().node_added.disconnect(_node_added)
	if is_instance_valid(session_player):
		session_player.tree_exiting.disconnect(_player_exiting)
		if session_player.story_ended.is_connected(_story_ended): session_player.story_ended.disconnect(_story_ended)
		if session_player.vm.failed.is_connected(_failed): session_player.vm.failed.disconnect(_failed)
		if session_player.exit_requested.is_connected(cancel): session_player.exit_requested.disconnect(cancel)
		session_player.vm.host_context.clear()
		session_player.vm.start_variables.clear()
		if stop_player and session_player.is_inside_tree():
			session_player.modal.hide()
			session_player.confirmation.cancel()
			session_player.cancel_session()
		elif status != "completed": session_player.vm.running = false
	for record in _paused.values():
		var node = record.node.get_ref()
		if node == null or node.get_meta(LEASE, 0) != get_instance_id(): continue
		if record.has("ready") and node.ready.is_connected(record.ready): node.ready.disconnect(record.ready)
		if record.has("freeze") and node.freeze: node.freeze = record.freeze
		if record.has("mode") and node.process_mode == Node.PROCESS_MODE_DISABLED: node.process_mode = record.mode
	for record in _input.values():
		var node = record.node.get_ref()
		if node == null: continue
		if record.has("ready") and node.ready.is_connected(record.ready): node.ready.disconnect(record.ready)
		if node.get_meta(StoryInput.OWNER, 0) == get_instance_id(): node.remove_meta(StoryInput.OWNER)
		if node.get_meta(LEASE, 0) != get_instance_id(): continue
		for setter in record.get("callbacks", {}):
			if not node.call(INPUT_CALLBACKS[setter]): node.call(setter, record.callbacks[setter])
		for property in record.get("properties", {}):
			if node.get(property) == record.applied[property]: node.set(property, record.properties[property])
	for record in _hidden:
		var node = record.node.get_ref()
		if node == null or node.get_meta(LEASE, 0) != get_instance_id(): continue
		if not node.visible: node.visible = record.visible
	for reference in _claimed.values():
		var node = reference.get_ref()
		if node != null and node.get_meta(LEASE, 0) == get_instance_id(): node.remove_meta(LEASE)
	_paused.clear(); _input.clear(); _claimed.clear(); _hidden.clear(); _roots.clear(); _input_roots.clear()
	var focus := _focus
	_focus = null
	if focus != null:
		var focused: Control = focus.get_ref()
		if focused != null and focused.is_inside_tree() and focused.is_visible_in_tree() and focused.can_process():
			var current := focused.get_viewport().gui_get_focus_owner()
			if current == null or (is_instance_valid(session_player) and (current == session_player or session_player.is_ancestor_of(current))):
				focused.grab_focus()
	if is_inside_tree(): get_viewport().set_input_as_handled()
	var outcome := {"status": status, "value": value, "error": error}
	_completing = false
	exited.emit(outcome.duplicate(true))
	ticket.resolve(status, value, error)

func _exit_tree() -> void:
	if active != null: _complete("cancelled", null, "Story session left the scene tree.", true)
