@tool
extends AnimationPlayer
## Native animation tracks drive resolved layout values; no ATL is evaluated here.
const Layout = preload("res://addons/rendot/presentation/native_ui/layout.gd")
@export var values: Dictionary = {}:
	set(value):
		values = value.duplicate(true)
		if Engine.is_editor_hint() and is_inside_tree(): apply_values()
@export var enabled: Dictionary = {}:
	set(value):
		enabled = value.duplicate(true)
		if Engine.is_editor_hint() and is_inside_tree(): apply_values()
@export var bias: Dictionary = {}:
	set(value):
		bias = value.duplicate(true)
		if Engine.is_editor_hint() and is_inside_tree(): apply_values()
var host
var selected := ""
var snapshot: Dictionary = {}
var configured := false
var applied := {}
var retiring := false
var exit_elapsed := 0.0
var branches: Array[String] = []
var initial_frame := -1

func _init() -> void:
	root_node = NodePath(".")
	callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL

func prepare_players(scene_owner: Node = null) -> void:
	var count := 0
	for name in get_animation_list(): count = maxi(count, get_animation(name).get_meta("rendot_parallel", []).size())
	for index in count:
		var child := get_node_or_null("Parallel" + str(index + 1)) as AnimationPlayer
		if child == null:
			child = AnimationPlayer.new(); child.name = "Parallel" + str(index + 1)
			child.root_node = NodePath("..")
			child.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
			add_child(child); child.owner = scene_owner if scene_owner else owner
		if child.has_animation_library(""): child.remove_animation_library("")
		child.add_animation_library("", get_animation_library(""))
	# Seed dictionary keys so ordinary editor timeline seeks work before binding.
	for name in get_animation_list(): seed_clip(get_animation(name))

func seed_clip(clip: Animation) -> void:
	for track in clip.get_track_count():
		var path := clip.track_get_path(track)
		if clip.track_get_type(track) != Animation.TYPE_VALUE or path.get_subname_count() not in [2, 3] or clip.track_get_key_count(track) == 0: continue
		var property := str(path.get_subname(0))
		if property not in ["values", "enabled", "bias"]: continue
		var name := str(path.get_subname(1))
		if path.get_subname_count() == 3:
			if not get(property).get(name) is Dictionary: get(property)[name] = {}
			get(property)[name][str(path.get_subname(2))] = clip.track_get_key_value(track, 0)
		else: get(property)[name] = clip.track_get_key_value(track, 0)

func configure(animation_name: String, owner_screen) -> void:
	host = owner_screen
	var clock: Dictionary = host.clock_state("native_animations", self, {})
	var first_configuration := not configured or not is_same(snapshot, clock)
	if not animation_name.is_empty() and has_animation(animation_name):
		var alternate := str(get_animation(animation_name).get_meta("rendot_replace", ""))
		if not alternate.is_empty() and (clock.get("name") == alternate or configured and first_configuration and clock.is_empty()):
			animation_name = alternate
	if first_configuration:
		configured = true
		snapshot = clock
	if snapshot.get("name") != animation_name: snapshot.name = animation_name; snapshot.elapsed = 0.0; snapshot.erase("first_frame"); snapshot.erase("position_origin")
	if not snapshot.has("position_origin"): snapshot["position_origin"] = Layout.placement_channels(Layout.base_values(get_parent()))
	# Fresh controls contain serialized editor timeline values even with no active clip.
	if first_configuration or selected != animation_name:
		selected = animation_name
		initial_frame = -1
		stop()
		for child in get_children():
			if child is AnimationPlayer: child.stop()
		values.clear(); enabled.clear(); bias.clear(); branches.clear()
		if not selected.is_empty():
			if not has_animation(selected): host.binding_failure("Missing native animation: " + selected); return
			var clip := get_animation(selected)
			prepare_players()
			values.clear(); enabled.clear(); bias.clear()
			seed_clip(clip); play(selected)
			if clip.has_meta("rendot_initial") and snapshot.get("first_frame", float(snapshot.get("elapsed", 0.0)) == 0.0):
				initial_frame = Engine.get_process_frames(); snapshot["first_frame"] = true
			branches.assign(clip.get_meta("rendot_parallel", []))
			for index in branches.size():
				if not has_animation(branches[index]): host.binding_failure("Missing parallel native animation: " + branches[index]); return
				seed_clip(get_animation(branches[index]))
				get_node("Parallel" + str(index + 1)).play(branches[index])
	sample(float(snapshot.get("elapsed", 0.0)))

static func sample_clip(animator: AnimationPlayer, name: String, elapsed: float) -> void:
	var clip := animator.get_animation(name)
	if animator.assigned_animation != name: animator.play(name)
	var loop_start := clip.get_marker_time("loop_start") if clip.has_marker("loop_start") else float(clip.get_meta("rendot_loop_start", -1.0))
	var clock := maxf(0.0, elapsed)
	if loop_start >= 0 and loop_start < clip.length and clock >= clip.length: clock = loop_start + fposmod(clock - loop_start, clip.length - loop_start)
	# Reset the seek cursor without applying frame zero or invoking callbacks.
	animator.seek(0.0, false, true)
	animator.seek(minf(clock, clip.length), true, true)

func sample(elapsed: float) -> void:
	if not selected.is_empty():
		if initial_frame < 0 and snapshot.get("first_frame", false) and get_animation(selected).has_meta("rendot_initial"): initial_frame = Engine.get_process_frames()
		if initial_frame >= 0 and Engine.get_process_frames() <= initial_frame:
			for name in enabled: enabled[name] = false
			bias.clear()
			var initial := str(get_animation(selected).get_meta("rendot_initial"))
			seed_clip(get_animation(initial)); sample_clip(self, initial, 0.0)
		else:
			if initial_frame >= 0: snapshot["first_frame"] = false; initial_frame = -1
			sample_clip(self, selected, elapsed)
			for index in branches.size(): sample_clip(get_node("Parallel" + str(index + 1)), branches[index], elapsed)
	apply_values()

func pose() -> Dictionary:
	var result := {}
	var presence: bool = not selected.is_empty() and has_animation(selected) and get_animation(selected).get_meta("rendot_presence", false)
	# Unbound editor timelines use the exported presence keys; legacy clips have none.
	presence = presence or Engine.is_editor_hint() and not enabled.is_empty()
	for name in values:
		if str(name).begins_with("_inherit_") or presence and not enabled.get(name, false): continue
		if values[name] is Dictionary:
			var coordinate: Dictionary = values[name].duplicate()
			for field in ["absolute", "relative"]: coordinate[field] = float(coordinate.get(field, 0.0)) + float(bias.get(name, {}).get(field, 0.0))
			var weight_name := "_inherit_" + str(name)
			var weight: float = float(values.get(weight_name, 0.0)) + float(bias.get(weight_name, 0.0))
			var origins: Dictionary = Layout.placement_channels(Layout.base_values(get_parent())) if Engine.is_editor_hint() else snapshot.get("position_origin", {})
			var origin = origins.get(name, 0)
			var split := Vector2(float(origin.get("absolute", 0.0)), float(origin.get("relative", 0.0))) if origin is Dictionary else Vector2(0.0, origin) if origin is float else Vector2(origin, 0.0)
			coordinate.absolute += split.x * weight; coordinate.relative += split.y * weight
			result[name] = coordinate
		elif values[name] is bool: result[name] = values[name]
		else: result[name] = values[name] + bias.get(name, 0.0)
	if result.has("rotate") and not result.has("rotate_pad") and has_animation(assigned_animation) and get_animation(assigned_animation).get_meta("rendot_rotation_bounds", false):
		result["rotate_pad"] = true
	return result

func apply_values() -> void:
	var result := pose()
	var layout := get_parent().get_node_or_null("Layout") if get_parent() else null
	if layout != null and applied != result:
		applied = result.duplicate(); layout.motion = applied
		layout.invalidate()

func _process(delta: float) -> void:
	if not configured or Engine.is_editor_hint() or not is_instance_valid(host) or host.player == null or host.preview: return
	if retiring:
		exit_elapsed += delta
		sample(exit_elapsed)
		return
	if not get_parent().is_visible_in_tree():
		snapshot.elapsed = 0.0; initial_frame = -1
		if not selected.is_empty() and get_animation(selected).has_meta("rendot_initial"): snapshot["first_frame"] = true
		return
	if not host.player.vm.error.is_empty(): return
	snapshot.elapsed = float(snapshot.get("elapsed", 0.0)) + delta
	sample(snapshot.elapsed)

func set_exit_origin(clip: Animation, track: int, start: float) -> void:
	var count := clip.track_get_key_count(track)
	if count < 2: return # An instant change already has its target at time zero.
	var remaining: Curve = clip.get_meta("rendot_exit_origin") if clip.has_meta("rendot_exit_origin") else null
	if remaining != null:
		var delta := start - float(clip.track_get_key_value(track, 0))
		for index in range(1, count - 1):
			var time := clip.track_get_key_time(track, index) / clip.length
			var value := float(clip.track_get_key_value(track, index))
			clip.track_set_key_value(track, index, value + delta * remaining.sample(time))
	clip.track_set_key_value(track, 0, start)

func begin_hide() -> float:
	if selected.is_empty() or not has_animation(selected) or not get_parent().is_visible_in_tree(): return 0.0
	var target := str(get_animation(selected).get_meta("rendot_hide", ""))
	if target.is_empty() or not has_animation(target): return 0.0
	var clip: Animation = get_animation(target).duplicate(true)
	var frozen := applied.duplicate(true)
	var placement := Layout.placement_channels(Layout.values(get_parent()))
	for track in clip.get_track_count():
		var path := clip.track_get_path(track)
		if clip.track_get_type(track) != Animation.TYPE_VALUE or path.get_subname_count() not in [2, 3] or clip.track_get_key_count(track) == 0: continue
		if str(path.get_subname(0)) == "values":
			var property := str(path.get_subname(1))
			if clip.track_get_key_value(track, 0) is bool:
				if clip.track_get_key_count(track) > 1: clip.track_set_key_value(track, 0, applied.get(property, clip.track_get_key_value(track, 0)))
			elif property.begins_with("_inherit_"): set_exit_origin(clip, track, 0.0)
			elif path.get_subname_count() == 3:
				var current = placement.get(property, 0)
				var split := Vector2(float(current.get("absolute", 0.0)), float(current.get("relative", 0.0))) if current is Dictionary else Vector2(0.0, current) if current is float else Vector2(current, 0.0)
				frozen[property] = {"absolute": split.x, "relative": split.y}
				set_exit_origin(clip, track, split.x if str(path.get_subname(2)) == "absolute" else split.y)
			else: set_exit_origin(clip, track, applied.get(property, clip.track_get_key_value(track, 0)))
		elif str(path.get_subname(0)) == "enabled" and clip.track_get_key_count(track) > 1 and frozen.has(str(path.get_subname(1))):
			clip.track_set_key_value(track, 0, true)
	for child in get_children():
		if child is AnimationPlayer: child.stop()
	branches.clear(); initial_frame = -1; snapshot.erase("first_frame")
	values = frozen; enabled.clear(); bias.clear()
	for property in values: enabled[property] = true
	var exit_library := AnimationLibrary.new(); exit_library.add_animation("hide", clip)
	add_animation_library("exit", exit_library)
	selected = "exit/hide"; retiring = true
	seed_clip(clip); play(selected); sample(0)
	return clip.length
