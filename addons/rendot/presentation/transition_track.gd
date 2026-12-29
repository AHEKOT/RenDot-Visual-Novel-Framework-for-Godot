extends RefCounted
## A sequence draws into one TextureRect. A parallel input owns a separate viewport.
const Compound = preload("res://addons/rendot/language/compound_transition.gd")
const ATL = preload("res://addons/rendot/presentation/atl.gd")
const Stage = preload("res://addons/rendot/runtime/stage_state.gd")
var player
var picture: TextureRect
var composite_picture: TextureRect
var segments := []
var branches := []
var motions := []
var duration := 0.0
var playhead := 0.0
var index := -1

func _init(host, surface: TextureRect) -> void:
	player = host
	picture = surface

func frame(value, old: SubViewport, incoming: SubViewport) -> SubViewport:
	if value is bool: return incoming if value else old
	var control: Control = player.displayable(value, 0, &"backdrop")
	if control == null: return null
	return player.transition_view([control])

func build(spec: Dictionary, old: SubViewport, incoming: SubViewport) -> bool:
	var kind := Compound.kind(spec)
	if kind in Compound.MOTION or kind == "MoveTransition":
		var before: bool = spec.kwargs.get("old", kind.contains("out"))
		var moving := motion_branch(spec, old, incoming, before)
		if moving == null: return false
		var seconds := float(spec.args[0] if not spec.args.is_empty() else spec.kwargs.delay) if kind == "MoveTransition" else 0.5
		hold(moving, seconds)
		return true
	if kind == "MultipleTransition":
		var sequence: Array = Compound.options(spec).args
		var previous := frame(sequence[0], old, incoming)
		if previous == null: return false
		for slot in range(1, sequence.size(), 2):
			var current := frame(sequence[slot + 1], old, incoming)
			if current == null or not build(sequence[slot], previous, current): return false
			previous = current
		return true
	if kind == "ComposeTransition":
		var options := Compound.options(spec)
		var first := branch(options.get("before"), old, incoming, true)
		if first == null: return false
		var second := branch(options.get("after"), old, incoming, false)
		return second != null and build(options.trans, first, second)
	if kind in ["Fade", "fade"]:
		var times: Array = spec.args if kind == "Fade" else [0.5, 0.0, 0.5]
		var fill := ColorRect.new()
		fill.size = player.design_size
		fill.color = Color(str(spec.kwargs.get("color", "#000000")))
		var cover: SubViewport = player.transition_view([fill])
		if not build({"constructor": "Dissolve", "args": [times[0]], "kwargs": {}}, old, cover): return false
		if times[1] > 0: hold(cover, times[1])
		return build({"constructor": "Dissolve", "args": [times[2]], "kwargs": {}}, cover, incoming)
	if kind == "Pause":
		hold(incoming, spec.args[0] if not spec.args.is_empty() else spec.kwargs.get("delay", 0))
		return true
	var step: Dictionary = player.transition_material(spec)
	if step.is_empty(): return false
	if kind in ["Swing", "swing"] and not preload("res://addons/rendot/runtime/swing_transition.gd").settings(spec).flatten:
		# Keep off-stage pixels available as the far edge turns into view. Use
		# independent captures because adjacent compound segments share frames.
		var pad := Vector2i(mini(old.size.x / 2, maxi(0, (8192 - old.size.x) / 2)), mini(old.size.y / 2, maxi(0, (8192 - old.size.y) / 2)))
		picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		old = extended_view(old, pad)
		incoming = extended_view(incoming, pad)
		step.material.set_shader_parameter("swing_extent", Vector2(old.size) / player.design_size)
	step.start = duration
	step.texture = old.get_texture()
	step.material.set_shader_parameter("next_frame", incoming.get_texture())
	segments.append(step)
	duration += step.duration
	return true

func extended_view(source: SubViewport, pad: Vector2i) -> SubViewport:
	var copies := []
	for child in source.get_children(): copies.append(player.presentation_copy(child))
	var result: SubViewport = player.transition_view(copies)
	result.size = source.size + pad * 2
	result.canvas_transform = Transform2D(0.0, Vector2(pad))
	return result

func hold(view: SubViewport, seconds: float) -> void:
	var material := ShaderMaterial.new()
	material.shader = preload("res://addons/rendot/presentation/transition.gdshader")
	material.set_shader_parameter("next_frame", view.get_texture())
	segments.append({"start": duration, "duration": seconds, "texture": view.get_texture(), "material": material})
	duration += seconds

func branch(spec, old: SubViewport, incoming: SubViewport, before: bool) -> SubViewport:
	if spec == null: return old if before else incoming
	var kind := Compound.kind(spec)
	if kind in Compound.MOTION or kind == "MoveTransition":
		return motion_branch(spec, old, incoming, before)
	var surface := TextureRect.new()
	surface.size = player.design_size
	surface.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var viewport: SubViewport = player.transition_view([surface])
	var track = get_script().new(player, surface)
	if not track.build(spec, old, incoming): return null
	branches.append({"track": track, "start": duration})
	return viewport

func seek(time: float) -> void:
	playhead = time
	for item in branches:
		if time >= item.start: item.track.seek(minf(time - item.start, item.track.duration))
	for motion in motions:
		if time < motion.start: continue
		var fraction := clampf((time - motion.start) / motion.duration, 0.0, 1.0) if motion.duration > 0 else 1.0
		fraction = ATL.warp(fraction, motion.curve)
		motion.node.position = motion.from.lerp(motion.to, fraction)
	var next := maxi(index, 0)
	while next + 1 < segments.size() and segments[next + 1].start <= time: next += 1
	var step: Dictionary = segments[next]
	if index != next:
		index = next
		picture.texture = step.texture
		picture.material = step.material
		if is_instance_valid(composite_picture):
			composite_picture.texture = step.texture
			composite_picture.material = step.material
	var elapsed := clampf(time - step.start, 0.0, step.duration)
	step.material.set_shader_parameter("progress", ATL.warp(elapsed / step.duration if step.duration > 0 else 1.0, step.get("curve")))
	if step.get("mask") != null: player.sample_transition_mask(step.mask, elapsed)

# Child indices survive duplication even when Godot renames anonymous nodes.
static func child_indices(root: Node, source: Node) -> PackedInt32Array:
	var path := PackedInt32Array()
	while source != root:
		path.append(source.get_index())
		source = source.get_parent()
	path.reverse()
	return path

# The incoming stage shares the layer shader. Sequences may swap shaders.
func bind_composite(root: Node, copy: Node) -> void:
	if not root.is_ancestor_of(picture): return
	for index in child_indices(root, picture): copy = copy.get_child(index)
	composite_picture = copy

static func needs_actors(spec: Dictionary) -> bool:
	return spec.constructor in Compound.PARAMETERS or spec.constructor == "MoveTransition" or Compound.kind(spec) in Compound.MOTION

static func capture_actors(host, root: Node, copy: Node) -> void:
	var actors := {}
	for tag in host.actors:
		var source: Node = host.actors[tag]
		if not root.is_ancestor_of(source): continue
		var path := child_indices(root, source)
		actors[tag] = {"path": path, "position": host.actors[tag].position, "layer": Stage.layer(host.rendered_stage, tag),
			"base": host.rendered_stage.get("live_properties", {}).get(tag, {}).duplicate(true)}
	copy.set_meta("rendot_transition_actors", actors)

func motion_branch(spec: Dictionary, old: SubViewport, incoming: SubViewport, before: bool) -> SubViewport:
	if old.get_child_count() != 1 or incoming.get_child_count() != 1 or not old.get_child(0).has_meta("rendot_transition_actors") or not incoming.get_child(0).has_meta("rendot_transition_actors"):
		player.vm.abort("Composed actor movement requires the old and new stages.")
		return null
	var kind := Compound.kind(spec)
	var custom := kind == "MoveTransition"
	var seconds := float(spec.args[0] if not spec.args.is_empty() else spec.kwargs.delay) if custom else 0.5
	var source := old.get_child(0) if before else incoming.get_child(0)
	var other := incoming.get_child(0) if before else old.get_child(0)
	var actors: Dictionary = source.get_meta("rendot_transition_actors")
	var peers: Dictionary = other.get_meta("rendot_transition_actors")
	var copy: Control = player.presentation_copy(source)
	var viewport: SubViewport = player.transition_view([copy])
	for tag in actors:
		var actor: Dictionary = actors[tag]
		if actor.layer not in spec.kwargs.get("layers", ["master"]): continue
		var descendant: Node = copy
		for child in actor.path: descendant = descendant.get_child(child)
		var node := descendant as Control
		var target: Vector2 = actor.position
		var persisted: bool = peers.has(tag) and peers[tag].layer == actor.layer
		if persisted: target = peers[tag].position
		elif custom:
			var endpoint = spec.kwargs.get("leave" if before else "enter")
			if endpoint == null: continue
			target = player.motion_endpoint(node, actor.base, endpoint)
		elif kind.contains("out" if before else "in"):
			if kind.ends_with("left"): target.x = -node.size.x
			elif kind.ends_with("right"): target.x = player.design_size.x
			elif kind.ends_with("top"): target.y = -node.size.y
			else: target.y = player.design_size.y
		else: continue
		var key := "time_warp" if persisted else ("leave_time_warp" if before else "enter_time_warp")
		motions.append({"node": node, "start": duration, "duration": seconds, "curve": spec.kwargs.get(key, "ease" if kind.begins_with("ease") else null),
			"from": actor.position if before else target, "to": target if before else actor.position})
	return viewport
