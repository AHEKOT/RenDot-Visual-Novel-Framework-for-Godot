@tool
extends RefCounted
## Read-only projection of the compiler's label, control-flow and state references.
const Writer = preload("res://addons/rendot/language/native_writer.gd")
const Expressions = preload("res://addons/rendot/language/expressions.gd")
const Addresses = preload("res://addons/rendot/language/label_addresses.gd")
const Endings = preload("res://addons/rendot/extensions/endings/ending_progress.gd")

var writer := Writer.new()
var names := Expressions.new()
var instructions: Array
var labels: Dictionary
var overrides: Dictionary
var ending_ids: PackedStringArray
var entries := {}
var nodes := {}
var links := {}
var writes := {}
var checks := {}
var dynamic_targets := {}

func build(program: Dictionary, catalog := PackedStringArray(), include_data_links := true) -> Dictionary:
	instructions = program.get("instructions", [])
	labels = program.get("labels", {})
	overrides = program.get("label_overrides", {})
	ending_ids = catalog
	entries = {}
	nodes = {}
	links = {}
	writes = {}
	checks = {}
	dynamic_targets = {}
	var ordered := labels.keys()
	ordered.sort_custom(func(a, b): return labels[a] < labels[b])
	for name in ordered:
		var address := int(labels[name])
		if address < 0 or address >= instructions.size(): continue
		var op: Dictionary = instructions[address]
		entries[address] = name
		nodes[name] = {"file": op.file, "line": int(op.line), "rows": {}, "variations": {}, "dialogues": 0, "endings": {}}
	var owner := ""
	for index in instructions.size():
		owner = entries.get(index, owner)
		if nodes.has(owner) and instructions[index].op == "say": nodes[owner].dialogues += 1
	for name in nodes: walk(name, int(labels[name]), -1, "", "", 0, true)
	if include_data_links:
		for root in writes:
			for write in writes[root]:
				for check in checks.get(root, []):
					if write.label == check.label or not paths_overlap(write.path, check.path): continue
					link(write.label, check.label, write.port, check.port, check.condition, "data")
	return {"nodes": nodes, "links": links.values(), "dynamic_targets": dynamic_targets.size()}

# The compiler's branch and menu exits converge at op.next. Traverse each arm
# up to that point and carry a predicate forward only when some arms leave early.
func walk(label: String, start: int, stop: int, guard: String, port: String, depth: int, entry := false):
	var ip := start
	var visited := {}
	while ip >= 0 and ip <= instructions.size():
		if ip == stop: return guard
		if ip == instructions.size() or visited.has(ip): break
		if entries.has(ip) and not (entry and ip == start):
			link(label, entries[ip], port, "", guard)
			break
		visited[ip] = true
		var op: Dictionary = instructions[ip]
		var next := int(op.next)
		if not port.is_empty(): record_effect(label, port, op)
		match op.op:
			"branch", "menu":
				var continued = walk_arms(label, op, guard, port, depth)
				if continued == null: return null
				guard = continued
			"jump", "call":
				transfer(label, port, op.target, guard, op, op.op == "call", depth)
				if op.op == "jump": return null
			"return": return null
			"set", "augment": record_write(label, op.target, op, depth)
			"invoke":
				var service := names.call_name(op.call.func)
				if service == "story.exit": return null
				if service in ["story.call_in_new_context", "story.call_replay", "story.jump_out_of_context"] and not op.call.args.is_empty():
					transfer(label, port, op.call.args[0], guard, op, service != "story.jump_out_of_context", depth)
					if service == "story.jump_out_of_context": return null
				if service == Endings.UNLOCK and op.call.args.size() == 1:
					record_endings(nodes[label].endings, op.call.args[0])
				record_write(label, op.target, op, depth)
			"statement":
				if op.command in ["show screen", "call screen"]:
					for argument in op.get("arguments", []):
						screen_action(label, port, argument[1], guard, op)
		ip = next
	return null

func record_endings(result: Dictionary, target: Dictionary) -> void:
	match target.get("type"):
		"IfExp":
			var test = condition(target.test)
			if test != null: record_endings(result, target.body)
			if test != "": record_endings(result, target.orelse)
		"Constant":
			if target.value == Endings.ALL:
				for id in ending_ids: result[id] = true
			elif target.value is String and target.value in ending_ids:
				result[target.value] = true

func walk_arms(label: String, op: Dictionary, guard: String, parent: String, depth: int):
	var menu: bool = op.op == "menu"
	var loop: bool = op.get("loop", false)
	var arms: Array = op.choices if menu else op.branches
	var remaining = ""
	var continuing: Array[String] = []
	var all_continue := true
	var local_ports: Array[String] = []
	var predicates: Array[String] = []
	for index in arms.size():
		var arm = arms[index]
		var test: Dictionary = arm.condition if menu else arm[0]
		var term = condition(test)
		var choice: String = "Choose " + JSON.stringify(arm.text) if menu else ""
		if menu and op.has("set") and term != null:
			term = combine(term, JSON.stringify(arm.text) + " not in " + writer.expression(op.set))
		var port := "%s/%d" % [op.id, index]
		var caption := choice if menu else ("Else" if term == "" and index > 0 else ("While " if loop else "If " if index == 0 else "Else if ") + writer.expression(test))
		if menu and term != null and term != "": caption += " if " + term
		record_branch(label, port, caption, test, depth, parent)
		nodes[label].rows[port].short = choice if menu and term in [null, ""] else (caption if caption == "Else" else term)
		if term == null or not menu and remaining == null: continue
		local_ports.append(port)
		if menu: predicates.append(choice if term.is_empty() else caption)
		elif not term.is_empty(): predicates.append(term)
		var branch_guard := combine(guard, combine(choice, term) if menu else combine(remaining, term))
		var stop := int(arm[1]) - 1 if loop else int(op.next)
		var outcome = walk(label, int(arm.target if menu else arm[1]), stop, branch_guard, port, depth + 1)
		nodes[label].rows[port].rejoins = outcome != null
		if outcome != null and outcome not in continuing: continuing.append(outcome)
		all_continue = all_continue and outcome == branch_guard
		remaining = null if term == "" or remaining == null else combine(remaining, "not (%s)" % term)
	if loop: return null if remaining == null else guard
	if all_continue:
		if not predicates.is_empty(): summarize_variation(label, predicates, local_ports)
		return guard
	if remaining != null: continuing.append(combine(guard, remaining))
	if continuing.is_empty(): return null
	if continuing.size() == 1: return continuing[0]
	return "(" + " or ".join(continuing) + ")"

func condition(test: Dictionary):
	if test.get("type") == "Constant": return "" if names.truth(test.get("value")) else null
	return writer.expression(test)

func combine(prefix: String, term: String) -> String:
	if prefix.is_empty(): return term
	if term.is_empty(): return prefix
	return prefix + " and " + term

func record_effect(label: String, port: String, op: Dictionary) -> void:
	var effect := ""
	match op.op:
		"say": effect = "Dialogue"
		"scene", "show", "hide", "transition": effect = "Visuals"
		"set", "augment": effect = "State"
		"call": effect = "Label calls"
		"invoke": effect = "Actions" if op.target.is_empty() else "State and actions"
		"statement":
			match str(op.command).get_slice(" ", 0):
				"play", "queue", "stop", "voice": effect = "Audio"
				"show", "hide", "call": effect = "Screens"
	if effect.is_empty(): return
	var rows: Dictionary = nodes[label].rows
	while not port.is_empty():
		var row: Dictionary = rows[port]
		row.get_or_add("effects", {})[effect] = true
		if op.op == "say" and not row.has("sample"):
			var sample: String = op.text.replace("\n", " ").strip_edges()
			row.sample = sample.left(125) + ("…" if sample.length() > 125 else "")
		port = row.parent

func summarize_variation(label: String, predicates: Array[String], ports: Array[String]) -> void:
	var effects := {}
	var examples: Array[String] = []
	for port in ports:
		var row: Dictionary = nodes[label].rows[port]
		effects.merge(row.get("effects", {}))
		if row.has("sample"): examples.append("%s\n%s" % [row.text, row.sample])
	if effects.is_empty(): return
	var variations: Dictionary = nodes[label].variations
	var key := "  /  ".join(predicates)
	var variation: Dictionary = variations.get_or_add(key, {"checks": 0, "effects": {}, "examples": examples})
	variation.checks += 1
	variation.effects.merge(effects)
	if variation.examples.is_empty(): variation.examples = examples

func record_branch(label: String, port: String, caption: String, test: Dictionary, depth: int, parent: String) -> void:
	nodes[label].rows[port] = {"text": caption, "depth": depth, "kind": "branch", "parent": parent}
	var references := {}
	collect_reads(test, references)
	for path in references.values():
		checks.get_or_add(path[0], []).append({"label": label, "port": port, "path": path, "condition": writer.expression(test)})

func record_write(label: String, target: Dictionary, op: Dictionary, depth: int, prefix := "Set ") -> void:
	if target.get("type") in ["Tuple", "List"]:
		for element in target.elts: record_write(label, element, op, depth, prefix)
		return
	var path := state_path(target)
	if path.is_empty(): return
	var text := prefix + writer.expression(target)
	var port: String = op.id + "/write/" + text
	nodes[label].rows[port] = {"text": text, "depth": depth, "kind": "write"}
	writes.get_or_add(path[0], []).append({"label": label, "port": port, "path": path})

func state_path(node: Dictionary) -> Array:
	match node.get("type"):
		"Name": return [node.id]
		"Attribute", "Subscript":
			var path := state_path(node.value)
			if path.is_empty(): return []
			if node.type == "Attribute": path.append(node.attr)
			else:
				var key = node.slice.get("value") if node.slice.get("type") == "Constant" else null
				path.append(key if key is String or key is int else null)
			if path[0] == "store": path.pop_front()
			return path
	return []

func collect_reads(node, result: Dictionary) -> void:
	if node is Array:
		for child in node: collect_reads(child, result)
	if not node is Dictionary or node.get("type") == "Constant": return
	var path := state_path(node)
	if not path.is_empty():
		result[path] = path
		# An index expression can itself depend on a variable.
		var owner: Dictionary = node
		while owner.get("type") in ["Attribute", "Subscript"]:
			if owner.type == "Subscript": collect_reads(owner.slice, result)
			owner = owner.value
		return
	for key in node:
		if key != "type": collect_reads(node[key], result)

func paths_overlap(left: Array, right: Array) -> bool:
	for index in mini(left.size(), right.size()):
		if left[index] != null and right[index] != null and left[index] != right[index]: return false
	return true

func transfer(label: String, port: String, target: Dictionary, guard: String, op: Dictionary, call: bool, depth := 0) -> void:
	if target.get("type") == "IfExp":
		var test := writer.expression(target.test)
		var yes := "%s/target/%d/if" % [op.id, hash(target)]
		var no := yes + "/else"
		record_branch(label, yes, "If " + test, target.test, depth, port)
		record_branch(label, no, "Else", {}, depth, port)
		nodes[label].rows[yes].short = test
		nodes[label].rows[no].short = "Else"
		transfer(label, yes, target.body, combine(guard, test), op, call, depth + 1)
		transfer(label, no, target.orelse, combine(guard, "not (%s)" % test), op, call, depth + 1)
		return
	var name = target.get("value") if target.get("type") == "Constant" else null
	if not name is String:
		dynamic_targets[op.id] = true
		return
	if name.begins_with("."): name = op.get("global_label", label.get_slice(".", 0)) + name
	var address := Addresses.address(labels, overrides, name)
	if entries.has(address):
		var caption := ("Call" if guard.is_empty() else "Call · " + guard) if call else guard
		link(label, entries[address], port, "", caption)

func screen_action(label: String, port: String, node: Dictionary, guard: String, op: Dictionary) -> void:
	if node.get("type") in ["List", "Tuple"]:
		for child in node.elts: screen_action(label, port, child, guard, op)
	elif node.get("type") == "IfExp":
		var test := writer.expression(node.test)
		screen_action(label, port, node.body, combine(guard, test), op)
		screen_action(label, port, node.orelse, combine(guard, "not (%s)" % test), op)
	elif node.get("type") == "Call":
		var action := names.call_name(node.func)
		if action in ["Jump", "Call", "CallInNewContext", "Start"] and not node.args.is_empty():
			transfer(label, port, node.args[0], guard, op, action in ["Call", "CallInNewContext"])

func link(from: String, to: String, output: String, input: String, caption: String, kind := "story") -> void:
	var key := [from, to, output, input, kind]
	var edge: Dictionary = links.get_or_add(key, {"from": from, "to": to, "output": output, "input": input, "kind": kind, "captions": []})
	if not caption.is_empty() and caption not in edge.captions: edge.captions.append(caption)
