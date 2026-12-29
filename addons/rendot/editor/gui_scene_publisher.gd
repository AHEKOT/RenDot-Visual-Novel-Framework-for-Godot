@tool
extends RefCounted
## Compose native GUI documents from the converter's already validated scenes.
const Document = preload("res://addons/rendot/presentation/native_ui/gui_scene.gd")
const Screen = preload("res://addons/rendot/presentation/native_ui/screen.gd")

static func publish(destination: String, groups: Dictionary) -> Dictionary:
	var output := {}
	var written := PackedStringArray()
	for group: String in groups:
		var path := destination.path_join(group + ".tscn")
		if FileAccess.file_exists(path):
			remove_files(written)
			return {"error": "GUI scene already exists: " + path}
		var document := Document.new()
		document.name = group.to_pascal_case()
		document.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		document.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var modules: Dictionary = groups[group]
		var keys := modules.keys()
		keys.sort()
		for name: String in keys:
			var source: PackedScene = modules[name]
			var view := source.instantiate()
			if not view is Screen:
				if view != null: view.free()
				document.free()
				remove_files(written)
				return {"error": "Invalid native GUI module: " + name}
			view.name = name.validate_node_name()
			document.add_child(view, true)
			view.owner = document
			view.hide()
			view.set_meta(Document.FLAT, true)
			flatten(view, view, document)
			document.modules[name] = document.get_path_to(view)
		var packed := PackedScene.new()
		var error := packed.pack(document)
		document.free()
		if error == OK: error = ResourceSaver.save(packed, path)
		if error != OK:
			remove_files(written)
			return {"error": "Cannot publish GUI scene %s: %s" % [path, error_string(error)]}
		written.append(path)
		packed.take_over_path(path)
		output[group] = packed
	return {"scenes": output}

static func flatten(node: Node, original_root: Node, document: Node) -> void:
	node.scene_file_path = ""
	# Pack the entire tree in one scene and restore its original unique-name scopes on mount.
	if node != original_root:
		if node.owner != original_root and node.owner != null:
			node.set_meta(Document.SCOPE, node.get_path_to(node.owner))
		if node.unique_name_in_owner:
			node.set_meta(Document.UNIQUE, true)
			node.unique_name_in_owner = false
		node.owner = document
	for child in node.get_children():
		if child.owner != null: flatten(child, original_root, document)
	var templates := {}
	var folder: Node
	for property in [&"item_scene", &"row_scene", &"content_scene", &"variants"]:
		if not property in node: continue
		var value = node.get(property)
		if not value is PackedScene and not (property == &"variants" and value is Dictionary and not value.is_empty()): continue
		if folder == null:
			folder = Node.new()
			folder.name = "Templates"
			node.add_child(folder, true)
			folder.owner = document
		if value is PackedScene:
			templates[property] = add_template(value, str(property).to_pascal_case(), folder, document)
			node.set(property, null)
		else:
			var variants := {}
			for variant in value:
				variants[variant] = add_template(value[variant], variant.to_pascal_case() if not variant.is_empty() else "Default", folder, document)
			templates[property] = variants
			var empty: Dictionary[String, PackedScene] = {}
			node.set(property, empty)
	if folder != null: folder.set_meta(Document.TEMPLATES, templates)

static func add_template(scene: PackedScene, label: String, folder: Node, document: Node) -> NodePath:
	var view := scene.instantiate()
	view.name = label.validate_node_name()
	folder.add_child(view, true)
	view.owner = document
	flatten(view, view, document)
	return folder.get_path_to(view)

static func remove_files(paths: PackedStringArray) -> void:
	for path in paths: DirAccess.remove_absolute(path)
