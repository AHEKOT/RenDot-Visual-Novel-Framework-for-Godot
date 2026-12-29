@tool
extends RefCounted
## Movie declarations and inline displayables share one normalized playlist.
const FIELDS := ["play", "channel", "loop", "size", "image", "start_image", "side_mask", "oversample", "keep_last_frame", "group"]
const ADAPT := {
	"mask": "Pack luminance beside the color frames in one video and set side_mask=True.",
	"mask_channel": "Pack the mask beside the color frames and remove the independent mask channel.",
	"play_callback": "Use a play list, a loop filename or a registered native scene for custom playback.",
}

static func normalize(options: Dictionary) -> Dictionary:
	for key in ADAPT:
		if options.get(key) not in [null, false]: return {"error":ADAPT[key]}
	if options.get("crop") != null: return {"error":"Movie crop requires a native scene."}
	var files: Array = options.play.duplicate() if options.get("play") is Array else [options.get("play")]
	if files.is_empty(): return {"error":"Movie needs at least one video path."}
	var repeat = options.get("loop", true)
	var restart := -1
	if repeat is String:
		restart = files.size()
		files.append(repeat)
	elif not repeat is bool: return {"error":"Use a Boolean loop or a video path to repeat after the introduction."}
	elif repeat: restart = 0
	for file in files:
		if not file is String or file.is_empty() or "[" in file:
			return {"error":"Movie needs a video path or list of paths. Use a native scene for channel-only playback."}
	var channel = options.get("channel", "movie")
	if not channel is String or channel.is_empty(): return {"error":"Movie channel requires a nonempty name."}
	var group = options.get("group")
	if group != null and not group is String: return {"error":"Movie group must be a name or None."}
	for key in ["side_mask","keep_last_frame"]:
		if not options.get(key, false) is bool: return {"error":"Movie " + key + " requires a Boolean."}
	var scale = options.get("oversample")
	if scale == null: scale = 1.0
	if not (scale is float or scale is int) or not is_finite(float(scale)) or scale < 1:
		return {"error":"Movie oversample must be a finite number of at least one."}
	var size = options.get("size")
	if size != null and (not size is Array or size.size() != 2 or not size.all(func(n): return (n is int or n is float) and is_finite(n) and n > 0)):
		return {"error":"Movie size must be a pair of positive pixel dimensions."}
	return {"play":files.front(), "queue":files.slice(1), "restart":restart, "loop":restart == 0 and files.size() == 1,
		"channel":channel, "side_mask":options.get("side_mask",false), "oversample":float(scale),
		"keep_last_frame":options.get("keep_last_frame",false), "group":group if group != null else ""}

