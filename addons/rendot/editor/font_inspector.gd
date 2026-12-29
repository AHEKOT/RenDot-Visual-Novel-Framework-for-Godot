@tool
extends EditorInspectorPlugin

const Fonts = preload("res://addons/rendot/editor/bundled_fonts.gd")
const Settings = preload("res://addons/rendot/runtime/playback_settings.gd")

func _can_handle(object: Object) -> bool:
	return object is Settings or object is Theme or object is Control

func _parse_property(object: Object, type: Variant.Type, name: String, _hint: PropertyHint, hint_text: String, _usage: int, _wide: bool) -> bool:
	var font_property := type == TYPE_OBJECT and hint_text == "Font" and (name == "default_font" or name.begins_with("theme_override_fonts/"))
	if not font_property and not (object is Settings and name == "default_language"): return false
	var path: String = object.resource_path if object is Resource else EditorInterface.get_edited_scene_root().scene_file_path if EditorInterface.get_edited_scene_root() else ""
	var game: Resource = Fonts.game_for_path(path)
	if game == null: return false
	if name == "default_language":
		var property := LanguageProperty.new()
		var keys: Array = game.translation_catalogs.keys()
		if FileAccess.file_exists(game.translation_path):
			var catalogs = JSON.parse_string(FileAccess.get_file_as_string(game.translation_path))
			if catalogs is Dictionary: keys.append_array(catalogs.keys())
		property.add_languages(keys)
		add_property_editor(name, property)
	else:
		var property := FontProperty.new()
		property.directory = game.asset_root.path_join("fonts")
		add_property_editor(name, property)
	return true

class LanguageProperty extends EditorProperty:
	var options := OptionButton.new()
	func add_languages(keys: Array) -> void:
		options.add_item("Original script")
		options.set_item_metadata(0, "")
		keys.sort()
		var previous := ""
		for key: String in keys:
			if key == previous: continue
			options.add_item(key.capitalize())
			options.set_item_metadata(options.item_count - 1, key)
			previous = key
		add_child(options)
		options.item_selected.connect(func(index): emit_changed(get_edited_property(), options.get_item_metadata(index)))

	func _update_property() -> void:
		var saved: String = get_edited_object().get(get_edited_property())
		for i in options.item_count:
			if options.get_item_metadata(i) == saved:
				options.select(i)
				return
		options.select(-1)
		options.text = saved + " (unavailable)"

class FontProperty extends EditorProperty:
	var directory: String
	var resource := EditorResourcePicker.new()
	var families := ConfirmationDialog.new()
	var search := LineEdit.new()
	var list := ItemList.new()
	var message := AcceptDialog.new()
	var names: PackedStringArray

	func _init() -> void:
		var row := HBoxContainer.new()
		add_child(row)
		resource.base_type = "Font"
		resource.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(resource)
		resource.resource_selected.connect(func(value, _inspect): EditorInterface.edit_resource(value))
		resource.resource_changed.connect(assign_font)
		var choose := Button.new()
		choose.text = "Installed…"
		choose.tooltip_text = "Copy an installed font into the game's font folder."
		row.add_child(choose)
		choose.pressed.connect(open_families)
		families.title = "Bundle an Installed Font"
		families.ok_button_text = "Use Font"
		add_child(families)
		var column := VBoxContainer.new()
		families.add_child(column)
		search.placeholder_text = "Search font families"
		column.add_child(search)
		column.add_child(list)
		list.size_flags_vertical = Control.SIZE_EXPAND_FILL
		search.text_changed.connect(filter_families)
		list.item_selected.connect(func(_i): families.get_ok_button().disabled = false)
		list.item_activated.connect(func(_i): families.hide(); use_family())
		families.confirmed.connect(use_family)
		add_child(message)

	func _update_property() -> void:
		var edited := get_edited_object()
		resource.edited_resource = edited.get(get_edited_property())
		if edited is Settings and resource.edited_resource == null:
			resource.edited_resource = edited.game_font()
			resource.tooltip_text = "Default (bundled DejaVu Sans)"
		else:
			resource.tooltip_text = ""

	func open_families() -> void:
		names = OS.get_system_fonts()
		names.sort()
		search.clear()
		filter_families("")
		families.popup_centered(Vector2i(440, 480) * EditorInterface.get_editor_scale())
		search.grab_focus()

	func filter_families(query: String) -> void:
		list.clear()
		families.get_ok_button().disabled = true
		for family in names:
			if query.is_empty() or family.containsn(query): list.add_item(family)

	func use_family() -> void:
		if list.get_selected_items().is_empty(): return
		var result := Fonts.package_family(list.get_item_text(list.get_selected_items()[0]), directory)
		if result.has("error"): show_error(result.error); return
		EditorInterface.get_resource_filesystem().update_file(result.font.resource_path)
		assign_font(result.font)

	func assign_font(value: Font) -> void:
		if value is FontFile and value.allow_system_fallback and value.resource_path.begins_with(directory + "/") and value.resource_path.get_extension().to_lower() in ["ttf", "otf", "woff", "woff2"]:
			var path := value.resource_path
			if Fonts.configure_import(path) == OK:
				EditorInterface.get_resource_filesystem().reimport_files([path])
				value = load(path)
		var problem := Fonts.font_error(value)
		if not problem.is_empty(): show_error(problem); return
		emit_changed(get_edited_property(), value)
		_update_property()

	func show_error(reason: String) -> void:
		message.dialog_text = reason
		message.popup_centered()
		_update_property()
