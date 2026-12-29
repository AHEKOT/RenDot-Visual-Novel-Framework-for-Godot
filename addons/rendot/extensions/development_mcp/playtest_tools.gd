@tool
extends RefCounted

const Tool = preload("res://addons/rendot/extensions/localization_mcp/agent.gd")
const Model = preload("res://addons/rendot/editor/project_model.gd")
const Service = preload("res://addons/rendot/editor/project_service.gd")
const DebugLaunch = preload("res://addons/rendot/runtime/debug_launch.gd")
const ScriptTools = preload("res://addons/rendot/extensions/development_mcp/script_tools.gd")
const REQUEST := "res://.godot/rendot-mcp-playtest.json"
const SCENE := "res://addons/rendot/extensions/development_mcp/playtest_launch.tscn"

var debugger: EditorDebuggerPlugin
var workspace: Control
var scripts: ScriptTools
var launch_id := ""
var launch_pending := false
var next_request := 0
var pending := {}

func _init(bridge: EditorDebuggerPlugin, panel: Control, story: ScriptTools) -> void:
	debugger = bridge
	workspace = panel
	scripts = story
	debugger.mcp_result.connect(receive)

static func definitions() -> Array[Dictionary]:
	var string := {"type": "string"}
	var integer := {"type": "integer"}
	var target := {"action": string, "session": integer, "player": string, "feature": string, "args": {"type": "object"}}
	return [
		Tool.tool("rendot_playtest_start", "Start one muted, isolated Godot playtest at a RenDot label, exact compiled file/line, instruction or screen. Poll playtest inspect to locate its player.", {"entry": {"type": "object"}}, [], false),
		Tool.tool("rendot_playtest_inspect", "List running RenDot players or inspect a specific session: snapshot, screenshot, features or a read-only registered feature. Snapshot can read comma-separated watch paths.", target.merged({"watches": string}), ["action"], true),
		Tool.tool("rendot_playtest_control", "Control a specific RenDot session. Actions: pause, step, continue, advance, choose, breakpoint, stop or feature. Dialogue input needs the current interaction token; a breakpoint needs a relative compiled file, line and enabled flag.", target.merged({"interaction": string, "index": integer, "file": string, "line": integer, "enabled": {"type": "boolean"}}), ["action", "session", "player"], false),
		Tool.tool("rendot_story_check_status", "Read the progress and paged label coverage of the isolated Story Board check.", {"offset": integer, "limit": integer}, [], true),
		Tool.tool("rendot_story_check_control", "Start or cancel an isolated Story Board check. An optional ending target limits the check.", {"action": {"enum": ["start", "cancel"]}, "ending": string}, ["action"], false),
	]

func dispatch(name: String, args: Dictionary) -> Dictionary:
	if name == "rendot_playtest_start": return await start(args)
	if name == "rendot_story_check_status": return check_status(args)
	if name == "rendot_story_check_control": return await control_check(args)
	var action := str(args.get("action", ""))
	var active := sessions()
	if name == "rendot_playtest_inspect" and action == "list":
		return {"players": active, "launch_id": launch_id, "editor_playing": EditorInterface.is_playing_scene()}
	var session := int(args.get("session", -1))
	var player := str(args.get("player", ""))
	var match_player := active.filter(func(item): return item.session == session and item.player == player)
	if match_player.is_empty(): return ScriptTools.problem("NO_SESSION", "Select an active session and player from playtest inspect list.")
	if name == "rendot_playtest_inspect":
		if action not in ["snapshot", "screenshot", "features", "feature"]:
			return ScriptTools.problem("INVALID_ACTION", "Choose a read-only playtest inspection.")
		return await request(session, player, {"action": action, "feature": args.get("feature"), "args": args.get("args", {}), "watches": args.get("watches", ""), "read_only": true})
	if action == "stop":
		if launch_id.is_empty() or match_player[0].launch_id != launch_id:
			return ScriptTools.problem("NOT_OWNED", "Stop the existing playtest using its original launcher.")
		EditorInterface.stop_playing_scene()
		return {"status": "stopping"}
	if action in ["pause", "step", "continue"]:
		debugger.send_player_command(action, session, player)
		return {"status": "requested", "action": action}
	if action not in ["advance", "choose", "feature", "breakpoint"]:
		return ScriptTools.problem("INVALID_ACTION", "Choose a supported RenDot playtest action.")
	return await request(session, player, {"action": action, "interaction": args.get("interaction"), "index": args.get("index"),
		"feature": args.get("feature"), "args": args.get("args", {}), "file": args.get("file"), "line": args.get("line"),
		"enabled": args.get("enabled"), "read_only": false})

func start(args: Dictionary) -> Dictionary:
	var config = load(Model.registration()) if not Model.registration().is_empty() else null
	if config == null: return ScriptTools.problem("NO_GAME", "Register a RenDot game first.")
	if launch_pending or EditorInterface.is_playing_scene() or not sessions().is_empty():
		return ScriptTools.problem("ALREADY_RUNNING", "An editor test is already running or launching.")
	if workspace.job != null: return ScriptTools.problem("BUSY", "Wait for project setup.")
	var drafts := scripts.drafts(config)
	if not drafts.is_empty() or not EditorInterface.get_script_editor().get_unsaved_files().is_empty():
		return ScriptTools.problem("UNSAVED_SCRIPTS", "Save the scripts to include in this playtest first.")
	var entry = args.get("entry", {"label": "start"})
	if not entry is Dictionary: return ScriptTools.problem("INVALID_ENTRY", "Supply a RenDot debug entry object.")
	var rendered := JSON.stringify(entry)
	if rendered.to_utf8_buffer().size() > 65536: return ScriptTools.problem("INVALID_ENTRY", "The playtest request exceeds 64 KiB.")
	var checked := Service.new().preview_registration(config.resource_path, {})
	if not checked.success: return ScriptTools.diagnostics(checked, {})
	var error := DebugLaunch.validate(entry, checked.program, true)
	if not error.is_empty(): return ScriptTools.problem("INVALID_ENTRY", error)
	var id := Crypto.new().generate_random_bytes(16).hex_encode()
	var contents := JSON.stringify({"id": id, "request": entry}, "", true, true)
	var wrote := preload("res://addons/rendot/runtime/file_output.gd").publish(REQUEST, contents.to_utf8_buffer())
	if wrote != OK:
		return ScriptTools.problem("WRITE_FAILED", "Could not save the playtest request: " + error_string(wrote))
	launch_id = id
	launch_pending = true
	EditorInterface.play_custom_scene(SCENE)
	for frame in 2: await workspace.get_tree().process_frame
	launch_pending = false
	if not EditorInterface.is_playing_scene():
		clear_request()
		return ScriptTools.problem("LAUNCH_FAILED", "Godot did not start the playtest. See Build diagnostics and the editor Output.")
	return {"status": "launching", "launch_id": id}

func sessions() -> Array:
	var result := []
	for session in debugger.panels:
		if not debugger.get_session(session).is_active(): continue
		for player in debugger.panels[session].players:
			var info: Dictionary = debugger.panels[session].players[player]
			result.append({"session": session, "player": player, "launch_id": info.get("launch_id", ""),
				"source_root": info.root, "program_hash": info.hash, "state": info.get("state", {})})
	return result

func request(session: int, player: String, data: Dictionary) -> Dictionary:
	next_request += 1
	var id := next_request
	pending[id] = {"session": session, "player": player, "result": null}
	debugger.send_data_command(session, player, "mcp", data.merged({"request": id}))
	var deadline := Time.get_ticks_msec() + 5000
	while Time.get_ticks_msec() < deadline and pending[id].result == null and debugger.get_session(session).is_active():
		await workspace.get_tree().process_frame
	var result = pending[id].result
	pending.erase(id)
	return result if result is Dictionary else ScriptTools.problem("DEBUGGER_TIMEOUT", "No result arrived. Inspect the current session before retrying.")

func receive(session: int, message: Dictionary) -> void:
	var id = message.get("request")
	if pending.has(id) and pending[id].session == session and pending[id].player == message.player:
		pending[id].result = message.get("result")

func check_status(args := {}) -> Dictionary:
	var board = workspace.story_board
	var state: Dictionary = board.check_state
	var coverage := []
	var labels: Array = state.get("total", {}).keys()
	labels.sort()
	for label in labels:
		coverage.append({"label": label, "total": state.total[label], "covered": state.get("covered", {}).get(label, 0)})
	return {"running": board.check_preparing or board.check_pid > 0, "done": state.get("done", false),
		"runs": state.get("runs", 0), "queued": state.get("queued", 0), "active": state.get("active", ""),
		"coverage": ScriptTools.page(coverage, args), "issues": state.get("issues", []).slice(0, 100)}

func control_check(args: Dictionary) -> Dictionary:
	var board = workspace.story_board
	match args.get("action"):
		"start":
			if board.check_preparing or board.check_pid > 0: return ScriptTools.problem("ALREADY_RUNNING", "A story check is already running.")
			if workspace.job != null or Model.registration().is_empty(): return ScriptTools.problem("NO_GAME", "Register a game and finish setup first.")
			var config := load(Model.registration()) as Model.Config
			if config == null: return ScriptTools.problem("NO_GAME", "The registered game could not be loaded.")
			if not scripts.drafts(config).is_empty(): return ScriptTools.problem("UNSAVED_STORY", "Save the story revisions before running the text check.")
			var target := str(args.get("ending", ""))
			if not target.is_empty() and target not in config.ending_ids: return ScriptTools.problem("UNKNOWN_ENDING", target)
			board.refresh()
			await board.start_check(target)
		"cancel": board.stop_check()
		_: return ScriptTools.problem("INVALID_ACTION", "Choose start or cancel.")
	return check_status()

func clear_request() -> void:
	if launch_id.is_empty() or not FileAccess.file_exists(REQUEST): return
	var saved = JSON.parse_string(FileAccess.get_file_as_string(REQUEST))
	if saved is Dictionary and saved.get("id") == launch_id: DirAccess.remove_absolute(REQUEST)
