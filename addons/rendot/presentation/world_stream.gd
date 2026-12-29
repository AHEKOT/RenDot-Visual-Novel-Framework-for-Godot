@tool
extends RefCounted
## One cache per player. Keep speculative loads separate from the frame barrier.
const Textures = preload("res://addons/rendot/presentation/texture_cache.gd")

var pending: Array[String] = []
var ready := {}
var wanted: Array[String] = []
var script_paths := {}
var pending_scripts := {}
var worlds := {}:
	set(value):
		worlds = value
		script_paths.clear()
		for info in worlds.values():
			if info.has("path") and info.has("root_script"):
				script_paths[info.path] = info.root_script

func paths(id: String, image: String, cues := {}) -> Array[String]:
	var data: Dictionary = worlds.get(id, {})
	var view: Dictionary = data.get("views", {}).get(image, {})
	var result: Array[String] = []
	if data.has("path"): result.append(data.path)
	var keys: Array = Array(view.get("preload", [])).duplicate()
	if view.has("region"): keys.push_front(view.region)
	var resources: Dictionary = data.get("view_resources", {})
	var key_name: String = view.get("resource", view.get("camera", ""))
	if resources.has(key_name): result.append(resources[key_name])
	for cue in cues.values():
		keys.append_array(data.get("routes", {}).get(cue.clip, []))
	for key in keys:
		var path: String = data.get("regions", {}).get(key, resources.get(key, ""))
		if not path.is_empty() and path not in result: result.append(path)
	return result

func prefetch(paths_to_keep: Array[String]) -> void:
	wanted = paths_to_keep.duplicate()
	for path in ready.keys():
		if path not in wanted: ready.erase(path)
	request(paths_to_keep)

func request(paths_to_load: Array[String]) -> void:
	for path in paths_to_load:
		if path not in wanted: wanted.append(path)
		if path in pending or path in ready: continue
		# Compile scene scripts on the main thread. Loading a new GDScript on
		# a worker can strand its references when the scene is released.
		var script: Resource = load(script_paths[path]) if script_paths.has(path) else null
		if ResourceLoader.load_threaded_request(path) == OK:
			pending.append(path)
			if script: pending_scripts[path] = script

func poll() -> void:
	for i in range(pending.size() - 1, -1, -1):
		var path := pending[i]
		if ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS: continue
		var resource := ResourceLoader.load_threaded_get(path)
		if path in wanted and resource: ready[path] = resource
		pending.remove_at(i)
		pending_scripts.erase(path)

func loading(required: Array[String]) -> bool:
	poll()
	for path in required:
		if path in pending: return true
	return false

func fetch(path: String) -> Resource:
	if path in ready: return ready[path]
	if path in pending:
		pending.erase(path)
		var resource := ResourceLoader.load_threaded_get(path)
		pending_scripts.erase(path)
		return resource
	return ResourceLoader.load(path)

func clear() -> void:
	Textures.release_pending(pending.duplicate())
	pending.clear()
	pending_scripts.clear()
	ready.clear()
	worlds = {}
	wanted.clear()
