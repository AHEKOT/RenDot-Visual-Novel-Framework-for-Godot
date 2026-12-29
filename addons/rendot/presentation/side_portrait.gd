@tool
extends Control
## Optional default-dialogue portrait using the runner's native side-image selection.
@export_node_path("Control") var player_path: NodePath = ^"../.."
var player
var content: Control
var specification: Variant
var refresh_pending := false

func _ready() -> void:
	if Engine.is_editor_hint(): return
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(arrange)
	if player_path.is_empty(): return
	hide()
	player = get_node_or_null(player_path) as Control
	if player == null or not player.has_method("displayable") or not player.has_signal("ui_invalidated"):
		push_error("Side Portrait requires a native RenDot program player.")
		return
	if player.is_node_ready(): bind_player()
	else: player.ready.connect(bind_player, CONNECT_ONE_SHOT)

func bind_player() -> void:
	player.vm.presented.connect(func(_wait): queue_refresh())
	player.vm.finished.connect(queue_refresh)
	player.ui_invalidated.connect(func(_roots): queue_refresh())
	for control in [player.dialogue, player.game_menu, player.main_menu_view, player.modal]:
		control.visibility_changed.connect(queue_refresh)
	queue_refresh()

func queue_refresh() -> void:
	if refresh_pending: return
	refresh_pending = true
	call_deferred("refresh")

func refresh() -> void:
	refresh_pending = false
	if not is_instance_valid(player) or not player.is_node_ready(): return
	var active: bool = player.vm.running and player.vm.error.is_empty() and player.vm.waiting.get("op") == "say" and player.dialogue.is_visible_in_tree() and not player.main_menu and player.menu_name.is_empty() and player.menu_screen_return.is_empty() and not player.hidden_ui and not player.busy and not player.modal.visible
	if not active:
		hide()
		return
	show_portrait(player.vm.side_image([], {}))

func refresh_binding(_context: Dictionary, host) -> void:
	player = host.player
	if player == null or not host.preview and player.vm.waiting.get("op") != "say":
		hide()
		return
	show_portrait(host.service("SideImage"))

func show_portrait(selected) -> void:
	var transition = preload("res://addons/rendot/presentation/portrait_transition.gd")
	if transition.available(player) and player.vm.error.is_empty():
		if not is_instance_valid(content) or content.get_script() != transition:
			if is_instance_valid(content): remove_child(content); content.queue_free()
			content = transition.new()
			add_child(content)
			content.resized.connect(arrange, CONNECT_DEFERRED)
		content.select_portrait(selected, player)
		arrange()
		visible = selected != null or content.is_processing()
		return
	if selected == null or not player.vm.error.is_empty():
		hide()
		return
	if typeof(specification) != typeof(selected) or specification != selected or not is_instance_valid(content) or content.has_meta("rendot_flow_portrait"):
		if not selected is String or not is_instance_valid(content) or not player.has_method("refresh_native_appearance") or not player.refresh_native_appearance(content, selected):
			if is_instance_valid(content): remove_child(content); content.queue_free()
			content = player.displayable(selected)
			if content == null: hide(); return
			content.mouse_filter = Control.MOUSE_FILTER_IGNORE
			add_child(content)
			content.resized.connect(arrange, CONNECT_DEFERRED)
		specification = selected
	if player.has_method("refresh_dynamic_displayables"): player.refresh_dynamic_displayables(content)
	arrange()
	visible = player.vm.error.is_empty()

func arrange() -> void:
	if not is_instance_valid(player) or not is_instance_valid(content): return
	var placement := {"xpos": 0.5, "xanchor": 0.5, "ypos": 1.0, "yanchor": 1.0}
	placement.merge(content.get_meta("rendot_image_placement", {}), true)
	player.place(content, placement, player.design_size)
