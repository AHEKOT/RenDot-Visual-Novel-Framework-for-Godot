@tool
extends AnimationPlayer
## Native texture tracks with a serialized displayable/tag timebase.
@export var animation_timebase := true
@export var clip := "frames"
@export var loop_marker := ""
var clock: Dictionary = {}
var player
var tag_clocks: Dictionary = {}
var tag := ""
var preview := false
var bound := false

func _init() -> void:
	callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL

func bind_clock(state: Dictionary, owner_player, scope: Dictionary = {}, identity := "", restore := false) -> void:
	var asset := str(get_meta("rendot_frame_id", clip))
	var fresh: bool = state.get("asset") != asset or not bound and not restore and not animation_timebase
	if fresh:
		state.clear(); state.merge({"asset": asset, "position": float(scope.get(identity, 0.0)) if animation_timebase and not identity.is_empty() else 0.0, "completed": false})
	clock = state; player = owner_player; tag_clocks = scope; tag = identity
	if not bound or restore:
		play(clip)
		sample(float(clock.position))
	bound = true

func sample(elapsed: float) -> void:
	if not has_animation(clip): return
	var animation := get_animation(clip)
	var time := fposmod(elapsed, animation.length) if animation.loop_mode != Animation.LOOP_NONE else minf(elapsed, animation.length)
	if not loop_marker.is_empty() and animation.has_marker(loop_marker):
		var start := animation.get_marker_time(loop_marker)
		if elapsed >= animation.length and start < animation.length: time = start + fposmod(elapsed - start, animation.length - start)
	if assigned_animation != clip: play(clip)
	# A backwards discrete seek selects the following key in Godot. Start a
	# forward sample without applying frame zero or replaying callbacks.
	seek(0.0, false, true)
	seek(time, true, true)
	var visual := get_parent()
	if visual is TextureRect:
		if is_instance_valid(player) and player.has_method("localize_animated_texture"): player.localize_animated_texture(visual)
		if visual.texture: visual.set_meta("source_texture", visual.texture)
		else: visual.remove_meta("source_texture")
		if visual.has_method("apply_frame_blend"): visual.apply_frame_blend(player)
	if visual.has_method("apply_animation_pose"): visual.apply_animation_pose()
	if visual.has_meta("stage_transform") and is_instance_valid(player) and player.has_method("sync_stage_blur"):
		player.sync_stage_blur(visual)
	if visual.has_method("native_image_properties") and visual.has_meta("origin_properties") and is_instance_valid(player) and not tag.is_empty():
		player.vm.stage.get_or_add("live_properties", {})[tag] = visual.get("resolved_properties").duplicate(true)

func make_preview(elapsed: float) -> void:
	preview = true; player = null; clock = {}; tag_clocks = {}; tag = ""
	sample(elapsed)

func _process(delta: float) -> void:
	if Engine.is_editor_hint() or preview or not bound or not is_instance_valid(player): return
	if not tag.is_empty() and player.stage_animation_paused(): return
	if tag.is_empty() and not get_parent().is_visible_in_tree(): return
	if animation_timebase and not tag.is_empty(): clock.position = float(tag_clocks.get(tag, clock.position))
	else: clock.position = float(clock.position) + delta
	sample(clock.position)
