@tool
extends "res://addons/rendot/editor/native_atl_frame_import.gd"
## Bake sequential pure source motion once into editable native value tracks.
const ATL = preload("res://addons/rendot/presentation/atl.gd")
const Named = preload("res://addons/rendot/editor/native_atl_transform_import.gd")
const PROPERTIES := ["zpos", "zzoom", "alpha", "blur", "zoom", "xzoom", "yzoom", "rotate", "rotate_pad", "nearest", "xpos", "ypos", "xanchor", "yanchor", "xoffset", "yoffset", "pos", "anchor", "align", "offset", "xalign", "yalign", "xcenter", "ycenter", "xycenter"]
const POSITIONS := ["xpos", "ypos", "xanchor", "yanchor"]
const POSITION_ALIASES := ["pos", "anchor", "align", "xalign", "yalign", "xcenter", "ycenter", "xycenter"]
const WARPERS := ATL.CURVES
const CURVE_SAMPLES := 256
var timeline: Dictionary
var approximated := false
var inherit_positions := false
var inherited_channels: Array[String] = []

static func motion_candidate(block: Dictionary, depth := 0) -> bool:
	if depth > 32: return true
	for item in block.fields.statements:
		if item.type == "RawBlock":
			if not motion_candidate(item, depth + 1): return false
		elif item.type == "RawParallel":
			if item.fields.blocks.any(func(branch): return not motion_candidate(branch, depth + 1)): return false
		elif item.type == "RawMultipurpose":
			if item.fields.get("revolution") != null or item.fields.properties.any(func(pair): return pair[0] not in PROPERTIES): return false
		elif item.type != "RawRepeat": return false
	return true

func read(block: Dictionary, compiled: Dictionary, context) -> Dictionary:
	program = compiled; values = context
	var named := Named.new(); named.program = program; named.values = context
	var expanded := named.expand(block, context.context)
	if not named.error.is_empty(): fail(named.error)
	timeline = sequence(expanded)
	if context.context.get("config", {}).get("mixed_position", true) != true: fail("ATL motion requires mixed_position=True; legacy mixed-coordinate interpolation needs native adaptation.")
	var result := motion_descriptor(timeline, block.fields.get("animation", false))
	result["named_transforms"] = named.included
	result["parallel_clips"] = []
	for lane in timeline.lanes:
		var clip := motion_descriptor(lane, result.animation_timebase)
		clip["named_transforms"] = named.included
		result.parallel_clips.append(clip)
	var frame_count := 0; var has_frame := false
	for clip in [result] + result.parallel_clips:
		if clip.frame_tracks:
			frame_count += clip.frames.size()
			has_frame = has_frame or clip.frames.any(func(image): return image is String)
	if frame_count > 1024: fail("ATL frame expansion exceeds 1024 keys across parallel clips.")
	if not has_frame: fail("ATL image requires at least one constant texture frame.")
	if not values.error.is_empty(): fail(values.error)
	return result

func motion_descriptor(source: Dictionary, animation_timebase: bool) -> Dictionary:
	var has_frames: bool = not source.events.is_empty()
	var result := descriptor(source, animation_timebase, false)
	result["frame_tracks"] = has_frames
	result["pose_tracks"] = source.tracks
	result["pose_enabled"] = source.enabled
	for keys in source.tracks.values() + source.enabled.values() + [source.events]:
		var probe := Animation.new(); var track := probe.add_track(Animation.TYPE_VALUE)
		var distinct := 0
		for i in keys.size():
			if i and keys[i].has("blend") and keys[i].time == keys[i-1].time: continue
			distinct += 1
			probe.track_insert_key(track, keys[i].time, 0.0)
		if probe.track_get_key_count(track) != distinct: fail("ATL motion key times overlap at native clip precision; use separate native animation segments.")
	return result

func sequence(block: Dictionary, depth := 0) -> Dictionary:
	timeline = motion_sequence(block, {}, depth)
	return timeline

func default_pose(key: String):
	if key in ["alpha", "zoom", "xzoom", "yzoom"]: return 1.0
	if key == "rotate_pad": return true
	if key in ["nearest", "zzoom"]: return false
	if key in ["rotate", "xpos", "ypos", "xanchor", "yanchor"]: return null
	return 0.0

func mix(before, after, weight: float):
	if before is Dictionary: return {"absolute": lerpf(before.absolute, after.absolute, weight), "relative": lerpf(before.relative, after.relative, weight)}
	return lerpf(float(before), float(after), weight)

func point(keys: Array, time: float, value, mode := 0) -> void:
	var next := {"time": time, "value": value, "mode": mode}
	if not keys.is_empty() and keys[-1].time == time:
		var previous = keys.pop_back()
		if previous.has("incoming_value"): next["incoming_value"] = previous.incoming_value
		elif previous.get("incoming", false) and previous.value != value: next["incoming_value"] = previous.value
		if previous.get("incoming", false): next["incoming"] = true
	keys.append(next)

func ensure(result: Dictionary, key: String, initial: Dictionary, value) -> void:
	if result.tracks.has(key): return
	var before = initial.get(key, default_pose(key))
	if before == null: before = {"absolute": 0.0, "relative": 0.0} if value is Dictionary else 0.0
	result.tracks[key] = [{"time": 0.0, "value": before, "mode": 0}]
	result.enabled[key] = [{"time": 0.0, "value": initial.has(key), "mode": 0}]

func property_step(result: Dictionary, name: String, initial: Dictionary, before, value, seconds: float, warper, present := true) -> void:
	ensure(result, name, initial, value)
	if before == null: before = {"absolute": 0.0, "relative": 0.0} if value is Dictionary else 0.0
	if warper == "instant":
		point(result.enabled[name], result.duration, present)
		point(result.tracks[name], result.duration, value)
	elif seconds > 0 and warper != "pause" and not value is bool:
		point(result.enabled[name], result.duration, true)
		point(result.tracks[name], result.duration, before, 1)
		var samples := 1 if warper == "linear" else CURVE_SAMPLES
		if samples > 1: approximated = true
		for step in range(1, samples + 1):
			point(result.tracks[name], result.duration + seconds * step / samples, mix(before, value, ATL.warp(float(step) / samples, warper)) if step < samples else value, 1 if step < samples else 0)
			result.tracks[name][-1]["incoming"] = true
	else:
		point(result.enabled[name], result.duration + seconds, present)
		point(result.tracks[name], result.duration + seconds, value)
	result.pose[name] = value

func append_timeline(result: Dictionary, child: Dictionary) -> void:
	var offset: float = result.duration
	for lane in child.lanes:
		var shifted: Dictionary = lane.duplicate(true)
		for name in lane.tracks:
			shifted.tracks[name] = result.tracks.get(name, []).duplicate(true)
			for key in lane.tracks[name]:
				point(shifted.tracks[name], offset + key.time, key.value, key.mode)
				copy_boundary(shifted.tracks[name][-1], key)
			shifted.enabled[name] = result.enabled.get(name, []).duplicate(true)
			for key in lane.enabled[name]: point(shifted.enabled[name], offset + key.time, key.value)
			result.tracks.erase(name); result.enabled.erase(name)
		if not lane.events.is_empty():
			shifted.events = result.events.duplicate(true)
			for key in lane.events: event(shifted.events, offset + key.time, key.image, key.get("blend", {}))
			result.events = []
		shifted.duration += offset
		if shifted.loop_start >= 0: shifted.loop_start += offset
		result.lanes.append(shifted)
	for key in child.events: event(result.events, offset + key.time, key.image, key.get("blend", {}))
	for name in child.tracks:
		ensure(result, name, result.pose, child.tracks[name][0].value)
		for key in child.tracks[name]:
			point(result.tracks[name], offset + key.time, key.value, key.mode)
			copy_boundary(result.tracks[name][-1], key)
		for key in child.enabled[name]: point(result.enabled[name], offset + key.time, key.value)
	if child.loop_start >= 0: result.loop_start = offset + child.loop_start
	result.duration += child.duration
	result.pose = child.pose

func copy_boundary(target: Dictionary, source: Dictionary) -> void:
	if source.get("incoming", false): target["incoming"] = true
	if source.has("incoming_value"): target["incoming_value"] = source.incoming_value

func infinite(result: Dictionary) -> bool:
	return result.loop_start >= 0 or result.lanes.any(func(lane): return lane.loop_start >= 0)

func channels(result: Dictionary) -> Array:
	var names: Array = result.tracks.keys()
	if not result.events.is_empty(): names.append("texture")
	for lane in result.lanes:
		names.append_array(lane.tracks.keys())
		if not lane.events.is_empty(): names.append("texture")
	return names

func parallel(blocks: Array, initial: Dictionary, depth: int) -> Dictionary:
	var result := {"events": [], "duration": 0.0, "loop_start": -1.0, "tracks": {}, "enabled": {}, "pose": initial.duplicate(true), "lanes": []}
	var occupied := []
	for block in blocks:
		var branch := motion_sequence(block, initial, depth + 1)
		for name in channels(branch):
			if name in occupied: fail("Parallel ATL branches must own independent properties; conflicting channel: " + str(name)); return result
			occupied.append(name)
		result.duration = maxf(result.duration, branch.duration)
		for name in channels(branch):
			if name != "texture": result.pose[name] = branch.pose[name]
		if branch.loop_start >= 0:
			result.lanes.append(branch)
		else:
			result.tracks.merge(branch.tracks); result.enabled.merge(branch.enabled)
			for key in branch.events: event(result.events, key.time, key.image, key.get("blend", {}))
			result.lanes.append_array(branch.lanes)
		if not limits(result): return result
	return result

func motion_sequence(block: Dictionary, initial: Dictionary, depth := 0) -> Dictionary:
	var result := {"events": [], "duration": 0.0, "loop_start": -1.0, "tracks": {}, "enabled": {}, "pose": initial.duplicate(true), "lanes": []}
	if depth > 32: fail("ATL motion block nesting exceeds 32 levels."); return result
	var statements: Array = block.fields.statements
	for index in statements.size():
		if not error.is_empty(): return result
		if infinite(result): fail("Statements after an infinite ATL motion block require native control-flow adaptation."); return result
		var item: Dictionary = statements[index]
		match item.type:
			"RawBlock": append_timeline(result, motion_sequence(item, result.pose, depth + 1))
			"RawParallel": append_timeline(result, parallel(item.fields.blocks, result.pose, depth))
			"RawRepeat":
				if index != statements.size() - 1 or result.duration < 0.001: fail("ATL motion repeat must end a positive block of at least 0.001 seconds."); return result
				var count = pure(item.fields.repeats) if item.fields.repeats != null else 2
				if not count is int or count < 1 or count > 1024: fail("ATL motion repeat count requires an integer from 1 to 1024."); return result
				var prefix := {"fields": {"statements": statements.slice(0, index)}}
				if item.fields.repeats == null: result.loop_start = result.duration
				for _iteration in range(1, count):
					append_timeline(result, motion_sequence(prefix, result.pose, depth + 1))
					if not limits(result): return result
			"RawMultipurpose":
				var fields: Dictionary = item.fields
				if fields.get("revolution") != null or fields.properties.any(func(pair): return pair[0] not in PROPERTIES): fail("ATL motion properties/revolution require native scene adaptation."); return result
				if fields.properties.is_empty() and fields.warper == null:
					if fields.expressions.size() != 1: fail("ATL motion transform calls require native scene adaptation."); return result
					child_frame(result, fields.expressions[0])
				else:
					if not fields.expressions.is_empty() or fields.warper != null and fields.warper not in WARPERS: fail("ATL motion warper/transform call requires native scene adaptation."); return result
					var seconds := duration(fields.duration, fields.warper == "pause") if fields.warper != null else 0.0
					var target := {}
					for pair in fields.properties:
						var value = pure(pair[1])
						if pair[0] == "blur" and value == null:
							target.blur = null
							continue
						elif pair[0] in ["rotate_pad", "nearest", "zzoom"]:
							if not value is bool: fail("ATL motion " + str(pair[0]) + " requires a boolean.")
						elif pair[0] in ["pos", "anchor", "align", "offset", "xycenter"]:
							if inherit_positions and value == null and pair[0] == "xycenter": value = [null, null]
							if not value is Array or value.size() != 2 or not value.all(func(v): return v is int or v is float and is_finite(v) or inherit_positions and v == null and pair[0] != "offset"): fail("ATL motion coordinate pairs require two finite numbers or supported inherited positions.")
						elif not (value is int or value is float and is_finite(value) or inherit_positions and value == null and (pair[0] in POSITIONS or pair[0] in POSITION_ALIASES)): fail("ATL motion properties require finite numeric values.")
						if not error.is_empty(): return result
						target.merge(ATL.new().normalize({pair[0]: value}), true)
					target.erase("polar_active")
					for name in target:
						var value = target[name]
						var before = result.pose.get(name, default_pose(name))
						var inherited: bool = value == null
						if name == "blur" and value == null:
							# A target of None turns off the filter at the end of the interval.
							property_step(result, name, initial, before, 0.0, seconds, "instant" if fields.warper == "instant" else "pause")
							continue
						if name in POSITIONS:
							var split := Vector2.ZERO if inherited else ATL.new().parts(value); value = {"absolute": split.x, "relative": split.y}
							if inherit_positions:
								var weight_name := "_inherit_" + str(name)
								var weights := initial.duplicate(true)
								weights[weight_name] = 1.0 if initial.get(name) == null else 0.0
								property_step(result, weight_name, weights, result.pose.get(weight_name, 1.0 if before == null else 0.0), 1.0 if inherited else 0.0, seconds, fields.warper)
								if seconds > 0 and fields.warper not in ["instant", "pause"] and (before == null or inherited) and name not in inherited_channels: inherited_channels.append(name)
						elif value is int: value = float(value)
						property_step(result, name, initial, before, value, seconds, fields.warper, not inherited)
						if inherited: result.pose[name] = null
					result.duration += seconds
			_:
				fail("ATL motion control flow requires native scene adaptation: " + str(item.type))
		if not limits(result): return result
	return result

func limits(result: Dictionary) -> bool:
	var count := 0
	for lane in [result] + result.lanes:
		for name in lane.tracks:
			var keys: Array = lane.tracks[name]
			var fields := 2 if keys[0].value is Dictionary else 1
			count += keys.size() * fields + lane.enabled[name].size()
			var jumps := keys.filter(func(key): return key.has("incoming_value")).size()
			if jumps > 0: count += (jumps + 1) * fields
	if count > 8192: fail("ATL motion expansion exceeds 8192 property/presence keys.")
	if not is_finite(result.duration): fail("ATL motion requires a finite timeline.")
	return error.is_empty()
