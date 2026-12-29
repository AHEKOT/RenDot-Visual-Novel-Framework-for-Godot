extends RefCounted
## Scene-owned visuals and AnimationPlayer state. Source ATL stays an import adapter.
const API = preload("res://addons/rendot/language/native_api.gd")

static func texture(scene: PackedScene) -> Texture2D:
	return state_texture(scene.get_state())

static func state_texture(state: SceneState) -> Texture2D:
	for property in state.get_node_property_count(0):
		if state.get_node_property_name(0, property) == &"texture": return state.get_node_property_value(0, property) as Texture2D
	return state_texture(state.get_base_scene_state()) if state.get_base_scene_state() else null

static func instantiate(scene: PackedScene, extent := Vector2(1280, 720), environment := false) -> Control:
	var node := scene.instantiate()
	var view: Control
	if not node is Control:
		view = preload("res://addons/rendot/presentation/scene_view.gd").new()
		view.configure(node, extent, not environment)
	elif node.get_meta("rendot_source_visual", false):
		view = node
		if view is TextureRect and view.texture:
			view.set_meta("source_texture", view.texture)
			if view.texture.has_meta("rendot_logical_size") and not view.has_method("native_image_properties"): view.set_meta("rendot_intrinsic_size", view.size)
	else:
		view = Control.new()
		view.add_child(node)
		if node is Control: view.size = node.size
		view.set_meta("rendot_actor_root", node)
	view.set_meta("rendot_scene_actor", true)
	view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return view

static func capture(view: Control) -> Dictionary:
	var state := {"version": 1, "animations": {}}
	for node in view.find_children("*", "AnimationPlayer", true, false):
		var identifier := str(node.get_meta("rendot_state_id", view.get_path_to(node)))
		state.animations[identifier] = {"clip": str(node.assigned_animation), "position": node.current_animation_position if not node.assigned_animation.is_empty() else 0.0, "playing": node.is_playing(), "speed": node.speed_scale}
	var actor: Node = view.get_meta("rendot_actor_root", view)
	if actor.has_method("capture_actor_state"): state["data"] = actor.capture_actor_state()
	return state if API.state_value_valid(state) else {}

static func restore(view: Control, state: Dictionary) -> bool:
	if state.is_empty(): return true
	if not API.actor_state_valid(state): return false
	for node in view.find_children("*", "AnimationPlayer", true, false):
		var identifier := str(node.get_meta("rendot_state_id", view.get_path_to(node)))
		var record: Dictionary = state.get("animations", {}).get(identifier, {})
		if record.is_empty() or str(record.get("clip", "")).is_empty(): continue
		if not node.has_animation(record.clip): return false
		node.speed_scale = float(record.get("speed", 1.0))
		node.play(record.clip)
		# Seeking updates properties without replaying method/audio callbacks.
		node.seek(float(record.position), true, true)
		if not record.get("playing", false): node.pause()
	var actor: Node = view.get_meta("rendot_actor_root", view)
	if actor.has_method("restore_actor_state"):
		var accepted = actor.restore_actor_state(state.get("data", {}))
		if accepted is bool and not accepted: return false
	return true

static func apply_attributes(view: Control, attributes: Array, image := "") -> String:
	var actor: Node = view.get_meta("rendot_actor_root", view)
	if not image.is_empty() and actor.has_method("apply_stage_image"):
		var problem: String = actor.apply_stage_image(image)
		if not problem.is_empty(): return problem
	return actor.apply_actor_attributes(attributes) if actor.has_method("apply_actor_attributes") else ""
