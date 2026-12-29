extends RefCounted
## Retain recently used textures within an estimated decoded-memory budget.
## Godot's resource lookup alone does not retain a texture after its last user exits.
var budget_bytes := 256 * 1024 * 1024
var retained_bytes := 0
var entries := {}
var order: Array[String] = []
var hits := 0
var misses := 0
var pending: Array[String] = []
var prediction: Array[String] = []
var next_request := 0

func prefetch(paths: Array[String]) -> void:
	prediction = paths.duplicate()
	next_request = 0
	continue_prefetch()

func continue_prefetch() -> void:
	if budget_bytes <= 0 or OS.has_feature("web") and not OS.has_feature("threads"): return
	# Visit each request once per interaction, even for a wildcard larger than the cache.
	while next_request < prediction.size() and pending.size() < 2:
		var path := prediction[next_request]
		next_request += 1
		if entries.has(path) or path in pending: continue
		if ResourceLoader.load_threaded_request(path, "Texture2D") == OK: pending.append(path)

func loading_any(paths: Array[String]) -> bool:
	for path in pending:
		if path in paths and ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			return true
	return false

func poll() -> void:
	for path in pending.duplicate():
		var status := ResourceLoader.load_threaded_get_status(path)
		if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS: continue
		pending.erase(path)
		if status != ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			retain(path, ResourceLoader.load_threaded_get(path))

func fetch(path: String) -> Resource:
	trim()
	if entries.has(path):
		hits += 1
		order.erase(path)
		order.append(path)
		return entries[path].texture
	misses += 1
	var resource: Resource
	if path in pending:
		resource = ResourceLoader.load_threaded_get(path)
		pending.erase(path)
	else: resource = ResourceLoader.load(path)
	return retain(path, resource)

func retain(path: String, resource: Resource) -> Resource:
	if not resource is Texture2D: return resource
	# Use uncompressed RGBA plus mipmaps as a conservative retention estimate.
	var bytes := ceili(float(resource.get_width()) * resource.get_height() * 4.0 * 4.0 / 3.0)
	if bytes > budget_bytes or budget_bytes <= 0: return resource
	entries[path] = {"texture": resource, "bytes": bytes}
	order.append(path)
	retained_bytes += bytes
	trim()
	return resource

func trim() -> void:
	while not order.is_empty() and retained_bytes > maxi(0, budget_bytes):
		evict(order.front())

func evict(path: String) -> void:
	if not entries.has(path): return
	retained_bytes -= int(entries[path].bytes)
	entries.erase(path)
	order.erase(path)

static func collect_variants(path: String, affected: Dictionary, visited: Dictionary) -> bool:
	if affected.has(path): return true
	if visited.has(path): return false
	visited[path] = true
	if not ResourceLoader.exists(path): return false
	for dependency in ResourceLoader.get_dependencies(path):
		# Godot reports external resources as paths or UID::type::fallback records.
		var parts := dependency.split("::")
		var child := parts[0]
		if child.begins_with("uid://"):
			var uid := ResourceUID.text_to_id(child)
			child = ResourceUID.get_id_path(uid) if ResourceUID.has_id(uid) else parts[-1]
		if collect_variants(child, affected, visited): affected[path] = true
	return affected.has(path)

func invalidate(path: String) -> void:
	# Finish only matching threaded jobs so a later poll cannot reinsert old pixels.
	var affected := {path: true}
	var visited := {}
	for key: String in order + pending:
		if not collect_variants(key, affected, visited): continue
		if key in pending:
			pending.erase(key)
			if ResourceLoader.load_threaded_get_status(key) != ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
				ResourceLoader.load_threaded_get(key)
		evict(key)
	# A visible control can keep an old resource alive. Remove its loader binding
	# so the next read starts from defaults, even for properties omitted on disk.
	for key in affected:
		var old := ResourceLoader.get_cached_ref(key)
		if old is Texture2D: old.resource_path = ""

static func release_pending(paths: Array[String]) -> void:
	# Match each request with a get without blocking scene teardown.
	var tree := Engine.get_main_loop() as SceneTree
	while not paths.is_empty():
		for path in paths.duplicate():
			var status := ResourceLoader.load_threaded_get_status(path)
			if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS and tree != null: continue
			if status != ResourceLoader.THREAD_LOAD_INVALID_RESOURCE: ResourceLoader.load_threaded_get(path)
			paths.erase(path)
		if not paths.is_empty(): await tree.process_frame

func clear() -> void:
	if not pending.is_empty(): release_pending(pending.duplicate())
	pending.clear()
	prediction.clear()
	next_request = 0
	entries.clear()
	order.clear()
	retained_bytes = 0
