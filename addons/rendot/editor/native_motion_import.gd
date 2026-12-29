@tool
extends RefCounted
## Compiles a bounded ATL subset into editable Godot Animation tracks once.
const Values = preload("res://addons/rendot/editor/native_proxy_import.gd")
const Named = preload("res://addons/rendot/editor/native_atl_transform_import.gd")
const Reader = preload("res://addons/rendot/editor/native_atl_motion_import.gd")
const Tracks = preload("res://addons/rendot/editor/native_frame_import.gd")
const Motion = preload("res://addons/rendot/presentation/native_ui/motion.gd")
const Parser = preload("res://addons/rendot/language/expression_parser.gd")
const Code = preload("res://addons/rendot/editor/gd_expression_writer.gd")
const PROPERTIES := ["alpha", "zoom", "xzoom", "yzoom", "rotate", "rotate_pad", "xoffset", "yoffset", "offset", "xpos", "ypos", "xanchor", "yanchor", "pos", "anchor", "align", "xalign", "yalign", "xcenter", "ycenter", "xycenter"]
var program: Dictionary = {}
var errors: Array[String] = []
var warnings: Array[String] = []
var library := AnimationLibrary.new()
var cache := {}

func selector(expression: Dictionary) -> String:
	if expression.get("type") == "Constant" and expression.get("value") == null: return '""'
	if expression.get("type") == "IfExp":
		var writer := Code.new()
		var condition := writer.expression(expression.test)
		errors.append_array(writer.errors)
		return "(" + selector(expression.body) + " if " + condition + " else " + selector(expression.orelse) + ")"
	var key := JSON.stringify(expression)
	if cache.has(key): return JSON.stringify(cache[key])
	var name := ""
	name = Named.name_of(expression)
	var constants := Values.new()
	for record in program.get("native_initialization", []): constants.capture(record)
	var named := Named.new(); named.program = program; named.values = constants
	var binding := named.bind(expression, constants.context)
	if not named.error.is_empty(): errors.append(named.error); return '""'
	var context: Dictionary = binding.scope
	var entry := named.expand(binding.block, context, [name])
	if not named.error.is_empty(): errors.append(named.error); return '""'
	var hide_handler := {}
	var replacement := {}
	var source_statements: Array = entry.get("fields", {}).get("statements", [])
	for statement in source_statements:
		if statement.type != "RawOn": continue
		var handlers: Dictionary = statement.fields.handlers
		if not handlers.has("show") and not handlers.has("start"):
			errors.append("GUI animation requires an on show or on start handler.")
			return '""'
		if source_statements.size() != 1 and (handlers.has("replace") or handlers.has("hide")):
			errors.append("Use a separate GUI transform with lifecycle handlers for replacement or hiding.")
			return '""'
		var used := {}
		if handlers.has("hide"):
			hide_handler = handlers.hide
			handlers.erase("hide")
		if handlers.has("replace"): replacement = handler_sequence(handlers, "replace", used)
		elif handlers.has("start") and handlers.has("show"): replacement = handler_sequence(handlers, "start", used)
		var first := "show" if handlers.has("show") else "start"
		var entrance := handler_sequence(handlers, first, used)
		for event in handlers:
			if not used.has(event): errors.append("Unbound GUI animation event: " + event)
		statement.fields.handlers = {"show": entrance}
	var first_frame := first_frame_prefix(entry, context)
	var clips := compile_clips(entry, context)
	if not errors.is_empty(): return '""'
	var identifier := name.validate_node_name() + "_" + str(cache.size())
	var animation := publish_motion(name, identifier, clips)
	animation.set_meta("rendot_transform", name)
	animation.set_meta("rendot_included_transforms", named.included)
	if not first_frame.is_empty():
		var initial_clips := compile_clips(first_frame, context)
		if not errors.is_empty(): return '""'
		library.add_animation(identifier + "_initial", native_animation(name + " initial frame", initial_clips[0]))
		animation.set_meta("rendot_initial", identifier + "_initial")
	if not hide_handler.is_empty():
		var hide_statements: Array = hide_handler.get("fields", {}).get("statements", [])
		if hide_statements.size() != 1 or hide_statements[0].type != "RawMultipurpose" or hide_statements[0].fields.get("warper") not in Reader.WARPERS:
			errors.append("Hide animation requires one timed step with a supported curve."); return '""'
		var exit_clips := compile_clips(hide_handler, context)
		var exit_duration = evaluate(hide_statements[0].fields.duration, context)
		if not errors.is_empty() or float(exit_duration) <= 0: errors.append("Hide animation requires a positive duration."); return '""'
		var exit_clip := native_animation(name + " hide", exit_clips[0])
		var warper: String = hide_statements[0].fields.warper
		if warper not in ["linear", "instant", "pause"]:
			# The start pose is only known when a widget leaves, possibly mid-entrance.
			var remaining := Curve.new()
			remaining.min_value = -1.0
			remaining.max_value = 2.0
			for index in Reader.CURVE_SAMPLES + 1:
				var time := float(index) / Reader.CURVE_SAMPLES
				var weight := 1.0 - Reader.ATL.warp(time, warper) if index > 0 and index < Reader.CURVE_SAMPLES else 1.0 - time
				remaining.add_point(Vector2(time, weight), 0.0, 0.0, Curve.TANGENT_LINEAR, Curve.TANGENT_LINEAR)
			exit_clip.set_meta("rendot_exit_origin", remaining)
		library.add_animation(identifier + "_hide", exit_clip)
		animation.set_meta("rendot_hide", identifier + "_hide")
	var clip_names: Array = [identifier] + animation.get_meta("rendot_parallel")
	if not replacement.is_empty():
		var replace_clips := compile_clips(replacement, context)
		if not errors.is_empty(): return '""'
		var replace_id := identifier + "_replace"
		var alternate := publish_motion(name + " replace", replace_id, replace_clips)
		animation.set_meta("rendot_replace", replace_id)
		if animation.has_meta("rendot_hide"): alternate.set_meta("rendot_hide", animation.get_meta("rendot_hide"))
		clip_names.append(replace_id)
		clip_names.append_array(alternate.get_meta("rendot_parallel"))
	var key_count := 0
	for metadata in ["rendot_initial", "rendot_hide"]:
		if animation.has_meta(metadata): clip_names.append(str(animation.get_meta(metadata)))
	for clip_name in clip_names:
		var clip := library.get_animation(clip_name)
		for track in clip.get_track_count(): key_count += clip.track_get_key_count(track)
	if key_count > 8192: errors.append("GUI animation expansion exceeds 8192 native keys, including initial/exit clips."); return '""'
	cache[key] = identifier
	return JSON.stringify(identifier)

# Resolve deterministic event chains once so Godot can play and seek the
# resulting tracks without a runtime dispatcher. Each handler owns its repeat.
func handler_sequence(handlers: Dictionary, event: String, used: Dictionary) -> Dictionary:
	var sequence := []
	var positions := {}
	while handlers.has(event):
		if positions.has(event):
			var loop: Array = sequence.slice(positions[event])
			sequence.resize(positions[event])
			loop.append({"type": "RawRepeat", "fields": {"repeats": null}})
			sequence.append({"type": "RawBlock", "fields": {"statements": loop}})
			break
		positions[event] = sequence.size()
		used[event] = true
		var steps := []
		var next := "" if event == "default" else "default"
		for step in handlers[event].fields.statements:
			if step.type == "RawEvent":
				next = step.fields.name
				if not handlers.has(next): errors.append("No GUI animation handler for event: " + next)
				break
			steps.append(step)
			if step.type == "RawRepeat" and step.fields.repeats == null:
				next = ""
				break
		sequence.append({"type": "RawBlock", "fields": {"statements": steps}})
		event = next
	if sequence.size() == 1: return sequence[0]
	return {"type": "RawBlock", "fields": {"statements": sequence}}

func publish_motion(name: String, identifier: String, clips: Array) -> Animation:
	var animation := native_animation(name, clips[0])
	if clips.any(func(item): return item.pose_tracks.has("rotate")): animation.set_meta("rendot_rotation_bounds", true)
	var branches: Array[String] = []
	for index in range(1, clips.size()):
		var branch_name := identifier + "_parallel" + str(index)
		library.add_animation(branch_name, native_animation(name + " parallel " + str(index), clips[index]))
		branches.append(branch_name)
	animation.set_meta("rendot_parallel", branches)
	library.add_animation(identifier, animation)
	return animation

func first_frame_prefix(entry: Dictionary, context: Dictionary) -> Dictionary:
	if context.get("config", {}).get("atl_one_frame", true) != true: return {}
	var prefix := []
	var statements: Array = entry.fields.statements
	for index in statements.size():
		var statement: Dictionary = statements[index]
		if statement.type != "RawMultipurpose": break
		var fields: Dictionary = statement.fields
		if fields.warper == "pause" and evaluate(fields.duration, context) == 0:
			if not fields.properties.is_empty() or not fields.expressions.is_empty(): break
			statements.remove_at(index)
			return {"fields": {"statements": prefix}}
		if fields.warper != null or not fields.expressions.is_empty(): break
		prefix.append(statement)
	return {}

static func native_animation(name: String, descriptor: Dictionary) -> Animation:
	var animation := Animation.new()
	animation.resource_name = name
	animation.length = descriptor.duration
	if descriptor.loop_start >= 0: animation.add_marker("loop_start", descriptor.loop_start)
	animation.set_meta("rendot_presence", true)
	if descriptor.pose_tracks.has("rotate"): animation.set_meta("rendot_rotation_bounds", true)
	if not descriptor.get("inherited_channels", []).is_empty(): animation.set_meta("rendot_inherited_positions", descriptor.inherited_channels)
	if descriptor.pose_tracks.keys().any(func(name): return name in Reader.POSITIONS): animation.set_meta("rendot_position_tracks", true)
	var target := Motion.new()
	Tracks.add_pose_tracks(animation, target, descriptor, "values", "enabled", "bias")
	target.free()
	return animation

func evaluate(expression, context: Dictionary):
	var node: Dictionary = expression if expression is Dictionary else program.get("expressions", {}).get(str(expression), {})
	if node.is_empty():
		var parser := Parser.new()
		node = parser.parse(str(expression))
		if not parser.error.is_empty(): errors.append(parser.error); return null
	var evaluator := Values.new(); evaluator.context = context
	var value = evaluator.pure(node)
	if not evaluator.error.is_empty(): errors.append("GUI animation requires import-time constants: " + evaluator.error)
	return value

func compile_clips(block: Dictionary, context: Dictionary) -> Array:
	var normalized := prepare_block(block)
	if not errors.is_empty(): return []
	var reader := Reader.new(); reader.program = program
	reader.values = Values.new(); reader.values.context = context
	reader.inherit_positions = true
	var timeline := reader.sequence(normalized)
	var has_positions: bool = ([timeline] + timeline.lanes).any(func(lane): return lane.tracks.keys().any(func(name): return name in Reader.POSITIONS))
	if not reader.inherited_channels.is_empty():
		if context.get("config", {}).get("mixed_position", true) != true: errors.append("GUI position interpolation requires mixed_position=True.")
	if context.get("config", {}).get("transform_uses_child_position", true) != true and has_positions: errors.append("GUI position tracks require transform_uses_child_position=True.")
	if context.get("config", {}).get("mixed_position", true) != true and has_positions: errors.append("GUI position tracks require mixed_position=True; legacy interpolation needs adaptation.")
	var clips := []
	for lane in [timeline] + timeline.lanes:
		if not lane.events.is_empty(): errors.append("GUI transform children require native scene composition.")
		var descriptor := reader.motion_descriptor(lane, false)
		descriptor["inherited_channels"] = reader.inherited_channels
		clips.append(descriptor)
	if not reader.error.is_empty(): errors.append(reader.error)
	if reader.approximated and warnings.is_empty(): warnings.append("GUI nonlinear easing is baked into 256 linear samples per segment; interpolation between samples is an approximation.")
	return clips

func prepare_block(block: Dictionary, depth := 0) -> Dictionary:
	var result: Dictionary = block.duplicate(true)
	if depth > 32: errors.append("GUI animation block nesting exceeds 32 levels."); return result
	var statements := []
	for statement in result.get("fields", {}).get("statements", []):
		match statement.type:
			"RawOn":
				if statement.fields.handlers.keys() != ["show"]: errors.append("Animation lifecycle handlers other than show/hide require adaptation.")
				else: statements.append(prepare_block(statement.fields.handlers.show, depth + 1))
			"RawBlock": statements.append(prepare_block(statement, depth + 1))
			"RawParallel":
				var branches := []
				for branch in statement.fields.blocks: branches.append(prepare_block(branch, depth + 1))
				statement.fields.blocks = branches
				statements.append(statement)
			"RawMultipurpose":
				for pair in statement.fields.get("properties", []):
					if pair[0] not in PROPERTIES: errors.append("GUI animation property requires native conversion: " + str(pair[0]))
				if statement.fields.get("revolution") != null: errors.append("GUI animation revolution requires native conversion.")
				statements.append(statement)
			_: statements.append(statement)
	result.fields.statements = statements
	return result
