@tool
extends "res://addons/rendot/presentation/native_ui/screen.gd"
const GuiScene = preload("res://addons/rendot/presentation/native_ui/gui_scene.gd")
const NativeScreen = preload("res://addons/rendot/presentation/native_ui/screen.gd")
## Editable native scene alternatives; the empty key is the default variant.
@export var variants: Dictionary[String, PackedScene] = {}
@export var preview_variants: PackedStringArray = ["pc", "large"]
var selected_scene: PackedScene
var selected_view: Control

func _update_bindings(context: Dictionary) -> void:
	var active: Array = player.vm.active_variants() if player != null else Array(preview_variants)
	var packed: PackedScene
	for variant in active + [""]:
		if variants.has(variant): packed = variants[variant]; break
	if packed == null:
		binding_failure("No native screen variant matches " + screen_name + ". Active variants: " + ", ".join(active))
		return
	if packed != selected_scene:
		if is_instance_valid(selected_view): remove_child(selected_view); selected_view.queue_free()
		selected_scene = packed
		selected_view = GuiScene.instantiate_view(packed)
		if not selected_view is NativeScreen:
			selected_view.free(); selected_view = null
			selected_scene = null
			binding_failure("Screen variants require NativeScreen roots."); return
		selected_view.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
		preload("res://addons/rendot/presentation/native_ui/child_order.gd").add_child(self, selected_view)
		selected_view.set_process(false)
		is_modal = selected_view.is_modal
		z_index = selected_view.z_index
		selected_view.z_index = 0
		mouse_filter = Control.MOUSE_FILTER_STOP if is_modal else Control.MOUSE_FILTER_IGNORE
	selected_view.player = player
	selected_view.screen_name = screen_name
	selected_view.preview = preview
	selected_view.editor_preview = editor_preview
	selected_view.state = state
	selected_view.local_state = local_state
	selected_view.local_scope = local_scope
	selected_view.content_scene = content_scene
	selected_view.content_context = content_context
	selected_view.content_host = content_host
	selected_view.refresh_shared(context.duplicate())
