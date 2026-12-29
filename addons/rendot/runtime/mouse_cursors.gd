@tool
class_name RenDotMouseCursors
extends Resource
## Named hardware cursor animations for a standalone game.
@export var frames: SpriteFrames
## Pixel offsets from the top left, in SpriteFrames order. Missing tracks use zero.
@export var hotspots: Dictionary[StringName, PackedVector2Array] = {}
## Both zero for the entire year, otherwise a recurring date in local time.
@export_range(0, 12) var month := 0
@export_range(0, 31) var day := 0

func active(date: Dictionary) -> bool:
	return month == 0 and day == 0 or month == date.month and day == date.day

func hotspot(track: StringName, index: int) -> Vector2:
	if not hotspots.has(track) or index >= hotspots[track].size(): return Vector2.ZERO
	return hotspots[track][index]

func problem() -> String:
	if month or day:
		if month < 1 or month > 12 or day < 1 or day > [31,29,31,30,31,30,31,31,30,31,30,31][month-1]:
			return "Cursor date requires a valid month and day."
	if frames == null or not frames.has_animation(&"default"): return "A default cursor is required."
	for key in hotspots:
		if not frames.has_animation(key) or hotspots[key].size() != frames.get_frame_count(key):
			return "Cursor hotspots must match the frame count for " + str(key)
	for track in frames.get_animation_names():
		if not frames.get_frame_count(track): return "Empty cursor animation: " + track
		for i in frames.get_frame_count(track):
			var texture := frames.get_frame_texture(track, i)
			var label := "%s cursor frame %d" % [track, i+1]
			if texture == null or texture.get_width() < 1 or texture.get_height() < 1: return label + " needs a texture."
			if texture.get_width() > 256 or texture.get_height() > 256: return label + " exceeds 256 × 256 pixels."
			var point := hotspot(track, i)
			if not point.is_finite() or point != point.floor() or not Rect2(Vector2.ZERO, texture.get_size()).has_point(point):
				return label + " needs a hotspot inside the texture."
	return ""
