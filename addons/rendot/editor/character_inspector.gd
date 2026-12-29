@tool
extends EditorInspectorPlugin

const Catalog = preload("res://addons/rendot/runtime/character_catalog.gd")
const Character = Catalog.Character
const Model = preload("res://addons/rendot/editor/project_model.gd")
const Index = preload("res://addons/rendot/editor/asset_index.gd")
var undo_redo: EditorUndoRedoManager

func _can_handle(object: Object) -> bool:
	return object is Catalog or object is Character

func _parse_property(object: Object, _type: Variant.Type, name: String, _hint: PropertyHint, _hint_text: String, _usage: int, _wide: bool) -> bool:
	if object is Catalog and name == "characters":
		var list := VBoxContainer.new()
		list.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		for index in object.characters.size():
			var actor: Character = object.characters[index]
			var row := HBoxContainer.new()
			list.add_child(row)
			var open := Button.new()
			open.alignment = HORIZONTAL_ALIGNMENT_LEFT
			open.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			open.text = caption(actor, object)
			open.disabled = actor == null
			if actor != null: open.pressed.connect(EditorInterface.edit_resource.bind(actor), CONNECT_DEFERRED)
			row.add_child(open)
			var menu := MenuButton.new()
			menu.text = "⋮"
			menu.tooltip_text = "Character actions"
			row.add_child(menu)
			var popup := menu.get_popup()
			for label in ["Move Up", "Move Down", "Remove Character"]: popup.add_item(label)
			popup.set_item_disabled(0, index == 0)
			popup.set_item_disabled(1, index == object.characters.size() - 1)
			popup.id_pressed.connect(change_character.bind(object, index))
		var add := Button.new()
		add.text = "Add Character"
		add.pressed.connect(change_character.bind(3, object, -1))
		list.add_child(add)
		add_custom_control(list)
		return true
	if object is Character and name == "name_color":
		var color := NameColor.new()
		color.catalog = catalog_for(object)
		add_property_editor(name, color)
		return true
	if object is Character and name == "image_tag":
		add_custom_control(sprite_summary(object))
	return false

static func caption(actor: Character, catalog: Catalog) -> String:
	if actor == null: return "Unassigned character"
	var current := actor
	var visited := []
	while current != null and current not in visited:
		visited.append(current)
		if not current.use_parent_name or current.inherit_settings_from.is_empty():
			if not current.display_name.is_empty(): return "%s (%s)" % [current.display_name, actor.alias]
			break
		current = catalog.by_alias(current.inherit_settings_from)
	return actor.alias if not actor.alias.is_empty() else "New character"

func change_character(action: int, catalog: Catalog, index: int) -> void:
	var updated := catalog.characters.duplicate()
	match action:
		0, 1:
			var destination := index - 1 if action == 0 else index + 1
			if destination < 0 or destination >= updated.size(): return
			var character = updated.pop_at(index)
			updated.insert(destination, character)
		2: updated.remove_at(index)
		3:
			var actor := Character.new()
			var aliases := updated.map(func(entry): return entry.alias if entry != null else "")
			actor.alias = "character"
			var number := 2
			while actor.alias in aliases:
				actor.alias = "character_" + str(number)
				number += 1
			updated.append(actor)
	undo_redo.create_action(["Move Character", "Move Character", "Remove Character", "Add Character"][action], UndoRedo.MERGE_DISABLE, catalog)
	undo_redo.add_do_property(catalog, "characters", updated)
	undo_redo.add_undo_property(catalog, "characters", catalog.characters.duplicate())
	undo_redo.commit_action()

static func catalog_for(actor: Character) -> Catalog:
	var path := actor.resource_path.get_slice("::", 0)
	if path != actor.resource_path and not path.is_empty():
		var owner := load(path) as Catalog
		if owner != null: return owner
	for registration in Model.registrations():
		var config: Resource = load(registration)
		if config != null and config.characters != null and actor in config.characters.characters: return config.characters
	return null

func sprite_summary(actor: Character) -> Control:
	var label := Label.new()
	label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var filesystem := EditorInterface.get_resource_filesystem()
	var refresh := func():
		var catalog := catalog_for(actor)
		if catalog == null:
			label.text = "Sprites use the character folder under assets/sprites/."
			return
		var asset_root := catalog.resource_path.get_base_dir().path_join("assets")
		for registration in Model.registrations():
			var config: Resource = load(registration)
			if config != null and config.characters == catalog:
				asset_root = config.asset_root
				break
		var root := asset_root.path_join("sprites")
		var folders: Dictionary = catalog.sprite_sources(root, Index.indexed_editor_paths(root)).get(actor, {})
		var lines := PackedStringArray()
		for folder: String in folders:
			lines.append("%s/  (%d)" % [folder.trim_prefix(asset_root + "/"), folders[folder].size()])
		lines.sort()
		label.text = "Sprite folders\n" + "\n".join(lines) if not lines.is_empty() else "No sprites found. Add images to %s/." % (actor.custom_sprite_folder if not actor.custom_sprite_folder.is_empty() else root.path_join(actor.stage_tag()))
	refresh.call()
	filesystem.filesystem_changed.connect(refresh)
	actor.changed.connect(refresh)
	label.tree_exiting.connect(func():
		filesystem.filesystem_changed.disconnect(refresh)
		actor.changed.disconnect(refresh)
	, CONNECT_ONE_SHOT)
	return label

class NameColor extends EditorProperty:
	var catalog: Catalog
	var picker := ColorPickerButton.new()

	func _init() -> void:
		add_child(picker)
		add_focusable(picker)
		picker.color_changed.connect(func(value: Color):
			emit_changed(get_edited_property(), "#" + value.to_html(not is_equal_approx(value.a, 1.0)))
		)

	func _update_property() -> void:
		var actor := get_edited_object() as Character
		var current := actor
		var visited := []
		while current != null and current not in visited:
			visited.append(current)
			if not current.name_color.is_empty():
				picker.color = Color.from_string(current.name_color, Color("#c8ffc8"))
				return
			var parent := catalog.by_alias(current.inherit_settings_from) if catalog != null else null
			if parent == null and current.inherit_settings_from in ["adv", "name_only"]:
				picker.color = Color.WHITE
				return
			current = parent
		picker.color = Color("#c8ffc8")
