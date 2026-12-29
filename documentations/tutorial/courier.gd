extends TextureRect
## The same PackedScene can be registered under several stage names.
@export var poses: Dictionary[String, Texture2D] = {}

func apply_stage_image(image: String) -> String:
	if not poses.has(image): return "Unknown pose " + image
	texture = poses[image]
	return ""
