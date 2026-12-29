@tool
extends Node
## Local Streamable HTTP endpoint for the localization editor.

const MODERN := "2026-07-28"
const LEGACY := ["2025-11-25", "2025-06-18", "2025-03-26"]
const VERSIONS := [MODERN] + LEGACY
const INFO := {"name": "RenDot Localization", "version": "1.0.0"}
const MAX_HEADER := 16384
const MAX_BODY := 1048576
const MAX_PEERS := 12

var server := TCPServer.new()
var peers: Array[Dictionary] = []
var tools: Array[Dictionary] = []
var tool_timeouts := {}
var dispatch: Callable
var in_flight := {}
var instructions := ""
var token := ""

func _ready() -> void:
	set_process(false)

func start(port: int, secret: String) -> Error:
	stop()
	if secret.length() < 32: return ERR_INVALID_PARAMETER
	var error := server.listen(port, "127.0.0.1")
	if error == OK:
		token = secret
		set_process(true)
	return error

func stop() -> void:
	set_process(false)
	for client in peers: client.peer.disconnect_from_host()
	peers.clear()
	server.stop()
	token = ""

func url() -> String:
	return "http://127.0.0.1:%d/mcp" % server.get_local_port() if server.is_listening() else ""

func _exit_tree() -> void:
	stop()

func _process(_delta: float) -> void:
	while peers.size() < MAX_PEERS and server.is_connection_available():
		var peer := server.take_connection()
		if peer == null: break
		peers.append({"peer": peer, "data": PackedByteArray(), "reply": PackedByteArray(), "sent": 0,
			"deadline": Time.get_ticks_msec() + 10000, "busy": false})
	for client in peers.duplicate():
		var peer: StreamPeerTCP = client.peer
		peer.poll()
		if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED or Time.get_ticks_msec() > client.deadline:
			drop(client)
		elif not client.reply.is_empty():
			# A full-resolution Flow layer can span several MB. Background
			# editors run at a reduced frame rate, so time out stalled writes.
			var count := mini(256 * 1024, client.reply.size() - client.sent)
			var written := peer.put_partial_data(client.reply.slice(client.sent, client.sent + count))
			if written[0] != OK: drop(client); continue
			if written[1] > 0: client.deadline = Time.get_ticks_msec() + 10000
			client.sent += written[1]
			if client.sent == client.reply.size(): drop(client)
		elif not client.busy and peer.get_available_bytes() > 0:
			var chunk := peer.get_partial_data(mini(peer.get_available_bytes(), 32768))
			if chunk[0] != OK: drop(client); continue
			client.data.append_array(chunk[1])
			read_request(client)

func drop(client: Dictionary) -> void:
	client.peer.disconnect_from_host()
	peers.erase(client)

func read_request(client: Dictionary) -> void:
	var data: PackedByteArray = client.data
	# Use byte offsets for Content-Length, including when the body contains UTF-8 text.
	var terminator := data.slice(0, MAX_HEADER + 4).get_string_from_ascii().find("\r\n\r\n")
	if terminator < 0:
		if data.size() >= MAX_HEADER: respond(client, "431 Request Header Fields Too Large")
		return
	var rows := data.slice(0, terminator).get_string_from_ascii().split("\r\n")
	var request := rows[0].split(" ")
	if request.size() != 3 or request[1] != "/mcp":
		respond(client, "404 Not Found")
		return
	var headers := {}
	for row in rows.slice(1):
		var colon := row.find(":")
		if colon <= 0 or headers.has(row.left(colon).to_lower()):
			respond(client, "400 Bad Request")
			return
		headers[row.left(colon).to_lower()] = row.substr(colon + 1).strip_edges()
	var authority := "127.0.0.1:%d" % server.get_local_port()
	if headers.get("host") != authority or headers.get("origin", "http://" + authority) != "http://" + authority:
		respond(client, "403 Forbidden")
		return
	if headers.get("authorization") != "Bearer " + token:
		respond(client, "401 Unauthorized", {}, "WWW-Authenticate: Bearer\r\n")
		return
	if request[0] != "POST":
		respond(client, "405 Method Not Allowed", {}, "Allow: POST\r\n")
		return
	var length: String = headers.get("content-length", "")
	if headers.has("transfer-encoding") or not length.is_valid_int() or not headers.get("content-type", "").begins_with("application/json"):
		respond(client, "400 Bad Request")
		return
	var size := length.to_int()
	if size < 0 or size > MAX_BODY:
		respond(client, "413 Content Too Large")
		return
	var start := terminator + 4
	if data.size() < start + size: return
	client.busy = true
	serve(client, headers, preload("res://addons/rendot/runtime/json_numbers.gd").parse_request(data.slice(start, start + size).get_string_from_utf8()))

func serve(client: Dictionary, headers: Dictionary, request: Variant) -> void:
	if not request is Dictionary or request.get("jsonrpc") != "2.0" or not request.get("method") is String:
		respond(client, "400 Bad Request", rpc_error(null, -32600, "Invalid JSON-RPC request."))
		return
	var id = request.get("id")
	var method: String = request.method
	var params = request.get("params", {})
	if not params is Dictionary:
		respond(client, "400 Bad Request", rpc_error(id, -32602, "Invalid parameters."))
		return
	var version: String = headers.get("mcp-protocol-version", "")
	var meta = params.get("_meta", {})
	var declared = meta.get("io.modelcontextprotocol/protocolVersion", "") if meta is Dictionary else ""
	if version == MODERN or declared == MODERN:
		if version != declared or headers.get("mcp-method") != method or (method == "tools/call" and headers.get("mcp-name") != params.get("name")):
			respond(client, "400 Bad Request", rpc_error(id, -32020, "MCP headers do not match the request."))
			return
	elif not version.is_empty() and version not in LEGACY:
		var error := rpc_error(id, -32022, "Unsupported MCP protocol version.")
		error.error["data"] = {"supported": VERSIONS, "requested": version}
		respond(client, "400 Bad Request", error)
		return
	if not request.has("id"):
		respond(client, "202 Accepted")
		return
	var result := {}
	match method:
		"initialize":
			var desired = params.get("protocolVersion")
			result = {"protocolVersion": desired if desired in LEGACY else LEGACY[0], "capabilities": {"tools": {}},
				"serverInfo": INFO, "instructions": instructions}
		"server/discover":
			result = {"supportedVersions": VERSIONS, "capabilities": {"tools": {}}, "instructions": instructions}
		"ping":
			pass
		"tools/list":
			result = {"tools": tools}
		"tools/call":
			var args = params.get("arguments", {})
			var name = params.get("name")
			if not args is Dictionary or not name is String or not tools.any(func(tool): return tool.name == name):
				respond(client, "200 OK", rpc_error(id, -32602, "Unknown tool or invalid arguments."))
				return
			if tool_timeouts.has(name): client.deadline = Time.get_ticks_msec() + tool_timeouts[name]
			# A disconnected caller cannot cancel a write already in progress.
			# Keep identical retries from starting it twice until dispatch finishes.
			var operation := JSON.stringify([name, args], "", true, true).sha256_text()
			if in_flight.has(operation):
				respond(client, "200 OK", rpc_error(id, -32000, "This operation is still running. Check its result before retrying."))
				return
			in_flight[operation] = true
			var value: Dictionary = await dispatch.call(name, args)
			in_flight.erase(operation)
			if client not in peers or Time.get_ticks_msec() > client.deadline: return
			var content := []
			if value.get("image_png") is PackedByteArray:
				content.append({"type": "image", "mimeType": "image/png", "data": Marshalls.raw_to_base64(value.image_png)})
				value.erase("image_png")
			if value.get("review_png") is Array:
				for png in value.review_png:
					if png is PackedByteArray:
						content.append({"type":"image","mimeType":"image/png","data":Marshalls.raw_to_base64(png)})
				value.erase("review_png")
			content.push_front({"type": "text", "text": JSON.stringify(value, "", true, true)})
			result = {"content": content, "structuredContent": value, "isError": value.has("error")}
		_:
			respond(client, "404 Not Found" if version == MODERN else "200 OK", rpc_error(id, -32601, "Unknown MCP method."))
			return
	if version == MODERN or method == "server/discover":
		result["resultType"] = "complete"
		result["_meta"] = {"io.modelcontextprotocol/serverInfo": INFO}
		if method in ["server/discover", "tools/list"]:
			result["ttlMs"] = 0
			result["cacheScope"] = "private"
	respond(client, "200 OK", {"jsonrpc": "2.0", "id": id, "result": result})

func respond(client: Dictionary, status: String, value := {}, extra := "") -> void:
	var body := ("" if value.is_empty() else JSON.stringify(value, "", true, true)).to_utf8_buffer()
	client.reply = ("HTTP/1.1 %s\r\nContent-Type: application/json\r\nContent-Length: %d\r\nConnection: close\r\n%s\r\n" % [status, body.size(), extra]).to_utf8_buffer() + body
	client.deadline = Time.get_ticks_msec() + 10000

static func rpc_error(id: Variant, code: int, message: String) -> Dictionary:
	return {"jsonrpc": "2.0", "id": id, "error": {"code": code, "message": message}}
