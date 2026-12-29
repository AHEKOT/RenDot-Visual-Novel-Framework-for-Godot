@tool
extends VBoxContainer
const GuiScene = preload("res://addons/rendot/presentation/native_ui/gui_scene.gd")
## Retained rows from an editable scene, with explicit isolated preview data.
@export var row_scene: PackedScene
@export var preview_items: Array[Dictionary] = [{"id": "first", "caption": "Follow the path"}, {"id": "second", "caption": "Wait here"}]
var rows: Dictionary = {}
var selected: Callable
var item_ids: Array = []

func render_preview(inputs := {}) -> void:
	bind_items(inputs.get("items", preview_items))

func bind_items(items: Array, on_selected := Callable()) -> void:
	selected = on_selected
	item_ids.clear()
	for index in items.size():
		var item: Dictionary = items[index]
		var identifier := str(item.get("id", index))
		item_ids.append(identifier)
		var row: Control = rows.get(identifier)
		if row == null:
			row = GuiScene.instantiate_view(row_scene)
			add_child(row)
			rows[identifier] = row
			if row is Button: row.pressed.connect(choose.bind(identifier))
		if row is Button:
			row.text = str(item.get("caption", ""))
			row.disabled = not item.get("enabled", true)
		else:
			row.get_node("Speaker").text = str(item.get("who", ""))
			row.get_node("Text").text = str(item.get("text", ""))
		move_child(row, index)
	for identifier in rows.keys():
		if identifier not in item_ids:
			remove_child(rows[identifier]); rows[identifier].queue_free(); rows.erase(identifier)

func choose(identifier: String) -> void:
	if not Engine.is_editor_hint() and selected.is_valid() and identifier in item_ids: selected.call(item_ids.find(identifier))
