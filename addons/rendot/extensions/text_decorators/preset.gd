@tool
class_name RenDotTextDecoratorPreset
extends Resource

const Effect = preload("res://addons/rendot/extensions/text_decorators/effect_settings.gd")

@export var effects: Array[Effect] = []:
	set(value):
		for effect in effects:
			if effect != null and effect.changed.is_connected(emit_changed): effect.changed.disconnect(emit_changed)
		effects = value
		for effect in effects:
			if effect != null and not effect.changed.is_connected(emit_changed): effect.changed.connect(emit_changed)
		emit_changed()

func descriptors() -> Dictionary:
	var result := []
	for effect in effects:
		if effect == null: return {"error": "Assign every effect in the preset."}
		var descriptor := effect.descriptor()
		if descriptor.has("error"): return descriptor
		result.append(descriptor)
	if result.is_empty(): return {"error": "A decorator preset requires at least one effect."}
	return {"effects": result}
