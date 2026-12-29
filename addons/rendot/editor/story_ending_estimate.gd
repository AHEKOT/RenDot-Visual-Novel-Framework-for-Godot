@tool
extends RefCounted
## Approximate playthroughs from start using only the Endings extension state.
const Endings = preload("res://addons/rendot/extensions/endings/ending_progress.gd")
const Expressions = preload("res://addons/rendot/language/expressions.gd")
const Addresses = preload("res://addons/rendot/language/label_addresses.gd")
const MAX_STATES := 16000
const MAX_PLAYTHROUGHS := 8
const FLOW_OPS := ["menu", "branch", "jump", "call", "invoke", "return"]

var expressions := Expressions.new()
var ids: PackedStringArray
var flags: Dictionary

func estimate(program: Dictionary, catalog: PackedStringArray, defaults := {}) -> Dictionary:
	var estimates := {}
	var overrides: Dictionary = program.get("label_overrides", {})
	var start := Addresses.address(program.labels, overrides, "start")
	if catalog.is_empty() or start < 0: return estimates
	ids = catalog
	expressions.adapter = query
	var unlocked := {}
	for id in ids:
		if defaults.get(id) == true: unlocked[id] = true
	var upcoming := [unlocked]
	var completed_profiles := {}
	var seen := {}
	var remaining := MAX_STATES
	var instructions: Array = program.instructions
	for pass_number in range(1, MAX_PLAYTHROUGHS + 1):
		if upcoming.is_empty(): break
		var work: Array = []
		for profile in upcoming: work.append([start, [], profile])
		upcoming.clear()
		while not work.is_empty():
			var state: Array = work.pop_back()
			var ip: int = state[0]
			var stack: Array = state[1]
			flags = state[2]
			while ip >= 0 and ip < instructions.size():
				var instruction: Dictionary = instructions[ip]
				if instruction.op in FLOW_OPS or instruction.get("command") in ["show screen", "call screen"]: break
				ip = int(instruction.next)
			state[0] = ip
			var key := JSON.stringify(state, "", true)
			if seen.has(key): continue
			seen[key] = true
			remaining -= 1
			if remaining < 0: return estimates
			var op: Dictionary = instructions[ip] if ip >= 0 and ip < instructions.size() else {"op": "return", "next": -1}
			var next: int = int(op.next)
			match op.op:
				"menu", "branch":
					var menu: bool = op.op == "menu"
					var arms: Array = op.choices if menu else op.branches
					var definite := false
					for arm in arms:
						var test = predicate(arm.condition if menu else arm[0])
						if test == false: continue
						work.append([int(arm.target if menu else arm[1]), stack, flags])
						if test == true:
							definite = true
							if not menu: break
					if not definite or menu and op.has("set"): work.append([next, stack, flags])
				"jump", "call":
					add_transfer(work, program.labels, overrides, op, op.target, stack, op.op == "call")
				"statement":
					for argument in op.get("arguments", []):
						for action in screen_transfers(argument[1]):
							add_transfer(work, program.labels, overrides, op, action.args[0], stack, expressions.call_name(action.func) == "Call")
					work.append([next, stack, flags])
				"invoke":
					var service := expressions.call_name(op.call.func)
					if service == "story.exit":
						queue_profile(flags, upcoming, completed_profiles)
						continue
					if service in [Endings.UNLOCK, Endings.LOCK] and op.call.args.size() == 1:
						var id = evaluate(op.call.args[0])
						if id == Endings.ALL or id is String and id in ids:
							flags = flags.duplicate()
							for target in (ids if id == Endings.ALL else PackedStringArray([id])):
								if service == Endings.LOCK: flags.erase(target)
								else: flags[target] = true
							if service == Endings.UNLOCK and id != Endings.ALL:
								estimates.get_or_add(id, pass_number)
					work.append([next, stack, flags])
				"return":
					if stack.is_empty(): queue_profile(flags, upcoming, completed_profiles)
					else: work.append([stack.back(), stack.slice(0, -1), flags])
				_:
					work.append([next, stack, flags])
	return estimates

func queue_profile(profile: Dictionary, upcoming: Array, completed: Dictionary) -> void:
	var key := JSON.stringify(profile, "", true)
	if completed.has(key): return
	completed[key] = true
	upcoming.append(profile)

func evaluate(expression: Dictionary):
	expressions.error = ""
	var result = expressions.eval_node(expression, {})
	return result if expressions.error.is_empty() else null

func predicate(expression: Dictionary):
	var result = evaluate(expression)
	return null if not expressions.error.is_empty() else expressions.truth(result)

func targets(expression: Dictionary) -> Array:
	if expression.get("type") == "IfExp":
		var test = predicate(expression.test)
		if test == null: return targets(expression.body) + targets(expression.orelse)
		return targets(expression.body if test else expression.orelse)
	var value = evaluate(expression)
	return [value] if value is String else []

func add_transfer(work: Array, labels: Dictionary, overrides: Dictionary, op: Dictionary, target: Dictionary, stack: Array, is_call: bool) -> void:
	if is_call and stack.size() >= 32: return
	var frames := stack + [int(op.next)] if is_call else stack
	for name in targets(target):
		if name.begins_with("."): name = op.get("global_label", "") + name
		var address := Addresses.address(labels, overrides, name)
		if address >= 0: work.append([address, frames, flags])

func screen_transfers(expression: Dictionary) -> Array:
	match expression.get("type"):
		"Call":
			if expressions.call_name(expression.func) in ["Jump", "Call"] and not expression.args.is_empty():
				return [expression]
		"IfExp":
			var test = predicate(expression.test)
			if test == null: return screen_transfers(expression.body) + screen_transfers(expression.orelse)
			return screen_transfers(expression.body if test else expression.orelse)
		"List", "Tuple":
			var actions := []
			for item in expression.elts: actions.append_array(screen_transfers(item))
			return actions
	return []

func query(name: String, args: Array, kwargs: Dictionary) -> Dictionary:
	if name != Endings.QUERY or args.size() != 1 or not args[0] is String or not kwargs.is_empty():
		return {"handled": false}
	return {"handled": true, "value": flags.has(args[0])}
