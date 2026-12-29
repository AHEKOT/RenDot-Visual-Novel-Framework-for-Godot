@tool
extends RefCounted
## Import sequential ATL frame blocks into native keys, never runtime AST.
const Parser = preload("res://addons/rendot/language/expression_parser.gd")
var error := ""
var program: Dictionary
var values

static func candidate(block: Dictionary, depth := 0) -> bool:
	if depth > 32: return true # The reader reports the explicit nesting limit.
	for item in block.fields.statements:
		if item.type == "RawBlock":
			if not candidate(item, depth + 1): return false
		elif item.type == "RawMultipurpose":
			if not item.fields.properties.is_empty() or item.fields.get("revolution") != null: return false
		elif item.type != "RawRepeat": return false
	return true

func read(block: Dictionary, compiled: Dictionary, context) -> Dictionary:
	program = compiled; values = context
	var timeline := sequence(block)
	return descriptor(timeline, block.fields.get("animation", false))

func descriptor(timeline: Dictionary, animation_timebase: bool, require_frame := true) -> Dictionary:
	var events: Array = timeline.events
	if events.is_empty() or events[0].time > 0: events.push_front({"time": 0.0, "image": null})
	if events.size() > 1024: fail("ATL frame expansion exceeds 1024 keys, including the initial empty child.")
	var result := {"frames": [], "delays": [], "frame_times": [], "duration": maxf(timeline.duration, 0.001), "animation_timebase": animation_timebase, "loop_start": timeline.loop_start}
	# A child transition runs concurrently with the following pause or motion.
	# A terminal transition can continue after the final ATL statement.
	if events.any(func(key): return key.has("blend")):
		var blends := []
		for index in events.size():
			var blend: Dictionary = events[index].get("blend", {}) if index and events[index - 1].image != null else {}
			blends.append(blend)
			if index == events.size() - 1 and result.loop_start < 0 and not blend.is_empty():
				result.duration = maxf(result.duration, events[index].time + blend.duration)
		result.blends = blends
	for index in events.size():
		result.frames.append(events[index].image)
		result.frame_times.append(events[index].time)
		result.delays.append(events[index + 1].time - events[index].time if index + 1 < events.size() else maxf(timeline.duration - events[index].time, 0))
	if require_frame and not events.any(func(key): return key.image is String): fail("ATL image requires at least one constant texture frame.")
	if not values.error.is_empty(): fail(values.error)
	return result

func fail(message: String) -> void:
	if error.is_empty(): error = message

func pure(source):
	if source == null: return null
	var node: Dictionary = source if source is Dictionary else program.expressions.get(str(source), {})
	if node.is_empty():
		var parser := Parser.new(); node = parser.parse(str(source))
		if not parser.error.is_empty(): fail(parser.error); return null
	return values.pure(node)

func duration(source, frame_pause := false) -> float:
	var value = pure(source)
	if not (value is int or value is float) or not is_finite(float(value)) or value < 0:
		fail("ATL pauses require finite non-negative seconds."); return 0.0
	if frame_pause and value == 0 and values.context.get("config", {}).get("atl_one_frame", true):
		fail("Zero-length ATL pauses require frame-boundary scheduling; use a native controller or a positive duration.")
	return float(value)

func event(events: Array, time: float, image, blend := {}) -> void:
	# Keep a zero-time predecessor for a transition, including across a block boundary.
	if blend.is_empty():
		while not events.is_empty() and events[-1].time == time: events.pop_back()
	if events.size() >= 1024: fail("ATL frame expansion exceeds 1024 keys."); return
	var key := {"time": time, "image": image}
	if not blend.is_empty(): key.blend = blend
	events.append(key)

func frame_blend(source) -> Dictionary:
	if source == null: return {}
	var value = pure(source)
	if value == null: return {}
	var kind: String = value.get("constructor", "") if value is Dictionary else ""
	const Geometry = preload("res://addons/rendot/runtime/transition_geometry.gd")
	const Contracts = preload("res://addons/rendot/language/call_contracts.gd")
	if kind not in ["Dissolve", "Pixellate", "BuiltinTransition"] and kind not in Geometry.FIELDS:
		fail("ATL child transitions require a static Dissolve, Pixellate, CropMove or PushMove.")
		return {}
	var args: Array = value.get("args", [])
	var options: Dictionary = value.get("kwargs", {})
	if kind == "BuiltinTransition":
		if args.size() != 1 or args[0] not in Geometry.PUSH + Geometry.CROP:
			fail("Unsupported built-in ATL frame transition.")
			return {}
		return {"duration": 1.0, "geometry": value}
	var problem := Contracts.count_error(kind, args.size(), options.keys())
	if problem.is_empty(): problem = Contracts.value_error(kind, args, options)
	if not problem.is_empty(): fail(problem); return {}
	var seconds := float(args[0] if args.size() else options.time)
	if seconds == 0: return {}
	if kind in Geometry.FIELDS: return {"duration": seconds, "geometry": value}
	if kind == "Pixellate": return {"duration": seconds, "steps": args[1] if args.size() > 1 else options.steps}
	return {"duration": seconds, "curve": options.get("time_warp")}

func child_frame(result: Dictionary, pair: Array) -> void:
	var value = pure(pair[0])
	if value is int or value is float: result.duration += duration(pair[0], true)
	elif value is String and not value.is_empty() and "[" not in value:
		event(result.events, result.duration, value, frame_blend(pair[1]))
	else: fail("ATL child expressions require constant texture names or numeric pauses.")

func sequence(block: Dictionary, depth := 0) -> Dictionary:
	var result := {"events": [], "duration": 0.0, "loop_start": -1.0}
	if depth > 32: fail("ATL frame block nesting exceeds 32 levels."); return result
	var statements: Array = block.fields.statements
	for index in statements.size():
		if not error.is_empty(): return result
		if result.loop_start >= 0: fail("Statements after an infinite ATL block require native control-flow adaptation."); return result
		var item: Dictionary = statements[index]
		match item.type:
			"RawBlock":
				var child := sequence(item, depth + 1)
				for key in child.events: event(result.events, result.duration + key.time, key.image, key.get("blend", {}))
				if child.loop_start >= 0: result.loop_start = result.duration + child.loop_start
				result.duration += child.duration
			"RawRepeat":
				if index != statements.size() - 1: fail("ATL repeat must end its block."); return result
				if result.duration < 0.001: fail("ATL repeated cycles require at least 0.001 seconds."); return result
				var keys: Array = result.events.duplicate(true)
				if item.fields.repeats == null:
					# The first pass can have no child; later passes retain the final
					# child until their first frame. Loop the second native section.
					result.loop_start = result.duration
					for key in keys: event(result.events, result.duration + key.time, key.image, key.get("blend", {}))
					result.duration *= 2
				else:
					var count = pure(item.fields.repeats)
					if not count is int or count < 1 or count > 1024: fail("ATL repeat count requires an integer from 1 to 1024."); return result
					for iteration in range(1, count):
						for key in keys: event(result.events, result.duration * iteration + key.time, key.image, key.get("blend", {}))
					result.duration *= count
			"RawMultipurpose":
				var fields: Dictionary = item.fields
				if fields.warper != null and fields.expressions.is_empty(): result.duration += duration(fields.duration, fields.warper == "pause")
				elif fields.warper == null and fields.expressions.size() == 1:
					child_frame(result, fields.expressions[0])
				else: fail("ATL interpolation/transform calls require native scene adaptation.")
			_: fail("ATL statement requires native scene adaptation: " + str(item.type))
		if not is_finite(result.duration): fail("ATL frame timeline requires a finite duration.")
	return result
