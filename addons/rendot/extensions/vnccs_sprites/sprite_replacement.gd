@tool
extends RefCounted
## Publish sprites with backups and persistent completion receipts.

const Client = preload("res://addons/rendot/extensions/vnccs_sprites/comfy_client.gd")
const Source = preload("res://addons/rendot/language/source_document.gd")
const Story = preload("res://addons/rendot/extensions/vnccs_sprites/story_index.gd")
const Project = preload("res://addons/rendot/editor/project_service.gd")
const UPSCALE := "sprite-upscale"
const INPUT_FORMATS := ["png", "jpg", "jpeg", "webp"]

static func backup_root(operation: String) -> String:
	if operation == "sprite-regeneration": return "res://.godot/backup/sprite-regeneration"
	return "res://backup/" + operation

static func pending_path(operation: String) -> String:
	return "res://.godot/rendot-%s.pending.json" % operation

static func staging_prefix(operation: String) -> String:
	return "res://.godot/rendot-%s-" % operation

static func files(game: Resource, character: Resource) -> Array[String]:
	var root := Story.sprites_root(game)
	var groups: Dictionary = game.characters.sprite_sources(root, Source.files(root), true).get(character, {})
	var found: Array[String] = []
	for paths: Array in groups.values(): found.append_array(paths)
	found.sort()
	return found

static func prepare(root: String, paths: Array[String]) -> Dictionary:
	if paths.is_empty(): return {"error": "The selected character has no sprites."}
	if FileAccess.file_exists(pending_path(UPSCALE)):
		return {"error": "Recover the previous sprite replacement before starting a new run."}
	if not safe_directory(receipt_directory()):
		return {"error": "The upscale completion directory is unsafe."}
	var entries: Array[Dictionary] = []
	var seen := {}
	for path: String in paths:
		if seen.has(path): continue
		if path.get_extension().to_lower() not in INPUT_FORMATS:
			return {"error": "Upscaling requires %s sprites. Cannot replace %s in its original format." % [
				", ".join(INPUT_FORMATS).to_upper(), path.get_file()]}
		if not path.begins_with(root + "/") or not safe_directory(path) or not FileAccess.file_exists(path):
			return {"error": "Cannot safely replace sprite %s." % path}
		var sha := FileAccess.get_sha256(path)
		if sha.is_empty(): return {"error": "Cannot read sprite %s." % path}
		var receipt := receipt_path(path, sha)
		if not safe_directory(receipt): return {"error": "The upscale completion record is unsafe."}
		entries.append({"path": path, "original_sha": sha, "installed": FileAccess.file_exists(receipt)})
		seen[path] = true
	return {"entries": entries}

static func receipt_directory() -> String:
	return backup_root(UPSCALE).path_join(".completed")

static func receipt_path(path: String, sha: String) -> String:
	return receipt_directory().path_join(path.sha256_text() + "-" + sha)

static func safe_directory(path: String) -> bool:
	if not path.begins_with("res://") or path != path.simplify_path(): return false
	var parent := "res://"
	for part: String in path.trim_prefix("res://").split("/", false):
		var directory := DirAccess.open(parent)
		if directory != null and directory.is_link(part): return false
		parent = parent.path_join(part)
	return true

static func regenerate(path: String, image: Image, original_sha: String, backup: String) -> String:
	var extension := path.get_extension().to_lower()
	if extension not in INPUT_FORMATS: return "Unsupported sprite format."
	if not safe_directory(path): return "Cannot safely replace " + path
	var entry := {"path": path, "original_sha": original_sha}
	if entry.original_sha.is_empty(): return "Cannot back up " + path
	var staged := staging_prefix("regeneration") + Crypto.new().generate_random_bytes(12).hex_encode() + "." + extension
	var issue := install(entry, image, staged, backup, false)
	if FileAccess.file_exists(staged): DirAccess.remove_absolute(staged)
	return issue

static func install(entry: Dictionary, image: Image, staged: String, backup: String, upscale := true) -> String:
	var path: String = entry.path
	var copy := backup.path_join(path.trim_prefix("res://"))
	if not safe_directory(staged) or not safe_directory(copy):
		return "Cannot safely stage or back up " + path
	if save_image(image, staged) != OK: return "Could not stage the result for " + path
	var result_sha := FileAccess.get_sha256(staged)
	if result_sha.is_empty(): return "Could not verify the staged sprite " + path
	if not safe_directory(path) or FileAccess.get_sha256(path) != entry.original_sha:
		return "The original sprite changed during processing: " + path
	if DirAccess.make_dir_recursive_absolute(copy.get_base_dir()) != OK:
		return "Could not create a safe sprite backup directory."
	# The editor cache is already excluded. Only mark a visible backup tree.
	var ignore := "res://backup/.gdignore" if backup.begins_with("res://backup/") else backup.path_join(".gdignore")
	if not backup.begins_with("res://.godot/") and not FileAccess.file_exists(ignore):
		if not safe_directory(ignore): return "Cannot safely exclude the backup from Godot import."
		var marker := FileAccess.open(ignore, FileAccess.WRITE)
		if marker == null: return "Could not exclude the backup from Godot import."
		marker.close()
	if FileAccess.file_exists(copy): return "A backup already exists for " + path
	if DirAccess.copy_absolute(path, copy) != OK or FileAccess.get_sha256(copy) != entry.original_sha:
		return "Could not back up " + path
	if upscale:
		var receipt := receipt_path(path, result_sha)
		if not safe_directory(receipt) or DirAccess.make_dir_recursive_absolute(receipt_directory()) != OK:
			return "Could not create a safe upscale completion directory."
		# A receipt counts only when the project file matches the result, including across a crash during publication.
		var record := FileAccess.open(receipt, FileAccess.WRITE)
		if record == null: return "Could not record the completed upscale for " + path
		record.close()
	if not safe_directory(path) or FileAccess.get_sha256(path) != entry.original_sha \
			or DirAccess.rename_absolute(staged, path) != OK:
		return "Could not replace " + path
	return ""

static func wait_for_outputs(client: Client, prompt: Dictionary, deadline := Time.get_ticks_msec() + 30 * 60 * 1000) -> Dictionary:
	if Time.get_ticks_msec() >= deadline: return {"error": "Generation timed out before submission."}
	var queued := await client.queue_prompt(prompt)
	if queued.has("error"): return queued
	var next_queue_check := Time.get_ticks_msec() + 30_000
	var timeouts := 0
	while Time.get_ticks_msec() < deadline:
		var missing_from_queue := false
		if Time.get_ticks_msec() >= next_queue_check:
			next_queue_check = Time.get_ticks_msec() + 30_000
			var queue := await client.json("/queue")
			if not queue.has("error") and queue.value is Dictionary \
					and queue.value.get("queue_running") is Array and queue.value.get("queue_pending") is Array:
				var matches_job := func(item): return item is Array and item.size() > 1 and item[1] == queued.id
				missing_from_queue = not queue.value.queue_running.any(matches_job) and not queue.value.queue_pending.any(matches_job)
		# A job can move from the queue to history between requests.
		var response := await client.history(queued.id)
		if response.get("transport_result") == HTTPRequest.RESULT_TIMEOUT:
			timeouts += 1
			if timeouts < 3:
				await client.get_tree().create_timer(1.0).timeout
				continue
		if response.has("error"): return {"error": "%s (job %s)" % [response.error, queued.id]}
		timeouts = 0
		if not response.entry is Dictionary: return {"error": "ComfyUI returned invalid sprite history."}
		if not response.entry.is_empty():
			var entry: Dictionary = response.entry
			var failure := Client.execution_error(entry)
			if not failure.is_empty(): return {"error": "%s (job %s)" % [failure, queued.id]}
			if not entry.get("outputs") is Dictionary: return {"error": "ComfyUI returned no sprite output."}
			return {"outputs": entry.outputs}
		if missing_from_queue: return {"error": "ComfyUI no longer lists job %s." % queued.id}
		await client.get_tree().create_timer(1.0).timeout
	return {"error": "Timed out waiting for ComfyUI job %s. Check its status before retrying." % queued.id}

static func download_preview(client: Client, outputs: Dictionary, output_id: String) -> Dictionary:
	var preview: Variant = outputs.get(output_id)
	var images: Variant = preview.get("images") if preview is Dictionary else null
	if not images is Array or images.size() != 1 or not images[0] is Dictionary:
		return {"error": "ComfyUI must return exactly one image for each sprite."}
	return await client.output_image(images[0])

static func save_image(image: Image, path: String) -> Error:
	match path.get_extension():
		"jpg", "jpeg": return image.save_jpg(path, 1.0)
		"webp": return image.save_webp(path)
		_: return image.save_png(path)

static func recover(root: String, operation: String) -> Dictionary:
	if not FileAccess.file_exists(pending_path(operation)): return {"paths": []}
	if not safe_directory(pending_path(operation)): return {"error": "The sprite recovery file is unsafe."}
	var journal := Project.read_json(pending_path(operation))
	var id := str(journal.get("id", ""))
	if journal.get("root") != root or id.length() != 32 or not id.is_valid_hex_number() or not journal.get("entries") is Array:
		return {"error": "Could not read sprite recovery data. Review the files in " + backup_root(operation)}
	var backup := backup_root(operation).path_join(id)
	var paths := PackedStringArray()
	for entry in journal.entries:
		if not entry is Dictionary or not entry.get("path") is String:
			return {"error": "Could not read sprite recovery data. Review the files in " + backup}
		var path: String = entry.path
		var copy := backup.path_join(path.trim_prefix("res://"))
		if not path.begins_with(root + "/") or not safe_directory(path) or not safe_directory(copy) \
				or not FileAccess.file_exists(copy) or FileAccess.get_sha256(copy) != entry.get("original_sha"):
			return {"error": "Could not verify the original sprite backup for " + path}
		var current := FileAccess.get_sha256(path) if FileAccess.file_exists(path) else ""
		if current == entry.original_sha: continue
		if not current.is_empty() and current != entry.get("result_sha"):
			return {"error": "A sprite was edited during recovery. Its original is available in " + backup}
		var temporary := staging_prefix(operation) + id + ".restore"
		if not safe_directory(temporary) or DirAccess.copy_absolute(copy, temporary) != OK \
				or DirAccess.rename_absolute(temporary, path) != OK:
			return {"error": "Could not restore " + path + ". Its original is available in " + backup}
		paths.append(path)
	if DirAccess.remove_absolute(pending_path(operation)) != OK: return {"error": "Could not finish recovering the sprite replacement."}
	return {"paths": paths}
