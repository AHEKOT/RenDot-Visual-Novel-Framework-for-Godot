@tool
extends "res://addons/rendot/presentation/image_frame.gd"
## Import-only Animation constructor conversion to editable native texture tracks.
const YEAR := 365.25 * 86400.0
var error := ""

func read(node: Dictionary, values) -> Dictionary:
	var result := {"frames": [], "delays": [], "animation_timebase": true}
	if node.args.is_empty() or node.args.size() > 2048: error = "Animation requires 1–1024 image/duration frames."; return result
	for index in node.args.size():
		var value = values.pure(node.args[index])
		if index % 2 == 0:
			if not value is String or value.is_empty() or "[" in value: error = "Animation frames require constant image/asset names; other displayables need native scene adaptation."
			result.frames.append(value)
		else:
			if not (value is int or value is float) or not is_finite(float(value)) or value < 0: error = "Animation durations require finite non-negative seconds."
			result.delays.append(value)
	var seen := {}
	for keyword in node.keywords:
		if keyword.arg != "anim_timebase" or seen.has(keyword.arg): error = "Animation keyword requires native adaptation or is duplicated: " + str(keyword.arg); continue
		seen[keyword.arg] = true
		var value = values.pure(keyword.value)
		if not value is bool: error = "Animation anim_timebase requires a boolean."
		else: result.animation_timebase = value
	if result.delays.size() < result.frames.size(): result.delays.append(YEAR)
	if error.is_empty():
		var duration: float = result.delays.reduce(func(total, delay): return total + float(delay), 0.0)
		if not is_finite(duration) or duration < 0.001: error = "Animation requires a finite cycle of at least 0.001 seconds; shorter cycles need native adaptation."
	if not values.error.is_empty(): error = values.error
	return result
