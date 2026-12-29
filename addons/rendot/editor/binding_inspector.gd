@tool
extends EditorInspectorPlugin
const Binding = preload("res://addons/rendot/presentation/native_ui/control_binding.gd")
var undo_redo: EditorUndoRedoManager
var edit_node: Callable
var scene_root: Callable
func _can_handle(object: Object) -> bool:
	if not object is Control: return false
	var parent: Node = object
	while parent != null:
		if parent.has_method("refresh_shared"): return true
		parent = parent.get_parent()
	return false
func _parse_begin(object: Object) -> void:
	var button := Button.new(); button.text = "Add Control Binding"; button.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	button.pressed.connect(add_binding.bind(object)); add_custom_control(button)
func add_binding(control: Control) -> void:
	var root: Node = scene_root.call()
	if root == null or control != root and not root.is_ancestor_of(control): return
	var binding := Binding.new(); binding.name = "ControlBinding"
	undo_redo.create_action("Add RenDot Control Binding", UndoRedo.MERGE_DISABLE, control)
	undo_redo.add_do_method(control, "add_child", binding, true)
	undo_redo.add_do_property(binding, "owner", root)
	undo_redo.add_undo_method(control, "remove_child", binding)
	undo_redo.add_do_reference(binding)
	undo_redo.commit_action()
	edit_node.call(binding)
