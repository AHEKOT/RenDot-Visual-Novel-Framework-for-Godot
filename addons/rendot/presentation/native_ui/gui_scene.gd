@tool
extends Control
## An editable collection of named NativeScreen modules.
@export var modules: Dictionary[String, NodePath] = {}

const FLAT := &"rendot_gui_flat"
const SCOPE := &"rendot_gui_scope"
const UNIQUE := &"rendot_gui_unique"
const TEMPLATES := &"rendot_gui_templates"
const CAPTION_FILE := &"rendot_gui_caption_file"
const CAPTION_PATH := &"rendot_gui_caption_path"

static func module_paths(scene: PackedScene) -> Dictionary:
	var state := scene.get_state() if scene != null else null
	while state != null and state.get_node_count() > 0:
		for property in state.get_node_property_count(0):
			if state.get_node_property_name(0, property) == &"modules":
				return state.get_node_property_value(0, property)
		state = state.get_base_scene_state()
	return {}

static func take_module(document: Node, path: NodePath, prepare := true) -> Node:
	if path.is_empty() or path.is_absolute(): return null
	var view := document.get_node_or_null(path)
	if view == null or view == document or not document.is_ancestor_of(view): return null
	view.set_meta(CAPTION_FILE, document.scene_file_path)
	view.set_meta(CAPTION_PATH, str(path))
	view.get_parent().remove_child(view)
	if view is Control: view.show()
	if prepare: prepare_view(view)
	return view

static func instantiate_view(scene: PackedScene) -> Node:
	if scene == null or not scene.can_instantiate(): return null
	var view := scene.instantiate()
	prepare_view(view)
	if view.scene_file_path.is_empty(): view.scene_file_path = view.get_meta(CAPTION_FILE, "")
	return view

static func pack_module(scene: PackedScene, path: NodePath) -> PackedScene:
	if scene == null or path.is_empty(): return scene
	if not scene.can_instantiate(): return null
	var document := scene.instantiate()
	var view := take_module(document, path, false)
	var result: PackedScene
	if view != null:
		result = pack_view(view)
		view.free()
	document.free()
	return result

static func prepare_view(view: Node) -> void:
	if not view.has_meta(FLAT) and not view.has_meta(CAPTION_PATH): return
	view.remove_meta(FLAT)
	restore_tree(view, view, view.get_meta(CAPTION_FILE, ""), view.get_meta(CAPTION_PATH, ""))

static func restore_tree(node: Node, root: Node, file: String, prefix: String) -> void:
	if node != root:
		var scope: NodePath = node.get_meta(SCOPE, NodePath(""))
		if not scope.is_empty():
			var owner := node.get_node_or_null(scope)
			node.owner = owner if owner != null else root
		elif node.owner != root and (node.owner == null or not root.is_ancestor_of(node.owner)):
			node.owner = root
		node.remove_meta(SCOPE)
		if node.has_meta(UNIQUE):
			node.unique_name_in_owner = true
			node.remove_meta(UNIQUE)
		if not file.is_empty() and node.has_method("refresh_shared"):
			node.set_meta(CAPTION_FILE, file)
		node.set_meta(CAPTION_PATH, prefix if node == root else prefix.path_join(str(root.get_path_to(node))))
	for child in node.get_children():
		if child.has_meta(TEMPLATES):
			var properties: Dictionary = child.get_meta(TEMPLATES)
			for property in properties:
				var value = properties[property]
				if value is Dictionary:
					var variants: Dictionary[String, PackedScene] = {}
					for variant in value: variants[variant] = pack_template(child.get_node_or_null(value[variant]), root, file, prefix)
					node.set(property, variants)
				else:
					node.set(property, pack_template(child.get_node_or_null(value), root, file, prefix))
			node.remove_child(child)
			child.free()
		else:
			restore_tree(child, root, file, prefix)

static func pack_template(view: Node, root: Node, file: String, prefix: String) -> PackedScene:
	if view == null: return null
	if not file.is_empty():
		view.set_meta(CAPTION_FILE, file)
		view.set_meta(CAPTION_PATH, prefix.path_join(str(root.get_path_to(view))))
	view.get_parent().remove_child(view)
	view.set_meta(FLAT, true)
	var result := pack_view(view)
	view.free()
	return result

static func pack_view(view: Node) -> PackedScene:
	own_controls(view, view)
	var result := PackedScene.new()
	return result if result.pack(view) == OK else null

static func own_controls(node: Node, root: Node) -> void:
	for child in node.get_children():
		if child.owner == null or child.owner != root and not root.is_ancestor_of(child.owner):
			child.owner = root
		own_controls(child, root)

static func caption_slots(view: Node, catalog: Dictionary) -> Dictionary:
	return relative_slots(catalog.get(view.get_meta(CAPTION_FILE, view.scene_file_path), {}), view.get_meta(CAPTION_PATH, ""))

static func relative_slots(slots: Dictionary, prefix: String) -> Dictionary:
	if prefix.is_empty(): return slots
	var relative := {}
	for slot: String in slots:
		if slot.begins_with(prefix + "/"):
			relative[slot.trim_prefix(prefix + "/")] = slots[slot]
		elif slot == prefix or slot.begins_with(prefix + ":"):
			relative["." + slot.trim_prefix(prefix)] = slots[slot]
	return relative
