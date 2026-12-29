@tool
extends RefCounted
## Pure image selection shared by show, dialogue and side-image resolution.
const FlowAttributes = preload("res://addons/rendot/extensions/vnccs_flow/attributes.gd")
const Profile = preload("res://addons/rendot/presentation/appearance_profile.gd")

static func words(image: String) -> Array:
	return Array(image.split(" ", false))

static func showing_prefix(shown: String, requested: String) -> bool:
	if shown.is_empty(): return false
	var attributes := words(requested).slice(1)
	return attributes == words(shown).slice(1, 1 + attributes.size())

static func flow_profile(images: Dictionary, tag: String) -> Dictionary:
	var entry = images.get(tag)
	if entry is Dictionary and entry.get("appearance") is Dictionary and entry.appearance.has("flow"): return entry.appearance
	return {}

static func appearance(images: Dictionary, image: String) -> Dictionary:
	var tag := image.get_slice(" ", 0)
	var profile := flow_profile(images, tag)
	if not profile.is_empty(): return {"name": tag, "profile": profile, "attributes": words(image).slice(1)}
	if images.has(image) and not images[image].has("appearance"): return {}
	var selected := ""
	for name in images:
		if images[name] is Dictionary and images[name].get("appearance") is Dictionary and (image == name or image.begins_with(str(name) + " ")) and str(name).length() > selected.length(): selected = name
	return {} if selected.is_empty() else {"name": selected, "profile": images[selected].appearance, "attributes": words(image.trim_prefix(selected))}

static func valid_appearance(images: Dictionary, image: String) -> bool:
	var record := appearance(images, image)
	if record.is_empty(): return true
	var choice := Profile.choose(record.profile, record.attributes, [])
	return choice.matches and choice.error.is_empty() and choice.attributes == record.attributes

static func changes(previous: Array, requested: Array) -> Dictionary:
	var optional := previous.duplicate()
	var required := []
	for attribute in requested:
		if str(attribute).begins_with("-"):
			optional.erase(str(attribute).substr(1))
			required.erase(str(attribute).substr(1))
		elif attribute not in required: required.append(attribute)
	return {"required": required, "optional": optional}

static func possible(images: Dictionary, requested: String) -> bool:
	var flow := flow_profile(images, requested.get_slice(" ", 0))
	if not flow.is_empty(): return FlowAttributes.choose(flow, [], words(requested).slice(1), false).matches
	if images.has(requested): return true
	var parts := words(requested)
	if parts.is_empty(): return false
	var tag: String = parts.pop_front()
	var required: Array = changes([], parts).required
	var removed := parts.filter(func(value): return str(value).begins_with("-") and str(value).substr(1) not in required).map(func(value): return str(value).substr(1))
	for name in images:
		var candidate := words(str(name))
		if candidate.is_empty() or candidate.pop_front() != tag: continue
		var profile = images[name].get("appearance") if images[name] is Dictionary else null
		if profile is Dictionary and candidate.all(func(value): return value in required):
			var choice := Profile.choose(profile, required.filter(func(value): return value not in candidate), [])
			if choice.matches: return true
		if required.all(func(value): return value in candidate) and not removed.any(func(value): return value in candidate): return true
	return false

static func select(images: Dictionary, requested: String, current := "", report_ambiguity := true) -> Dictionary:
	var parts := words(requested)
	if parts.is_empty(): return {"image": requested, "known": false, "error": ""}
	var tag: String = parts.pop_front()
	var previous := words(current)
	if not previous.is_empty(): previous.pop_front()
	var flow := flow_profile(images, tag)
	if not flow.is_empty():
		var choice := FlowAttributes.choose(flow, previous, parts)
		var selected := " ".join([tag] + choice.attributes) if choice.matches else ""
		return {"image": selected, "known": true, "error": choice.error, "motions": choice.get("motions", [])}
	if images.has(requested) and not images[requested].has("appearance"): return {"image": requested, "known": true, "error": ""}
	var attributes := changes(previous, parts)
	var candidates := []
	var maximum := -1
	var known := false
	for name in images:
		var candidate := words(str(name))
		if candidate.is_empty() or candidate.pop_front() != tag: continue
		known = true
		if not candidate.all(func(value): return value in attributes.required or value in attributes.optional): continue
		var profile = images[name].get("appearance") if images[name] is Dictionary else null
		var canonical: String = str(name)
		if profile is Dictionary:
			var choice := Profile.choose(profile, attributes.required.filter(func(value): return value not in candidate), attributes.optional.filter(func(value): return value not in candidate))
			if not choice.error.is_empty(): return {"image": "", "known": true, "error": choice.error}
			if not choice.matches: continue
			candidate.append_array(choice.attributes)
			canonical = tag + (" " + " ".join(candidate) if not candidate.is_empty() else "")
		elif not attributes.required.all(func(value): return value in candidate): continue
		if candidate.size() > maximum: maximum = candidate.size(); candidates = [canonical]
		elif candidate.size() == maximum and canonical not in candidates: candidates.append(canonical)
	if candidates.size() == 1: return {"image": candidates[0], "known": known, "error": ""}
	var error := ""
	if candidates.size() > 1 and report_ambiguity:
		candidates.sort()
		error = "Ambiguous image attributes: " + requested + ". Candidates: " + ", ".join(candidates)
	return {"image": "", "known": known, "error": error}

static func side(images: Dictionary, prefix: String, attributes: Array) -> Dictionary:
	var candidates := []
	var maximum := -1
	for name in images:
		var parts := words(str(name))
		if parts.is_empty() or parts.pop_front() != prefix or not parts.all(func(value): return value in attributes): continue
		var canonical: String = str(name)
		var profile = images[name].get("appearance") if images[name] is Dictionary else null
		if profile is Dictionary:
			var choice := Profile.choose(profile, attributes.filter(func(value): return value not in parts and value in profile.attributes), [])
			if not choice.error.is_empty(): return {"image": "", "error": choice.error}
			parts.append_array(choice.attributes)
			canonical = prefix + " " + " ".join(parts)
		# The speaker tag is required. Other attributes only refine the choice.
		if attributes.is_empty() or attributes[0] not in parts: continue
		if parts.size() > maximum: maximum = parts.size(); candidates = [canonical]
		elif parts.size() == maximum and canonical not in candidates: candidates.append(canonical)
	return {"image": candidates[0] if candidates.size() == 1 else "", "error": ""}

# Unlike show, a query may complete a partial name with a unique registered variant.
static func check_attributes(images: Dictionary, attributes: Array) -> Dictionary:
	for name: String in images:
		if " " in name: continue
		var flow := flow_profile(images, name)
		if flow.is_empty(): continue
		var choice := FlowAttributes.choose(flow, [], attributes, false)
		return {"value": attributes if choice.matches else null}
	var negative := attributes.filter(func(item): return item.begins_with("-"))
	var required := attributes.filter(func(item): return not item.begins_with("-"))
	var candidates := []
	for name in images:
		var fixed := words(name).slice(1)
		var remaining := required.filter(func(item): return item not in fixed)
		var profile = images[name].get("appearance")
		if profile is Dictionary:
			var selection := Profile.choose(profile, remaining, [])
			if not selection.error.is_empty(): return {"error": selection.error}
			if not selection.matches: continue
			fixed.append_array(remaining)
		elif not remaining.is_empty(): continue
		if not negative.any(func(item): return item.substr(1) in fixed): candidates.append(fixed)
	for candidate in candidates:
		if candidate.size() == required.size(): return {"value": candidate + negative}
	return {"value": candidates[0] + negative if candidates.size() == 1 else null}

# Keep consecutive groups in declaration order, with alphabetical choices per group.
static func profile_sequence(profile: Dictionary, filters: Array) -> Array:
	var groups := {}
	var banned := {}
	for group in profile.groups:
		var members: Array = profile.groups[group]
		var active := members.filter(func(item): return item in filters)
		for member in members:
			groups[member] = group
			if active.size() > 1 or (not active.is_empty() and member != active[0]): banned[member] = true
	var result := []
	var batch := []
	var previous = null
	for item in profile.attributes:
		var group = groups.get(item)
		if previous != group:
			batch.sort()
			result.append_array(batch)
			batch.clear()
			previous = group
		if not banned.has(item): batch.append(item)
	batch.sort()
	if profile.has("motion_names"):
		batch.append_array(profile.motion_names.keys())
		batch.append_array(["still", "null"])
	return result + batch

static func ordered_attributes(images: Dictionary, filters: Array, sort_key: Callable) -> Dictionary:
	var positions := {}
	var counts := {}
	var sequences := []
	var names := {}
	for name in images:
		var sequence := words(name).slice(1)
		var profile = images[name].get("appearance")
		if profile is Dictionary:
			sequence.append_array(profile_sequence(profile, filters.filter(func(item): return item not in sequence)))
		if not filters.all(func(item): return item in sequence): continue
		for item in sequence: names[item] = true
		if profile is Dictionary: sequences.append(sequence)
		else:
			for index in sequence.size():
				var item = sequence[index]
				positions[item] = positions.get(item, 0) + index
				counts[item] = counts.get(item, 0) + 1
	if not sort_key.is_valid(): return {"value": names.keys()}
	var keys := {}
	var numeric = null
	for item in names:
		var value = sort_key.call(item)
		var number := value is int or value is float
		if (not number and not value is String) or (value is float and not is_finite(value)) or (numeric != null and number != numeric):
			return {"error": "Image attribute keys must be all numbers or all strings."}
		numeric = number
		keys[item] = value
	var less := func(a, b): return a < b if keys[a] == keys[b] else keys[a] < keys[b]
	# Across profiles, resolve conflicting orders by taking the fewest outstanding predecessors.
	var after := {}
	for sequence in sequences:
		var prior := {}
		for item in sequence:
			after.get_or_add(item, {}).merge(prior)
			prior[item] = true
			positions.erase(item)
	var result := []
	while not after.is_empty():
		var ready := []
		var minimum := names.size() + 1
		for item in after:
			if after[item].size() < minimum:
				minimum = after[item].size()
				ready.clear()
			if after[item].size() == minimum: ready.append(item)
		for item in ready: after.erase(item)
		for pending in after.values():
			for item in ready: pending.erase(item)
		ready.sort_custom(less)
		result.append_array(ready)
	var ordinary := positions.keys()
	for item in ordinary: positions[item] = floori(float(positions[item]) / counts[item])
	ordinary.sort_custom(func(a, b): return less.call(a, b) if positions[a] == positions[b] else positions[a] < positions[b])
	return {"value": result + ordinary}
