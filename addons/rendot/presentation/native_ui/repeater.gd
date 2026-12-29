@tool
extends "res://addons/rendot/presentation/native_ui/container.gd"
const GuiScene = preload("res://addons/rendot/presentation/native_ui/gui_scene.gd")
## Editable item scenes with retained instances. No source-language tree is stored.
@export var item_scene: PackedScene
@export var item_variable := "item"
@export var key_field := ""
@export var sibling_items := false
var _items: Dictionary = {}

func synchronize(entries, context: Dictionary, host) -> void:
	if item_scene == null: return
	if not entries is Array or entries.size() > 10000:
		host.binding_failure("Repeater requires an array of at most 10,000 items.")
		return
	var keys := {}
	var parent := get_parent() if sibling_items else self
	var ordered_keys := []
	# Validate the complete key set before changing existing controls.
	for index in entries.size():
		var key = index
		if not key_field.is_empty():
			if not entries[index] is Dictionary or not entries[index].has(key_field):
				host.binding_failure("Repeater item is missing its key field: " + key_field)
				return
			key = entries[index][key_field]
			if not (key is String or key is int):
				host.binding_failure("Repeater keys must be strings or integers.")
				return
		if keys.has(key):
			host.binding_failure("Repeater keys must be unique.")
			return
		keys[key] = true
		ordered_keys.append(key)
	for index in entries.size():
		var key = ordered_keys[index]
		var item = _items.get(key)
		if not is_instance_valid(item):
			item = GuiScene.instantiate_view(item_scene)
			item.name = "Item_" + JSON.stringify([typeof(key), key]).sha256_text()
			preload("res://addons/rendot/presentation/native_ui/child_order.gd").add_child(parent, item)
			item.set_process(false)
			_items[key] = item
		# Iteration-local assignments are ordered, including values carried from
		# an earlier item. The enclosing screen already owns this context copy.
		item.player = host.player
		item.screen_name = host.screen_name
		item.preview = host.preview
		item.editor_preview = host.editor_preview
		item.state = host.state
		item.local_scope = host.local_scope
		item.local_state = host.local_state
		if not item.bind_item(entries[index], context): return
		item.refresh_shared(context)
		preload("res://addons/rendot/presentation/native_ui/child_order.gd").move_child(parent, item, get_index() + 1 + index if sibling_items else index)
	for key in _items.keys():
		if keys.has(key): continue
		var item: Node = _items[key]
		parent.remove_child(item)
		item.queue_free()
		_items.erase(key)

func _exit_tree() -> void:
	if not sibling_items: return
	for item in _items.values():
		if is_instance_valid(item): item.queue_free()
