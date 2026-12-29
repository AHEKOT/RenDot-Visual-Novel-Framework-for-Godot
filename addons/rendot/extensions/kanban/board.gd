@tool
extends RefCounted
## Project-wide task data shared by the editor and MCP.

signal changed

const WriterLock = preload("res://addons/rendot/runtime/writer_lock.gd")
const ImageDecoder = preload("res://addons/rendot/editor/native_data_image_import.gd")
const PATH := "res://rendot_kanban.json"
const IMAGE_DIRECTORY := ".rendot-kanban-images"
const IMAGE_EXTENSIONS := ["png", "jpg", "jpeg", "webp"]
const IMAGE_BYTE_LIMIT := 16 * 1024 * 1024
const VERSION := 1
const TODO := "todo"
const DONE := "done"
const NAME_LIMIT := 48
const TITLE_LIMIT := 160
const DESCRIPTION_LIMIT := 16000
const DEFAULT_BOARD := {
	"version": VERSION,
	"columns": [{"id": TODO, "name": "Todo"}, {"id": "doing", "name": "In Progress"}, {"id": DONE, "name": "Done"}],
	"categories": [],
	"tasks": [],
}

var path: String
var error := ""
var _hash := ""
var _data := DEFAULT_BOARD.duplicate(true)

func _init(board_path := PATH) -> void:
	path = ProjectSettings.globalize_path(board_path)
	reload()

func snapshot() -> Dictionary:
	return _data.duplicate(true)

func reload() -> void:
	var disk := _read_disk()
	if disk.has("error"):
		_set_error(disk.error)
		return
	if disk.hash == _hash and error.is_empty(): return
	var parsed: Variant = DEFAULT_BOARD.duplicate(true) if disk.hash.is_empty() else JSON.parse_string(disk.contents)
	if not _valid_board(parsed):
		_set_error("Invalid Kanban board data. Restore %s to continue." % PATH)
		return
	_data = parsed
	_hash = disk.hash
	error = ""
	changed.emit()

func task(id: String) -> Dictionary:
	var index := _index(_data.tasks, id)
	if index == -1: return {"error": "Unknown task ID: " + id}
	var card: Dictionary = _data.tasks[index].duplicate(true)
	card["completed"] = card.column_id == DONE
	return {"task": card}

func save_task(id: String, fields: Dictionary, expected := {}) -> Dictionary:
	reload()
	if not error.is_empty(): return {"error": error}
	var next := snapshot()
	var index := _index(next.tasks, id)
	if not id.is_empty() and index == -1: return {"error": "Unknown task ID: " + id}
	var card: Dictionary = next.tasks[index] if index != -1 else {
		"id": Crypto.new().generate_random_bytes(16).hex_encode(),
		"title": "", "description": "", "column_id": TODO, "category_id": "",
	}
	var title: String = fields.get("title", card.title).strip_edges()
	if not _valid_label(title, TITLE_LIMIT):
		return {"error": "Enter a single-line title of 1 to %d characters." % TITLE_LIMIT}
	var description: String = fields.get("description", card.description)
	if description.length() > DESCRIPTION_LIMIT:
		return {"error": "The description is limited to %d characters." % DESCRIPTION_LIMIT}
	var column: String = fields.get("column_id", card.column_id)
	if _index(next.columns, column) == -1: return {"error": "Unknown column ID: " + column}
	var category: String = fields.get("category_id", card.category_id)
	if not category.is_empty() and _index(next.categories, category) == -1:
		return {"error": "Unknown category ID: " + category}
	var updated := {"title": title, "description": description, "column_id": column, "category_id": category}
	for field: String in expected:
		if fields.has(field) and card.get(field) != expected[field] and card.get(field) != updated.get(field):
			return {"error": "This field changed while you were editing: %s. Reopen the task to review the latest value." % field.capitalize()}
	if index == -1 or column != card.column_id:
		if index != -1: next.tasks.remove_at(index)
		next.tasks.append(card)
	card.merge(updated, true)
	if fields.has("script_links"):
		if not _valid_script_links(fields.script_links): return {"error": "Invalid RDS links."}
		card["script_links"] = fields.script_links.duplicate(true)
	return _save_task_result(next, card.id)

func replace_script_link(id: String, previous: Dictionary, replacement: Dictionary) -> Dictionary:
	reload()
	if not error.is_empty(): return {"error": error}
	var next := snapshot()
	var index := _index(next.tasks, id)
	if index == -1 or not _valid_script_links([replacement]): return {"error": "Invalid task or RDS link."}
	var links: Array = next.tasks[index].get("script_links", [])
	var position := links.find(previous)
	if position == -1: return {"error": "This RDS link has changed. Reopen the task and retry."}
	links[position] = replacement.duplicate(true)
	return _save_task_result(next, id)

func delete_task(id: String, expected := {}) -> Dictionary:
	reload()
	if not error.is_empty(): return {"error": error}
	var next := snapshot()
	var index := _index(next.tasks, id)
	if index == -1: return {"error": "Unknown task ID: " + id}
	if not expected.is_empty() and task(id).task != expected:
		return {"error": "This task changed. Review it before deleting it."}
	var card: Dictionary = next.tasks.pop_at(index)
	var result := _save(next)
	if not result.has("error"): _remove_image_files(card.get("images", []))
	return result

func add_images(id: String, sources: PackedStringArray) -> Dictionary:
	reload()
	if not error.is_empty(): return {"error": error}
	var next := snapshot()
	var index := _index(next.tasks, id)
	if index == -1: return {"error": "Unknown task ID: " + id}
	var added := []
	for source: String in sources:
		var copied := _copy_image(source)
		if copied.has("error"):
			_remove_image_files(added)
			return copied
		added.append(copied.image)
	if added.is_empty(): return {}
	var card: Dictionary = next.tasks[index]
	var images: Array = card.get("images", [])
	images.append_array(added)
	card["images"] = images
	var result := _save(next)
	if result.has("error"): _remove_image_files(added)
	return result

func remove_image(id: String, image_id: String) -> Dictionary:
	reload()
	if not error.is_empty(): return {"error": error}
	var next := snapshot()
	var index := _index(next.tasks, id)
	if index == -1: return {"error": "Unknown task ID: " + id}
	var card: Dictionary = next.tasks[index]
	var images: Array = card.get("images", [])
	var image_index := _index(images, image_id)
	if image_index == -1: return {"error": "This image is no longer attached."}
	var attachment: Dictionary = images.pop_at(image_index)
	if images.is_empty(): card.erase("images")
	var result := _save(next)
	if not result.has("error"): _remove_image_files([attachment])
	return result

func load_image(attachment: Dictionary) -> Image:
	if not _valid_image(attachment): return null
	var bytes := _image_bytes(_image_path(attachment))
	return ImageDecoder.image_from_bytes(bytes, attachment.name) if not bytes.is_empty() else null

func _copy_image(source: String) -> Dictionary:
	var attachment := {"id": Crypto.new().generate_random_bytes(16).hex_encode(), "name": source.get_file()}
	if not _valid_image(attachment): return {"error": "Choose a PNG, JPEG, or WebP image."}
	var bytes := _image_bytes(source)
	if bytes.is_empty(): return {"error": "Could not read '%s'. Images must be at most 16 MiB." % attachment.name}
	if ImageDecoder.image_from_bytes(bytes, attachment.name) == null:
		return {"error": "Invalid image: " + attachment.name}
	var destination := _image_path(attachment)
	var result := DirAccess.make_dir_recursive_absolute(destination.get_base_dir())
	if result == OK:
		result = preload("res://addons/rendot/runtime/file_output.gd").write(destination, bytes)
	if result != OK:
		_remove_image_files([attachment])
		return {"error": "Could not copy '%s'. %s" % [attachment.name, error_string(result)]}
	return {"image": attachment}

func _image_path(attachment: Dictionary) -> String:
	return path.get_base_dir().path_join(IMAGE_DIRECTORY).path_join(attachment.id + "." + attachment.name.get_extension().to_lower())

func _remove_image_files(images: Array) -> void:
	for attachment: Dictionary in images:
		var file := _image_path(attachment)
		if FileAccess.file_exists(file) and DirAccess.remove_absolute(file) != OK:
			push_warning("Could not remove the Kanban copy of '" + attachment.name + "'.")

static func _image_bytes(file_path: String) -> PackedByteArray:
	var file := FileAccess.open(file_path, FileAccess.READ)
	if file == null: return PackedByteArray()
	var size := file.get_length()
	if size <= 0 or size > IMAGE_BYTE_LIMIT: return PackedByteArray()
	var bytes := file.get_buffer(size)
	return bytes if bytes.size() == size else PackedByteArray()

func move_task(id: String, column: String, before := "") -> Dictionary:
	reload()
	if not error.is_empty(): return {"error": error}
	var next := snapshot()
	var index := _index(next.tasks, id)
	if index == -1: return {"error": "Unknown task ID: " + id}
	if _index(next.columns, column) == -1: return {"error": "Unknown column ID: " + column}
	var card: Dictionary = next.tasks[index]
	if before == id and card.column_id == column: return task(id)
	next.tasks.remove_at(index)
	card.column_id = column
	if before.is_empty():
		next.tasks.append(card)
	else:
		var target := _index(next.tasks, before)
		if target == -1 or next.tasks[target].column_id != column:
			return {"error": "The card to insert before must be in the destination column."}
		next.tasks.insert(target, card)
	return _save_task_result(next, id)

func set_completed(id: String, completed: bool) -> Dictionary:
	reload()
	if not error.is_empty(): return {"error": error}
	var current := task(id)
	if current.has("error") or current.task.completed == completed: return current
	return save_task(id, {"column_id": DONE if completed else TODO})

func add_category(name: String) -> Dictionary:
	return _save_name("categories", "", name)

func save_column(id: String, name: String) -> Dictionary:
	return _save_name("columns", id, name)

func shift_column(id: String, direction: int) -> Dictionary:
	reload()
	if not error.is_empty(): return {"error": error}
	var next := snapshot()
	var index := _index(next.columns, id)
	if index == -1: return {"error": "Unknown column ID: " + id}
	var target := index + direction
	if target < 0 or target >= next.columns.size(): return {}
	var column: Dictionary = next.columns.pop_at(index)
	next.columns.insert(target, column)
	return _save(next)

func _save_name(group: String, id: String, name: String) -> Dictionary:
	reload()
	if not error.is_empty(): return {"error": error}
	name = name.strip_edges()
	if not _valid_label(name, NAME_LIMIT):
		return {"error": "Enter a single-line name of 1 to %d characters." % NAME_LIMIT}
	var next := snapshot()
	var items: Array = next[group]
	var index := _index(items, id)
	if not id.is_empty() and index == -1: return {"error": "Unknown column ID: " + id}
	for item: Dictionary in items:
		if item.id != id and item.name.nocasecmp_to(name) == 0:
			return {"error": "That name is already in use."}
	if index != -1:
		items[index].name = name
	else:
		var item := {"id": Crypto.new().generate_random_bytes(16).hex_encode(), "name": name}
		if group == "columns": items.insert(_index(items, DONE), item)
		else: items.append(item)
	return _save(next)

func _save_task_result(next: Dictionary, id: String) -> Dictionary:
	var result := _save(next)
	return result if result.has("error") else task(id)

func _read_disk() -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		var open_error := FileAccess.get_open_error()
		if open_error == ERR_FILE_NOT_FOUND: return {"hash": "", "contents": ""}
		return {"error": "Could not read the Kanban board. " + error_string(open_error)}
	var size := file.get_length()
	var bytes := file.get_buffer(size)
	file.close()
	if bytes.size() != size: return {"error": "Could not read the complete Kanban board."}
	var contents := bytes.get_string_from_utf8()
	return {"hash": contents.sha256_text(), "contents": contents}

func _save(next: Dictionary) -> Dictionary:
	if next == _data: return {}
	var writer := WriterLock.new()
	var result := writer.acquire(path.get_base_dir().path_join("." + path.get_file() + ".writer"))
	if result != OK: return {"error": "Could not lock the Kanban board. " + error_string(result)}
	var disk := _read_disk()
	if disk.get("hash") != _hash:
		writer.release()
		reload()
		return {"error": "The Kanban board changed on disk. Review it and try again."}
	var contents := JSON.stringify(next, "\t") + "\n"
	result = preload("res://addons/rendot/runtime/file_output.gd").publish(path, contents.to_utf8_buffer())
	writer.release()
	if result != OK: return {"error": "Could not save the Kanban board. " + error_string(result)}
	_hash = contents.sha256_text()
	_data = next
	changed.emit()
	return {}

func _set_error(message: String) -> void:
	if error == message: return
	error = message
	changed.emit()

static func _valid_board(data: Variant) -> bool:
	if not data is Dictionary or data.get("version") != VERSION: return false
	if not data.get("tasks") is Array: return false
	var columns := _named_ids(data.get("columns"))
	var categories := _named_ids(data.get("categories"))
	if not columns.has(TODO) or not columns.has(DONE) or not categories.has(""): return false
	var ids := {}
	var image_ids := {}
	for card: Variant in data.tasks:
		if not card is Dictionary or not _valid_label(card.get("id"), 64) or ids.has(card.id): return false
		if not _valid_label(card.get("title"), TITLE_LIMIT): return false
		if not card.get("description") is String or card.description.length() > DESCRIPTION_LIMIT: return false
		if card.get("column_id") == "" or not columns.has(card.get("column_id")): return false
		if not categories.has(card.get("category_id")): return false
		if not _valid_script_links(card.get("script_links", [])): return false
		var images: Variant = card.get("images", [])
		if not images is Array: return false
		for attachment: Variant in images:
			if not _valid_image(attachment) or image_ids.has(attachment.id): return false
			image_ids[attachment.id] = true
		ids[card.id] = true
	return true

static func _valid_script_links(links: Variant) -> bool:
	if not links is Array: return false
	for link in links:
		if not link is Dictionary: return false
		var file: Variant = link.get("path")
		if not file is String or not file.begins_with("res://") or file.get_extension() != "rds": return false
		if file.contains("\\") or ".." in file.trim_prefix("res://").split("/"): return false
		for key in ["line", "last_line", "start", "length"]:
			var value: Variant = link.get(key)
			if not (value is float or value is int) or value < 0 or value > 2147483647 or value != floor(value): return false
		if link.line < 1 or link.last_line < link.line or link.length < 1: return false
		for key in ["sample", "digest", "revision", "label", "before", "after"]:
			if not link.get(key) is String: return false
		if link.sample.is_empty() or link.sample.length() > mini(160, int(link.length)) or link.before.length() > 80 or link.after.length() > 80: return false
		if link.has("scope") and not link.scope is String: return false
		if link.has("ambiguous") and not link.ambiguous is bool: return false
		if link.digest.length() != 64 or link.revision.length() != 64: return false
	return true

static func _valid_image(attachment: Variant) -> bool:
	if not attachment is Dictionary: return false
	var id: Variant = attachment.get("id")
	return id is String and id.length() == 32 and id == id.to_lower() and id.is_valid_hex_number(false) \
		and _valid_label(attachment.get("name"), 255) and attachment.name.get_extension().to_lower() in IMAGE_EXTENSIONS

static func _named_ids(items: Variant) -> Dictionary:
	if not items is Array: return {}
	var ids := {}
	var names := {}
	for item: Variant in items:
		if not item is Dictionary or not _valid_label(item.get("id"), 64) or ids.has(item.id): return {}
		if not _valid_label(item.get("name"), NAME_LIMIT) or names.has(item.name.to_lower()): return {}
		ids[item.id] = true
		names[item.name.to_lower()] = true
	ids[""] = true
	return ids

static func _valid_label(value: Variant, limit: int) -> bool:
	return value is String and not value.strip_edges().is_empty() and value.length() <= limit and not value.contains("\n") and not value.contains("\r")

static func _index(items: Array, id: String) -> int:
	return items.find_custom(func(item: Dictionary): return item.id == id)
