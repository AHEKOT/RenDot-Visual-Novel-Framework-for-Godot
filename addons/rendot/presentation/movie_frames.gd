@tool
extends RefCounted
## One handoff cache per player. Hold a live texture by reference, then copy
## the final image only if its decoder is about to go away.
var recent := {}

func receive(group: String) -> Texture2D:
	if group.is_empty() or not recent.has(group): return null
	var frame: Dictionary = recent[group]
	if Engine.get_process_frames() - frame.at > 1: return null
	var source = frame.source.get_ref()
	return source.capture_texture() if source else frame.get("texture")

func remember(group: String, view: VideoStreamPlayer) -> void:
	if group.is_empty(): return
	var frame: Dictionary = recent.get_or_add(group, {})
	if not frame.has("source") or frame.source.get_ref() != view:
		frame.clear()
		frame.source = weakref(view)
	frame.at = Engine.get_process_frames()

func leaving(group: String, view: VideoStreamPlayer) -> void:
	if group.is_empty() or not recent.has(group): return
	var frame: Dictionary = recent[group]
	if frame.source.get_ref() != view: return
	if Engine.get_process_frames() - frame.at <= 1:
		frame.texture = view.capture_texture()
		frame.source = WeakRef.new()
	else: recent.erase(group)

func expire() -> void:
	for name in recent.keys():
		if Engine.get_process_frames() - recent[name].at > 1: recent.erase(name)

