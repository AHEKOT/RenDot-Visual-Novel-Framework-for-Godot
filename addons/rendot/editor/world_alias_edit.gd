@tool
extends RefCounted

const SCENE_FILTER := "*.tscn,*.scn,*.glb,*.gltf,*.blend,*.fbx,*.dae ; 3D Scenes"
const Worlds = preload("res://addons/rendot/runtime/world_catalog.gd")
const Compiler = preload("res://addons/rendot/language/native_compiler.gd")

static func catalog_for(config: Resource) -> Worlds:
	var file := Worlds.path_for(config)
	if file.is_empty(): return null
	if ResourceLoader.exists(file): return load(file) as Worlds
	return Worlds.new()

static func change_scene_alias(catalog: Worlds, index: int, name: String, history) -> void:
	var entries := catalog.entries.duplicate()
	var previous: String = entries[index].alias
	if name.is_empty():
		entries.remove_at(index)
	else:
		entries[index] = entries[index].duplicate(true)
		entries[index].alias = name
	history.create_action("Remove 3D Scene" if name.is_empty() else "Rename 3D Scene", UndoRedo.MERGE_DISABLE)
	history.add_do_property(catalog, "entries", entries)
	history.add_undo_property(catalog, "entries", catalog.entries)
	for property in ["placed_views", "layouts"]:
		var original: Dictionary = catalog.get(property)
		if not original.has(previous): continue
		var updated := original.duplicate()
		updated.erase(previous)
		if not name.is_empty(): updated[name] = original[previous]
		history.add_do_property(catalog, property, updated)
		history.add_undo_property(catalog, property, original)
	history.commit_action()

static func save(config: Resource, catalog: Worlds) -> String:
	var file := Worlds.path_for(config)
	if DirAccess.make_dir_recursive_absolute(file.get_base_dir()) != OK:
		return "Cannot create " + file.get_base_dir()
	var error := ResourceSaver.save(catalog, file, ResourceSaver.FLAG_CHANGE_PATH)
	if error != OK: return "Cannot save %s: %s" % [file, error_string(error)]
	if catalog.resource_path.is_empty(): catalog.take_over_path(file)
	catalog.emit_changed()
	if Engine.is_editor_hint(): EditorInterface.get_resource_filesystem().update_file(file)
	return ""

static func save_view(config: Resource, id: String, name: String, view: Dictionary) -> String:
	if not Worlds.valid_name(name) or " parallax " in name: return "Enter a valid camera name."
	var issues := []
	var item: Dictionary = Worlds.registrations(config, issues).get(id, {})
	if item.is_empty(): return "Unknown 3D background: " + id
	var info := Worlds.inspect(item, issues)
	if not issues.is_empty(): return issues[0]
	if info.is_empty(): return "Cannot open 3D background: " + id
	if info.views.has(name): return "Camera name already in use: " + name
	var catalog := catalog_for(config)
	if not catalog: return "Cannot open the 3D scene catalog."
	var previous := catalog.placed_views
	catalog.placed_views = previous.duplicate(true)
	catalog.placed_views.get_or_add(id, {})[name] = view
	var issue := save(config, catalog)
	if not issue.is_empty(): catalog.placed_views = previous
	return issue

static func active_world(editor: CodeEdit, number: int) -> String:
	for i in range(number - 1, -1, -1):
		var line := editor.get_line(i).strip_edges()
		var command := line.get_slice(" ", 0)
		if command in ["label", "scene", "jump", "return", "call"]: break
		if command == "scene3d": return line.get_slice(" ", 1)
	return ""

# Editor shortcut only. The story contains the resulting ordinary command.
static func assign(config: Resource, statement: String, active: String) -> Dictionary:
	var parts := Compiler.split_clause(statement, "alias")
	if parts.size() != 2: return {}
	var words := parts[0].split(" ", false, 1)
	if words.size() != 2: return {}
	var name := parts[1]
	var catalog := catalog_for(config)
	if not catalog: return {"error": "Cannot read the 3D scene catalog."}
	var entries := catalog.entries.duplicate()
	var replacement := ""
	var source := words[1].strip_edges()
	if words[0] == "scene3d" and (source.begins_with('"') or source.begins_with("'") or source.get_extension().to_lower() in ["tscn", "scn", "glb", "gltf", "blend", "fbx", "dae"]):
		if not name.is_valid_unicode_identifier() or name in ["with", "alias"]:
			return {"error": "Use one identifier for the scene alias."}
		if source.begins_with('"') or source.begins_with("'"):
			var parsed := Compiler.Expr.new().parse(source)
			source = parsed.get("value", "") if parsed.get("value") is String else ""
		var entry := Worlds.World.new()
		entry.alias = name
		entry.file = source
		var path := Worlds.resolve(entry, config.asset_root)
		if not path.begins_with("res://") or not ResourceLoader.exists(path, "PackedScene"):
			return {"error": "Choose a 3D scene file."}
		var errors := []
		var metadata := Worlds.inspect({"path": path, "scene": null, "entry": entry}, errors)
		if metadata.is_empty() and errors.is_empty(): return {"error": "Cannot load " + path}
		if not errors.is_empty(): return {"error": errors[0]}
		if Worlds.registrations(config, []).has(name) or catalog.placed_views.has(name) or catalog.layouts.has(name):
			return {"error": "Scene alias already assigned: " + name}
		var uid := ResourceLoader.get_resource_uid(path)
		entry.file = ResourceUID.id_to_text(uid) if uid != ResourceUID.INVALID_ID else path
		entries.append(entry)
		replacement = "scene3d " + name + " "
	else:
		var id := active
		if words[0] == "scene3d":
			var pair := source.split(" ", false, 1)
			if pair.size() != 2: return {"error": "Choose a camera after the scene name."}
			id = pair[0]
			source = pair[1]
		if not Worlds.valid_name(name): return {"error": "Enter a valid camera alias."}
		var item: Dictionary = Worlds.registrations(config, []).get(id, {})
		if item.is_empty() or not item.entry is Worlds.World:
			return {"error": "Use scene3d with a registered scene alias first."}
		var info := Worlds.inspect(item, [])
		var views: Dictionary = info.get("views", {})
		var path: String = views.get(source, {}).get("camera", source)
		if path not in info.get("cameras", []): return {"error": "Unknown camera in " + id + ": " + source}
		if views.has(name): return {"error": "Camera name already assigned in " + id + ": " + name}
		var entry := item.entry.duplicate(true) as Worlds.World
		entry.cameras[name] = path
		if entry.variants.has(source): entry.variants[name] = entry.variants[source].duplicate()
		entries[entries.find(item.entry)] = entry
		replacement = ("scene3d " + id + " " if words[0] == "scene3d" else "camera3d ") + name
	var previous := catalog.entries
	catalog.entries = entries
	var problem := save(config, catalog)
	if not problem.is_empty():
		catalog.entries = previous
		return {"error": problem}
	return {"text": replacement}
