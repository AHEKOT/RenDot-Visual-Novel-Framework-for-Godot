extends RefCounted
## Preserve shared collections within the rollback-owned store and screen scopes.

var collections := {}
var references := {}
var detached_paths := []

func capture(roots: Dictionary, detached: Array) -> Dictionary:
	if collections.is_empty() or detached != detached_paths or not same_collections(roots, collections):
		detached_paths = detached
		references = {}
		collections = collect(roots, [], {})
	return references.duplicate()

static func same_collections(value, entry: Dictionary) -> bool:
	if entry.value != null and not is_same(value, entry.value): return false
	if not entry.has("children"): return true
	var children: Dictionary = entry.children
	var count := 0
	for key in range(value.size()) if value is Array else value.keys():
		var child = value[key]
		if not (child is Array or child is Dictionary): continue
		if not children.has(key) or not same_collections(child, children[key]): return false
		count += 1
	return count == children.size()

static func collection_keys(value) -> Array:
	if value is Array: return range(value.size())
	var keys: Array = value.keys()
	# JSON reads StringName keys back as Strings.
	keys.sort_custom(func(left, right): return str(left) < str(right))
	return keys

func collect(value, path: Array, seen: Dictionary) -> Dictionary:
	# Never insert bookkeeping objects into the live store. Hashes narrow the
	# search only. Equal but distinct containers must remain independent.
	var entry := {"value": null if path.is_empty() or path in detached_paths else value}
	var bucket: Array = seen.get_or_add(hash(value), [])
	for prior: Array in bucket:
		if is_same(prior[0], value):
			references[JSON.stringify(path)] = JSON.stringify(prior[1])
			return entry
	var children := {}
	for key in collection_keys(value):
		var child = value[key]
		if child is Array or child is Dictionary: children[key] = collect(child, path + [key], seen)
	bucket.append([value, path])
	entry["children"] = children
	return entry

static func restore(roots: Dictionary, references) -> bool:
	if not references is Dictionary: return false
	if references.is_empty(): return true
	var pending: Dictionary = references.duplicate()
	var ready := {}
	for target in pending:
		var source = pending[target]
		if not target is String or not source is String: return false
		ready[source] = null
	return link_children(roots, [], pending, ready) and pending.is_empty()

static func link_children(value, path: Array, pending: Dictionary, ready: Dictionary) -> bool:
	for key in collection_keys(value):
		var child = value[key]
		if not (child is Dictionary or child is Array): continue
		var child_path := path + [key]
		var address := JSON.stringify(child_path)
		if pending.has(address):
			var original = ready.get(pending[address])
			if typeof(original) != typeof(child) or original != child: return false
			value[key] = original
			pending.erase(address)
		else:
			if not link_children(child, child_path, pending, ready): return false
			# Only completed subtrees are eligible sources, so links cannot create cycles.
			if ready.has(address): ready[address] = child
	return true
