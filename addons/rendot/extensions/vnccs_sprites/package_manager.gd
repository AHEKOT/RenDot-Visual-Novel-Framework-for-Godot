@tool
extends RefCounted
## Query Control Center and manage the VNCCS Registry package through ComfyUI-Manager.
const Client = preload("res://addons/rendot/extensions/vnccs_sprites/comfy_client.gd")
const PACKAGE := "vnccs"
const MODULE_STATUS := "/vnccs/module_status"
const MODULE_VERSIONS := "/vnccs/module_versions/" + PACKAGE
const CONTROL_CENTER := "VNCCS_ControlCenter"
const TASK_TIMEOUT_MS := 10 * 60 * 1000
const RESTART_TIMEOUT_MS := 2 * 60 * 1000

static var release_pattern := RegEx.create_from_string("\\A[0-9]+\\.[0-9]+\\.[0-9]+\\z")

static func inspect(client: Client) -> Dictionary:
	var result := await client.json(MODULE_STATUS)
	if result.has("error") and not missing_route(result): return result
	if not result.has("error"):
		var main := module(result)
		if main.is_empty(): return {"error": "VNCCS returned an invalid module status."}
		if main.get("error") != "not_found":
			var installed := installed_version(main)
			if main.get("duplicate") == true: return {"version": installed, "duplicate": true}
			return await check_loaded_package(client, installed, true)

	# A clean ComfyUI does not serve the VNCCS routes yet.
	var inventory := await client.json("/customnode/installed")
	if missing_route(inventory): inventory = await client.json("/v2/customnode/installed")
	if missing_route(inventory):
		return {"error": "VNCCS status is unavailable. Enable ComfyUI-Manager to check or install VNCCS."}
	if inventory.has("error"): return inventory
	var packs: Variant = inventory.get("value")
	if not packs is Dictionary: return {"error": "ComfyUI-Manager returned an invalid installed package list."}
	var installed_pack := {}
	for folder: String in packs:
		var pack: Variant = packs[folder]
		if not pack is Dictionary or not pack.has("ver") or pack.get("enabled") is not bool:
			return {"error": "ComfyUI-Manager returned an invalid installed package list."}
		var name := folder.to_lower().get_slice("@", 0).trim_suffix(".disabled")
		if pack.get("cnr_id") == PACKAGE or name in [PACKAGE, "comfyui_vnccs"]:
			installed_pack = pack
			if pack.enabled: break
	var loaded := await control_center_status(client)
	if loaded.has("error"): return loaded
	if installed_pack.is_empty() and not loaded.active: return {"missing": true}
	var version: Variant = installed_pack.get("ver")
	var installed: String = version if version is String else ""
	if not loaded.active: return {"version": installed, "unloaded": true}
	return await check_loaded_package(client, installed, false)

static func check_loaded_package(client: Client, installed: String, use_control_center: bool) -> Dictionary:
	var info := {"version": installed}
	if is_release(installed):
		var releases := await client.json(MODULE_VERSIONS) if use_control_center else await manager_versions(client)
		if use_control_center and missing_route(releases): releases = await manager_versions(client)
		info["latest"] = latest_release(releases.get("value"))
		if info.latest.is_empty():
			var reason := str(releases.get("message", ""))
			info["update_issue"] = reason if not reason.is_empty() else "No release versions received from Comfy Registry."
	var library := await client.characters()
	if library.has("error"): info["library_issue"] = "Could not read the VNCCS character library. " + str(library.error)
	return info

static func control_center_status(client: Client) -> Dictionary:
	var result := await client.json("/object_info/" + CONTROL_CENTER)
	if result.has("error"): return result
	if not result.value is Dictionary: return {"error": "ComfyUI returned invalid VNCCS node information."}
	return {"active": result.value.has(CONTROL_CENTER)}

static func manager_versions(client: Client) -> Dictionary:
	var result := await client.json("/customnode/versions/" + PACKAGE)
	if missing_route(result): result = await client.json("/v2/customnode/versions/" + PACKAGE)
	return result

static func module(response: Dictionary) -> Dictionary:
	var value: Variant = response.get("value")
	return value.main if value is Dictionary and value.get("main") is Dictionary else {}

static func installed_version(main: Dictionary) -> String:
	var value: Variant = main.get("version")
	return value if value is String else ""

static func latest_release(releases: Variant) -> String:
	if not releases is Array: return ""
	var latest := ""
	for item in releases:
		if not item is Dictionary or not is_release(item.get("version")) or item.get("deprecated") == true: continue
		var candidate: String = item.version
		if latest.is_empty() or newer(candidate, latest): latest = candidate
	return latest

static func is_release(version: Variant) -> bool:
	return version is String and release_pattern.search(version) != null

static func newer(left: String, right: String) -> bool:
	for index in 3:
		var a := int(left.get_slice(".", index))
		var b := int(right.get_slice(".", index))
		if a != b: return a > b
	return false

static func install(client: Client, version: String) -> Dictionary:
	if version != "latest" and not is_release(version): return {"error": "Invalid VNCCS release version."}
	var id := "rendot-vnccs-" + Crypto.new().generate_random_bytes(16).hex_encode()
	var socket := await open_events(client, id)
	if socket == null: return {"error": "Could not connect to ComfyUI-Manager events. Check the ComfyUI address."}
	var queued := await queue_install(client, version, id)
	if not queued.has("error"):
		queued.merge(await wait_for_install(client.get_tree(), socket, id))
	socket.close()
	return queued

static func queue_install(client: Client, version: String, id: String) -> Dictionary:
	var params := {"id": PACKAGE, "version": version, "selected_version": version, "title": "VNCCS",
		"ui_id": id, "channel": "default", "mode": "remote", "skip_post_install": false}
	var prefix := ""
	var result := await client.json("/manager/queue/install", params)
	if missing_route(result):
		prefix = "/v2"
		result = await client.json("/v2/manager/queue/task", {"ui_id": id, "client_id": id, "kind": "install", "params": params})
		if missing_route(result):
			# Manager 4 with the legacy UI starts its batch when it accepts it.
			result = await client.json("/v2/manager/queue/batch", {"install": [params]})
			if result.has("error"): return manager_error(result)
			if not result.value is Dictionary or result.value.get("failed") != []:
				return {"error": "ComfyUI-Manager rejected the VNCCS task. Check its settings and server logs."}
			return {"prefix": prefix}
	if result.has("error"): return manager_error(result)
	result = await client.json(prefix + "/manager/queue/start", {})
	if result.has("error"):
		return {"unconfirmed": true, "error": "VNCCS was queued. Check the ComfyUI-Manager queue before retrying. " + str(result.error)}
	return {"prefix": prefix}

static func missing_route(result: Dictionary) -> bool:
	return result.get("status") == 405 or (result.get("status") == 404
		and result.get("message", "") in ["", "404: Not Found", "Not Found"])

static func manager_error(result: Dictionary) -> Dictionary:
	if missing_route(result): return {"error": "Enable ComfyUI-Manager on the server to manage VNCCS."}
	if result.get("status") in [401, 403]:
		return {"error": "ComfyUI-Manager denied the VNCCS action. Check its access settings and server logs."}
	return result

static func open_events(client: Client, id: String) -> WebSocketPeer:
	var socket := WebSocketPeer.new()
	var url := ("wss" if client.address.begins_with("https:") else "ws") + client.address.substr(client.address.find(":"))
	if socket.connect_to_url(url + "/ws" + Client.query({"clientId": id})) != OK: return null
	var deadline := Time.get_ticks_msec() + 8000
	while Time.get_ticks_msec() < deadline:
		socket.poll()
		if socket.get_ready_state() == WebSocketPeer.STATE_OPEN: return socket
		if socket.get_ready_state() == WebSocketPeer.STATE_CLOSED: break
		await client.get_tree().create_timer(0.1).timeout
	socket.close()
	return null

static func wait_for_install(tree: SceneTree, socket: WebSocketPeer, id: String) -> Dictionary:
	var deadline := Time.get_ticks_msec() + TASK_TIMEOUT_MS
	while Time.get_ticks_msec() < deadline:
		socket.poll()
		while socket.get_available_packet_count() > 0:
			var bytes := socket.get_packet()
			if not socket.was_string_packet(): continue
			var result := task_result(JSON.parse_string(bytes.get_string_from_utf8()), id)
			if not result.is_empty(): return result
		if socket.get_ready_state() == WebSocketPeer.STATE_CLOSED: break
		await tree.create_timer(0.2).timeout
	return {"unconfirmed": true, "error": "Could not confirm the VNCCS task result. Check the ComfyUI-Manager queue before retrying."}

static func task_result(event: Variant, id: String) -> Dictionary:
	if not event is Dictionary or not event.get("data") is Dictionary: return {}
	var data: Dictionary = event.data
	if event.get("type") == "cm-task-completed" and data.get("ui_id") == id:
		var status: Variant = data.get("status")
		var state: String = str(status.get("status_str", "")) if status is Dictionary else ""
		if state == "success" or (state.is_empty() and data.get("result") == "success"): return {"completed": true}
		var messages: Variant = status.get("messages") if status is Dictionary else null
		var detail := "\n".join(messages) if messages is Array and not messages.is_empty() else str(data.get("result", ""))
		return {"error": "ComfyUI-Manager could not complete the VNCCS task. " + detail.left(600)}
	if event.get("type") == "cm-queue-status" and data.get("status") in ["done", "batch-done"]:
		var results: Variant = data.get("nodepack_result")
		if results is Dictionary and results.has(id):
			if results[id] in ["success", "skip"]: return {"completed": true}
			return {"error": "ComfyUI-Manager could not complete the VNCCS task. " + str(results[id]).left(600)}
	return {}

static func restart(client: Client, prefix: String, target: String) -> Dictionary:
	var socket := await open_events(client, "rendot-restart-" + Crypto.new().generate_random_bytes(16).hex_encode())
	if socket == null: return {"error": "Could not connect to ComfyUI. Restart the server and check VNCCS again."}
	var result := await client.json(prefix + "/manager/reboot", {})
	# A successful reboot can drop the HTTP connection before sending a response.
	if result.has("status"):
		socket.close()
		return manager_error(result)
	var deadline := Time.get_ticks_msec() + RESTART_TIMEOUT_MS
	while Time.get_ticks_msec() < deadline:
		socket.poll()
		if socket.get_ready_state() == WebSocketPeer.STATE_CLOSED:
			var main := module(await client.json(MODULE_STATUS))
			var version := installed_version(main)
			if not version.is_empty() and (target == "latest" or version == target):
				var loaded := await control_center_status(client)
				if loaded.get("active", false): return {"version": version}
		await client.get_tree().create_timer(1.5).timeout
	socket.close()
	return {"error": "Could not verify VNCCS after restarting. Check the ComfyUI server logs."}
