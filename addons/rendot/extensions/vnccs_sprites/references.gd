@tool
extends RefCounted
## Project-local snapshots. Only opaque candidate IDs are exposed over MCP.
const Output = preload("res://addons/rendot/runtime/file_output.gd")
const ROOT := "res://.godot/rendot-vnccs-references"
const PREFIX := "rendot-ref:"

static func store(image: Image, root := ROOT) -> String:
	if image == null or image.is_empty(): return ""
	if DirAccess.make_dir_recursive_absolute(root) != OK: return ""
	var bytes := image.save_png_to_buffer()
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	digest.update(bytes)
	var id := digest.finish().hex_encode()
	var path := root.path_join(id + ".png")
	if not FileAccess.file_exists(path) and Output.publish(path, bytes) != OK: return ""
	return PREFIX + id

static func resolve(key: String, root := ROOT) -> String:
	if not key.begins_with(PREFIX): return ""
	var id := key.trim_prefix(PREFIX)
	if id.length() != 64 or not id.is_valid_hex_number(): return ""
	var path := root.path_join(id + ".png")
	return path if FileAccess.file_exists(path) else ""

static func candidate(data: Dictionary) -> Dictionary:
	var path: String = data.get("base", "")
	if resolve(path).is_empty(): return {}
	var extra: String = data.get("extra", "")
	return {"id": (path + extra).sha256_text().left(24), "label": "Connector costume base",
		"emotion": "reference", "path": path, "extra": extra}
