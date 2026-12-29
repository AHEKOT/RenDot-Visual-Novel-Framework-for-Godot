@tool
extends RefCounted

const StoryProgram = preload("res://addons/rendot/runtime/story_program.gd")
const AssetCatalog = preload("res://addons/rendot/runtime/asset_catalog.gd")
const Expressions = preload("res://addons/rendot/language/expressions.gd")
const LabelAddresses = preload("res://addons/rendot/language/label_addresses.gd")
const ValueOperations = preload("res://addons/rendot/language/value_operations.gd")
const ImageAttributes = preload("res://addons/rendot/runtime/image_attributes.gd")
## Locate saved continuations in a new compiled revision and check their execution contract.

const CONTRACT_VERSION := 2
const INCOMPATIBLE := "Incompatible save: "

# Only state shared by all continuations belongs here. Presentation and active
# interactions are checked locally against each snapshot after relocation.
static func state_contract(program: Dictionary, storage_id: String) -> String:
	var fields := {"storage": storage_id, "game": program.get("game_identity", {}).get("name", "")}
	for field in ["version", "authoring_profile", "stage_order_version", "state_schema", "default_expressions", "record_factory_hash", "story_method_contract"]:
		if program.has(field): fields[field] = program[field]
	return fingerprint(fields)

static func describe(program: Dictionary, legacy_save_contracts := {}, storage_id := "", previous: StoryProgram = null) -> Dictionary:
	var addresses := []
	var labels := {}
	var label := ""
	var file := ""
	var start := 0
	for op in program.instructions:
		if op.file != file:
			label = ""
			file = op.file
		if op.op == "label":
			label = op.name
			start = addresses.size()
			labels[label] = {"start": start, "instructions": []}
		addresses.append([] if label.is_empty() else [label, addresses.size() - start])
	var flow := []
	var flow_addresses := []
	var anchors := []
	var flow_counts := {}
	var named := {}
	var dialogue := {}
	var sentences := {}
	var repeated := {}
	var bindings := []
	var layouts := {}
	var logical_addresses := []
	var named_positions := {}
	for index in addresses.size():
		var address: Array = addresses[index]
		var op: Dictionary = program.instructions[index]
		if op.op == "say":
			var binding: Dictionary = program.get("dialogue_ids", {}).get(op.identifier, {})
			var identity: String = binding.get("resume_id", op.get("story_id", ""))
			if binding.get("explicit", false): identity = "explicit:" + op.identifier
			if not identity.is_empty(): dialogue[str(index)] = identity
			bindings.append([identity, op.get("story_id"), op.get("voice_asset")])
			if op.interact:
				var sentence := [op.who, op.text]
				if sentences.has(sentence):
					repeated[str(sentences[sentence])] = true
					repeated[str(index)] = true
				else: sentences[sentence] = index
		var logical: Array = []
		if not address.is_empty():
			var layout: Dictionary = layouts.get_or_add(address[0], {"positions": [], "ops": []})
			logical = [address[0], layout.positions.size()]
			if not presentation_only(op): layout.positions.append(index)
		logical_addresses.append(logical)
		var soft := movable_dialogue(op)
		flow.append(not address.is_empty() and not soft)
		var point: Array = []
		var anchor := ""
		if not address.is_empty():
			var owner: Dictionary = labels[address[0]]
			var position: int = flow_counts.get(address[0], 0)
			point = [address[0], position]
			anchor = "say:" + fingerprint([op.who, op.text]) if soft else "op:%d" % position
			if not soft: flow_counts[address[0]] = position + 1
			var local: Dictionary = owner.get_or_add("anchors", {})
			local[anchor] = -1 if local.has(anchor) else index
		flow_addresses.append(point)
		anchors.append(anchor)
	for index in range(addresses.size() - 2, -1, -1):
		if not flow[index] and not flow_addresses[index].is_empty(): flow_addresses[index] = flow_addresses[index + 1]
	for index in addresses.size():
		var address: Array = addresses[index]
		if address.is_empty(): continue
		var op: Dictionary = program.instructions[index].duplicate(true)
		var marker: Dictionary = op.get("save_anchor", {})
		if not presentation_only(op):
			layouts[address[0]].ops.append(logical_op(op, logical_addresses))
		for key in ["id", "file", "line", "origin", "save_anchor", "story_id", "voice_asset", "choice_story_ids"]: op.erase(key)
		if plain_dialogue(op):
			op.erase("text")
			op.erase("identifier")
		if not marker.is_empty():
			var shape := op.duplicate(true)
			shape.erase("next")
			for branch in shape.get("branches", []): branch[1] = 0
			for choice in shape.get("choices", []): choice.erase("target")
			var legacy_signature := fingerprint([marker.version, shape])
			if op.op == "say":
				shape = {"op": "say", "interact": op.interact, "extend": op.who == "extend", "multiple": op.get("multiple")}
			var signature := fingerprint([marker.version, shape])
			var name: String = marker.id
			named[name] = {"index": index, "signature": signature, "legacy_signature": legacy_signature}
			named_positions[index] = name
			if op.op == "menu":
				for slot in op.choices.size():
					var target: int = op.choices[slot].target
					var choice_name := "%s:%d" % [name, slot]
					named[choice_name] = {"index": target, "signature": signature}
					named_positions.get_or_add(target, choice_name)
		var owner: Dictionary = labels[address[0]]
		if flow[index]: owner.get_or_add("flow", []).append(with_locations(op.duplicate(true), flow_addresses))
		owner.instructions.append(with_locations(op, addresses))
	for name in layouts:
		labels[name]["layout"] = fingerprint(layouts[name].ops)
		labels[name]["positions"] = layouts[name].positions
	for label_data in labels.values():
		label_data["size"] = label_data.instructions.size()
		label_data["hash"] = fingerprint(label_data.instructions)
		label_data["flow_hash"] = fingerprint(label_data.get("flow", []))
		label_data.erase("flow")
		label_data.erase("instructions")
	var shared := program.duplicate()
	for field in ["hash", "instructions", "labels", "dialogue_ids", "source_hashes", "label_lines", "expressions", "errors", "continuations", "media_by_source"]:
		shared.erase(field)
	var compatible := [fingerprint(shared)]
	for field in ["automatic_images", "localized_media", "localized_only_audio", "localized_audio_paths"]:
		shared.erase(field)
	var old_contract := fingerprint(shared)
	if old_contract not in compatible: compatible.append(old_contract)
	var contract := state_contract(program, storage_id)
	# Carry forward only verified pre-v2 hashes. The old compiled metadata is
	# available during an upgrade even if the author has already edited RDS.
	var inherited := []
	if previous != null:
		var prior: Dictionary = previous.metadata.get("continuations", {})
		if prior.get("contract_version") == CONTRACT_VERSION and prior.get("contract") == contract:
			inherited = prior.get("inherited", []).duplicate()
		elif not prior.has("contract_version") and prior.has("contract"):
			var metadata := previous.metadata.duplicate()
			metadata.version = previous.version
			if state_contract(metadata, storage_id) == contract:
				inherited = [prior.contract] + prior.get("legacy_contracts", [])
	for legacy in inherited:
		if legacy not in compatible: compatible.append(legacy)
	for legacy: String in legacy_save_contracts:
		if legacy_save_contracts[legacy] in [contract, old_contract] and legacy not in compatible:
			compatible.append(legacy)
	return {"contract": contract, "contract_version": CONTRACT_VERSION, "legacy_contracts": compatible, "inherited": inherited,
		"dialogue": dialogue, "repeated": repeated, "binding_hash": fingerprint(bindings), "labels": labels, "addresses": addresses, "anchors": anchors, "named": named, "named_positions": named_positions,
		"return_signatures": return_sites(program.instructions, addresses).by_position}

# Imported projects without a localization catalog still have structural
# anchors. Preserve branch edges, including exits, across media insertions.
static func presentation_only(op: Dictionary) -> bool:
	return op.has("audio") or op.op in ["show", "hide", "scene"] or op.op == "transition" and not op.get("blocking", false)

static func logical_op(op: Dictionary, addresses: Array) -> Array:
	var shape: Array = [op.op, location(addresses, op.next)]
	match op.op:
		"say": shape.append_array([op.interact, op.who == "extend", op.get("multiple"), op.get("multiple_index")])
		"branch":
			for branch in op.branches: shape.append([branch[0], location(addresses, branch[1])])
		"menu":
			for choice in op.choices: shape.append([choice.condition, location(addresses, choice.target)])
		"jump", "call": shape.append(op.target)
		"statement": shape.append(op.command)
		"invoke": shape.append(op.call.func)
	return shape

static func with_locations(op: Dictionary, addresses: Array) -> Dictionary:
	op.next = location(addresses, op.next)
	for branch in op.get("branches", []): branch[1] = location(addresses, branch[1])
	for choice in op.get("choices", []): choice.target = location(addresses, choice.target)
	return op

static func location(addresses: Array, index: int) -> Array:
	return addresses[index] if index >= 0 and index < addresses.size() else []

static func fingerprint(value) -> String:
	return JSON.stringify(value, "", true, true).sha256_text()

# References outside the instruction pointer also move when modules shift.
static func source_records(state: Dictionary) -> Array:
	var records := []
	if state.get("waiting") is Dictionary and state.waiting.get("choice_overlay") is Dictionary:
		records.append(state.waiting.choice_overlay)
	if state.get("pending_menu") is Dictionary: records.append(state.pending_menu)
	var stage = state.get("stage")
	if stage is Dictionary:
		for field in ["layer_transforms", "transforms", "exits"]:
			if not stage.get(field) is Dictionary: continue
			for record in stage[field].values():
				if not record is Dictionary: continue
				if field == "exits": record = record.get("handlers")
				if record is Dictionary and (record.has("event_source") or field == "layer_transforms"): records.append(record)
	if state.get("audio") is Dictionary:
		for spec in state.audio.values():
			if spec is Dictionary and spec.has("source_id"): records.append(spec)
	return records

static func capture(data: Dictionary, index: Dictionary, entry_label: String) -> void:
	if index.is_empty(): return
	var references := {}
	var return_signatures := {}
	var dialogue := {}
	var repeated := {}
	var layouts := {}
	for state in [data.state] + data.checkpoints + data.future:
		var wait: Dictionary = state.waiting
		var positions: Array = [instruction_index(wait.get("id", ""))] + state.stack
		for choice in branch_choices(wait): positions.append(choice.target)
		for record in source_records(state):
			for field in ["id", "event_source", "source_id"]:
				if record.get(field) is String: positions.append(instruction_index(record[field]))
		for position in positions:
			if position is String or position == -1: continue
			var address := location(index.addresses, int(position))
			if address.is_empty(): continue
			var label: Dictionary = index.labels[address[0]]
			var reference: Array = address + [label.hash]
			var key := str(int(position))
			if label.has("layout"):
				var layout: Dictionary = layouts.get_or_add(address[0], {"hash": label.layout, "size": label.size, "positions": {}})
				var logical: int = label.positions.bsearch(int(position))
				if logical < label.positions.size() and label.positions[logical] == position: layout.positions[key] = logical
			if index.get("dialogue", {}).has(key): dialogue[key] = index.dialogue[key]
			if index.get("repeated", {}).has(key): repeated[key] = true
			# Portable JSON builds serialize dictionary keys as strings.
			var named_positions: Dictionary = index.get("named_positions", {})
			var name: String = named_positions.get(int(position), named_positions.get(key, ""))
			if index.has("anchors"):
				var anchor: String = index.anchors[int(position)]
				if label.anchors[anchor] == position: reference.append_array([anchor, label.flow_hash])
			if not name.is_empty():
				if reference.size() == 3: reference.append_array(["", ""])
				reference.append_array([name, index.named[name].signature])
			references[str(int(position))] = reference
		for frame in state.stack:
			if frame is int and index.get("return_signatures", {}).has(str(frame)):
				return_signatures[str(frame)] = index.return_signatures[str(frame)]
	data["resume"] = {"contract": index.contract, "references": references, "entry_label": entry_label}
	if index.has("contract_version"):
		data.resume["contract_version"] = index.contract_version
		data.resume["binding_hash"] = index.binding_hash
		data.resume["dialogue"] = dialogue
		if not repeated.is_empty(): data.resume["repeated"] = repeated
		data.resume["layouts"] = layouts
	if not return_signatures.is_empty(): data.resume["return_signatures"] = return_signatures

static func rebase(data: Dictionary, program: Dictionary, overrides: Dictionary, validate: Callable, assets: Dictionary, revision_index: Dictionary, refresh: Callable) -> bool:
	var index: Dictionary = program.get("continuations", {})
	var resume = data.get("resume")
	if index.is_empty() or not resume is Dictionary or not resume.get("references") is Dictionary:
		return false
	var identities = resume.get("dialogue", {})
	var layouts = resume.get("layouts", {})
	if not identities is Dictionary or not layouts is Dictionary or not resume.get("repeated", {}) is Dictionary: return false
	var contract = resume.get("contract")
	if not contract is String or contract != index.contract and contract not in index.get("legacy_contracts", []):
		return false
	if not data.get("state") is Dictionary or data.checkpoints.size() + data.future.size() > 10000: return false
	var entry_label = resume.get("entry_label", program.get("debug_launch", {}).get("label", "start"))
	if not entry_label is String: return false
	var entry := LabelAddresses.address(program.labels, overrides, entry_label)
	if entry < 0: entry = LabelAddresses.address(program.labels, overrides, "start")
	var old_returns = resume.get("return_signatures", {})
	if not old_returns is Dictionary: return false
	if not is_same(revision_index.get("program"), program):
		revision_index.clear()
		var instructions := StoryProgram.materialize(program)
		if instructions.is_empty(): return false
		var by_identity := {}
		for key in index.get("dialogue", {}):
			var identity: String = index.dialogue[key]
			by_identity[identity] = -1 if by_identity.has(identity) else int(key)
		revision_index.merge({"program": program, "instructions": instructions, "by_identity": by_identity,
			"dialogue": dialogue_positions(instructions, index.addresses), "returns": return_sites(instructions, index.addresses)})
	if revision_index.get("entry") != entry or revision_index.get("overrides") != overrides:
		revision_index["entry"] = entry
		revision_index["overrides"] = overrides.duplicate()
		revision_index["reachable"] = reachable_instructions(revision_index.instructions, program.labels, overrides, entry)
	var positions := {}
	for key in resume.references:
		var address = resume.references[key]
		if not key is String or not key.is_valid_int() or not address is Array or address.size() not in [3, 5, 7] or not address[0] is String or not position_valid(address[1]):
			return false
		if not address[2] is String or address[1] < 0: return false
		if address.size() >= 5 and (not address[3] is String or not address[4] is String): return false
		if address.size() == 7:
			if not address[5] is String or not address[6] is String: return false
			var marker: Dictionary = index.get("named", {}).get(address[5], {})
			if not marker.is_empty() and (marker.signature == address[6] or not resume.has("contract_version") and marker.get("legacy_signature") == address[6]):
				positions[key] = marker.index
			continue
		var label: Dictionary = index.labels.get(address[0], {})
		if label.is_empty(): continue
		if address.size() == 5 and address[4] == label.get("flow_hash"):
			var resolved: int = label.anchors.get(address[3], -1)
			if resolved >= 0:
				positions[key] = resolved
				continue
		if address[1] < label.size and address[2] == label.hash:
			positions[key] = int(label.start) + int(address[1])
			continue
		var layout = layouts.get(address[0])
		if not layout is Dictionary or not layout.get("positions") is Dictionary or layout.get("hash") != label.get("layout"): continue
		if layout.positions.has(key):
			var logical = layout.positions[key]
			if not position_valid(logical) or logical < 0 or logical >= label.positions.size(): return false
			positions[key] = label.positions[int(logical)]
		elif layout.get("size") == label.size and address[1] < label.size:
			# Audio and visual commands are not themselves logical successors.
			var current: int = label.start + int(address[1])
			if presentation_only(revision_index.instructions[current]): positions[key] = current
	var context := {"positions": positions, "references": resume.references, "reachable": revision_index.reachable, "dialogue": revision_index.dialogue,
		"returns": revision_index.returns, "old_returns": old_returns, "overrides": overrides, "instructions": revision_index.instructions,
		"labels": index.labels, "addresses": index.addresses, "assets": assets, "identities": identities, "repeated": resume.get("repeated", {}),
		"by_identity": revision_index.by_identity, "refresh": refresh, "versioned": resume.has("contract_version")}
	if not relocate_checkpoint(data.state, program, context) or not validate.call(data.state): return false
	for key in ["checkpoints", "future"]:
		var timeline := []
		var last_preserved := false
		for state in data[key]:
			last_preserved = relocate_checkpoint(state, program, context) and validate.call(state)
			if last_preserved: timeline.append(state)
		if key == "checkpoints" and not last_preserved: timeline.append(data.state.duplicate(true))
		data[key] = timeline
	var portraits := {}
	for state: Dictionary in [data.state] + data.checkpoints + data.future:
		var config = state.variables.get("config", {})
		if not config is Dictionary or not config.get("say_attributes_use_side_image", true): continue
		var prefix = config.get("side_image_prefix_tag", "side")
		if not prefix is String or not prefix.is_valid_identifier(): continue
		if not portraits.has(prefix):
			var images := {}
			for name: String in program.get("automatic_images", []):
				if name.begins_with(prefix + " "): images[name] = {}
			for name: String in program.get("images", {}):
				if name.begins_with(prefix + " "): images[name] = program.images[name]
			portraits[prefix] = images
		if not portraits[prefix].is_empty(): rebase_side_attributes(state, portraits[prefix], prefix)
	data.program_hash = program.hash
	return true

static func rebase_side_attributes(state: Dictionary, side_images: Dictionary, prefix: String) -> void:
	var remembered = state.get("character_attributes", {})
	if not remembered is Dictionary: return
	for key in remembered:
		if state.stage.sprites.has(key) or key == state.stage.get("background_tag"): continue
		if not remembered[key] is String: continue
		var attributes := ImageAttributes.words(remembered[key])
		if attributes.size() < 3: continue
		var tag := str(key)
		if tag.contains("::"): tag = tag.get_slice("::", 1)
		attributes[0] = tag
		var existing := ImageAttributes.side(side_images, prefix, attributes)
		if not existing.image.is_empty() or not existing.error.is_empty(): continue
		# Offstage dialogue stores unmatched requests before the older attributes.
		var prior := prefix + " " + " ".join(attributes)
		for attribute in attributes.slice(1):
			var choice := ImageAttributes.select(side_images, "%s %s %s" % [prefix, tag, attribute], prior, false)
			if choice.image.is_empty() or not choice.error.is_empty(): continue
			remembered[key] = choice.image.trim_prefix(prefix + " ")
			break

static func reachable_instructions(instructions: Array, labels: Dictionary, overrides: Dictionary, entry: int) -> Dictionary:
	var pending := [entry] if entry >= 0 else labels.values()
	var reached := {}
	var dynamic_entry := entry < 0
	while not pending.is_empty():
		var position: int = pending.pop_back()
		if position < 0 or position >= instructions.size() or reached.has(position): continue
		reached[position] = true
		var op: Dictionary = instructions[position]
		var falls_through := true
		match op.op:
			"return":
				falls_through = false
			"branch":
				for branch in op.branches:
					var condition: Dictionary = branch[0]
					var constant: bool = condition.get("type") == "Constant"
					if constant and not ValueOperations.truth(condition.value): continue
					pending.append(branch[1])
					if constant:
						falls_through = false
						break
			"menu":
				for choice in op.choices:
					var condition: Dictionary = choice.get("condition", {})
					var constant: bool = condition.get("type") == "Constant"
					if constant and not ValueOperations.truth(condition.value): continue
					pending.append(choice.target)
					if constant and not op.has("set"): falls_through = false
			"jump", "call":
				if op.target.get("type") == "Constant":
					pending.append(LabelAddresses.address(labels, overrides, literal_target(op)))
				elif not dynamic_entry:
					pending.append_array(labels.values())
					dynamic_entry = true
				falls_through = op.op == "call"
			"statement":
				# Native screen actions can transfer to labels from outside the script graph.
				if op.command == "call screen" and not dynamic_entry:
					pending.append_array(labels.values())
					dynamic_entry = true
		if falls_through: pending.append(op.next)
	return reached

static func dialogue_positions(instructions: Array, addresses: Array) -> Dictionary:
	var positions := {}
	for position in instructions.size():
		var op: Dictionary = instructions[position]
		if op.op != "say" or not op.interact: continue
		for field in ["story_id", "identifier"]:
			var identity = op.get(field)
			if identity is String and not identity.is_empty():
				var key := [field, identity]
				positions[key] = -1 if positions.has(key) else position
		var text_key := ["text", op.who, op.text]
		positions[text_key] = -1 if positions.has(text_key) else position
		var address := location(addresses, position)
		if not address.is_empty():
			var key := ["label", address[0], op.who, op.text]
			positions[key] = -1 if positions.has(key) else position
	return positions

static func return_sites(instructions: Array, addresses: Array) -> Dictionary:
	var by_position := {}
	var by_signature := {}
	var by_caller := {}
	for position in instructions.size():
		var op: Dictionary = instructions[position]
		if op.op != "call" or op.next < 0: continue
		var address := location(addresses, position)
		if address.is_empty(): continue
		var caller: String = address[0]
		var signature := fingerprint([caller, op.target, op.get("arguments", [])])
		by_signature[signature] = -1 if by_signature.has(signature) else op.next
		by_position[str(op.next)] = signature
		by_caller.get_or_add(caller, []).append(position)
	return {"by_position": by_position, "by_signature": by_signature, "by_caller": by_caller}

static func literal_target(op: Dictionary):
	var target = op.target.get("value") if op.target.get("type") == "Constant" else null
	if target is String and target.begins_with("."): target = op.get("global_label", "") + target
	return target

static func return_position(frame: int, callee: String, context: Dictionary) -> int:
	var key := str(frame)
	var saved: Array = context.references.get(key, [])
	if saved.size() == 7: return context.positions.get(key, -1)
	var signature = context.old_returns.get(key, "")
	var position: int = context.returns.by_signature.get(signature, -1) if signature is String else -1
	if not context.reachable.has(position): position = context.positions.get(key, -1)
	if context.reachable.has(position): return position
	var reference: Array = context.references.get(key, [])
	if reference.is_empty(): return -1
	var callers: Array = context.returns.by_caller.get(reference[0], [])
	var matches := []
	var dynamic_calls := []
	for call_position in callers:
		var op: Dictionary = context.instructions[call_position]
		if not context.reachable.has(call_position) or not context.reachable.has(op.next): continue
		var target = literal_target(op)
		if target is String and context.overrides.get(target, target) == callee: matches.append(op.next)
		elif op.target.get("type") != "Constant": dynamic_calls.append(op.next)
	if matches.size() == 1: return matches[0]
	return dynamic_calls[0] if matches.is_empty() and dynamic_calls.size() == 1 else -1

static func restore_return_stack(state: Dictionary, callee: String, program: Dictionary, context: Dictionary, positions: Dictionary) -> bool:
	if not state.get("stack") is Array: return false
	var scopes = state.get("dynamic_scopes", [])
	if not scopes is Array or not scopes.is_empty() and scopes.size() != state.stack.size() + 1: return false
	if not scopes.all(dynamic_order_valid): return false
	for index in range(state.stack.size() - 1, -1, -1):
		var frame = state.stack[index]
		if not frame is String and not position_valid(frame): return false
		var position := LabelAddresses.address(program.labels, context.overrides, frame) if frame is String else return_position(int(frame), callee, context)
		if position >= 0:
			if not frame is String: positions[str(int(frame))] = position
			var address := location(context.addresses, position)
			if not address.is_empty(): callee = address[0]
		elif frame != -1:
			if context.versioned: return false
			# An obsolete caller must not prevent resuming a reachable wait.
			state.stack.remove_at(index)
			if not scopes.is_empty():
				var removed: Dictionary = scopes.pop_at(index + 1)
				merge_dynamic_scope(scopes[index], removed)
	return true

static func dynamic_order_valid(scope) -> bool:
	if not scope is Dictionary: return false
	var positions := {}
	for entry in scope.values():
		if not entry is Dictionary: return false
		if not entry.has("order"): continue
		var position = entry.order
		if not position is int or position < 0 or position >= scope.size() or positions.has(position): return false
		positions[position] = true
	return true

static func ordered_dynamic_names(scope: Dictionary) -> Array:
	var names := scope.keys()
	var positions := {}
	# JSON sorts dictionary keys. Legacy saves have only their stored key order.
	for index in names.size():
		var name = names[index]
		positions[name] = scope[name].get("order", index)
	names.sort_custom(func(left, right): return positions[left] < positions[right])
	return names

static func merge_dynamic_scope(parent: Dictionary, child: Dictionary) -> void:
	for name in ordered_dynamic_names(child):
		if parent.has(name): continue
		var record: Dictionary = child[name].duplicate()
		record["order"] = parent.size()
		parent[name] = record

static func choice_source(choice: Dictionary) -> Dictionary:
	var source := choice.duplicate()
	for key in ["args", "kwargs", "choice_values", "selectable"]: source.erase(key)
	return source

static func choice_positions(wait: Dictionary, op: Dictionary) -> Dictionary:
	var positions := {}
	var start := 0
	for choice in branch_choices(wait):
		if not choice is Dictionary or not position_valid(choice.get("target")): return {}
		var source := choice_source(choice)
		var match_found := false
		for offset in range(start, op.choices.size()):
			var current: Dictionary = op.choices[offset].duplicate()
			var target = current.target # Preserve the numeric type used by the compiled choice.
			current.target = choice.target
			if current != source: continue
			positions[str(int(choice.target))] = target
			start = offset + 1
			match_found = true
			break
		if not match_found: return {}
	return positions

static func moved_cutscene_asset(wait: Dictionary, op: Dictionary, assets: Dictionary) -> String:
	if wait.get("op") != "video" or op.op != "invoke" or wait.get("target") != op.target: return ""
	var saved_call = wait.get("call")
	if not saved_call is Dictionary or saved_call.get("func") != op.call.func: return ""
	if Expressions.new().call_name(op.call.func) != "media.cutscene": return ""
	var saved_args = saved_call.get("args")
	if not saved_args is Array or saved_args.size() != 1 or op.call.args.size() != 1: return ""
	if not saved_args[0] is Dictionary or saved_args[0].get("type") != "Constant" or op.call.args[0].get("type") != "Constant": return ""
	var old_path = saved_args[0].get("value")
	var new_path = op.call.args[0].get("value")
	if not old_path is String or not new_path is String or old_path == new_path or wait.get("asset") != old_path: return ""
	var resolved := AssetCatalog.resolve(assets, new_path)
	return new_path if resolved.ends_with(".ogv") and AssetCatalog.resolve(assets, old_path) == resolved else ""

static func same_interaction(wait: Dictionary, op: Dictionary, assets: Dictionary) -> bool:
	if wait.get("native_call", false):
		return op.op == "invoke" and op.target == wait.get("target") \
			and (op.call == wait.get("call") or not moved_cutscene_asset(wait, op, assets).is_empty())
	match wait.get("op"):
		"screen", "pause":
			return op.op == "statement" and op.command == wait.get("command") and op.data == wait.get("data") and op.get("arguments") == wait.get("arguments")
		"transition":
			return op.op == "transition" and op.get("blocking", false) and op.expression == wait.get("expression")
		"menu":
			return op.op == "menu" and not branch_choices(wait).is_empty() and not choice_positions(wait, op).is_empty()
	return false

static func interaction_position(wait: Dictionary, reference: Array, context: Dictionary) -> int:
	# Explicit checkpoint versions remain authoritative for non-dialogue waits.
	if reference.is_empty() or reference.size() == 7: return -1
	var label: Dictionary = context.labels.get(reference[0], {})
	if label.is_empty(): return -1
	var found := -1
	for position in range(label.start, label.start + label.size):
		if not context.reachable.has(position) or not same_interaction(wait, context.instructions[position], context.assets): continue
		if found >= 0: return -1
		found = position
	return found

static func relocate_checkpoint(state: Dictionary, program: Dictionary, context: Dictionary) -> bool:
	if not state.get("waiting") is Dictionary or not state.waiting.get("id") is String: return false
	var wait: Dictionary = state.waiting
	var key := str(instruction_index(wait.id))
	var position: int = context.positions.get(key, -1)
	var reference: Array = context.references.get(key, [])
	if reference.size() == 7:
		if position < 0: return false
	elif wait.get("op") == "say":
		if not wait.get("who") is String or not wait.get("text") is String: return false
		var identity = context.identities.get(key, wait.get("story_id", ""))
		if not identity is String: return false
		var found: int = context.by_identity.get(identity, -1)
		if found < 0 and context.by_identity.has(identity): return false
		if found < 0:
			for field in ["story_id", "identifier"]:
				var saved = wait.get(field)
				if saved != null and not saved is String: return false
				if saved == null: continue
				var candidate: int = context.dialogue.get([field, saved], -1)
				if candidate < 0: continue
				# Auto-generated translation IDs can be reused by a different
				# occurrence of the same sentence after an insertion.
				if field == "identifier" and not program.get("dialogue_ids", {}).get(saved, {}).get("explicit", false): continue
				found = candidate
				break
		# A repeated line can become unique because the saved occurrence was
		# edited or removed. Do not jump to its surviving twin.
		if found < 0 and not context.repeated.has(key):
			var who = wait.who
			if who == "narrator" and program.characters.has("narrator"): who = ""
			if not reference.is_empty(): found = context.dialogue.get(["label", reference[0], who, wait.text], -1)
			if found < 0 and position < 0: found = context.dialogue.get(["text", who, wait.text], -1)
		if found >= 0: position = found
	elif position < 0:
		position = interaction_position(wait, reference, context)
	if not context.reachable.has(position): return false
	var instruction: Dictionary = context.instructions[position]
	var cutscene := moved_cutscene_asset(wait, instruction, context.assets)
	if not cutscene.is_empty():
		wait.asset = cutscene
		wait.call = instruction.call.duplicate(true)
	var positions := {}
	if not branch_choices(wait).is_empty():
		var op: Dictionary = context.instructions[position]
		if op.op != "menu": return false
		positions = choice_positions(wait, op)
		if positions.is_empty(): return false
	var address := location(context.addresses, position)
	var callee: String = address[0] if not address.is_empty() else ""
	if not restore_return_stack(state, callee, program, context, positions): return false
	for record in source_records(state):
		for field in ["id", "event_source", "source_id"]:
			if not record.get(field) is String: continue
			var old := instruction_index(record[field])
			if old < 0: continue
			var mapped: int = context.positions.get(str(old), -1)
			if mapped >= 0: record[field] = context.instructions[mapped].id
			elif field == "source_id": record.erase(field)
	if not rebase_state(state, program, positions, position): return false
	return context.refresh.call(state, instruction)

# Both live editing and save recovery operate on detached waits and stacks.
static func remap_wait(wait: Dictionary, stack: Array, op: Dictionary, positions: Dictionary) -> bool:
	for choice in branch_choices(wait):
		if not choice is Dictionary or not position_valid(choice.get("target")) or not positions.has(str(int(choice.target))): return false
		choice.target = positions[str(int(choice.target))]
	for i in stack.size():
		var frame = stack[i]
		if frame is String: continue
		if not position_valid(frame): return false
		if frame == -1: continue
		if not positions.has(str(int(frame))): return false
		stack[i] = positions[str(int(frame))]
	for key in ["id", "file", "line", "next"]: wait[key] = op[key]
	return true

static func rebase_state(state: Dictionary, program: Dictionary, positions: Dictionary, wait_position := -1) -> bool:
	if not state.get("waiting") is Dictionary or not state.get("stack") is Array or not state.get("history") is Array: return false
	var wait: Dictionary = state.waiting
	if not wait.get("id") is String: return false
	var previous: String = wait.id
	var index: int = wait_position if wait_position >= 0 else positions.get(str(instruction_index(previous)), -1)
	if index < 0: return false
	var op := StoryProgram.instruction(program, index)
	if op.is_empty(): return false
	if not remap_wait(wait, state.stack, op, positions): return false
	state.ip = op.next
	if wait.get("op") == "say" and (op.op != "say" or not op.interact): return false
	if state.get("nvl") is Array and not state.nvl.is_empty() and state.nvl.back() is Dictionary and state.nvl.back().get("id") == previous:
		state.nvl.back().id = op.id
	var reading = state.get("reading_state")
	if reading is Dictionary and reading.get("key") is String and reading.key.begins_with(previous + ":"):
		reading.key = str(op.id) + reading.key.substr(previous.length())
	if state.get("caption") is Dictionary and state.caption.get("id") == previous: state.caption.id = op.id
	for i in range(state.history.size() - 1, -1, -1):
		var entry = state.history[i]
		if entry is Dictionary and entry.get("id") == previous:
			state.history[i] = entry.duplicate()
			state.history[i].id = op.id
			break
	return true

static func position_valid(value) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and value >= -1 and value <= 2147483647 and value == int(value)

static func branch_choices(wait: Dictionary) -> Array:
	return wait.choices if wait.get("op") == "menu" and not wait.has("menu_request") and wait.get("choices") is Array else []

static func plain_dialogue(op: Dictionary) -> bool:
	var text = op.get("text")
	return (
		op.get("op") == "say" and op.get("interact", false) and op.get("who") != "extend" and not op.has("multiple")
		and op.get("identifier") is String and text is String and "[" not in text and "{" not in text
	)

static func movable_dialogue(op: Dictionary) -> bool:
	return plain_dialogue(op) and op.who.is_empty() and op.get("attributes", []).is_empty() \
		and not op.has("temporary_attributes") and not op.has("transition") and not op.get("transition_checkpoint", false)

static func instruction_index(identifier: String) -> int:
	var suffix := identifier.get_slice(":", identifier.get_slice_count(":") - 1)
	return suffix.to_int() if suffix.is_valid_int() else -1

static func source_site(index: Dictionary, identifier: String) -> Dictionary:
	var position := instruction_index(identifier)
	var address := location(index.get("addresses", []), position)
	if address.is_empty(): return {}
	var label: String = address[0]
	var anchors: Array = index.get("anchors", [])
	var anchor: String = anchors[position] if position < anchors.size() else ""
	return {"label": label, "anchor": anchor if index.labels[label].get("anchors", {}).get(anchor) == position else ""}
