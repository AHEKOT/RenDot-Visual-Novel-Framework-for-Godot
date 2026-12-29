@tool
extends RefCounted
## Background candidates live outside the game's asset tree until Import Accepted.
const Index = preload("../../editor/asset_index.gd")
const Catalog = preload("../../runtime/asset_catalog.gd")
const Output = preload("../../runtime/file_output.gd")
const Replacement = preload("sprite_replacement.gd")
const References = preload("references.gd")
const Batch = preload("batch.gd")

var game: Resource
var root := ""
var files := {}
var reserved := {}
var pending := {}
var folder := "backgrounds"

func scan(config: Resource, preview := false) -> void:
	var directory: String = config.asset_root.path_join(folder) if config != null and not config.asset_root.is_empty() else ""
	if config != game or root != directory: pending.clear()
	game = config
	root = directory
	files.clear()
	reserved.clear()
	if root.is_empty(): return
	var game_root := game.resource_path.get_base_dir()
	var index: Dictionary
	# EditorFileSystem already indexed these paths and their UIDs. Publication
	# still checks the live filesystem, including files outside the editor cache.
	if preview and Engine.is_editor_hint() and not EditorInterface.get_resource_filesystem().is_scanning():
		var paths := func(directory: String, _issues: Array): return Index.indexed_editor_paths(directory)
		index = Catalog.build(game, game_root, paths, true)
	else:
		index = Index.build(game, game_root)
	reserved.merge(index.conflicts)
	for id in Catalog.image_names(index.assets):
		var path: String = index.assets[id]
		if not reserved.has(id) and path.begins_with(root + "/") and path.get_extension().to_lower() in Replacement.INPUT_FORMATS:
			files[id] = path
		else:
			reserved[id] = path
	# A native scene can use a same-named background as its texture.
	# Preserve that backing file, but never create a new shadowed name.
	for id in game.stage_scenes:
		if not files.has(id): reserved[id] = true

func groups() -> Dictionary:
	var names := files.merged(pending).keys()
	names.sort()
	var result := {}
	for id: String in names:
		var base: String = pending[id].base if pending.has(id) else id
		var prefix := id.get_slice(" ", 0)
		for word in id.split(" ").slice(1):
			if result.has(prefix):
				base = prefix
				break
			prefix += " " + word
		var tags: Array = result.get_or_add(base, [])
		if base != id: tags.append(id.trim_prefix(base + " "))
	return result

static func full_name(base: String, tag: String) -> String:
	return base if tag.is_empty() else base + " " + tag

func target(base: String, tag: String) -> String:
	var id := full_name(base, tag)
	if files.has(id): return files[id]
	var directory: String = files[base].get_base_dir() if files.has(base) else root
	return directory.path_join(id + ".png")

func plan(base: String, tags: Array, existing: bool) -> Dictionary:
	if root.is_empty(): return {"error": "Register a game with an asset folder."}
	var known := groups().has(base)
	if existing and not known: return {"error": "The background is no longer available."}
	if not existing and known:
		return {"error": "Select the existing background to replace it."}
	if not files.has(base) and not base.is_valid_ascii_identifier():
		return {"error": "Use a background name with letters, digits and underscores."}
	var entries := {}
	var paths := {}
	for tag: String in tags:
		var id := full_name(base, tag)
		if not existing and (files.has(id) or pending.has(id)):
			return {"error": "Select the existing background to replace " + id + "."}
		if not tag.is_empty() and not files.has(id) and not tag.is_valid_ascii_identifier():
			return {"error": "Invalid variant name."}
		var path := target(base, tag)
		if reserved.has(id) or paths.has(path) or not Replacement.safe_directory(path):
			return {"error": "Unavailable background name: " + id}
		var sha := ""
		if files.has(id):
			sha = FileAccess.get_sha256(path)
			if sha.is_empty(): return {"error": "Cannot read " + path}
		elif FileAccess.file_exists(path):
			return {"error": "File already exists: " + path}
		if pending.has(id) and (pending[id].path != path or pending[id].sha != sha):
			return {"error": "The file changed. Discard the previous result for " + id + "."}
		entries[tag] = {"base": base, "path": path, "sha": sha, "accepted": false}
		paths[path] = true
	return {"entries": entries}

# Stage textures render at native size. Crop around the center without stretching the art.
static func fit(image: Image, size: Vector2i) -> Image:
	if image.get_size() == size: return image
	var scale := minf(float(image.get_width()) / size.x, float(image.get_height()) / size.y)
	var crop := Vector2i((Vector2(size) * scale).round()).max(Vector2i.ONE)
	var result := image.get_region(Rect2i(Vector2i((image.get_size() - crop) * 0.5), crop))
	if crop != size: result.resize(size.x, size.y, Image.INTERPOLATE_LANCZOS)
	return result

func stage(entries: Dictionary, images: Dictionary, output_size := Vector2i.ZERO) -> String:
	var candidates := {}
	for tag: String in entries:
		var entry: Dictionary = entries[tag]
		var size := Vector2i(game.design_size) if output_size == Vector2i.ZERO else output_size
		if not entry.sha.is_empty():
			var original := Batch.read_source_image(entry.path)
			if original == null: return "Cannot read " + entry.path
			size = original.get_size()
		var image: Image = images.get(tag)
		if image == null or image.is_empty() or size.x <= 0 or size.y <= 0: return "Invalid background image size."
		entry.reference = References.store(fit(image, size))
		if entry.reference.is_empty(): return "Cannot save the background preview."
		candidates[full_name(entry.base, tag)] = entry
	pending.merge(candidates, true)
	return ""

func preview_path(id: String) -> String:
	return References.resolve(pending[id].reference) if pending.has(id) else files.get(id, "")

func accepted_ids() -> Array:
	return pending.keys().filter(func(id): return pending[id].accepted)

func import_accepted(only_ids := []) -> Dictionary:
	scan(game)
	var ids := accepted_ids()
	if not only_ids.is_empty():
		ids = ids.filter(func(id): return id in only_ids)
		if ids.size() != only_ids.size(): return {"error":"Choose distinct accepted background IDs."}
	var replaced := PackedStringArray()
	var added := PackedStringArray()
	var seen := {}
	for id: String in ids:
		var entry: Dictionary = pending[id]
		var path: String = entry.path
		if not path.begins_with(root + "/") or not Replacement.safe_directory(path) or reserved.has(id) or seen.has(path):
			return {"error": "Unavailable background target: " + path}
		seen[path] = true
		if entry.sha.is_empty():
			if files.has(id) or FileAccess.file_exists(path): return {"error": "Background already exists: " + id}
		elif files.get(id) != path or FileAccess.get_sha256(path) != entry.sha:
			return {"error": "Background changed since review: " + id}
		var preview := References.resolve(entry.reference)
		if preview.is_empty() or FileAccess.get_sha256(preview) != entry.reference.trim_prefix(References.PREFIX):
			return {"error": "Missing or changed result for " + id}
	var backup := "res://.godot/backup/background-regeneration/" + Crypto.new().generate_random_bytes(12).hex_encode()
	for id: String in ids:
		var entry: Dictionary = pending[id]
		var path: String = entry.path
		var source := References.resolve(entry.reference)
		var issue := ""
		if entry.sha.is_empty():
			if DirAccess.make_dir_recursive_absolute(path.get_base_dir()) != OK or FileAccess.file_exists(path) \
					or Output.publish(path, FileAccess.get_file_as_bytes(source)) != OK:
				issue = "Cannot import " + path
			else: added.append(path)
		else:
			issue = Replacement.regenerate(path, Batch.read_source_image(source), entry.sha, backup)
			if issue.is_empty(): replaced.append(path)
		if not issue.is_empty():
			for file in added:
				if DirAccess.remove_absolute(file) != OK: issue += "\nCannot remove " + file
			for file in replaced:
				if DirAccess.copy_absolute(backup.path_join(file.trim_prefix("res://")), file) != OK:
					issue += "\nRecover " + file + " from " + backup
			return {"error": issue}
	for id in ids: pending.erase(id)
	Index.invalidate_folders()
	scan(game)
	return {"added": added, "replaced": replaced}
