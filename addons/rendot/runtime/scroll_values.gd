@tool
extends RefCounted

const NAMES := ["XScrollValue", "YScrollValue", "Scroll"]
const DIRECTIONS := ["increase", "decrease", "horizontal increase", "horizontal decrease", "vertical increase", "vertical decrease"]
const FIELDS := ["id", "direction", "amount", "delay"]

static func shape_error(kind: String, count: int, keywords: Array) -> String:
	if kind != "Scroll":
		return "" if count == 1 and keywords.is_empty() or count == 0 and keywords == ["viewport"] else "Use " + kind + "(viewport)."
	if count > FIELDS.size(): return "Scroll takes at most four arguments."
	var supplied := FIELDS.slice(0, count)
	for key in keywords:
		if key not in FIELDS or key in supplied: return "Unknown or duplicate Scroll argument: " + str(key)
		supplied.append(key)
	return "" if "id" in supplied and "direction" in supplied else "Scroll needs a widget ID and direction."

static func options(args: Array, kwargs: Dictionary) -> Dictionary:
	var result := {"amount":"step", "delay":0.0}
	for index in args.size(): result[FIELDS[index]] = args[index]
	result.merge(kwargs, true)
	return result

static func value_error(kind: String, args: Array, kwargs: Dictionary) -> String:
	var issue := shape_error(kind, args.size(), kwargs.keys())
	if not issue.is_empty(): return issue
	var id = args[0] if not args.is_empty() else kwargs["id" if kind == "Scroll" else "viewport"]
	if not id is String or id.is_empty(): return kind + " needs a nonempty widget ID."
	if kind != "Scroll": return ""
	var values := options(args, kwargs)
	if values.direction not in DIRECTIONS: return "Unknown Scroll direction: " + str(values.direction)
	var numbers = preload("res://addons/rendot/runtime/ui_adjustments.gd")
	if values.amount not in ["step", "page"] and not numbers.finite(values.amount):
		return "Scroll amount must be step, page or a finite pixel distance."
	if not numbers.finite(values.delay) or values.delay < 0: return "Scroll delay must be a finite nonnegative duration."
	return ""
