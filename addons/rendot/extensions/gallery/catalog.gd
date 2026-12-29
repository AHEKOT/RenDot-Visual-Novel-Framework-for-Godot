@tool
class_name RenDotCGGallery
extends Resource

const Entry = preload("res://addons/rendot/extensions/gallery/entry.gd")
const Assets = preload("res://addons/rendot/runtime/asset_catalog.gd")

@export var entries: Array[Entry] = []
## Folder relative to GameConfig.asset_root. Leave blank for manual entries only.
@export var auto_import_folder := ""

func catalog(asset_root: String, assets: Dictionary) -> Dictionary:
	var result := {"entries": {}, "order": []}
	for entry in entries:
		if entry == null or not valid_id(entry.id) or entry.images.is_empty() or "" in entry.images:
			return {"error": "CG entries require a valid ID and at least one image reference."}
		var problem := add_entry(result, entry.id, Array(entry.images))
		if not problem.is_empty(): return {"error": problem}
	if not auto_import_folder.is_empty():
		var relative := auto_import_folder.trim_suffix("/")
		if relative != relative.simplify_path() or relative.is_absolute_path() or relative.get_slice("/", 0) not in Assets.STAGE_FOLDERS:
			return {"error": "CG auto-import requires a folder within the game's stage assets."}
		var prefix := asset_root.path_join(relative) + "/"
		var paths := {}
		for path: String in assets.values():
			if path.begins_with(prefix) and path.get_extension().to_lower() in Assets.IMAGE_EXTENSIONS:
				paths[path] = true
		var ordered := paths.keys()
		ordered.sort()
		for path: String in ordered:
			var id := path.get_file().get_basename()
			if not valid_id(id): return {"error": "Invalid CG filename for auto-import: " + path}
			var problem := add_entry(result, id, [path])
			if not problem.is_empty(): return {"error": problem + " (" + path + ")"}
	if result.entries.is_empty(): return {"error": "Add a CG entry or choose a folder containing images."}
	return result

static func valid_id(id: String) -> bool:
	return not id.is_empty() and id == id.strip_edges() and not id.contains("\n") and not id.contains("\r")

static func add_entry(result: Dictionary, id: String, images: Array) -> String:
	if result.entries.has(id): return "Duplicate CG ID: " + id
	result.entries[id] = images
	result.order.append(id)
	return ""
