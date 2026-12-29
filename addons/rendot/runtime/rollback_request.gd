@tool
extends RefCounted
## Screen actions and direct story commands share checkpoint selection and validation.
const FIELDS := ["force", "checkpoints", "defer", "greedy", "label", "abnormal"]
const CALLS := ["Rollback", "RestartStatement", "story.rollback"]

static func shape_error(kind: String, count: int, keywords: Array) -> String:
	if kind == "RestartStatement":
		return "" if count == 0 and keywords.is_empty() else "RestartStatement takes no arguments."
	if count > FIELDS.size(): return "Too many rollback arguments."
	var supplied := FIELDS.slice(0, count)
	for key in keywords:
		if key not in FIELDS or key in supplied: return "Unknown or repeated rollback argument: " + str(key)
		supplied.append(key)
	return ""

static func options(kind: String, args: Array, kwargs: Dictionary) -> Dictionary:
	var issue := shape_error(kind, args.size(), kwargs.keys())
	if not issue.is_empty(): return {"error": issue}
	var result := {"force": false, "checkpoints": 1, "defer": false, "greedy": true, "label": null, "abnormal": true}
	if kind == "RestartStatement":
		result.merge({"force": true, "checkpoints": 0, "defer": true}, true)
	elif kind == "Rollback": result.force = "menu"
	for index in args.size(): result[FIELDS[index]] = args[index]
	result.merge(kwargs, true)
	if not result.force is bool and not (result.force is String and result.force == "menu"):
		return {"error": "Rollback force must be a Boolean or 'menu'."}
	if not result.checkpoints is int or result.checkpoints < 0: return {"error": "Rollback requires a nonnegative checkpoint count."}
	for key in ["defer", "greedy", "abnormal"]:
		if not result[key] is bool: return {"error": "Rollback " + key + " requires a Boolean."}
	if result.label != null and not result.label is String: return {"error": "A rollback label must be a string or None."}
	return result

static func forced(request: Dictionary) -> bool:
	return request.force is bool and request.force

static func first_index(vm, from_script: bool) -> int:
	# Between interactions the most recent wait is already in the past.
	return vm.checkpoints.size() - (1 if from_script else 2)

static func destination(vm, request: Dictionary, from_script: bool) -> int:
	if not vm.running or vm.checkpoints.is_empty() or not vm.contexts.is_empty(): return -1
	var force := forced(request)
	if not force and not vm.rollback_allowed(): return -1
	if request.checkpoints == 0: return vm.checkpoints.size() - 1
	var index := first_index(vm, from_script)
	var left: int = request.checkpoints
	var target := -1
	while index >= 0:
		if vm.rollback_stop(vm.checkpoints[index], force):
			target = index
			left -= 1
			if left == 0: break
		index -= 1
	return target
