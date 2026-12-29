@tool
extends RefCounted
## Serializable native border slices and independent content padding.
const PARAMETERS := ["left", "top", "right", "bottom", "pad_left", "pad_top", "pad_right", "pad_bottom"]
static func create(args: Array, kwargs: Dictionary) -> Dictionary:
	if args.size() > 8: return {"error": "Borders accepts at most eight arguments."}
	var values: Array = [null, null, null, null, 0, 0, 0, 0]
	for index in args.size(): values[index] = args[index]
	for key in kwargs:
		var index := PARAMETERS.find(key)
		if index < 0 or index < args.size(): return {"error": "Unknown or repeated Borders argument: " + str(key)}
		values[index] = kwargs[key]
	for index in 8:
		if not values[index] is int or index < 4 and values[index] < 0: return {"error": "Borders requires four non-negative integer slices and optional integer padding adjustments."}
	var value := {"constructor": "Borders", "args": values.slice(0, 4), "kwargs": {}, "padding": []}
	for index in 4:
		value.padding.append(values[index] + values[index + 4])
		value[PARAMETERS[index]] = values[index]
		value[PARAMETERS[index + 4]] = values[index + 4]
		value.kwargs[PARAMETERS[index + 4]] = values[index + 4]
	return {"value": value}
