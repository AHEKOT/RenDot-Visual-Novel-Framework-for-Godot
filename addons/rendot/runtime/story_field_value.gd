extends Resource
## Read a detached value as of the last completed story transaction.

const StoryMethod = preload("res://addons/rendot/runtime/story_method.gd")

var path: String
var present: bool:
	get: return _present
var value: Variant:
	get: return StoryMethod.detach(_value)

var _present := false
var _value: Variant

func _init(field_path := "") -> void:
	path = field_path

func root_key() -> String:
	return "persistent" if path.begins_with("persistent.") else path

func update_from(snapshot: Dictionary) -> void:
	var values: Dictionary = snapshot.get("persistent", {}) if path.begins_with("persistent.") else snapshot
	var key := path.trim_prefix("persistent.")
	var next_present := values.has(key)
	var next_value: Variant = values.get(key)
	if _present == next_present and typeof(_value) == typeof(next_value) and _value == next_value: return
	_present = next_present
	_value = StoryMethod.detach(next_value)
	emit_changed()
