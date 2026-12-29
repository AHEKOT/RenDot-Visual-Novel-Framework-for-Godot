@tool
extends RefCounted
## Convert a self-contained Blender export into a native RenDot world.
const Edit = preload("../../editor/world_alias_edit.gd")
const Worlds = Edit.Worlds
const Files = preload("sprite_replacement.gd")
const MAX_BYTES := 512 * 1024 * 1024

static func embedded(bytes: PackedByteArray) -> bool:
	if bytes.size() < 28 or bytes.decode_u32(0) != 0x46546c67 or bytes.decode_u32(4) != 2: return false
	var length := bytes.decode_u32(12)
	if bytes.decode_u32(8) != bytes.size() or bytes.decode_u32(16) != 0x4e4f534a or length > bytes.size() - 20: return false
	var doc = JSON.parse_string(bytes.slice(20, 20 + length).get_string_from_utf8())
	if not doc is Dictionary: return false
	for section in ["buffers", "images"]:
		var entries = doc.get(section, [])
		if not entries is Array: return false
		for entry in entries:
			if not entry is Dictionary or entry.has("uri"): return false
	return true

static func calibrate(state: GLTFState) -> String:
	# glTF has no lens shift. The Blender bridge stores the film gate on each camera node.
	var nodes: Array = state.json.get("nodes", [])
	for index in nodes.size():
		var node: Dictionary = nodes[index]
		var extra = node.get("extras")
		if not node.has("camera") or not extra is Dictionary or not extra.has("rendot_lens"): continue
		var camera := state.get_scene_node(index) as Camera3D
		var lens = extra.rendot_lens
		if not camera or not lens is Array or lens.size() != 5: return "Invalid camera calibration."
		for value in lens:
			if typeof(value) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(value): return "Invalid lens value."
		if lens[0] <= 0 or lens[3] <= 0 or lens[4] <= lens[3]: return "Invalid film gate or clip range."
		var width: float = lens[0] * lens[3]
		camera.keep_aspect = Camera3D.KEEP_WIDTH
		camera.set_frustum(width, Vector2(lens[1], lens[2]) * width, lens[3], lens[4])
	return ""

static func read(path: String, draft_id: String, expected: String = "") -> Dictionary:
	if not Files.safe_directory(path) or not FileAccess.file_exists(path):
		return {"error":"Export candidate.glb in the prepared workspace first."}
	var file := FileAccess.open(path, FileAccess.READ)
	if not file or file.get_length() > MAX_BYTES: return {"error":"Use a readable GLB up to 512 MiB."}
	var bytes := file.get_buffer(file.get_length())
	file.close()
	if not embedded(bytes): return {"error":"Export GLB 2.0 with embedded buffers and textures only."}
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(bytes)
	var review_id := (draft_id + ":" + hash.finish().hex_encode()).sha256_text()
	if not expected.is_empty() and expected != review_id: return {"error":"The candidate changed. Review it again."}
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	state.handle_binary_image_mode = GLTFState.HANDLE_BINARY_IMAGE_MODE_EMBED_AS_UNCOMPRESSED
	state.create_animations = false
	var error := doc.append_from_buffer(bytes, "", state)
	if error != OK: return {"error":"Cannot read the candidate: " + error_string(error)}
	var root := doc.generate_scene(state)
	if not root is Node3D:
		if root: root.free()
		return {"error":"Export a 3D scene."}
	var issue := calibrate(state)
	var meshes := root.find_children("*", "MeshInstance3D", true, false)
	var packed := PackedScene.new()
	if issue.is_empty() and meshes.is_empty(): issue = "Export the reconstructed meshes."
	if issue.is_empty() and packed.pack(root) != OK: issue = "Cannot pack the candidate scene."
	root.free()
	if not issue.is_empty(): return {"error":issue}
	var issues := []
	var views: Dictionary = Worlds.describe(packed, null, issues).views
	if not issues.is_empty(): return {"error":issues[0]}
	if views.is_empty(): return {"error":"Include at least one camera in the export."}
	return {"scene":packed, "views":views, "review_id":review_id, "meshes":meshes.size()}

static func target(config: Resource, world: String) -> Dictionary:
	if not world.is_valid_ascii_identifier() or world in ["with","alias"]:
		return {"error":"Use a new world identifier with letters, digits and underscores."}
	var issues := []
	var worlds := Worlds.registrations(config, issues)
	if not issues.is_empty(): return {"error":issues[0]}
	var path := config.resource_path.get_base_dir().path_join("world").path_join(world + ".scn")
	if worlds.has(world) or FileAccess.file_exists(path): return {"error":"World or file already exists: " + world}
	if not Files.safe_directory(path) or not Files.safe_directory(Worlds.path_for(config)):
		return {"error":"Use a registered game with local world and alias folders."}
	return {"path":path}

static func publish(config: Resource, world: String, packed: PackedScene) -> Dictionary:
	var destination := target(config, world)
	if destination.has("error"): return destination
	var path: String = destination.path
	if DirAccess.make_dir_recursive_absolute(path.get_base_dir()) != OK: return {"error":"Cannot create the world folder."}
	var error := ResourceSaver.save(packed, path, ResourceSaver.FLAG_COMPRESS | ResourceSaver.FLAG_BUNDLE_RESOURCES)
	if error != OK: return {"error":"Cannot save the world: " + error_string(error)}
	var result := Edit.assign(config, 'scene3d "%s" alias %s' % [path, world], "")
	if not result.has("text"):
		if DirAccess.remove_absolute(path) != OK: return {"error":"Registration failed. Check the unregistered file " + path}
		return {"error":result.get("error","Cannot register the world.")}
	if Engine.is_editor_hint(): EditorInterface.get_resource_filesystem().update_file(path)
	return {"path":path, "world":world}
