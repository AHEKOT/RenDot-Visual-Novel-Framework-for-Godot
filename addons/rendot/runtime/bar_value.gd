extends RefCounted
## Validated standard read-only bar values, independent of presentation clocks.
static func parse(kind: String, args: Array, kwargs: Dictionary) -> Dictionary:
	var names := ["value", "range", "delay", "old_value"] if kind == "AnimatedValue" else ["value", "range"]
	if args.size() > names.size(): return {"error": "Too many " + kind + " arguments."}
	var values := {"value": 0.0, "range": 1.0, "delay": 1.0, "old_value": null}
	for index in args.size(): values[names[index]] = args[index]
	for key in kwargs:
		if key not in names or names.find(key) < args.size(): return {"error": "Unknown or duplicate " + kind + " argument: " + str(key)}
		values[key] = kwargs[key]
	for key in ["value", "range", "delay", "old_value"]:
		if key == "old_value" and values[key] == null: continue
		if not (values[key] is int or values[key] is float) or not is_finite(float(values[key])):
			return {"error": kind + " requires a finite numeric " + key + "."}
	if values.range <= 0: return {"error": kind + " requires a positive range."}
	if values.delay < 0: return {"error": "AnimatedValue requires a non-negative delay."}
	return values
