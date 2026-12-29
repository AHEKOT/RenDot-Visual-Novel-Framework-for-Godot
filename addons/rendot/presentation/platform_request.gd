extends "res://addons/rendot/presentation/story_interaction.gd"
## Only a player gesture can read the clipboard or start an HTTP request.
## Mounting a saved request never resends data.
const Numbers = preload("res://addons/rendot/runtime/json_numbers.gd")
const API = preload("res://addons/rendot/language/native_api.gd")
const METHODS := {"GET": HTTPClient.METHOD_GET, "HEAD": HTTPClient.METHOD_HEAD, "POST": HTTPClient.METHOD_POST,
	"PUT": HTTPClient.METHOD_PUT, "DELETE": HTTPClient.METHOD_DELETE, "OPTIONS": HTTPClient.METHOD_OPTIONS,
	"PATCH": HTTPClient.METHOD_PATCH}
@onready var prompt: Label = $Center/Panel/Content/Prompt
@onready var allow: Button = $Center/Panel/Content/Actions/Allow
@onready var cancel: Button = $Center/Panel/Content/Actions/Cancel
@onready var http: HTTPRequest = $HTTPRequest

func _ready() -> void:
	allow.pressed.connect(approve)
	cancel.pressed.connect(decline)
	http.request_completed.connect(receive)

func begin(payload: Dictionary, state: Dictionary) -> void:
	super.begin(payload, state)
	cancel.grab_focus()
	match request.get("operation"):
		"clipboard_text":
			prompt.text = tr("Allow this game to read the text on your clipboard?")
		"fetch":
			var url = request.get("url")
			if url is String and (url.begins_with("https://") or url.begins_with("http://")) and "\n" not in url and "\r" not in url:
				var host := str(url).split("://", true, 1)[1].get_slice("/", 0).get_slice("?", 0).get_slice("#", 0)
				if not host.is_empty() and "@" not in host and "\\" not in host:
					prompt.text = tr("Allow this game to send an HTTP request to %s?") % (str(url).get_slice(":", 0) + "://" + host)
					return
			allow.disabled = true
			prompt.text = tr("Invalid HTTP address.")
		_:
			allow.disabled = true
			prompt.text = tr("Unknown platform request.")

func decline() -> void:
	http.cancel_request()
	completed.emit("" if request.get("operation") == "clipboard_text" else null)

func clipboard_text() -> String:
	return DisplayServer.clipboard_get() if DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD) else ""

func approve() -> void:
	if allow.disabled or not is_visible_in_tree(): return
	allow.disabled = true
	if request.operation == "clipboard_text":
		completed.emit(clipboard_text())
		return
	var options := http_options(request)
	if options.is_empty():
		failed("Invalid request options.")
		return
	http.timeout = options.timeout
	prompt.text = tr("Waiting for response…")
	var status := http.request_raw(options.url, options.headers, options.method, options.data)
	if status != OK: failed(error_string(status))

static func http_options(payload: Dictionary) -> Dictionary:
	var url: String = payload.url
	var params = payload.get("params")
	if params != null:
		if not params is Dictionary: return {}
		var query := HTTPClient.new().query_string_from_dict(params)
		if not query.is_empty(): url += ("&" if "?" in url else "?") + query
	var data = payload.get("data")
	var json = payload.get("json")
	var content_type = payload.get("content_type")
	var method = payload.get("method")
	if method == null: method = "POST" if data != null or json != null else "GET"
	if not method is String or not METHODS.has(method.to_upper()): return {}
	method = method.to_upper()
	var timeout = payload.get("timeout", 5.0)
	if not (timeout is float or timeout is int) or not is_finite(float(timeout)) or timeout <= 0: return {}
	if payload.get("result", "bytes") not in ["bytes", "text", "json"]: return {}
	var body := PackedByteArray()
	if json != null:
		if data != null: return {}
		body = JSON.stringify(json, "", false, true).to_utf8_buffer()
	elif data is String: body = data.to_utf8_buffer()
	elif data is Array:
		if not data.all(func(n): return n is int and n >= 0 and n <= 255): return {}
		body = PackedByteArray(data)
	elif data != null: return {}
	var headers = payload.get("headers", {})
	if not headers is Dictionary: return {}
	var lines := PackedStringArray()
	var typed := false
	for key in headers:
		if not key is String or not headers[key] is String or key.is_empty() or ":" in key: return {}
		if key.to_lower() in ["host", "content-length", "transfer-encoding"]: return {}
		if key.to_lower() == "content-type": typed = true
		lines.append(key + ": " + headers[key])
	if not typed and method in ["POST", "PUT", "PATCH"]:
		if content_type == null: content_type = "application/json" if json != null else "application/octet-stream"
		if not content_type is String: return {}
		lines.append("Content-Type: " + content_type)
	for line in lines:
		if "\r" in line or "\n" in line: return {}
	return {"url": url, "headers": lines, "method": METHODS[method], "data": body, "timeout": float(timeout)}

func receive(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code < 200 or code >= 300:
		failed("Transport %d, status %d." % [result, code])
		return
	match request.get("result", "bytes"):
		"bytes": completed.emit(Array(body))
		"text": completed.emit(body.get_string_from_utf8())
		"json":
			var decoded = Numbers.parse_request('{"value":' + body.get_string_from_utf8() + '}')
			if decoded is Dictionary and decoded.size() == 1 and decoded.has("value") and API.state_value_valid(decoded.value):
				completed.emit(decoded.value)
			else: failed("Invalid JSON response.")

func failed(reason: String) -> void:
	push_warning("HTTP request failed. " + reason)
	completed.emit(null)

func story_wait_unmounted() -> void:
	http.cancel_request()
