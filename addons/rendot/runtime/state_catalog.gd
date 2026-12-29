@tool
class_name RenDotStateCatalog
extends Resource
## Serializable new-game, profile and initialization data used by the story.
const Field = preload("res://addons/rendot/runtime/state_field.gd")

@export var fields: Array[Field] = []
@export var new_game: Dictionary[String, Variant] = {}
@export var profile: Dictionary[String, Variant] = {}
@export var constants: Dictionary[String, Variant] = {}
@export_storage var initialization_order := {}

func field_values() -> Dictionary:
	var groups := {"new_game": new_game.duplicate(), "profile": profile.duplicate(), "constants": constants.duplicate()}
	var schema := {}
	var errors := PackedStringArray()
	for field in fields:
		if field == null or not field.key.is_valid_identifier() or field.lifetime not in Field.Lifetime.values():
			errors.append("State fields require a name and a valid lifetime.")
			continue
		var group: Dictionary = groups[Field.GROUPS[field.lifetime]]
		var path := field.path()
		var contract := field.contract()
		if group.has(field.key) or schema.has(path) or field.value_type not in Field.VALUE_TYPES or not Field.accepts(contract, field.default_value):
			errors.append("Invalid or duplicate typed state field: " + path)
			continue
		group[field.key] = field.default_value
		schema[path] = contract
	return {"groups": groups, "schema": schema, "errors": errors}
