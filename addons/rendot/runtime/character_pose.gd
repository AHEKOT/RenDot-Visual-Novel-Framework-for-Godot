@tool
class_name RenDotCharacterPose
extends Resource
## An optional authored name for a sprite with an arbitrary filename.
@export var attributes := ""
@export_file("*.png", "*.jpg", "*.jpeg", "*.webp", "*.svg", "*.bmp") var texture: String
