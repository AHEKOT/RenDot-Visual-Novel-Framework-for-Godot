extends "res://addons/rendot/runtime/storage.gd"
## One memory-only profile per replay. Use the same numeric codec, merge
## policies and service calls as the game without touching a reader's files.
const Stores = preload("res://addons/rendot/runtime/shared_profiles.gd")
const Profile = preload("res://addons/rendot/runtime/persistent_profile.gd")
const ALBUM := "org.paper.album"
var payload := ""

func lock_profile() -> String:
	return ""

func unlock_profile() -> void:
	pass

func read(_name: String, validate := Callable()) -> Dictionary:
	if payload.is_empty(): return {}
	var decoded := decode_text(payload, validate)
	if not decoded.ok:
		last_error = decoded.error
		return {}
	return decoded.data

func write(_name: String, data: Dictionary, validate := Callable()) -> Error:
	var encoded := JSON.stringify(data, "", true, true)
	if not decode_text(encoded, validate).ok: return ERR_INVALID_DATA
	payload = encoded
	return OK

static func keep_best(older, newer, _current):
	return maxi(older if older != null else 0, newer if newer != null else 0)

func flush(values: Dictionary, _explicit: bool, fields: RefCounted) -> String:
	return fields.commit(self, values)

func prepare(vm: RefCounted, task: String) -> String:
	if task == "publish":
		return vm.profiles.open(ALBUM, false, self)
	if task == "read":
		var previous := Stores.new()
		var issue := previous.open(ALBUM, true, self)
		if not issue.is_empty(): return issue
		var staged := previous.invoke("storage.shared_set", [ALBUM, "stamp", "daisy"], {}, false)
		if staged.has("error"): return staged.error
		issue = previous.save_on_quit()
		if not issue.is_empty(): return issue
		return vm.profiles.open(ALBUM, true, self)
	if task == "best":
		write("persistent", Profile.encode({"best":8}), Profile.decode)
		vm.register_persistent_merge("best", keep_best)
	vm.profiles.writer = flush.bind(vm.profiles.local)
	return ""

