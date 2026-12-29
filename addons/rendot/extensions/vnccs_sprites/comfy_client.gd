@tool
extends Node
## Asynchronous HTTP transport for the editor's configured ComfyUI.
const Story = preload("res://addons/rendot/extensions/vnccs_sprites/story_index.gd")
const References = preload("references.gd")
const PromptPose = preload("res://addons/rendot/extensions/vnccs_sprites/prompt_pose.gd")
const DEFAULT_ADDRESS := "http://127.0.0.1:8188"
const CHARACTERS := "/vnccs/cg-creator/characters"
const REPO := "MIUProject/VNCCS_v3.0"
const MAX_BODY := 40 * 1024 * 1024
const IMAGE_TRANSFER_TIMEOUT := 120.0

var address := DEFAULT_ADDRESS
var progress_socket: WebSocketPeer
var progress_id := ""
var progress_job := ""

static func valid_address(value: String) -> bool:
	var matched := RegEx.create_from_string("^https?://(?:[A-Za-z0-9._-]+|\\[[0-9A-Fa-f:.]+\\])(?::([0-9]{1,5}))?(?:/[A-Za-z0-9._~%/-]*)?$").search(value)
	if matched == null: return false
	var port := matched.get_string(1)
	return port.is_empty() or (int(port) > 0 and int(port) <= 65535)

func request(path: String, method := HTTPClient.METHOD_GET, headers := PackedStringArray(), body := PackedByteArray(),
		timeout := 25.0) -> Dictionary:
	var http := HTTPRequest.new()
	http.use_threads = true
	http.timeout = timeout
	http.body_size_limit = MAX_BODY
	http.max_redirects = 0
	add_child(http)
	var error := http.request_raw(address + "/api" + path, headers, method, body)
	if error != OK:
		http.queue_free()
		return {"error": "Could not start ComfyUI request: " + error_string(error)}
	var response: Array = await http.request_completed
	http.queue_free()
	if response[0] != HTTPRequest.RESULT_SUCCESS:
		var route := path.get_slice("?", 0)
		var message := "ComfyUI request to %s failed (Godot HTTP result %d)." % [route, response[0]]
		if response[0] == HTTPRequest.RESULT_TIMEOUT:
			message = "ComfyUI request to %s timed out after %d seconds." % [route, timeout]
		elif response[0] == HTTPRequest.RESULT_BODY_SIZE_LIMIT_EXCEEDED:
			message = "ComfyUI response from %s exceeded the %d MiB download limit." % [route, MAX_BODY / 1048576]
		return {"error": message, "transport_result": response[0]}
	if response[1] < 200 or response[1] >= 300:
		var details: Variant
		if response[3].size() < 65536:
			var parser := JSON.new()
			if parser.parse(response[3].get_string_from_utf8()) == OK: details = parser.data
		var message := str(details.get("error", details.get("message", ""))) if details is Dictionary else ""
		if message.is_empty() and response[3].size() < 65536:
			for header: String in response[2]:
				if header.to_lower().begins_with("content-type: text/plain"):
					message = response[3].get_string_from_utf8().strip_edges()
					break
		var nodes: Variant = details.get("node_errors") if details is Dictionary else null
		if nodes is Dictionary and not nodes.is_empty():
			message = message.left(250) + " " + JSON.stringify(nodes)
		return {"error": "ComfyUI returned HTTP %d for %s. %s" % [response[1], path.get_slice("?", 0), message.left(600)],
			"status": response[1], "message": message.left(600)}
	return {"body": response[3]}

func json(path: String, input: Variant = null, extra_headers := PackedStringArray()) -> Dictionary:
	var method := HTTPClient.METHOD_GET if input == null else HTTPClient.METHOD_POST
	var headers := PackedStringArray(["Content-Type: application/json"])
	headers.append_array(extra_headers)
	var received := await request(path, method, headers, JSON.stringify(input).to_utf8_buffer() if input != null else PackedByteArray())
	if received.has("error"): return received
	if received.body.is_empty(): return {"value": {}}
	var value: Variant = JSON.parse_string(received.body.get_string_from_utf8())
	return {"value": value} if value is Dictionary or value is Array else {"error": "ComfyUI returned invalid JSON for " + path.get_slice("?", 0)}

func context_lists() -> Dictionary:
	var result := await json("/vnccs/context_lists")
	if result.has("error"): return result
	if not result.value is Dictionary: return {"error": "VNCCS returned an invalid model catalog."}
	for key in ["diffusion_models", "text_encoders", "vae_models", "checkpoints", "samplers", "schedulers", "loras"]:
		var values: Variant = result.value.get(key, [])
		if not values is Array or not values.all(func(item): return item is String):
			return {"error": "VNCCS returned an invalid list for " + key}
	return result

func characters() -> Dictionary:
	var result := await json(CHARACTERS)
	if result.has("error"): return result
	if not result.value is Dictionary or not result.value.get("characters") is Array:
		return {"error": "VNCCS did not return a character library."}
	return {"characters": result.value.characters.filter(func(value): return value is String and not value.is_empty())}

func costume_catalog(character: String) -> Dictionary:
	var route := CHARACTERS + "/" + character.uri_encode()
	var first := await json(route)
	if first.has("error"): return first
	if not first.value is Dictionary or not first.value.get("costumes") is Array:
		return {"error": "VNCCS did not return a costume library."}
	var options := {}
	for costume in first.value.costumes:
		if not costume is String or costume.is_empty() or Story.is_side_asset(costume): continue
		var result := first if first.value.get("costume") == costume else await json(route + query({"costume": costume}))
		if result.has("error"): return result
		var references := []
		var sprites: Variant = result.value.get("sprites", []) if result.value is Dictionary else []
		if not sprites is Array: continue
		for sprite in sprites:
			if not sprite is Dictionary or not sprite.get("name") is String or not sprite.get("emotions") is Array: continue
			if sprite.get("side", false) == true or Story.is_side_asset(sprite.name) or Story.is_side_asset(str(sprite.get("path", ""))): continue
			for emotion in sprite.emotions:
				if not emotion is String: continue
				var path := route + "/sprite" + query({"costume": costume, "sprite": sprite.name, "emotion": emotion})
				references.append({"id": path.sha256_text().left(24), "label": "%s (%s)" % [sprite.name, emotion], "emotion": emotion,
					"neutral": emotion.nocasecmp_to("neutral") == 0, "path": path})
		references.reverse()
		references.sort_custom(func(left, right): return left.neutral and not right.neutral)
		options[costume] = references
	return {"costumes": options}

static func references_for(costume: String, options: Dictionary) -> Array:
	if options.has(costume): return options[costume]
	var matches := options.keys().filter(func(name): return name.nocasecmp_to(costume) == 0)
	return options[matches[0]] if matches.size() == 1 else []

func reference_image(path: String, timeout := 25.0) -> Dictionary:
	if path.begins_with(References.PREFIX):
		var file := References.resolve(path)
		var local := Image.load_from_file(file) if not file.is_empty() else null
		if local == null or local.is_empty(): return {"error": "Reload the missing costume reference in Characters."}
		return {"image": local}
	var result := await request(path, HTTPClient.METHOD_GET, PackedStringArray(), PackedByteArray(), timeout)
	if result.has("error"): return result
	var image := Image.new()
	if image.load_png_from_buffer(result.body) != OK and image.load_webp_from_buffer(result.body) != OK and image.load_jpg_from_buffer(result.body) != OK and image.load_bmp_from_buffer(result.body) != OK:
		return {"error": "VNCCS returned an unreadable reference image."}
	return {"image": image}

func pose_rotations(pose: String) -> Dictionary:
	var reply := await request("/vnccs/pose_studio/prompt_pose", HTTPClient.METHOD_POST,
		PackedStringArray(["Content-Type: application/json"]), JSON.stringify({"prompt": pose}).to_utf8_buffer(), 300.0)
	if reply.has("error"): return reply
	var response = JSON.parse_string(reply.body.get_string_from_utf8())
	if not response is Dictionary: return {"error": "PoseScript returned an invalid response."}
	return response

func render_pose(pose: String, prompt: String, character: Dictionary, is_current: Callable) -> Dictionary:
	var response := await pose_rotations(pose)
	if not is_current.call(): return {}
	if response.has("error"): return response
	return await PromptPose.render(self, response.get("rotations"), prompt, character)

func upload(image: Image) -> Dictionary:
	var boundary := "rendot-" + Crypto.new().generate_random_bytes(12).hex_encode()
	var filename := boundary + ".png"
	var body := ("--%s\r\nContent-Disposition: form-data; name=\"image\"; filename=\"%s\"\r\nContent-Type: image/png\r\n\r\n" % [boundary, filename]).to_utf8_buffer()
	body.append_array(image.save_png_to_buffer())
	body.append_array(("\r\n--%s--\r\n" % boundary).to_utf8_buffer())
	var result := await request("/upload/image", HTTPClient.METHOD_POST,
		PackedStringArray(["Content-Type: multipart/form-data; boundary=" + boundary]), body, IMAGE_TRANSFER_TIMEOUT)
	if result.has("error"): return result
	var output: Variant = JSON.parse_string(result.body.get_string_from_utf8())
	if not output is Dictionary or not output.get("name") is String or output.name.is_empty():
		return {"error": "ComfyUI did not return the uploaded image name."}
	return {"file": str(output.get("subfolder", "")).path_join(output.name)}

## Step events are optional. HTTP history remains authoritative for completion.
func watch_progress(id: String) -> void:
	if progress_socket != null:
		progress_socket.close()
		progress_socket = null
	progress_id = id
	progress_job = ""
	if id.is_empty(): return
	var socket := WebSocketPeer.new()
	# ComfyUI can interleave binary previews with the small progress messages.
	socket.inbound_buffer_size = 2 * 1024 * 1024
	var url := ("wss" if address.begins_with("https:") else "ws") + address.substr(address.find(":"))
	if socket.connect_to_url(url + "/ws" + query({"clientId": id})) == OK:
		progress_socket = socket

func poll_progress(job: String) -> Dictionary:
	var latest := {}
	progress_socket.poll()
	while progress_socket.get_available_packet_count() > 0:
		var bytes := progress_socket.get_packet()
		if not progress_socket.was_string_packet() or job.is_empty(): continue
		var parser := JSON.new()
		if parser.parse(bytes.get_string_from_utf8()) != OK: continue
		var event = parser.data
		if not event is Dictionary or not event.get("data") is Dictionary or event.data.get("prompt_id") != job: continue
		match event.get("type"):
			"execution_start", "executing", "execution_success":
				latest = {"finishing": event.type == "execution_success" or (event.type == "executing" and event.data.get("node") == null)}
			"progress":
				var value = event.data.get("value")
				var total = event.data.get("max")
				if (value is float or value is int) and (total is float or total is int) and total > 0:
					latest = {"step": clampi(int(value), 0, int(total)), "steps": int(total)}
	if progress_socket.get_ready_state() == WebSocketPeer.STATE_CLOSED:
		progress_socket = null
		return {"disconnected": true}
	return latest

func queue_prompt(graph: Dictionary) -> Dictionary:
	var body := {"prompt": graph}
	if progress_socket != null: body.client_id = progress_id
	var result := await json("/prompt", body)
	if result.has("error"): return result
	if not result.value is Dictionary or not result.value.get("prompt_id") is String or result.value.prompt_id.is_empty():
		return {"error": "ComfyUI did not return a generation ID."}
	if progress_socket != null: progress_job = result.value.prompt_id
	return {"id": result.value.prompt_id}

func history(id: String) -> Dictionary:
	var result := await json("/history/" + id.uri_encode())
	if result.has("error"): return result
	if not result.value is Dictionary: return {"error": "ComfyUI returned invalid generation history."}
	var entry: Variant = result.value.get(id, {})
	if not entry is Dictionary: return {"error": "ComfyUI returned invalid generation history."}
	return {"entry": entry}

static func execution_error(entry: Dictionary) -> String:
	var status: Variant = entry.get("status")
	if not status is Dictionary: return ""
	if status.get("messages") is Array:
		for message in status.messages:
			if not message is Array or message.is_empty(): continue
			if message[0] == "execution_interrupted": return "ComfyUI interrupted generation."
			if message[0] == "execution_error" and message.size() > 1 and message[1] is Dictionary:
				return str(message[1].get("exception_message", "ComfyUI generation failed.")).left(800)
	return "ComfyUI generation failed." if status.get("status_str") == "error" else ""

func output_image(details: Dictionary) -> Dictionary:
	if not details.get("filename") is String or details.get("type", "") not in ["temp", "output"]:
		return {"error": "ComfyUI did not return a generated image."}
	var route := "/view" + query({"filename": details.filename, "subfolder": details.get("subfolder", ""), "type": details.type})
	var result := await reference_image(route, IMAGE_TRANSFER_TIMEOUT)
	if result.get("transport_result") == HTTPRequest.RESULT_TIMEOUT:
		result = await reference_image(route, IMAGE_TRANSFER_TIMEOUT)
	return result

func cancel_prompt(id: String) -> String:
	var deleted := await json("/queue", {"delete": [id]})
	var interrupted := await json("/interrupt", {"prompt_id": id})
	return str(interrupted.get("error", deleted.get("error", "")))

static func query(values: Dictionary) -> String:
	var parameters := PackedStringArray()
	for key in values: parameters.append(str(key).uri_encode() + "=" + str(values[key]).uri_encode())
	return "?" + "&".join(parameters)
