extends MainLoop
## Standalone stdio bridge. No project scripts, autoloads or editor plugins are
## needed for discovery. Only the first tool call starts a graphical editor.
const PLUGIN := "addons/rendot/plugin.cfg"
const CATALOG := "addons/rendot/extensions/localization_mcp/catalog.json"
const MODERN := "2026-07-28"
const LEGACY := ["2025-11-25", "2025-06-18", "2025-03-26"]
const INFO := {"name": "RenDot", "version": "1.0.0"}
const VERSION := "io.modelcontextprotocol/protocolVersion"
const FLAGS := ["--headless", "--no-header", "--script"]
# This launcher is installed alone. Allow the editor's 15-minute scene call and response transfer.
const SCENE_TIMEOUT_SEC := 920
const EDITOR_START_SEC := 90
var project := ""
var catalog := {"tools": [], "instructions": ""}

func _initialize() -> void:
	if "--install" in OS.get_cmdline_user_args():
		_install()
		return
	project = _project_root()
	if project != "":
		var published := _json(project.path_join(CATALOG))
		if published.get("tools") is Array and published.get("instructions") is String:
			_restore_array_limits(published.tools)
			catalog = published
	while true:
		var line := OS.read_string_from_stdin(4194304)
		if line.is_empty(): break
		var parser := JSON.new()
		if parser.parse(line) != OK or not parser.data is Dictionary:
			print(JSON.stringify(_error(null, "Invalid JSON-RPC request.", -32700)))
			continue
		if parser.data.has("id"):
			var reply := _reply(parser.data, line)
			if reply.has("wire"):
				print(reply.wire)
				continue
			if reply.id is float and reply.id == floor(reply.id): reply.id = int(reply.id)
			print(JSON.stringify(reply))

func _process(_delta: float) -> bool:
	return true

# Godot parses JSON numbers as floats. MCP clients require integer array limits,
# including in nested schemas such as a rotation map's additionalProperties.
func _restore_array_limits(value: Variant) -> void:
	if value is Array:
		for item in value: _restore_array_limits(item)
	elif value is Dictionary:
		for key in value:
			var child: Variant = value[key]
			if key in ["minItems", "maxItems"] and child is float and child == floor(child):
				value[key] = int(child)
			elif child is Dictionary or child is Array:
				_restore_array_limits(child)

func _install() -> void:
	var home := OS.get_environment("CODEX_HOME")
	if home.is_empty():
		home = OS.get_environment("USERPROFILE" if OS.get_name() == "Windows" else "HOME").path_join(".codex")
	var target := home.path_join("rendot/stdio.gd")
	var source := ProjectSettings.globalize_path(get_script().resource_path)
	var status := DirAccess.make_dir_recursive_absolute(target.get_base_dir())
	if status == OK and source != target: status = DirAccess.copy_absolute(source, target)
	if status != OK:
		printerr("Cannot install the RenDot launcher. ", error_string(status))
		return
	print("[mcp_servers.rendot]")
	print("command = ", JSON.stringify(OS.get_executable_path()))
	print("args = ", JSON.stringify(FLAGS + [target]))
	print("startup_timeout_sec = 15\ntool_timeout_sec = ", EDITOR_START_SEC + SCENE_TIMEOUT_SEC + 15)

func _project_root() -> String:
	var folder := ProjectSettings.globalize_path("res://").trim_suffix("/")
	while folder != "":
		var path := folder.path_join("project.godot")
		if FileAccess.file_exists(path):
			if not FileAccess.file_exists(folder.path_join(PLUGIN)) or not FileAccess.file_exists(folder.path_join(CATALOG)): return ""
			var section := ""
			for line in FileAccess.get_file_as_string(path).split("\n"):
				line = line.strip_edges()
				if line.begins_with("["): section = line
				elif section == "[editor_plugins]" and line.get_slice("=", 0).strip_edges() == "enabled":
					if ('"res://' + PLUGIN + '"') in line.get_slice(";", 0): return folder
			return ""
		var parent := folder.get_base_dir()
		if folder == parent: break
		folder = parent
	return ""

func _json(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	var parser := JSON.new()
	if f and parser.parse(f.get_as_text()) == OK and parser.data is Dictionary: return parser.data
	return {}

func _endpoint() -> Dictionary:
	var data := _json(project.path_join(".godot/rendot-localization-mcp.json"))
	var identity := project.to_lower() if OS.get_name() == "Windows" else project
	if data.get("project") != identity.sha256_text().left(12): return {}
	if not RegEx.create_from_string("^[0-9a-f]{48}$").search(str(data.get("token"))): return {}
	var url := RegEx.create_from_string("^http://127[.]0[.]0[.]1:([1-9][0-9]{0,4})/mcp$").search(str(data.get("url")))
	if not url or url.get_string(1).to_int() > 65535: return {}
	return {"port": url.get_string(1).to_int(), "token": data.token}

func _error(id, message: String, code := -32000) -> Dictionary:
	return {"jsonrpc": "2.0", "id": id, "error": {"code": code, "message": message}}

func _reply(request: Dictionary, line: String) -> Dictionary:
	var id = request.id
	var params = request.get("params", {})
	if not params is Dictionary or not params.get("_meta", {}) is Dictionary: return _error(id, "Invalid params.")
	var method = request.get("method")
	var result := {}
	match method:
		"tools/call":
			if project.is_empty() or not catalog.tools.any(func(t): return t.name == params.get("name")):
				return _error(id, "Unknown tool for this RenDot project.")
			if _project_root() != project: return _error(id, "RenDot is no longer enabled in this project.")
			return _forward(request, line)
		"initialize", "server/discover":
			result = {"capabilities": {"tools": {}}, "instructions": catalog.instructions}
			if method == "server/discover": result.supportedVersions = [MODERN] + LEGACY
			else:
				result.serverInfo = INFO
				result.protocolVersion = params.protocolVersion if params.get("protocolVersion") in LEGACY else LEGACY[0]
		"tools/list": result.tools = catalog.tools
		"ping": pass
		_: return _error(id, "Unknown MCP method.", -32601)
	if method == "server/discover" or params.get("_meta", {}).get(VERSION) == MODERN:
		result.resultType = "complete"
		result._meta = {"io.modelcontextprotocol/serverInfo": INFO}
		if method in ["server/discover", "tools/list"]:
			result.ttlMs = 0
			result.cacheScope = "private"
	return {"jsonrpc": "2.0", "id": id, "result": result}

func _forward(request: Dictionary, line: String) -> Dictionary:
	# The OS releases the loopback startup lock if a chat closes unexpectedly.
	var lock := TCPServer.new()
	var pid := -1
	var deadline := Time.get_ticks_msec() + EDITOR_START_SEC * 1000
	while Time.get_ticks_msec() < deadline:
		var live := _endpoint()
		if not live.is_empty():
			var probe := _post(live, {"jsonrpc": "2.0", "id": 1, "method": "tools/call",
				"params": {"name": "rendot_project_inspect", "arguments": {}}}, 5000)
			if probe.get("result", {}).get("structuredContent", {}).get("editor_ready") == true:
				# A dispatched edit must never be replayed on transport failure.
				# Preserve integer tokens and decimal precision in both directions.
				var timeout := SCENE_TIMEOUT_SEC * 1000 if str(request.params.name).begins_with("rendot_scenes_") else 185000
				var reply := _post(live, request, timeout, line)
				if reply.is_empty(): return _error(request.id, "Editor connection lost. Check the result before retrying.")
				if reply.get("id") != request.id: return _error(request.id, "RenDot returned a different request ID.")
				return reply
			if not probe.is_empty():
				OS.delay_msec(300)
				continue
		if not lock.is_listening():
			if lock.listen(20000 + project.hash() % 20000, "127.0.0.1") == OK: continue
		elif pid < 0:
			var godot := OS.get_environment("RENDOT_GODOT")
			if godot.is_empty(): godot = OS.get_executable_path()
			pid = OS.create_process(godot, ["--editor", "--quiet", "--path", project])
			if pid < 0: return _error(request.id, "Cannot start Godot for " + project)
		elif not OS.is_process_running(pid): return _error(request.id, "Godot exited before RenDot started in " + project)
		OS.delay_msec(200)
	return _error(request.id, "RenDot did not start within 90 seconds in " + project)

func _post(live: Dictionary, request: Dictionary, timeout: int, line := "") -> Dictionary:
	var client := HTTPClient.new()
	if client.connect_to_host("127.0.0.1", live.port) != OK: return {}
	var deadline := Time.get_ticks_msec() + timeout
	var body := PackedByteArray()
	var sent := false
	while Time.get_ticks_msec() < deadline:
		if client.poll() != OK: return {}
		match client.get_status():
			HTTPClient.STATUS_CONNECTED, HTTPClient.STATUS_DISCONNECTED:
				if sent: break
				if client.get_status() == HTTPClient.STATUS_DISCONNECTED: return {}
				var headers := PackedStringArray(["Authorization: Bearer " + live.token,
					"Content-Type: application/json", "Accept: application/json, text/event-stream"])
				var version = request.params.get("_meta", {}).get(VERSION)
				if version in [MODERN] + LEGACY:
					headers.append_array(["Mcp-Protocol-Version: " + version, "Mcp-Method: tools/call", "Mcp-Name: " + request.params.name])
				if client.request(HTTPClient.METHOD_POST, "/mcp", headers, JSON.stringify(request) if line.is_empty() else line) != OK: return {}
				sent = true
			HTTPClient.STATUS_BODY:
				var chunk := client.read_response_body_chunk()
				body.append_array(chunk)
				if client.get_status() != HTTPClient.STATUS_BODY: break
				if not chunk.is_empty(): continue
			HTTPClient.STATUS_REQUESTING, HTTPClient.STATUS_CONNECTING: pass
			_: return {}
		OS.delay_msec(5)
	if client.get_response_code() != 200: return _error(request.id, "RenDot returned HTTP %d." % client.get_response_code())
	var parser := JSON.new()
	var response := body.get_string_from_utf8()
	if parser.parse(response) == OK and parser.data is Dictionary:
		if not line.is_empty(): return {"id": parser.data.get("id"), "wire": response}
		return parser.data
	return {}
