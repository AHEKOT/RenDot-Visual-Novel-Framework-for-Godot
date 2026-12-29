@tool
extends RefCounted
## Owns one persistent loopback address and the running editor's discovery file.
const Server = preload("res://addons/rendot/extensions/localization_mcp/mcp_server.gd")
const CACHE := ".godot"
const DISCOVERY := "rendot-localization-mcp.json"
const SETTINGS := "rendot-mcp-connection.json"
const AUTHORITY := "http://127.0.0.1:"
const SCENE_TIMEOUT_SEC := 900
static var token_pattern := RegEx.create_from_string("^[0-9a-f]{48}$")

var project_root: String
var project_key: String
var record := {}
var storage_error := OK
var address_changed := false
var already_running := false


func _init(root: String) -> void:
	project_root = root.simplify_path()
	var identity := project_root.to_lower() if OS.get_name() == "Windows" else project_root
	project_key = identity.sha256_text().left(12)


func start(listener: Server) -> Error:
	var prior := read(SETTINGS)
	var port := saved_port(prior)
	var token: String = prior.token if port != 0 else new_token()
	if token.is_empty(): return ERR_CANT_CREATE
	var error := listener.start(port, token)
	if error != OK and port != 0:
		var live := read(DISCOVERY)
		if saved_port(live) == port and live.token == token and await active_editor(listener, live):
			already_running = true
			return error
		token = new_token()
		if token.is_empty(): return ERR_CANT_CREATE
		error = listener.start(0, token)
	if error != OK: return error

	var settings := {"url": listener.url(), "token": token, "project": project_key}
	record = settings.merged({"pid": OS.get_process_id()})
	address_changed = port != 0 and prior.url != settings.url
	var settings_error := OK if prior == settings else write_private(SETTINGS, settings)
	var discovery_error := write_private(DISCOVERY, record)
	storage_error = settings_error if settings_error != OK else discovery_error
	return OK


func active_editor(listener: Server, live: Dictionary) -> bool:
	var probe := HTTPRequest.new()
	probe.timeout = 3.0
	probe.max_redirects = 0
	probe.body_size_limit = 65536
	listener.add_child(probe)
	var headers := PackedStringArray(["Authorization: Bearer " + live.token, "Content-Type: application/json", "Accept: application/json, text/event-stream"])
	var request := {"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": Server.LEGACY[0]}}
	var error := probe.request(live.url, headers, HTTPClient.METHOD_POST, JSON.stringify(request))
	var reply: Array = await probe.request_completed if error == OK else []
	probe.queue_free()
	if reply.is_empty() or reply[0] != HTTPRequest.RESULT_SUCCESS or reply[1] != 200: return false
	var message = JSON.parse_string(reply[3].get_string_from_utf8())
	if not message is Dictionary or not message.get("result") is Dictionary: return false
	return message.get("id") == 1 and message.result.get("serverInfo") == Server.INFO


func close() -> void:
	if not record.is_empty() and FileAccess.get_file_as_string(path(DISCOVERY)) == JSON.stringify(record):
		DirAccess.remove_absolute(path(DISCOVERY))
	record.clear()


func codex_config() -> String:
	if record.is_empty(): return ""
	return ("[mcp_servers.rendot_%s]\nurl = %s\nstartup_timeout_sec = 15\ntool_timeout_sec = %d\n"
		+ "http_headers = { Authorization = %s }\n") % [
			project_key, JSON.stringify(record.url), SCENE_TIMEOUT_SEC + 20, JSON.stringify("Bearer " + record.token),
		]


func path(file: String) -> String:
	return project_root.path_join(CACHE).path_join(file)


func saved_port(value: Dictionary) -> int:
	if value.get("project") != project_key: return 0
	var url = value.get("url")
	var token = value.get("token")
	if not url is String or not token is String or token_pattern.search(token) == null: return 0
	if not url.begins_with(AUTHORITY) or not url.ends_with("/mcp"): return 0
	var number: String = url.trim_prefix(AUTHORITY).trim_suffix("/mcp")
	if not number.is_valid_int(): return 0
	var port := number.to_int()
	return port if port > 0 and port < 65536 and number == str(port) else 0


func read(file: String) -> Dictionary:
	var source := FileAccess.open(path(file), FileAccess.READ)
	if source == null or source.get_length() > 4096: return {}
	var decoded = JSON.parse_string(source.get_as_text())
	return decoded if decoded is Dictionary else {}


func write_private(file_name: String, value: Dictionary) -> Error:
	var destination := path(file_name)
	var directory := destination + ".%d.tmp" % OS.get_process_id()
	var temporary := directory.path_join("endpoint.json")
	var unix := OS.get_name() in ["macOS", "Linux", "FreeBSD", "NetBSD", "OpenBSD", "BSD"]
	var owner_only := FileAccess.UNIX_READ_OWNER | FileAccess.UNIX_WRITE_OWNER
	var error := DirAccess.make_dir_recursive_absolute(directory)
	if error == OK and unix:
		error = FileAccess.set_unix_permissions(directory, owner_only | FileAccess.UNIX_EXECUTE_OWNER)
	if error == OK:
		var file := FileAccess.open(temporary, FileAccess.WRITE)
		if file == null:
			error = FileAccess.get_open_error()
		else:
			file.store_string(JSON.stringify(value))
			file.flush()
			error = file.get_error()
			file.close()
	if error == OK and unix: error = FileAccess.set_unix_permissions(temporary, owner_only)
	if error == OK: error = DirAccess.rename_absolute(temporary, destination)
	if FileAccess.file_exists(temporary): DirAccess.remove_absolute(temporary)
	DirAccess.remove_absolute(directory)
	return error


static func new_token() -> String:
	var bytes := Crypto.new().generate_random_bytes(24)
	return bytes.hex_encode() if bytes.size() == 24 else ""
