extends Control
## A still key changes the drawing, and a separate discrete size key keeps
## its bottom edge on the stage. Seek through the project's own frame player.
const Frames = preload("res://addons/rendot/presentation/frame_animation.gd")
var art := TextureRect.new()
var animation := Animation.new()
var frames := Frames.new()

func prepare(spec: Dictionary, pictures: Dictionary, area: Vector2) -> String:
	size = area
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	add_child(art)
	art.add_child(frames)
	animation.length = 1.2
	for path in [^".:texture", ^".:size"]:
		var index := animation.add_track(Animation.TYPE_VALUE)
		animation.track_set_path(index, path)
		animation.value_track_set_update_mode(index, Animation.UPDATE_DISCRETE)
	var names := [spec.target.first, spec.get("pose", spec.target.last)]
	for i in names.size():
		if not pictures.has(names[i]): return "Unknown texture " + names[i]
		var dimensions := Vector2.ONE * 560.0
		if i == 1 and spec.has("size"):
			var pair := str(spec.size).trim_prefix("(").trim_suffix(")").split(",")
			dimensions = Vector2(float(pair[0]), float(pair[1]))
		animation.track_insert_key(0, 0.55 * i, pictures[names[i]])
		animation.track_insert_key(1, 0.55 * i, dimensions)
	var library := AnimationLibrary.new()
	if library.add_animation(frames.clip, animation) != OK: return "Cannot add the frame animation."
	if frames.add_animation_library("", library) != OK: return "Cannot add the animation library."
	return ""

func _ready() -> void:
	sample(0.0)

func sample(seconds: float) -> void:
	frames.make_preview(seconds)
	art.position = (size - art.size) * Vector2(0.5, 1.0)
