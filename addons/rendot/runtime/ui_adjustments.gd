@tool
extends RefCounted
## Serializable adjustment handles retain shared identity across native screen state and saves.
const PARAMETERS := ["range", "value", "step", "page", "changed", "adjustable", "ranged", "force_step", "raw_changed"]
const FIELDS := ["range", "value", "step", "page", "adjustable", "force_step"]
const MAX_MODELS := 10000
# ponytail: handles live until session reset; add reachability collection if this allocation bound is reached.
var state := {"next_id": 1, "models": {}}

static func handle(value) -> bool:
	return value is Dictionary and value.has("native_adjustment")

static func shape_error(count: int, keywords: Array) -> String:
	if count > PARAMETERS.size(): return "Adjustment received too many arguments."
	var supplied := PARAMETERS.slice(0, count)
	for key in keywords:
		if key not in PARAMETERS or key in supplied: return "Unknown or duplicate adjustment argument: " + str(key)
		supplied.append(key)
	return ""

static func options(args: Array, kwargs: Dictionary) -> Dictionary:
	var result := {"range": 1, "value": 0, "step": null, "page": null, "changed": null, "adjustable": null, "ranged": null, "force_step": false, "raw_changed": null}
	for index in args.size(): result[PARAMETERS[index]] = args[index]
	result.merge(kwargs, true)
	return result

static func finite(value) -> bool:
	return (value is int or value is float) and is_finite(float(value))

static func options_error(values: Dictionary) -> String:
	for key in ["range", "value"]:
		if not finite(values[key]): return "Adjustment " + key + " requires a finite number."
	if values.range < 0 or values.range > 9007199254740991: return "Adjustment range must be between zero and the exact native Range bound (2^53 - 1)."
	for key in ["step", "page"]:
		if values[key] != null and (not finite(values[key]) or values[key] < 0 or key == "step" and values[key] == 0): return "Adjustment " + key + " requires a positive step or non-negative page."
	if values.page != null and not is_finite(float(values.range) + float(values.page)): return "Adjustment range and page exceed a finite native Range."
	if values.adjustable != null and not values.adjustable is bool: return "Adjustment adjustable requires True, False or None."
	if not values.force_step is bool: return "Adjustment release snapping requires a native controller; force_step supports True or False."
	for key in ["changed", "ranged", "raw_changed"]:
		if values.get(key) != null: return "Adjustment callback requires a native value_changed/changed signal binding: " + key
	return ""

static func value_error(args: Array, kwargs: Dictionary) -> String:
	var problem := shape_error(args.size(), kwargs.keys())
	return problem if not problem.is_empty() else options_error(options(args, kwargs))

func create(args: Array, kwargs: Dictionary) -> Dictionary:
	var problem := value_error(args, kwargs)
	if not problem.is_empty(): return {"error": problem}
	if state.next_id > MAX_MODELS: return {"error": "Too many native adjustments in this story session."}
	var values := options(args, kwargs)
	var model := {}
	for key in FIELDS: model[key] = values[key]
	model["viewport"] = false
	model.value = clamped(model.value, model.range)
	var identifier := str(state.next_id)
	state.next_id += 1
	state.models[identifier] = model
	return {"value": {"native_adjustment": identifier}}

func model(reference) -> Dictionary:
	if not handle(reference) or reference.size() != 1 or not reference.native_adjustment is String: return {}
	return state.models.get(reference.native_adjustment, {})

static func clamped(value, maximum):
	var amount := clampf(float(value), 0.0, float(maximum))
	return int(amount) if maximum is int else amount

static func page(model: Dictionary) -> float:
	return float(model.page) if model.page != null else float(model.range) / 10.0

static func step(model: Dictionary) -> float:
	if model.step != null: return float(model.step)
	if model.page != null and model.page > 0: return float(model.page) / 10.0
	return 1.0 if model.range is int else float(model.range) / 10.0

static func editable(model: Dictionary) -> bool:
	return model.adjustable if model.adjustable != null else model.viewport

func get_member(reference, key: String) -> Dictionary:
	var record := model(reference)
	if record.is_empty() or key not in FIELDS: return {"error": "Unavailable native adjustment field: " + key}
	return {"value": page(record) if key == "page" else step(record) if key == "step" else editable(record) if key == "adjustable" else record[key]}

func set_member(reference, key: String, value) -> Dictionary:
	var record := model(reference)
	if record.is_empty() or key not in FIELDS: return {"error": "Unavailable native adjustment field: " + key}
	var candidate := record.duplicate()
	candidate[key] = value
	var problem := options_error(candidate)
	if not problem.is_empty(): return {"error": problem}
	candidate.value = clamped(candidate.value, candidate.range)
	record.merge(candidate, true)
	return {"value": null}

func geometry(reference, maximum: int, visible_page: int) -> bool:
	var record := model(reference)
	if record.is_empty(): return false
	var previous := record.duplicate()
	record.range = maxi(0, maximum)
	record.page = maxi(0, visible_page)
	record.viewport = true
	record.value = clamped(record.value, record.range)
	return previous != record

func change(reference, value) -> Dictionary:
	return set_member(reference, "value", value)

static func state_valid(candidate) -> bool:
	if not candidate is Dictionary or candidate.size() != 2 or not candidate.get("next_id") is int or candidate.next_id < 1 or candidate.next_id > MAX_MODELS + 1 or not candidate.get("models") is Dictionary or candidate.models.size() > MAX_MODELS: return false
	for identifier in candidate.models:
		if not identifier is String or not identifier.is_valid_int() or str(identifier.to_int()) != identifier or identifier.to_int() < 1 or identifier.to_int() >= candidate.next_id: return false
		var record = candidate.models[identifier]
		if not record is Dictionary or record.size() != FIELDS.size() + 1 or not record.get("viewport") is bool: return false
		for key in FIELDS:
			if not record.has(key): return false
		if not options_error(record).is_empty() or record.value < 0 or record.value > record.range: return false
	return true

static func references_valid(value, candidate: Dictionary, depth := 0) -> bool:
	if depth > 64: return false
	if handle(value): return value.size() == 1 and value.native_adjustment is String and candidate.models.has(value.native_adjustment)
	if value is Dictionary:
		for item in value.values():
			if not references_valid(item, candidate, depth + 1): return false
	elif value is Array:
		for item in value:
			if not references_valid(item, candidate, depth + 1): return false
	return true
