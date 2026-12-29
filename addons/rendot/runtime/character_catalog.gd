@tool
class_name RenDotCharacterCatalog
extends Resource

const Character = preload("res://addons/rendot/runtime/character_definition.gd")
const AssetCatalog = preload("res://addons/rendot/runtime/asset_catalog.gd")
@export var characters: Array[Character] = []:
	set(value):
		characters = value
		notify_property_list_changed()
		emit_changed()
@export_storage var initialization_order := {}

func by_alias(id: String) -> Character:
	if not id.is_empty():
		for entry in characters:
			if entry != null and entry.alias == id: return entry
	return null

## Group the indexed textures once. An exact character folder wins over a shorter
## prefix, so a separate actor named ann_marie owns that folder ahead of ann.
func sprite_sources(root: String, paths: Array, include_shared_sides := false) -> Dictionary:
	var sources := {}
	var owners := {}
	for character in characters:
		if character != null: sources[character] = {}
	for path: String in paths:
		if not path.begins_with(root + "/") or path.get_extension().to_lower() not in AssetCatalog.IMAGE_EXTENSIONS: continue
		var relative := path.trim_prefix(root + "/")
		var directory_root := root
		var shared_sides := include_shared_sides and relative.get_slice("/", 0).nocasecmp_to("sides") == 0
		if shared_sides:
			directory_root = root.path_join(relative.get_slice("/", 0))
			relative = path.trim_prefix(directory_root + "/")
		var folder := directory_root.path_join(relative.get_slice("/", 0)) if "/" in relative else directory_root
		if not owners.has(folder):
			var longest := 0
			var matches := []
			var dirname := folder.get_file().to_lower()
			for character: Character in sources:
				if folder == directory_root: break
				for key in [character.alias.to_lower(), character.stage_tag().to_lower()]:
					if key.is_empty() or (dirname != key and not dirname.begins_with(key + "_")): continue
					if key.length() > longest:
						matches.clear()
						longest = key.length()
					if key.length() == longest and character not in matches: matches.append(character)
			owners[folder] = matches
		var stem := path.get_file().get_basename().to_lower()
		for character: Character in sources:
			var directory := character.custom_sprite_folder.trim_suffix("/")
			if not directory.begins_with(root + "/") or not path.begins_with(directory + "/"):
				directory = folder
				var tag := character.stage_tag()
				var named_side := not tag.is_empty() and (stem.begins_with("side " + tag + " ") or (include_shared_sides and stem == "side " + tag))
				if not (include_shared_sides and named_side):
					if not character.custom_sprite_folder.is_empty() and not shared_sides: continue
					if character not in owners[folder] and (tag.is_empty() or not (stem == tag or stem.begins_with(tag + " ") or named_side)): continue
			sources[character].get_or_add(directory, []).append(path)
	return sources

func bind_assets(asset_root: String, assets: Dictionary, issues: Array, explicit_aliases := {}) -> void:
	var root := asset_root.trim_suffix("/").path_join("sprites")
	var files := {}
	for target in assets.values():
		if target is String and target.begins_with(root + "/") and target.get_extension().to_lower() in AssetCatalog.IMAGE_EXTENSIONS:
			files[target] = true
	var sources := sprite_sources(root, files.keys())
	var choices := {}
	var ambiguous := {}
	var explicit := {}
	for character: Character in sources:
		var tag := character.stage_tag()
		if not character.custom_sprite_folder.is_empty() and not character.custom_sprite_folder.begins_with(root + "/"):
			asset_error(issues, "Choose a character folder under " + root)
		for textures: Array in sources[character].values():
			for path: String in textures:
				var stem := path.get_file().get_basename().to_lower()
				var name := stem if stem == tag or stem.begins_with(tag + " ") or stem.begins_with("side " + tag + " ") else tag + " " + stem
				if choices.has(name) and choices[name] != path: ambiguous[name] = true
				choices[name] = path
		for pose in character.sprite_name_overrides:
			if pose == null:
				asset_error(issues, "Assign a sprite name override for " + tag)
				continue
			var target: String = ResourceUID.ensure_path(pose.texture) if pose.texture.begins_with("uid://") else pose.texture
			var name := (tag + " " + pose.attributes.strip_edges()).strip_edges()
			if not files.has(target):
				var missing := (target.begins_with(root + "/") or target.begins_with("uid://")) and not ResourceLoader.exists(target) and not FileAccess.file_exists(target)
				asset_error(issues, "Choose a sprite inside " + root + "/ for " + name, "warning" if missing else "error")
			elif explicit.has(name): asset_error(issues, "Duplicate sprite name override: " + name)
			else: explicit[name] = target
	for name in choices:
		if not ambiguous.has(name) and not explicit_aliases.has(name): assets[name] = choices[name]
	assets.merge(explicit, true)

func asset_error(issues: Array, message: String, severity := "error") -> void:
	issues.append({"file": resource_path, "line": 1, "code": "character-pose", "severity": severity, "message": message})
