@tool
extends RefCounted
const Frames = preload("res://addons/rendot/presentation/frame_animation.gd")
const Placement = preload("res://addons/rendot/presentation/stage_placement.gd")

static func visual(descriptor: Dictionary, textures: Array[Texture2D], parallel_textures: Array = []) -> TextureRect:
	if textures.is_empty() or textures.size() != descriptor.frames.size(): return null
	if parallel_textures.size() != descriptor.get("parallel_clips", []).size(): return null
	for index in parallel_textures.size():
		if parallel_textures[index].is_empty() or parallel_textures[index].size() != descriptor.parallel_clips[index].frames.size(): return null
	var image := TextureRect.new(); image.name = "Visual"
	if descriptor.has("pose_tracks") or descriptor.has("blends"):
		image.set_script(preload("res://addons/rendot/presentation/animated_image.gd"))
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE; image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	image.set_meta("rendot_source_visual", true)
	add_clip(image, descriptor, textures, "Frames")
	for index in descriptor.get("parallel_clips", []).size():
		add_clip(image, descriptor.parallel_clips[index], parallel_textures[index], "Parallel" + str(index + 1))
	return image

static func add_clip(image: TextureRect, descriptor: Dictionary, textures: Array[Texture2D], player_name: String) -> void:
	var frame_tracks: bool = descriptor.get("frame_tracks", true)
	if not frame_tracks and descriptor.get("pose_tracks", {}).is_empty(): return
	var first := 0
	while first < descriptor.delays.size() - 1 and descriptor.delays[first] == 0: first += 1
	if frame_tracks:
		image.texture = textures[first]; image.size = Placement.texture_size(textures[first])
		image.texture_filter = Placement.texture_filter(textures[first])
	var animator := Frames.new(); animator.name = player_name; animator.animation_timebase = descriptor.animation_timebase
	animator.set_meta("rendot_frame_id", JSON.stringify(descriptor).sha256_text())
	image.add_child(animator)
	var animation := Animation.new(); animation.loop_mode = Animation.LOOP_NONE if descriptor.has("frame_times") else Animation.LOOP_LINEAR
	if not descriptor.get("named_transforms", []).is_empty(): animation.set_meta("rendot_included_transforms", descriptor.named_transforms)
	if descriptor.get("loop_start", -1.0) >= 0:
		animation.add_marker("loop_start", float(descriptor.loop_start)); animator.loop_marker = "loop_start"
	var mipmap_track: bool = frame_tracks and textures.any(func(texture): return texture != null and texture.has_meta("rendot_mipmap"))
	for path in ([".:texture", ".:size", ".:texture_filter"] if mipmap_track else [".:texture", ".:size"]) if frame_tracks else []:
		var track := animation.add_track(Animation.TYPE_VALUE)
		animation.track_set_path(track, NodePath(path))
		animation.value_track_set_update_mode(track, Animation.UPDATE_DISCRETE)
	var blend_track := -1
	if frame_tracks and descriptor.has("blends"):
		blend_track = animation.add_track(Animation.TYPE_VALUE)
		animation.track_set_path(blend_track, ^".:frame_blend")
		animation.value_track_set_update_mode(blend_track, Animation.UPDATE_DISCRETE)
	var time := 0.0
	for index in textures.size() if frame_tracks else 0:
		if descriptor.has("frame_times") or descriptor.delays[index] > 0:
			if descriptor.has("frame_times"): time = float(descriptor.frame_times[index])
			if blend_track >= 0:
				# At coincident keys only the final child is visible. Keep its predecessor as a resource.
				if index + 1 < textures.size() and descriptor.frame_times[index + 1] == time: continue
				var blend: Dictionary = descriptor.blends[index].duplicate()
				if not blend.is_empty():
					blend.previous = textures[index - 1]
					blend.start = time
				animation.track_insert_key(blend_track, time, blend)
			animation.track_insert_key(0, time, textures[index]); animation.track_insert_key(1, time, Placement.texture_size(textures[index]))
			if mipmap_track: animation.track_insert_key(2, time, Placement.texture_filter(textures[index]))
			time += float(descriptor.delays[index])
	animation.length = float(descriptor.get("duration", time))
	if blend_track >= 0:
		var clock := animation.add_track(Animation.TYPE_VALUE)
		animation.track_set_path(clock, ^".:frame_time")
		animation.track_set_interpolation_loop_wrap(clock, false)
		animation.track_insert_key(clock, 0.0, 0.0)
		animation.track_insert_key(clock, animation.length, animation.length)
	add_pose_tracks(animation, image, descriptor)
	var library := AnimationLibrary.new(); library.add_animation("frames", animation); animator.add_animation_library("", library)

static func add_pose_tracks(animation: Animation, target: Node, descriptor: Dictionary, value_property := "pose", presence_property := "pose_enabled", bias_property := "pose_bias") -> void:
	for name in descriptor.get("pose_tracks", {}):
		var keys: Array = descriptor.pose_tracks[name]
		target.get(value_property)[name] = keys[0].value.duplicate(true) if keys[0].value is Dictionary else keys[0].value
		target.get(presence_property)[name] = descriptor.pose_enabled[name][0].value
		var fields: Array = ["absolute", "relative"] if keys[0].value is Dictionary else [""]
		var jumps: bool = keys.any(func(key): return key.has("incoming_value"))
		if jumps: target.get(bias_property)[name] = {"absolute": 0.0, "relative": 0.0} if keys[0].value is Dictionary else 0.0
		for field in fields:
			var track := animation.add_track(Animation.TYPE_VALUE)
			animation.track_set_path(track, NodePath(".:" + value_property + ":" + str(name) + (":" + field if not field.is_empty() else "")))
			animation.value_track_set_update_mode(track, Animation.UPDATE_DISCRETE if keys[0].value is bool else Animation.UPDATE_CONTINUOUS)
			animation.track_set_interpolation_loop_wrap(track, false)
			var bias_track := -1
			if jumps:
				bias_track = animation.add_track(Animation.TYPE_VALUE)
				animation.track_set_path(bias_track, NodePath(".:" + bias_property + ":" + str(name) + (":" + field if not field.is_empty() else "")))
				animation.value_track_set_update_mode(bias_track, Animation.UPDATE_DISCRETE)
				animation.track_insert_key(bias_track, 0, 0.0)
			var bias := 0.0
			for key in keys:
				var value = key.value[field] if not field.is_empty() else key.value
				if key.has("incoming_value"):
					var incoming = key.incoming_value[field] if not field.is_empty() else key.incoming_value
					animation.track_insert_key(track, key.time, incoming - bias, float(key.mode))
					bias += float(value) - float(incoming)
					animation.track_insert_key(bias_track, key.time, bias)
				else: animation.track_insert_key(track, key.time, value - bias if jumps else value, float(key.mode))
		var present := animation.add_track(Animation.TYPE_VALUE)
		animation.track_set_path(present, NodePath(".:" + presence_property + ":" + str(name)))
		animation.value_track_set_update_mode(present, Animation.UPDATE_DISCRETE)
		for key in descriptor.pose_enabled[name]: animation.track_insert_key(present, key.time, key.value)
