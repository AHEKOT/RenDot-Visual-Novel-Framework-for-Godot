@tool
extends EditorInspectorPlugin

const Catalog = preload("res://addons/rendot/runtime/asset_aliases.gd")

const Worlds = preload("res://addons/rendot/runtime/world_catalog.gd")
const GameConfig = preload("res://addons/rendot/runtime/game_config.gd")
const WorldEdit = preload("res://addons/rendot/editor/world_alias_edit.gd")
var undo_redo: EditorUndoRedoManager

func open_worlds(config: Resource) -> void:
	var catalog := WorldEdit.catalog_for(config)
	if not catalog:
		EditorInterface.get_editor_toaster().push_toast("Save GameConfig first or check the world catalog.", EditorToaster.SEVERITY_WARNING)
		return
	if catalog.resource_path.is_empty():
		var problem := WorldEdit.save(config, catalog)
		if not problem.is_empty():
			EditorInterface.get_editor_toaster().push_toast(problem, EditorToaster.SEVERITY_WARNING)
			return
	EditorInterface.edit_resource(catalog)

func _can_handle(object: Object) -> bool:
	return object is Catalog or object is GameConfig

func _parse_property(object: Object, _type: Variant.Type, property: String, _hint: PropertyHint, _hint_text: String, _usage: int, _wide: bool) -> bool:
	if object is GameConfig:
		if property != "worlds_3d": return false
		var button := Button.new()
		button.text = "3D Scenes and Cameras…"
		button.pressed.connect(open_worlds.bind(object), CONNECT_DEFERRED)
		add_custom_control(button)
		return object.worlds_3d.is_empty()
	if property != "entries": return false
	var list := AliasList.new()
	list.undo_redo = undo_redo
	if object is Worlds:
		list.add.text = "Add Scene…"
		list.picker.title = "Choose 3D Scene"
		list.picker.filters = [WorldEdit.SCENE_FILTER]
	add_property_editor(property, list, false, "Aliases")
	return true

class AliasList extends EditorProperty:
	var undo_redo: EditorUndoRedoManager
	var search := LineEdit.new()
	var add := Button.new()
	var rows := Tree.new()
	var picker := EditorFileDialog.new()
	var file_row := -1

	func _init() -> void:
		auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		var layout := VBoxContainer.new()
		add_child(layout)
		set_bottom_editor(layout)
		var toolbar := HBoxContainer.new()
		layout.add_child(toolbar)
		search.placeholder_text = "Search alias or file"
		search.clear_button_enabled = true
		search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		toolbar.add_child(search)
		add.text = "Add Alias…"
		toolbar.add_child(add)
		rows.columns = 2
		rows.hide_root = true
		rows.column_titles_visible = true
		rows.set_column_title(0, "Alias")
		rows.set_column_title(1, "File")
		rows.set_column_expand_ratio(1, 2)
		layout.add_child(rows)
		for control in [search, add, rows]: add_focusable(control)
		picker.title = "Choose Alias File"
		picker.file_mode = EditorFileDialog.FILE_MODE_OPEN_FILE
		picker.access = EditorFileDialog.ACCESS_RESOURCES
		add_child(picker)
		search.text_changed.connect(func(_query): refresh_rows())
		add.pressed.connect(choose_file.bind(-1))
		rows.item_edited.connect(rename_alias)
		rows.button_clicked.connect(row_action)
		picker.file_selected.connect(set_file)

	func _update_property() -> void:
		refresh_rows.call_deferred()

	func _set_read_only(read_only: bool) -> void:
		add.disabled = read_only
		refresh_rows.call_deferred()

	func refresh_rows() -> void:
		var catalog := get_edited_object() as Catalog
		if catalog == null: return
		rows.clear()
		rows.create_item()
		var query := search.text.strip_edges().to_lower()
		var icons := EditorInterface.get_editor_theme()
		var visible_count := 0
		for index in catalog.entries.size():
			var entry := catalog.entries[index]
			var alias := entry.alias if entry != null else ""
			var path := display_path(entry.file) if entry != null else ""
			if not query.is_empty() and not alias.to_lower().contains(query) and not path.to_lower().contains(query): continue
			var row := rows.create_item()
			row.set_metadata(0, index)
			row.set_text(0, alias)
			row.set_editable(0, not is_read_only())
			row.set_text(1, short_path(path))
			row.set_tooltip_text(0, alias)
			row.set_tooltip_text(1, path)
			for column in 2: row.set_text_overrun_behavior(column, TextServer.OVERRUN_TRIM_ELLIPSIS)
			if catalog is Worlds and entry is Worlds.World:
				row.add_button(1, icons.get_icon("Camera3D", "EditorIcons"), 2, is_read_only(), "Cameras and aliases")
			row.add_button(1, icons.get_icon("Folder", "EditorIcons"), 0, is_read_only(), "Choose file")
			row.add_button(1, icons.get_icon("Remove", "EditorIcons"), 1, is_read_only(), "Remove alias")
			visible_count += 1
		if visible_count == 0:
			var empty := rows.create_item()
			empty.set_text(0, "No aliases" if query.is_empty() else "No matches")
			empty.set_selectable(0, false)
			empty.set_selectable(1, false)
		rows.custom_minimum_size.y = (32 + 26 * clampi(visible_count, 2, 9)) * EditorInterface.get_editor_scale()

	func row_action(row: TreeItem, _column: int, action: int, _mouse_button: int) -> void:
		if is_read_only(): return
		var index: int = row.get_metadata(0)
		if action == 0:
			choose_file(index)
		elif action == 2:
			var catalog := get_edited_object() as Worlds
			var entry := catalog.entries[index] as Worlds.World
			var path := Worlds.resolve(entry, catalog.resource_path.get_base_dir().get_base_dir())
			if not ResourceLoader.exists(path, "PackedScene"):
				EditorInterface.get_editor_toaster().push_toast("Choose a 3D scene first.", EditorToaster.SEVERITY_WARNING)
				return
			var dialog := preload("res://addons/rendot/editor/world_cameras.gd").new()
			add_child(dialog)
			dialog.setup(entry, path, undo_redo)
			dialog.applied.connect(func(updated):
				var entries := catalog.entries.duplicate()
				if entries[index] != entry: return
				entries[index] = updated
				emit_changed(get_edited_property(), entries))
			dialog.popup_centered(Vector2i(Vector2(760, 500) * EditorInterface.get_editor_scale()))
		else:
			var catalog := get_edited_object() as Catalog
			if catalog is Worlds and catalog.entries[index] != null:
				WorldEdit.change_scene_alias(catalog, index, "", undo_redo)
				return
			var entries := catalog.entries.duplicate()
			entries.remove_at(index)
			emit_changed(get_edited_property(), entries)

	func choose_file(index: int) -> void:
		var catalog := get_edited_object() as Catalog
		file_row = index
		var entry: Catalog.Entry = catalog.entries[index] if index >= 0 else null
		var directory := display_path(entry.file).get_base_dir() if entry != null else ""
		if not directory.begins_with("res://") or not DirAccess.dir_exists_absolute(directory):
			directory = catalog.resource_path.get_base_dir().get_base_dir().path_join("assets")
		picker.current_dir = directory if DirAccess.dir_exists_absolute(directory) else "res://"
		picker.popup_centered_ratio(0.65)

	func rename_alias() -> void:
		var row := rows.get_edited()
		var name := row.get_text(0).strip_edges()
		var index: int = row.get_metadata(0)
		var catalog := get_edited_object() as Catalog
		var entry := catalog.entries[index]
		if entry == null or entry.alias != name:
			update_entry(index, name, entry.file if entry != null else "")

	func set_file(path: String) -> void:
		var catalog := get_edited_object() as Catalog
		if file_row >= catalog.entries.size(): return
		var entry: Catalog.Entry = catalog.entries[file_row] if file_row >= 0 else null
		var name := entry.alias if entry != null and not entry.alias.is_empty() else path.get_file().get_basename()
		if catalog is Worlds and entry == null:
			var single: Array[String] = [name]
			name = Worlds.automatic_names(single).keys()[0]
		var uid := ResourceLoader.get_resource_uid(path)
		update_entry(file_row, name, ResourceUID.id_to_text(uid) if uid != ResourceUID.INVALID_ID else path)
		if file_row < 0:
			search.clear()
			refresh_rows.call_deferred()

	func update_entry(index: int, name: String, file: String) -> void:
		if is_read_only(): return
		var catalog := get_edited_object() as Catalog
		var entries := catalog.entries.duplicate()
		var entry := Catalog.Entry.new()
		if catalog is Worlds:
			var renaming: bool = index >= 0 and entries[index] != null and entries[index].alias != name
			if not name.is_valid_unicode_identifier() or name in ["alias", "with"] \
					or entries.any(func(item): return item and item.alias == name and (index < 0 or item != entries[index])) \
					or (index < 0 or renaming) and (catalog.placed_views.has(name) or catalog.layouts.has(name)):
				EditorInterface.get_editor_toaster().push_toast("Use a unique scene identifier.", EditorToaster.SEVERITY_WARNING)
				refresh_rows.call_deferred()
				return
			if renaming:
				WorldEdit.change_scene_alias(catalog, index, name, undo_redo)
				return
			entry = entries[index].duplicate(true) if index >= 0 and entries[index] is Worlds.World else Worlds.World.new()
		entry.alias = name
		entry.file = file
		if index < 0: entries.append(entry)
		else: entries[index] = entry
		emit_changed(get_edited_property(), entries)

	static func display_path(file: String) -> String:
		if file.begins_with("uid://"):
			var id := ResourceUID.text_to_id(file)
			if ResourceUID.has_id(id): return ResourceUID.get_id_path(id)
		return file

	static func short_path(path: String) -> String:
		if path.is_empty() or path.begins_with("uid://"): return path
		var folder := path.get_base_dir().get_file()
		return path.get_file() if folder.is_empty() else folder.path_join(path.get_file())
