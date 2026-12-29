@tool
extends RefCounted
## Stable original paths plus the standard Ren'Py image/audio/font search roots.
## Exact spellings win. Case-insensitive aliases are added only when unambiguous.
const IMAGE_EXTENSIONS := ["png", "jpg", "jpeg", "webp", "svg", "bmp"]
const Aliases = preload("res://addons/rendot/runtime/asset_aliases.gd")
const FOLDERS := ["backgrounds", "sprites", "cg", "images", "gui", "sounds", "fonts", "video"]
const STAGE_FOLDERS := ["backgrounds", "sprites", "cg", "images"]

static func accepts(category: String, extension: String) -> bool:
	match category:
		"sounds": return extension in ["ogg", "wav", "mp3"]
		"video": return extension in ["ogv"]
		"fonts": return extension in ["otf", "ttf", "fnt", "fontdata"]
		_: return (category in STAGE_FOLDERS or category == "gui") and extension in IMAGE_EXTENSIONS

static func aliases(original: String, image_directories: Array = ["images"]) -> Array[String]:
	var result: Array[String] = [original]
	for directory in image_directories:
		if original.begins_with(directory + "/"): result.append(original.trim_prefix(directory + "/"))
	for prefix in ["audio/", "fonts/"]:
		if original.begins_with(prefix): result.append(original.trim_prefix(prefix))
	return result

static func populate(assets: Dictionary, entries: Array, root: String, image_directories: Array = ["images"]) -> Array:
	var issues := []
	var folded := {}
	var conflicts := {}
	entries = entries.filter(func(entry): return FileAccess.file_exists(root.path_join(entry.target)))
	var original := {}
	for entry in entries:
		original.get_or_add(entry.source, root.path_join(entry.target))
	# Root files take precedence over search-root fallbacks.
	for entry in entries:
		for alias in aliases(entry.source, image_directories):
			original.get_or_add(alias, root.path_join(entry.target))
	# Ren'Py imports resolve implicit image names in sorted source order. Native
	# filename collisions stay ambiguous; explicit image declarations take priority.
	var automatic := {}
	var sorted_entries := entries.duplicate()
	sorted_entries.sort_custom(func(a, b): return str(a.source) < str(b.source))
	for directory in image_directories:
		for entry in sorted_entries:
			var source: String = entry.source
			if not source.begins_with(directory + "/") or source.get_extension().to_lower() not in IMAGE_EXTENSIONS: continue
			var name := source.get_file().get_basename().to_lower().get_slice("@", 0)
			automatic.get_or_add(name, original[source])
	assets.merge(automatic, true)
	assets.merge(original, true)
	for alias in assets:
		var key: String = alias.to_lower()
		if folded.has(key) and folded[key] != assets[alias]: conflicts[key] = true
		else: folded[key] = assets[alias]
	for key in folded:
		if not conflicts.has(key) and not assets.has(key): assets[key] = folded[key]
	for key in conflicts:
		issues.append({"file": key, "line": 1, "code": "asset-case-collision", "severity": "warning", "message": "Multiple assets differ only by case. Exact source spelling is required: " + key})
	for font in ["DejaVuSans.ttf", "DejaVuSans-Bold.ttf"]:
		if not assets.has(font): assets[font] = "res://addons/rendot/assets/fonts/" + font
	return issues

static func resolve(assets: Dictionary, name: String) -> String:
	if assets.has(name): return assets[name]
	if name.begins_with("uid://"):
		var uid := ResourceUID.text_to_id(name)
		if not ResourceUID.has_id(uid): return ""
		var path := ResourceUID.get_id_path(uid)
		# Only paths present in this game's scoped index are legal story resources.
		var suffix := path.trim_prefix("res://")
		while "/" in suffix:
			if assets.get(suffix, "") == path: return path
			suffix = suffix.substr(suffix.find("/") + 1)
		return ""
	var folded := name.to_lower()
	if not assets.has(folded): return ""
	var target: String = assets[folded]
	for alias: String in assets:
		if assets[alias] != target and alias.to_lower() == folded: return ""
	return target

static func image_names(assets: Dictionary) -> PackedStringArray:
	var names := PackedStringArray()
	for name in assets:
		if not name is String or name.is_empty() or not name.get_extension().is_empty() or "/" in name: continue
		if str(assets[name]).get_extension().to_lower() in IMAGE_EXTENSIONS: names.append(name)
	names.sort()
	return names

static func resolve_audio(assets: Dictionary, name: String) -> String:
	var path := resolve(assets, "audio." + name) if name.is_valid_identifier() else ""
	if path.is_empty(): path = resolve(assets, name)
	return path if path.get_extension().to_lower() in ["ogg", "wav", "mp3"] else ""

static func build(config: Resource, root: String, scan: Callable = Callable(), uids_indexed := false) -> Dictionary:
	var assets := {}
	var files := {}
	var short_names := {}
	var conflicts := {}
	var issues := []
	for folder in FOLDERS if not config.asset_root.is_empty() else []:
		var directory: String = config.asset_root.path_join(folder)
		var paths: Array[String] = scan.call(directory, issues) if scan.is_valid() else resource_files(directory)
		for path in paths:
			var extension := path.get_extension().to_lower()
			if not accepts(folder, extension) and not (folder == "fonts" and (path.ends_with(".fontgroup.tres") or path.ends_with(".bitmapfont.res"))): continue
			files[path] = true
			if not uids_indexed: register_media_uid(path)
			assets[path] = path
			assets[path.trim_prefix(config.asset_root + "/")] = path
			assets[path.trim_prefix(root + "/")] = path
			var name := path.get_file().get_basename().to_lower().get_slice("@", 0)
			if folder in STAGE_FOLDERS:
				add_short(short_names, conflicts, name, path)
			elif folder == "fonts":
				add_short(short_names, conflicts, path.trim_prefix(directory + "/"), path)
				add_short(short_names, conflicts, path.get_file(), path)
			elif folder == "sounds":
				add_short(short_names, conflicts, path.trim_prefix(directory + "/"), path)
				add_short(short_names, conflicts, path.get_file(), path)
				if name.is_valid_identifier(): add_short(short_names, conflicts, "audio." + name, path)
	for name: String in conflicts.keys():
		var sprite := matching_costume_sprite(config.asset_root.path_join("sprites"), name, conflicts[name])
		if not sprite.is_empty():
			short_names[name] = sprite
			conflicts.erase(name)
	for name in short_names:
		if not conflicts.has(name) and not assets.has(name): assets[name] = short_names[name]
	for font in ["DejaVuSans.ttf", "DejaVuSans-Bold.ttf"]:
		assets.get_or_add(font, "res://addons/rendot/assets/fonts/" + font)
	var missing_backdrops := {}
	var bindings := explicit_bindings(config.asset_root, root, files, issues, missing_backdrops)
	assets.merge(bindings, true)
	for alias in bindings: conflicts.erase(alias)
	if config.get("characters") != null: config.characters.bind_assets(config.asset_root, assets, issues, bindings)
	return {"assets": assets, "issues": issues, "conflicts": conflicts, "bindings": bindings, "missing_backdrops": missing_backdrops}

static func resource_files(directory: String) -> Array[String]:
	var paths: Array[String] = []
	if not DirAccess.dir_exists_absolute(directory): return paths
	for name in ResourceLoader.list_directory(directory):
		if name.ends_with("/"):
			paths.append_array(resource_files(directory.path_join(name.trim_suffix("/"))))
		else:
			paths.append(directory.path_join(name))
	return paths

static func register_media_uid(path: String) -> void:
	var uid := ResourceLoader.get_resource_uid(path)
	if uid == ResourceUID.INVALID_ID:
		# Fresh imports and selected-resource packs may use a different UID cache.
		var identifier := FileAccess.get_file_as_string(path + ".uid").strip_edges() if FileAccess.file_exists(path + ".uid") else ""
		if identifier.is_empty() and FileAccess.file_exists(path + ".import"):
			var metadata := ConfigFile.new()
			if metadata.load(path + ".import") == OK: identifier = metadata.get_value("remap", "uid", "")
		uid = ResourceUID.text_to_id(identifier)
	if uid != ResourceUID.INVALID_ID and not ResourceUID.has_id(uid): ResourceUID.add_id(uid, path)

static func explicit_bindings(asset_root: String, root: String, files: Dictionary, issues: Array, missing_backdrops: Dictionary) -> Dictionary:
	var bindings := {}
	for group in Aliases.CATALOGS:
		var catalog := Aliases.catalog_path(root, group)
		if not ResourceLoader.exists(catalog):
			if FileAccess.file_exists(catalog): issues.append(problem(catalog, "Cannot load alias catalog."))
			continue
		var resource := ResourceLoader.load(catalog, "", ResourceLoader.CACHE_MODE_IGNORE) as Aliases
		if resource == null:
			issues.append(problem(catalog, "Expected a RenDot asset alias catalog."))
			continue
		for entry in resource.entries:
			if entry == null or entry.alias.strip_edges().is_empty():
				issues.append(problem(catalog, "Asset aliases require a name and a file."))
				continue
			var path := entry.file
			var unresolved_uid := false
			if path.begins_with("uid://"):
				var id := ResourceUID.text_to_id(path)
				unresolved_uid = id != ResourceUID.INVALID_ID and not ResourceUID.has_id(id)
				path = ResourceUID.get_id_path(id) if ResourceUID.has_id(id) else ""
			elif not path.is_absolute_path():
				path = root.path_join(path)
			var matches_group: bool = Aliases.group_for(asset_root, path) == group
			var folder := path.trim_prefix(asset_root.trim_suffix("/") + "/").get_slice("/", 0)
			var missing_file := matches_group and accepts(folder, path.get_extension().to_lower()) \
				and not files.has(path) and not FileAccess.file_exists(path) and not ResourceLoader.exists(path)
			if unresolved_uid or missing_file:
				issues.append(problem(catalog, "Missing asset for alias '%s': %s" % [entry.alias, entry.file], "warning"))
				if group in ["backgrounds", "cg"]: missing_backdrops[entry.alias.to_lower()] = true
				continue
			if not files.has(path) or not matches_group:
				issues.append(problem(catalog, "Asset binding '%s' has no supported file in its category: %s" % [entry.alias, entry.file]))
				continue
			var name := "audio." + entry.alias if group == "audio" and entry.alias.is_valid_identifier() else entry.alias
			if bindings.has(name):
				issues.append(problem(catalog, "Duplicate asset alias: " + entry.alias))
				continue
			bindings[name] = path
	return bindings

# A moved costume may still contain copies of the generated PNGs. Resolve only
# duplicates that differ solely in the costume directory under the same actor.
static func matching_costume_sprite(root: String, name: String, paths: Array) -> String:
	var parts := name.split(" ", false)
	if parts.size() < 3: return ""
	var emotion := parts[-2].rstrip("0123456789")
	if emotion.is_empty() or emotion == parts[-2]: return ""
	var folder := ""
	var match_path := ""
	for path: String in paths:
		var costume := path.get_base_dir().get_base_dir()
		var parent := costume.get_base_dir()
		if not parent.begins_with(root + "/") or parent.get_file().to_lower() != "sprites": return ""
		if not folder.is_empty() and parent != folder: return ""
		folder = parent
		if path.get_file().to_lower() != name + ".png" or path.get_base_dir().get_file().to_lower() != emotion: return ""
		if costume.get_file().to_lower() == parts[-1]:
			if not match_path.is_empty(): return ""
			match_path = path
	return match_path

static func add_short(names: Dictionary, conflicts: Dictionary, alias: String, path: String) -> void:
	if names.has(alias) and names[alias] != path:
		var candidates: Array = conflicts.get_or_add(alias, [names[alias]])
		if path not in candidates: candidates.append(path)
	else:
		names[alias] = path

static func problem(path: String, message: String, severity := "error") -> Dictionary:
	return {"file": path, "line": 1, "code": "asset-binding", "message": message, "severity": severity}
