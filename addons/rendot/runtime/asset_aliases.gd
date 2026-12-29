@tool
class_name RenDotAssetAliases
extends Resource

const Entry = preload("res://addons/rendot/runtime/asset_alias.gd")
const GROUPS := {
	"backgrounds": "backgrounds", "cg": "cg", "sprites": "images", "images": "images",
	"gui": "gui", "sounds": "audio", "fonts": "fonts", "video": "video",
}
const CATALOGS := ["backgrounds", "cg", "images", "gui", "audio", "fonts", "video"]

@export var entries: Array[Entry] = []

static func catalog_path(root: String, group: String) -> String:
	return root.path_join("aliases").path_join(group + ".tres")

static func group_for(asset_root: String, path: String) -> String:
	var prefix := asset_root.trim_suffix("/") + "/"
	if not path.begins_with(prefix): return ""
	return GROUPS.get(path.trim_prefix(prefix).get_slice("/", 0), "")
