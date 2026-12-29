@tool
extends "res://addons/rendot/presentation/native_ui/container.gd"
const GuiScene = preload("res://addons/rendot/presentation/native_ui/gui_scene.gd")
## A reusable native scene slot. Caller and component scopes stay separate.
var _scene: PackedScene
var _view: Control

func _init() -> void:
	layout_transparent = true

func update_content(scene: PackedScene, context: Dictionary, host) -> void:
	if _scene != scene:
		if is_instance_valid(_view): remove_child(_view); _view.queue_free()
		_view = null
		_scene = scene
		if scene != null:
			_view = GuiScene.instantiate_view(scene)
			preload("res://addons/rendot/presentation/native_ui/child_order.gd").add_child(self, _view)
			_view.set_process(false)
	if not is_instance_valid(_view) or host == null: return
	_view.player = host.player
	_view.screen_name = host.screen_name
	_view.preview = host.preview
	_view.editor_preview = host.editor_preview
	_view.state = host.state
	_view.local_scope = host.local_scope
	_view.local_state = host.local_state
	# A forwarding slot refers to the caller's own content, not itself.
	_view.content_scene = host.content_scene
	_view.content_context = host.content_context
	_view.content_host = host.content_host
	_view.refresh(context)
