@tool
extends EditorDebuggerPlugin
signal source_requested(path: String, line: int, source_hash: String)
signal state_received(session_id: int, state: Dictionary)
signal live_script_result(session_id: int, result: Dictionary)
signal mcp_result(session_id: int, result: Dictionary)
signal watches_changed(paths: Array)
var panels := {}
var breakpoints := {}
var watches: Array = []
var pending_continue := {}
var data_panel: VBoxContainer

func _has_capture(capture: String) -> bool: return capture == "rendot"

func _setup_session(session_id: int) -> void:
	var panel := preload("res://addons/rendot/editor/playtest_panel.gd").new()
	panel.name = "RenDot"
	get_session(session_id).add_session_tab(panel)
	panel.watch_field.text = ", ".join(watches)
	panels[session_id] = panel
	panel.command.connect(send_command.bind(session_id))
	panel.source_requested.connect(func(path, line, source_hash): source_requested.emit(path, line, source_hash))
	panel.watches_changed.connect(func(paths): watches = paths; sync_settings(); watches_changed.emit(paths))
	var session := get_session(session_id)
	session.started.connect(func():
		if is_instance_valid(data_panel): data_panel.session_started(session_id))
	session.stopped.connect(func():
		if is_instance_valid(panel): panel.stopped()
		pending_continue.erase(session_id)
		state_received.emit(session_id, {})
		if is_instance_valid(data_panel): data_panel.session_stopped(session_id))
	session.breaked.connect(func(_can_debug):
		if pending_continue.erase(session_id): continue_session.call_deferred(session_id))

func continue_session(session_id: int) -> void:
	if get_session(session_id).is_active() and get_session(session_id).is_breaked(): get_session(session_id).send_message("continue", [])

func _capture(message: String, data: Array, session_id: int) -> bool:
	if message not in ["rendot:hello", "rendot:state", "rendot:data", "rendot:data_result", "rendot:live_result", "rendot:mcp_result"]: return false
	if data.size() != 1 or not data[0] is Dictionary or not data[0].get("player") is String or not panels.has(session_id): return true
	var panel = panels[session_id]
	if message == "rendot:hello":
		if not data[0].get("root") is String or not data[0].get("sources") is Dictionary: return true
		panel.register_player(data[0]); sync_settings()
		if is_instance_valid(data_panel): data_panel.register_player(session_id, data[0])
	elif message == "rendot:state":
		var state: Dictionary = data[0]
		panel.update_state(state)
		var player: Dictionary = panel.players.get(state.player, {})
		var file: String = state.get("file", "")
		state_received.emit(session_id, {
			"player": state.player,
			"status": state.get("status", ""),
			"path": str(player.get("root", "")).path_join(file).simplify_path(),
			"root": player.get("root", ""),
			"file": file,
			"line": int(state.get("line", 0)),
			"source_hash": player.get("sources", {}).get(file, ""),
			"sources": player.get("sources", {}),
			"label": state.get("label", ""),
			"from_label": state.get("from_label", ""),
			"anchor": state.get("anchor", ""),
		})
		if is_instance_valid(data_panel): data_panel.update_state(session_id, data[0])
	elif message == "rendot:live_result":
		var result: Dictionary = data[0]
		if result.get("sources") is Dictionary and panel.players.has(result.player):
			panel.players[result.player].sources = result.sources
			sync_settings()
		live_script_result.emit(session_id, result)
	elif message == "rendot:mcp_result":
		mcp_result.emit(session_id, data[0])
	elif is_instance_valid(data_panel):
		data_panel.receive_data(session_id, message, data[0])
	return true

func send_live_script(session_id: int, player: String, request: String) -> bool:
	var session := get_session(session_id)
	if not session.is_active(): return false
	session.send_message("rendot:command", [player, "live_script", request])
	return true

func send_data_command(session_id: int, player: String, action: String, data: Dictionary) -> void:
	var session := get_session(session_id)
	if session.is_active(): session.send_message("rendot:command", [player, action, data])

func sync_settings() -> void:
	for id in panels:
		if not get_session(id).is_active(): continue
		for player in panels[id].players:
			get_session(id).send_message("rendot:command", [player, "settings", {"breakpoints": breakpoints, "watches": watches}])

func send_command(action: String, session_id: int) -> void:
	var panel = panels[session_id]
	send_player_command(action, session_id, panel.selected_player())

func send_player_command(action: String, session_id: int, player: String) -> void:
	if not get_session(session_id).is_active(): return
	var panel = panels[session_id]
	if not panel.players.has(player): return
	get_session(session_id).send_message("rendot:command", [player, action, null])
	if action in ["step", "continue"]:
		if get_session(session_id).is_breaked(): get_session(session_id).send_message("continue", [])
		elif panel.players[player].get("state", {}).get("status") == "Paused": pending_continue[session_id] = true
