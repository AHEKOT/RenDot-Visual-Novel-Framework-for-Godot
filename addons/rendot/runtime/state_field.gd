@tool
class_name RenDotStateField
extends Resource
## Inspector declaration for one typed story variable.

enum Lifetime { NEW_GAME, PROFILE, CONSTANT }
const GROUPS := ["new_game", "profile", "constants"]
const VALUE_TYPES := [TYPE_NIL, TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_STRING, TYPE_DICTIONARY, TYPE_ARRAY]

@export var key := ""
@export var lifetime := Lifetime.NEW_GAME
@export_enum("Any:0", "Boolean:1", "Integer:2", "Float:3", "String:4", "Dictionary:27", "Array:28") var value_type: int = TYPE_NIL
@export var nullable := false
@export var default_value: Variant = null

func path() -> String:
	return "persistent." + key if lifetime == Lifetime.PROFILE else key

func contract() -> Dictionary:
	return {"type": value_type, "nullable": nullable}

static func accepts(schema: Dictionary, value: Variant) -> bool:
	return int(schema.type) == TYPE_NIL or (bool(schema.nullable) if value == null else typeof(value) == int(schema.type))
