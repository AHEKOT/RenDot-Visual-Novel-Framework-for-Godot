extends RefCounted
## Source actions that need project-supplied infrastructure. No implicit Ren'Py service access.
const CALLS := {"UploadSync": "rendot.sync.upload", "DownloadSync": "rendot.sync.download"}
var player

static func available(name: String, extensions: Array) -> bool:
	for extension in extensions:
		if CALLS.get(name, "") in extension.call_names(): return true
	return false

func perform(action: Dictionary) -> void:
	if not available(action.constructor, player.vm.extensions):
		player.notice("Cloud synchronization is not configured.")
		return
	if not action.args.is_empty() or not action.kwargs.is_empty():
		player.vm.abort("Synchronization action arguments require an explicit native provider contract.")
		return
	var result: Dictionary = player.vm.call_adapter(CALLS[action.constructor], [], {})
	if not result.get("handled", false): player.vm.abort("The registered synchronization provider did not handle the request.")
	player.process_screen_events()
	player.flush_persistent()
