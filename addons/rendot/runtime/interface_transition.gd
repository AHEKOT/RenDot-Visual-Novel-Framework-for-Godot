@tool
class_name RenDotInterfaceTransition
extends Resource
## Leave the transition slot empty for an instant change.
@export_enum("Dissolve", "Fade") var effect := 0
## A negative duration uses the built-in timing.
@export_range(-1, 120, 0.05, "or_greater", "suffix:s") var seconds := -1.0

func expression() -> Dictionary:
	var expr = preload("res://addons/rendot/language/expression_parser.gd")
	if seconds < 0:
		return {"type": "Name", "id": "fade" if effect == 1 else "dissolve"}
	var args := [expr.constant(seconds)]
	if effect == 1: args.append_array([expr.constant(0), expr.constant(seconds)])
	return {"type": "Call", "func": {"type": "Name", "id": "Fade" if effect == 1 else "Dissolve"}, "args": args, "keywords": []}
