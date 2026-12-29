@tool
extends Control
## Owns the projected stage nodes and captures their resumable presentation state.

const FlowActor = preload("res://addons/rendot/extensions/vnccs_flow/actor.gd")
const StagePlane = preload("res://addons/rendot/presentation/stage_plane.gd")
const FilterSurface = preload("res://addons/rendot/presentation/visual_filters/stage_surface.gd")
const StageScenes = preload("res://addons/rendot/presentation/stage_scenes.gd")
const StageState = preload("res://addons/rendot/runtime/stage_state.gd")

## Finite hpunch and vpunch clips can animate the stage in the Animation panel.
@export var transition_animation: AnimationPlayer
var actors: Dictionary = {}
var retiring := {}
var layer_nodes := {}
var camera_sources := {}
var background_node: Control
var last_background := ""
var environment_node: Control
var last_environment := ""
var rendered_stage: Dictionary = {}
var motion: Tween
var motion_revision := 0

func play_impact(kind: StringName, surface: Control) -> void:
	motion_revision += 1
	var revision := motion_revision
	if transition_animation != null and transition_animation.has_animation(kind) and transition_animation.get_animation(kind).loop_mode == Animation.LOOP_NONE:
		transition_animation.play(kind)
		while motion_revision == revision and transition_animation.is_playing(): await get_tree().process_frame
	else:
		motion = surface.create_tween()
		for i in 8:
			var amount := (12.0 * (1.0 - i / 8.0)) * (-1 if i % 2 else 1)
			motion.tween_property(surface, "position", Vector2(amount, 0) if kind == &"hpunch" else Vector2(0, amount), 0.05)
		motion.tween_property(surface, "position", Vector2.ZERO, 0.01)
		while motion_revision == revision and motion.is_valid(): await get_tree().process_frame

func cancel_motion(surface: Control) -> void:
	motion_revision += 1
	if motion != null: motion.kill()
	if transition_animation != null and transition_animation.is_playing(): transition_animation.stop(true)
	surface.position = Vector2.ZERO

const StageText = preload("res://addons/rendot/presentation/stage_text.gd")

func sync_exits(state: Dictionary, host, restoring: bool) -> void:
	var exits: Dictionary = state.get("exits", {})
	for key in retiring.keys():
		if restoring or not exits.has(key) or not is_same(retiring[key].get_meta("stage_exit"), exits[key]):
			remove_visual(retiring[key])
			retiring.erase(key)
	for key in exits.keys():
		if retiring.has(key): continue
		var record: Dictionary = exits[key]
		var tag: String = record.tag
		var node: Control
		# Take the displayed node before normal tag replacement can change its appearance.
		if not restoring and tag == rendered_stage.get("background_tag") and last_background == record.image:
			node = background_node
			background_node = null
		elif not restoring and actors.has(tag) and actors[tag].get_meta("image") == record.image:
			node = actors[tag]
			actors.erase(tag)
		if not is_instance_valid(node):
			var spec = record.get("visual", state.get("displayables", {}).get(record.image, record.image))
			node = host.stage_displayable(spec, record.image, record.background)
			if node != null: host.sprite_layer.add_child(host.stage_visual(node, record.image, record.background))
		if node == null or node.has_meta("rendot_missing_visual"):
			if node != null: remove_visual(node)
			exits.erase(key)
			continue
		node.set_meta("stage_exit", record)
		retiring[key] = node
	tick_exits(state, 0.0, host)

func tick_exits(state: Dictionary, delta: float, host) -> void:
	var exits: Dictionary = state.get("exits", {})
	for key in retiring.keys():
		if not exits.has(key): continue
		var record: Dictionary = exits[key]
		var node: Control = retiring[key]
		record.elapsed += delta
		var props: Dictionary = record.origin.duplicate(true)
		var complete := true
		for item in record.handlers.get("at", []):
			var sample: Dictionary = host.sample_transform(item, record.elapsed, props, key.hash(), record.event)
			props = sample.properties
			complete = complete and sample.complete
		if record.handlers.has("event_source"):
			var op: Dictionary = host.vm.source_instruction(record.handlers.event_source)
			var sample: Dictionary = host.atl_sampler.sample_exit(StageState.handlers(op.atl), record.event, record.elapsed, props, key.hash())
			if not host.atl_sampler.error.is_empty(): host.vm.abort(host.atl_sampler.error)
			props = sample.properties
			complete = complete and sample.complete
		if complete:
			camera_sources.get(record.layer, []).erase(node)
			remove_visual(node)
			retiring.erase(key)
			exits.erase(key)
		else:
			host.place(node, props, host.design_size)
			host.sync_stage_blur(node)

func visual_order(state: Dictionary, layers: Array) -> Array:
	if retiring.is_empty(): return StageState.ordered(state, layers)
	# Keep exits in the old draw slot, in front of a replacement of equal priority.
	var view := state.duplicate()
	view.draw_order = state.draw_order.duplicate()
	view.layers = state.get("layers", {}).duplicate()
	view.zorders = state.get("zorders", {}).duplicate()
	for key in retiring:
		var record: Dictionary = state.exits[key]
		var index: int = view.draw_order.find(record.tag)
		view.draw_order.insert(index + 1 if index >= 0 else clampi(record.index, 0, view.draw_order.size()), key)
		view.layers[key] = record.layer
		view.zorders[key] = record.zorder
	return StageState.ordered(view, layers)

var world := preload("res://addons/rendot/presentation/world_view.gd").new()

func draw(state: Dictionary, host, restore_movies: bool) -> void:
	sync_exits(state, host, restore_movies)
	var visuals: Dictionary = state.get("displayables", {})
	var previous_visuals: Dictionary = rendered_stage.get("displayables", {})
	var overrides: Dictionary = state.get("visual_overrides", {})
	var previous: Dictionary = rendered_stage.get("visual_overrides", {})
	draw_environment(state, host, restore_movies)
	world.draw(state.get("world3d", {}), host, restore_movies)
	var backdrop_hidden: bool = host.embedded or state.has("world3d") or not state.get("environment", {}).is_empty()
	var background_tag: String = state.get("background_tag", "")
	var transforms: Dictionary = state.get("transforms", {})
	if is_instance_valid(host.stage_backdrop): host.stage_backdrop.visible = host.stage_backdrop_visible and not backdrop_hidden
	host.background_slot.texture = null
	# The same expression instruction can produce a different displayable on each visit.
	var background_changed: bool = overrides.get(background_tag, visuals.get(state.background)) != previous.get(rendered_stage.get("background_tag", ""), previous_visuals.get(last_background))
	if not background_changed and not overrides.has(background_tag) and last_background != state.background and is_instance_valid(background_node) and host.refresh_native_appearance(background_node, state.background): last_background = state.background
	if background_changed or last_background != state.background or not is_instance_valid(background_node) or host.localized_scene_changed(background_node) or StageText.changed(background_node, visuals.get(state.background), host):
		if is_instance_valid(background_node):
			remove_visual(background_node)
		background_node = host.stage_displayable(overrides.get(background_tag, visuals.get(state.background, state.background)), state.background, true)
		if background_node:
			host.sprite_layer.add_child(host.stage_visual(background_node, state.background, true))
		last_background = state.background
	if is_instance_valid(background_node):
		# Only the implicit default is transparent; an explicit scene black stays black.
		background_node.visible = not (state.background == "black" and background_tag.is_empty() and backdrop_hidden)
		var descriptor: Dictionary = transforms.get(background_tag, {})
		if not background_node.has_meta("rendot_missing_visual"):
			background_node.set_meta("stage_transform", descriptor)
			if background_node.has_method("native_image_properties") or background_node.get_meta("rendot_source_visual", false):
				var background_placement: Dictionary = host.atl_sampler.normalize(host.transform_properties(descriptor))
				host.place(background_node, background_placement, host.design_size)
			if descriptor.get("replacing", false): background_node.set_meta("origin_properties", state.get("origins", {}).get(background_tag, {}))
			if descriptor.get("atl") != null or resume_transform(state, background_tag, descriptor):
				background_node.set_meta("base_position", background_node.position)
				host.animate_node(background_node, background_tag + "/", 0.0, state)
			host.sync_stage_blur(background_node)
	for tag in actors.keys():
		if not state.sprites.has(tag):
			remove_visual(actors[tag])
			actors.erase(tag)
	for tag in state.get("order", state.sprites.keys()):
		var name: String = state.sprites[tag]
		var visual_changed: bool = overrides.get(tag, visuals.get(name)) != previous.get(tag, previous_visuals.get(name))
		if not visual_changed and not overrides.has(tag) and actors.has(tag) and actors[tag].get_meta("image") != name and host.refresh_native_appearance(actors[tag], name): actors[tag].set_meta("image", name)
		if visual_changed or not actors.has(tag) or actors[tag].get_meta("image") != name or host.localized_scene_changed(actors[tag]) or StageText.changed(actors[tag], visuals.get(name), host):
			if actors.has(tag):
				remove_visual(actors[tag])
			var spec = overrides.get(tag, visuals.get(name, name))
			var node: Control = host.stage_displayable(spec, name, state.get("scene_tags", {}).get(tag, false))
			if node == null:
				actors.erase(tag)
				continue
			actors[tag] = node
			node.set_meta("image", name)
			host.sprite_layer.add_child(host.stage_visual(node, name, state.get("scene_tags", {}).get(tag, false)))
			if not node.has_meta("rendot_missing_visual"):
				var changed := Callable(self, "refresh_stage_size").bind(node, tag, host)
				if not node.resized.is_connected(changed): node.resized.connect(changed, CONNECT_DEFERRED)
				if not spec is Dictionary: node.position = Vector2((host.design_size.x - node.size.x) / 2, host.design_size.y - node.size.y)
		if actors[tag].has_meta("rendot_missing_visual"): continue
		var descriptor: Dictionary = transforms.get(tag, {})
		var placement := actor_placement(actors[tag], tag, descriptor, state, host)
		host.place(actors[tag], placement, host.design_size)
		state.get_or_add("live_properties", {})[tag] = placement
		actors[tag].set_meta("stage_transform", descriptor)
		actors[tag].set_meta("base_position", actors[tag].position)
		if descriptor.get("atl") != null or resume_transform(state, tag, descriptor): host.animate_node(actors[tag], tag + "/", 0.0, state)
		host.sync_stage_blur(actors[tag])
	var parents := prepare_layers(state, host)
	camera_sources.clear()
	var rig = world.surface.world_root if world.surface else null
	if rig: rig.character_planes.clear()
	if is_instance_valid(background_node) and background_tag.is_empty():
		var implicit := StagePlane.set_projected(background_node, false, host.design_size)
		if implicit.get_parent() != host.sprite_layer: implicit.reparent(host.sprite_layer, false)
		host.sprite_layer.move_child(implicit, 0)
	for tag in visual_order(state, host.vm.image_layers):
		var node: Control = retiring[tag] if retiring.has(tag) else background_node if tag == state.get("background_tag", "") else actors.get(tag)
		if not is_instance_valid(node): continue
		var layer: String = state.exits[tag].layer if retiring.has(tag) else StageState.layer(state, tag)
		var parent: Control = parents.get(layer, host.sprite_layer)
		var camera_node: Control = layer_nodes.get("camera/" + layer)
		var projected: bool = camera_node != null and state.get("layer_transforms", {}).has("camera/" + layer)
		if projected: camera_sources.get_or_add(layer, []).append(node)
		# Keep the character's authored position and ATL inside a moving plane.
		var follows_room: bool = rig != null and rig.look_degrees != Vector2.ZERO and not projected \
			and node != background_node and str(node.get_meta("image", "")).get_slice(" ", 0) in host.vm.character_stage_tags
		var visual := StagePlane.root_for(node) if projected and camera_node.has_meta("rendot_projection") else StagePlane.set_projected(node, follows_room, host.design_size)
		if follows_room: rig.character_planes.append(visual)
		if visual.get_parent() != parent: visual.reparent(parent, false)
		parent.move_child(visual, -1)
		while parent != host.sprite_layer:
			parent = FilterSurface.drawn(parent)
			parent.get_parent().move_child(parent, -1)
			parent = parent.get_parent()
	for key in layer_nodes.keys():
		if not state.get("layer_transforms", {}).has(key):
			remove_child_layer(key)
	if is_instance_valid(background_node) and not background_node.has_meta("base_position"): background_node.set_meta("base_position", background_node.position)
	if is_instance_valid(background_node): host.refresh_dynamic_displayables(background_node)
	for node in actors.values(): host.refresh_dynamic_displayables(node)
	var clocks: Dictionary = state.get_or_add("media_clocks", {})
	var tag_clocks: Dictionary = state.get_or_add("tag_clocks", {})
	if is_instance_valid(background_node): host.bind_movies(background_node, clocks, str(state.get("background_tag", "")) + "/", restore_movies, tag_clocks, str(state.get("background_tag", "")))
	for tag in actors: host.bind_movies(actors[tag], clocks, tag + "/", restore_movies, tag_clocks, str(tag))
	for tag in tag_clocks:
		var view: Control = background_node if tag == background_tag else actors.get(tag)
		if not is_instance_valid(view): continue
		var actor: Node = view.get_meta("rendot_actor_root", view)
		if actor is FlowActor:
			actor.bind_flow(state.get("flow", {}).get(tag, {}), tag_clocks, tag, restore_movies)
	if restore_movies:
		var saved_actors: Dictionary = state.get("native_actors", {})
		if is_instance_valid(background_node) and not background_node.has_meta("rendot_missing_visual") and saved_actors.get(background_tag, {}).get("asset") == last_background:
			if not StageScenes.restore(background_node, saved_actors[background_tag].state): host.vm.abort("Cannot restore background scene state.")
		for tag in actors:
			if not actors[tag].has_meta("rendot_missing_visual") and saved_actors.get(tag, {}).get("asset") == str(actors[tag].get_meta("image")):
				if not StageScenes.restore(actors[tag], saved_actors[tag].state): host.vm.abort("Cannot restore actor scene state: " + str(tag))
	project_layers(host.design_size)
	if rig: rig.project_characters()
	rendered_stage = state.duplicate(true)

func actor_placement(node: Control, tag: String, descriptor: Dictionary, state: Dictionary, host) -> Dictionary:
	# Inline ATL supplies its own transform, so the implicit sprite placement does not apply.
	var origin := {"xpos": 0.0, "xanchor": 0.0, "ypos": 0.0, "yanchor": 0.0} if descriptor.get("atl") != null or state.get("scene_tags", {}).get(tag, false) else {"xpos": 0.5, "xanchor": 0.5, "ypos": 1.0, "yanchor": 1.0}
	var image_placement: Dictionary = node.get_meta("rendot_image_placement", {}).duplicate(true)
	for key in ["xoffset", "yoffset"]: image_placement.erase(key)
	origin.merge(image_placement, true)
	origin.merge(host.atl_sampler.normalize(node.get_meta("intrinsic_properties", {})), true)
	origin.merge(state.get("origins", {}).get(tag, {}), true)
	node.set_meta("origin_properties", origin)
	var placement := origin.duplicate(true)
	var caller: Dictionary = host.atl_sampler.normalize(host.transform_properties(descriptor, true, origin))
	placement.merge(caller, true)
	if node.has_method("native_image_properties"): node.set_meta("rendot_image_default_keys", origin.keys().filter(func(key): return not caller.has(key)))
	return placement

# Bounds are local to the layer, before camera projection. A show command can
# precede the next draw, so never measure an actor left over from an earlier pose.
func image_bounds(tag: String, area: Vector2, host):
	var state: Dictionary = host.vm.stage
	var backdrop: bool = tag == state.get("background_tag")
	var image: String = state.background if backdrop else state.sprites.get(tag, "")
	if image.is_empty(): return null
	var node: Control = background_node if backdrop else actors.get(tag)
	var descriptor: Dictionary = state.get("transforms", {}).get(tag, {})
	var override = state.get("visual_overrides", {}).get(tag)
	var current: bool = is_instance_valid(node) and (last_background == image if backdrop else node.get_meta("image", "") == image)
	current = current and descriptor == rendered_stage.get("transforms", {}).get(tag, {}) and override == rendered_stage.get("visual_overrides", {}).get(tag)
	if override == null: current = current and state.get("displayables", {}).get(image) == rendered_stage.get("displayables", {}).get(image)
	current = current and state.get("origins", {}).get(tag, {}) == rendered_stage.get("origins", {}).get(tag, {})
	var props: Dictionary = state.get("live_properties", {}).get(tag, {}) if current else {}
	var temporary: bool = not current or area != host.design_size
	if temporary:
		var spec = override if override != null else state.get("displayables", {}).get(image, image)
		node = host.stage_displayable(spec, image, backdrop or state.get("scene_tags", {}).get(tag, false), area)
		if node == null: return null
		if node.has_meta("rendot_missing_visual"):
			node.free()
			return null
		if props.is_empty():
			props = host.atl_sampler.normalize(host.transform_properties(descriptor, true, state.get("origins", {}).get(tag, {}))) if backdrop else actor_placement(node, tag, descriptor, state, host)
		host.place(node, props, area)
	elif node.has_meta("rendot_missing_visual"): return null
	var dimensions := {"xzoom": node.scale.x, "yzoom": node.scale.y}
	if node.rotation != 0.0 or props.get("rotate") != null:
		dimensions.rotate = node.rotation_degrees
		dimensions.rotate_pad = props.get("rotate_pad", true)
	var size := preload("res://addons/rendot/presentation/stage_placement.gd").transformed_size(node.size, dimensions)
	var origin := node.position + (node.size - size) * 0.5
	if temporary: node.free()
	return [origin.x, origin.y, size.x, size.y]

func project_layers(area: Vector2) -> void:
	for layer in camera_sources:
		StagePlane.project(camera_sources[layer], layer_nodes["camera/" + layer], layer_nodes.get("layer/" + layer), area)

# Render the saved pose before the first tick, including while the stage is paused.
func resume_transform(state: Dictionary, tag: String, descriptor: Dictionary) -> bool:
	return descriptor.get("replacing", false) or (descriptor.has("call_atl") or not descriptor.get("at", []).is_empty()) and state.get("animation_clocks", {}).get(tag + "/", 0.0) > 0.0

# Only transformed layers need containers. A camera surrounds the layer transform.
func prepare_layers(state: Dictionary, host) -> Dictionary:
	var records: Dictionary = state.get("layer_transforms", {})
	var parents := {}
	if records.is_empty(): return parents
	for layer in host.vm.image_layers:
		var parent: Control = host.sprite_layer
		for prefix in ["camera/", "layer/"]:
			var key: String = prefix + layer
			if not records.has(key): continue
			var node: Control = layer_nodes.get(key)
			if node == null:
				node = Control.new()
				node.mouse_filter = Control.MOUSE_FILTER_IGNORE
				node.set_meta("base_position", Vector2.ZERO)
				parent.add_child(node)
				layer_nodes[key] = node
			elif FilterSurface.drawn(node).get_parent() != parent: FilterSurface.drawn(node).reparent(parent, false)
			node.size = host.design_size
			node.set_meta("origin_properties", records[key].origin)
			node.set_meta("stage_transform", records[key])
			host.animate_node(node, key, 0.0, state, true)
			host.sync_stage_blur(node)
			parent = node
		parents[layer] = parent
	return parents

func remove_child_layer(key: String) -> void:
	remove_visual(layer_nodes[key])
	layer_nodes.erase(key)

func remove_visual(source: Control) -> void:
	var visual := StagePlane.root_for(source)
	visual.get_parent().remove_child(visual)
	visual.queue_free()

func draw_environment(state: Dictionary, host, restore_movies: bool) -> void:
	var record: Dictionary = state.get("environment", {})
	var identifier: String = record.get("scene", "")
	if identifier != last_environment or (not is_instance_valid(environment_node) and not identifier.is_empty()) or (is_instance_valid(environment_node) and host.localized_scene_changed(environment_node)):
		clear_environment()
		last_environment = identifier
		if not identifier.is_empty():
			var original: PackedScene = host.game_config.environment_scenes.get(identifier) if host.game_config != null else null
			if original == null:
				environment_node = host.missing_visual(identifier, &"backdrop")
			else:
				var scene: PackedScene = host.localized_resource(original)
				environment_node = StageScenes.instantiate(scene, host.design_size, true)
				environment_node.set_meta("rendot_original_scene", original)
				environment_node.set_meta("rendot_active_scene", scene)
			environment_node.name = "Environment"
			host.stage_root.add_child(environment_node)
			host.stage_root.move_child(environment_node, 0)
			if environment_node.size == Vector2.ZERO: environment_node.size = host.design_size
	if not is_instance_valid(environment_node): return
	host.bind_movies(environment_node, record.get_or_add("media_clocks", {}), "environment/", restore_movies, record.get_or_add("tag_clocks", {}), "environment")
	if restore_movies and not environment_node.has_meta("rendot_missing_visual") and not StageScenes.restore(environment_node, record.get("state", {})): host.vm.abort("Cannot restore environment scene state: " + identifier)

func refresh_stage_size(node: Control, tag: String, host) -> void:
	if is_instance_valid(node) and actors.get(tag) == node:
		if node.has_method("apply_animation_pose"): node.apply_animation_pose()
		else: host.place(node, host.vm.stage.get("live_properties", {}).get(tag, {}), host.design_size)

func clear_environment() -> void:
	if is_instance_valid(environment_node):
		environment_node.get_parent().remove_child(environment_node)
		environment_node.queue_free()
		environment_node = null
	last_environment = ""


func tick(state: Dictionary, delta: float, host) -> void:
	if not retiring.is_empty(): tick_exits(state, delta, host)
	for key in layer_nodes:
		host.animate_node(layer_nodes[key], key, delta, state, true)
		host.sync_stage_blur(layer_nodes[key])
	var tag_clocks: Dictionary = state.get_or_add("tag_clocks", {})
	for tag in StageState.ordered(state, host.vm.image_layers): tag_clocks[tag] = float(tag_clocks.get(tag, 0.0)) + delta
	if not state.get("environment", {}).is_empty():
		var clocks: Dictionary = state.environment.get_or_add("tag_clocks", {})
		clocks.environment = float(clocks.get("environment", 0.0)) + delta
	if not state.has("animation_clocks"): state["animation_clocks"] = {}
	if is_instance_valid(background_node):
		host.animate_node(background_node, str(state.get("background_tag", "")) + "/", delta)
		host.sync_stage_blur(background_node)
	for tag in actors:
		host.animate_node(actors[tag], tag + "/", delta)
		host.sync_stage_blur(actors[tag])
	if not camera_sources.is_empty(): project_layers(host.design_size)

func capture(state: Dictionary) -> String:
	var world_error := world.capture(state.get("world3d", {}))
	if not world_error.is_empty(): return world_error
	var environment: Dictionary = state.get("environment", {})
	if is_instance_valid(environment_node) and environment.get("scene") == last_environment:
		var captured := StageScenes.capture(environment_node)
		if captured.is_empty(): return "Environment scene state must be serializable."
		environment["state"] = captured
	var native_actors := {}
	if is_instance_valid(background_node) and background_node.get_meta("rendot_scene_actor", false): native_actors[state.get("background_tag", "")] = {"asset": last_background, "state": StageScenes.capture(background_node)}
	for tag in actors:
		if actors[tag].get_meta("rendot_scene_actor", false): native_actors[tag] = {"asset": str(actors[tag].get_meta("image")), "state": StageScenes.capture(actors[tag])}
	for record in native_actors.values():
		if record.state.is_empty(): return "Actor scene state must be serializable."
	state["native_actors"] = native_actors
	return ""
