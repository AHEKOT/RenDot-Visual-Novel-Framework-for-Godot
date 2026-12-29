@tool
extends RefCounted
## Use the editor filesystem cache while indexing authored media.
const Document = preload("res://addons/rendot/language/source_document.gd")
const Catalog = preload("res://addons/rendot/runtime/asset_catalog.gd")
const FOLDERS := Catalog.FOLDERS

static var editor_folders := {}

static func invalidate_folders(changed := PackedStringArray()) -> void:
	# Godot sends paths for reimports and a general notification for tree moves.
	if changed.is_empty():
		editor_folders.clear()
		return
	for path in changed:
		for folder: String in editor_folders.keys():
			if path.begins_with(folder + "/"): editor_folders.erase(folder)

static func editor_paths(directory: EditorFileSystemDirectory, paths: Array[String]) -> void:
	for i in directory.get_file_count(): paths.append(directory.get_file_path(i))
	for i in directory.get_subdir_count(): editor_paths(directory.get_subdir(i), paths)

static func indexed_editor_paths(directory: String) -> Array[String]:
	if editor_folders.has(directory): return editor_folders[directory]
	var paths: Array[String] = []
	var filesystem := EditorInterface.get_resource_filesystem()
	if DirAccess.dir_exists_absolute(directory):
		var branch := filesystem.get_filesystem_path(directory)
		if branch != null: editor_paths(branch, paths)
	if not filesystem.is_scanning(): editor_folders[directory] = paths
	return paths

static func build(config: Resource, root: String, editor_tree := false) -> Dictionary:
	return Catalog.build(config, root, func(directory: String, issues: Array) -> Array[String]:
		if editor_tree and Engine.is_editor_hint() and not EditorInterface.get_resource_filesystem().is_scanning():
			return indexed_editor_paths(directory)
		if DirAccess.dir_exists_absolute(directory):
			return Document.files(directory, "", 0, issues, ProjectSettings.globalize_path(directory))
		return []
	)
