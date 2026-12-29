@tool
extends ConfirmationDialog
## Edit a copy so Cancel leaves the catalog and variant settings intact.
const Worlds = preload("res://addons/rendot/runtime/world_catalog.gd")
signal applied(entry: Resource)
var entry: Worlds.World
var file: String
var history: EditorUndoRedoManager
var rows := Tree.new()
var message := Label.new()
var names := {}
var paths: Array[String] = []

func setup(original: Worlds.World, path: String, undo_redo: EditorUndoRedoManager) -> void:
	title = "Cameras — " + original.alias
	entry = original.duplicate(true)
	file = path
	history = undo_redo
	dialog_hide_on_ok = false
	get_ok_button().text = "Apply"
	confirmed.connect(apply)
	close_requested.connect(queue_free)
	canceled.connect(queue_free)
	var layout := VBoxContainer.new()
	add_child(layout)
	var toolbar := HBoxContainer.new()
	layout.add_child(toolbar)
	var open := Button.new()
	open.text = "Open Scene"
	open.pressed.connect(open_scene)
	toolbar.add_child(open)
	var place := Button.new()
	place.text = "Add Camera from View"
	place.pressed.connect(add_camera)
	toolbar.add_child(place)
	var root := EditorInterface.get_edited_scene_root()
	var editable := file.get_extension() in ["tscn", "scn"]
	place.disabled = not editable or not root is Node3D or root.scene_file_path != file
	if not editable:
		open.disabled = true
		message.text = "Use New Inherited Scene on the model, save as .tscn and register that file to add cameras."
	elif place.disabled:
		message.text = "Open the scene, position the 3D editor view, then return here to add a camera."
	else:
		message.text = "Save new cameras in the scene before assigning aliases."
	message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layout.add_child(message)
	rows.columns = 3
	rows.hide_root = true
	rows.column_titles_visible = true
	rows.set_column_title(0, "Camera3D path")
	rows.set_column_title(1, "Script name")
	rows.set_column_title(2, "Alias")
	rows.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout.add_child(rows)
	rows.create_item()
	rows.button_clicked.connect(add_alias)
	var scene := load(path) as PackedScene
	paths = Worlds.camera_paths(scene)
	names = Worlds.automatic_names(paths)
	for camera in paths:
		var assigned := false
		for key in entry.cameras:
			if entry.cameras[key] == camera:
				append(camera, key)
				assigned = true
		if not assigned: append(camera, "")
	for key in entry.cameras:
		if entry.cameras[key] not in paths: append(entry.cameras[key], key)
	if paths.is_empty(): message.text = "No saved Camera3D nodes. " + message.text

func append(camera: String, key: String) -> TreeItem:
	var item := rows.create_item()
	item.set_text(0, camera)
	item.set_tooltip_text(0, camera)
	item.set_text(1, str(names.find_key(camera)) if camera in paths else "Missing")
	item.set_text(2, key)
	item.set_editable(2, true)
	item.set_metadata(2, key)
	if camera in paths:
		item.add_button(2, EditorInterface.get_editor_theme().get_icon("Add", "EditorIcons"), 0, false, "Another alias for this camera")
	return item

func add_alias(item: TreeItem, _column: int, _id: int, _mouse: int) -> void:
	var extra := append(item.get_text(0), "")
	extra.move_after(item)
	extra.select(2)
	rows.scroll_to_item(extra)
	rows.edit_selected.call_deferred()

func apply() -> void:
	var cameras: Dictionary[String, String] = {}
	var variants := {}
	for row in rows.get_root().get_children():
		var key := row.get_text(2).strip_edges()
		if key.is_empty(): continue
		var camera := row.get_text(0)
		if camera not in paths:
			message.text = "Clear the alias for missing camera " + camera
			return
		if not Worlds.valid_name(key) or cameras.has(key) or names.get(key, camera) != camera:
			message.text = "Invalid or duplicate camera alias: " + key
			return
		cameras[key] = camera
		var old: String = row.get_metadata(2)
		if entry.variants.has(old): variants[key] = entry.variants[old]
	entry.cameras = cameras
	entry.variants = variants
	applied.emit(entry)
	queue_free()

func open_scene() -> void:
	EditorInterface.open_scene_from_path.call_deferred(file)
	queue_free()

func add_camera() -> void:
	var root := EditorInterface.get_edited_scene_root() as Node3D
	if not root or root.scene_file_path != file: return
	var view := EditorInterface.get_editor_viewport_3d(0).get_camera_3d()
	if not view: return
	var camera := Camera3D.new()
	camera.name = "Shot"
	camera.transform = root.global_transform.affine_inverse() * view.global_transform
	camera.projection = view.projection
	camera.fov = view.fov
	camera.size = view.size
	camera.keep_aspect = view.keep_aspect
	history.create_action("Add 3D story camera", UndoRedo.MERGE_DISABLE, root)
	history.add_do_method(root, "add_child", camera, true)
	history.add_do_property(camera, "owner", root)
	history.add_do_reference(camera)
	history.add_undo_method(root, "remove_child", camera)
	history.commit_action()
	EditorInterface.get_selection().clear()
	EditorInterface.get_selection().add_node(camera)
	EditorInterface.edit_node.call_deferred(camera)
	queue_free()
