@tool
extends "res://addons/rendot/runtime/asset_aliases.gd"
## Metadata only. Do not instantiate authored scenes to index cameras.
const World = preload("res://addons/rendot/runtime/world_alias.gd")
const Base = preload("res://addons/rendot/runtime/asset_aliases.gd")
const NAME := "worlds"

# Named camera placements for registered scenes, including read-only imported models.
@export_storage var placed_views: Dictionary = {}
## Editor shots and switchable object layouts, indexed by world and author name.
@export_storage var layouts: Dictionary = {}

static func path_for(config: Resource) -> String:
	if not config or config.resource_path.is_empty(): return ""
	return Base.catalog_path(config.resource_path.get_base_dir(), NAME)

static func resolve(entry: Resource, root: String) -> String:
	var path: String = entry.file
	if path.begins_with("uid://"):
		var uid := ResourceUID.text_to_id(path)
		return ResourceUID.get_id_path(uid) if ResourceUID.has_id(uid) else ""
	if path.is_empty(): return ""
	return path if path.is_absolute_path() else root.path_join(path).simplify_path()

static func valid_name(value: String) -> bool:
	if value.is_empty(): return false
	for word in value.split(" "):
		if word in ["with", "alias"] or not (word.is_valid_unicode_identifier() or word.is_valid_int()): return false
	return true

static func camera_paths(scene: PackedScene) -> Array[String]:
	var paths: Array[String] = []
	if scene: collect(scene.get_state(), "", paths)
	paths.sort()
	return paths

static func collect(state: SceneState, prefix: String, paths: Array[String]) -> void:
	if not state: return
	collect(state.get_base_scene_state(), prefix, paths)
	for i in state.get_node_count():
		var local := str(state.get_node_path(i)).trim_prefix("./")
		var path := prefix if local == "." else prefix.path_join(local) if not prefix.is_empty() else local
		var type := state.get_node_type(i)
		if type == &"Camera3D" and not path.is_empty() and path not in paths: paths.append(path)
		if i == 0: continue
		var nested := state.get_node_instance(i)
		if nested: collect(nested.get_state(), path, paths)

static func automatic_names(paths: Array[String]) -> Dictionary:
	var result := {}
	var counts := {}
	for path in paths:
		var leaf := path.get_file()
		counts[leaf] = counts.get(leaf, 0) + 1
	for path in paths:
		var leaf := path.get_file()
		var key := leaf if counts[leaf] == 1 else path.replace("/", "_")
		key = key.validate_node_name().replace(" ", "_").replace("-", "_")
		var clean := ""
		for ch in key: clean += ch if ("_" + ch).is_valid_unicode_identifier() else "_"
		if not clean.is_valid_unicode_identifier() or clean in ["alias","with"]: clean = "_" + clean
		var unique := clean
		var serial := 2
		while result.has(unique):
			unique = clean + "_" + str(serial)
			serial += 1
		result[unique] = path
	return result

static func describe(scene: PackedScene, entry: Resource, errors: Array) -> Dictionary:
	var result := {}
	var state := scene.get_state()
	while state and state.get_node_count():
		for i in state.get_node_property_count(0):
			var key := str(state.get_node_property_name(0, i))
			if key == "script" and not result.has("root_script"):
				var script := state.get_node_property_value(0, i) as GDScript
				if script and script.resource_path.begins_with("res://") and not script.is_built_in():
					result.root_script = script.resource_path
			if key in ["views", "regions", "routes", "view_resources"] and not result.has(key):
				result[key] = state.get_node_property_value(0, i)
		state = state.get_base_scene_state()
	# A directly registered rig can also be used outside the owner project.
	if entry == null and not scene.resource_path.is_empty():
		var root := scene.resource_path.get_base_dir().get_base_dir()
		var aliases := Base.catalog_path(root, NAME)
		if ResourceLoader.exists(aliases):
			var catalog := load(aliases) as Base
			if catalog:
				for item in catalog.entries:
					if item and resolve(item, root) == scene.resource_path:
						entry = item
						break
	var paths := camera_paths(scene)
	var views: Dictionary = result.get("views", {}).duplicate(true)
	var defaults := {}
	for key in views:
		var view: Dictionary = views[key]
		var path := str(view.get("camera", ""))
		if path not in paths: errors.append("Missing Camera3D '%s' for '%s'." % [path, key])
		if not defaults.has(path) or key == path: defaults[path] = view
	var names := automatic_names(paths)
	for key in names:
		var path: String = names[key]
		if not views.has(key): views[key] = defaults.get(path, {"camera": path})
	if entry is World:
		for key in entry.cameras:
			var path: String = entry.cameras[key]
			if not valid_name(key) or path not in paths:
				errors.append("Invalid camera alias '%s' or missing Camera3D '%s' in '%s'." % [key, path, entry.alias])
			elif views.has(key) and views[key].camera != path:
				errors.append("Camera name '%s' already used in '%s'." % [key, entry.alias])
			else:
				views[key] = defaults.get(path, {"camera": path}).merged(entry.variants.get(key, {}), true)
	result.views = views
	result.cameras = paths
	return result

static func registrations(config: Resource, errors: Array) -> Dictionary:
	var result := {}
	if not config: return result
	for key in config.worlds_3d:
		result[key] = {"scene": config.worlds_3d[key], "entry": null, "path": ""}
	var file := path_for(config)
	if file.is_empty() or not ResourceLoader.exists(file): return result
	var catalog := load(file) as Base
	if not catalog:
		errors.append("Cannot read " + file)
		return result
	for entry in catalog.entries:
		if not entry or not entry.alias.is_valid_unicode_identifier() or entry.alias in ["alias", "with"]:
			errors.append("Invalid 3D scene name in " + file)
			continue
		var path := resolve(entry, file.get_base_dir().get_base_dir())
		if result.has(entry.alias):
			errors.append("Duplicate 3D scene name: " + entry.alias)
		elif path.is_empty() or not ResourceLoader.exists(path, "PackedScene"):
			errors.append("Missing 3D scene '%s': %s" % [entry.alias, entry.file])
		else:
			result[entry.alias] = {"entry": entry, "path": path, "scene": null}
	if "layouts" in catalog:
		for id in catalog.layouts:
			if result.has(id): result[id].layouts = catalog.layouts[id]
	if "placed_views" in catalog:
		for id in catalog.placed_views:
			if result.has(id): result[id].placed_views = catalog.placed_views[id]
	return result

static func inspect(item: Dictionary, errors: Array) -> Dictionary:
	var scene: PackedScene = item.scene if item.path.is_empty() else load(item.path) as PackedScene
	if not scene: return {}
	var state := scene.get_state()
	while state.get_base_scene_state(): state = state.get_base_scene_state()
	if not state.get_node_count() or not ClassDB.is_parent_class(state.get_node_type(0), &"Node3D"):
		errors.append("Expected a Node3D scene: " + scene.resource_path)
		return {}
	var data := describe(scene, item.entry, errors)
	for id in item.get("layouts",{}):
		# Only prop overrides are published. Mannequins and prompts stay in the editor.
		data.get_or_add("layouts",{})[id] = JSON.from_native(item.layouts[id].objects)
	for key: String in item.get("placed_views", {}):
		var view: Dictionary = item.placed_views[key]
		if not valid_name(key) or data.views.has(key) or not view.get("placement") is Transform3D:
			errors.append("Invalid or duplicate 3D view: " + key)
			continue
		# Story programs can be published as native resources or JSON.
		data.views[key] = view.merged({
			"placement": JSON.from_native(view.placement),
			"frustum_offset": JSON.from_native(view.get("frustum_offset", Vector2.ZERO))
		}, true)
	if not item.path.is_empty(): data.path = item.path
	return data

static func index(config: Resource, errors: Array) -> Dictionary:
	var data := {}
	var items := registrations(config, errors)
	for key in items:
		data[key] = inspect(items[key], errors)
	return data
