@tool
class_name RenDotTextDecorators
extends Resource

const Preset = preload("res://addons/rendot/extensions/text_decorators/preset.gd")
const Syntax = preload("res://addons/rendot/extensions/text_decorators/syntax.gd")

@export var presets: Dictionary[String, Preset] = {}
## Assign fonts shared by chaos effects. An empty list uses the bundled fonts.
@export var chaos_fonts: Array[Font] = []
## Disabled chaos effects keep a single style sample.
@export var animate_chaos := false

func resolve(name: String) -> Dictionary:
	var preset: Preset = presets.get(name)
	if preset == null: return {"error": "Unknown text decorator preset: " + name}
	return preset.descriptors()

func errors() -> PackedStringArray:
	var problems := PackedStringArray()
	for name in presets:
		if not name.is_valid_ascii_identifier() or name in Syntax.KINETIC_DEFAULTS or name in ["with", "id", "nointeract"]:
			problems.append("Use a unique RenDot identifier for the text decorator preset: " + name)
			continue
		var resolved := resolve(name)
		if resolved.has("error"): problems.append(name + ": " + resolved.error)
	return problems
