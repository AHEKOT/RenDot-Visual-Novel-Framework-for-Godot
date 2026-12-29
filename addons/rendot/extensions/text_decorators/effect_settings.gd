@tool
class_name RenDotTextDecoratorEffect
extends Resource

const Syntax = preload("res://addons/rendot/extensions/text_decorators/syntax.gd")

@export var effect := "shake":
	set(value):
		effect = value
		notify_property_list_changed()
		emit_changed()

@export var range := 5.0:
	set(value):
		range = value
		emit_changed()
@export var amplitude := 20.0:
	set(value):
		amplitude = value
		emit_changed()
@export var period := 4.0:
	set(value):
		period = value
		emit_changed()
@export var speed := 1.0:
	set(value):
		speed = value
		emit_changed()
@export var offset := 0:
	set(value):
		offset = value
		emit_changed()
@export var duration := 5.0:
	set(value):
		duration = value
		emit_changed()
@export var distance := 100.0:
	set(value):
		distance = value
		emit_changed()
@export var degrees_per_second := 400.0:
	set(value):
		degrees_per_second = value
		emit_changed()
@export var alternate := "":
	set(value):
		alternate = value
		emit_changed()
@export var interval := 0.5:
	set(value):
		interval = value
		emit_changed()
@export var radius := 150.0:
	set(value):
		radius = value
		emit_changed()
@export var strength := 3.0:
	set(value):
		strength = value
		emit_changed()

@export_storage var visual_parameters: Dictionary = {}

func _validate_property(property: Dictionary) -> void:
	if property.name == "effect":
		property.hint = PROPERTY_HINT_ENUM
		property.hint_string = ",".join(Syntax.DEFAULTS.keys())
	if property.name in ["range", "amplitude", "period", "speed", "offset", "duration", "distance", "degrees_per_second", "alternate", "interval", "radius", "strength"] and not Syntax.DEFAULTS.get(effect, {}).has(property.name):
		property.usage &= ~PROPERTY_USAGE_EDITOR

func _get_property_list() -> Array[Dictionary]:
	var properties: Array[Dictionary] = []
	var defaults: Dictionary = Syntax.VisualStyle.DEFAULTS.get(effect, {})
	for key in defaults:
		var type := TYPE_COLOR if key in Syntax.VisualStyle.COLOR_FIELDS else typeof(defaults[key])
		var property := {"name": key, "type": type, "usage": PROPERTY_USAGE_EDITOR}
		if Syntax.VisualStyle.BOUNDS.has(key):
			var limits: Vector2 = Syntax.VisualStyle.BOUNDS[key]
			property.merge({"hint": PROPERTY_HINT_RANGE, "hint_string": "%s,%s,%s" % [limits.x, limits.y, 1 if type == TYPE_INT else 0.01]})
		properties.append(property)
	return properties

func _get(property: StringName):
	var defaults: Dictionary = Syntax.VisualStyle.DEFAULTS.get(effect, {})
	if not defaults.has(String(property)): return null
	var value = visual_parameters.get(effect, {}).get(String(property), defaults[String(property)])
	return Color.html(value) if property in Syntax.VisualStyle.COLOR_FIELDS else value

func _set(property: StringName, value) -> bool:
	var key := String(property)
	var defaults: Dictionary = Syntax.VisualStyle.DEFAULTS.get(effect, {})
	if not defaults.has(key): return false
	var options: Dictionary = visual_parameters.get_or_add(effect, {})
	options[key] = "#" + value.to_html() if value is Color else value
	emit_changed()
	return true

func _property_can_revert(property: StringName) -> bool:
	return Syntax.VisualStyle.DEFAULTS.get(effect, {}).has(String(property))

func _property_get_revert(property: StringName):
	var value = Syntax.VisualStyle.DEFAULTS[effect][String(property)]
	return Color.html(value) if property in Syntax.VisualStyle.COLOR_FIELDS else value

func descriptor() -> Dictionary:
	if effect in Syntax.VisualStyle.DEFAULTS:
		return Syntax.descriptor(effect, visual_parameters.get(effect, {}))
	var values := {}
	for key in Syntax.DEFAULTS.get(effect, {}): values[key] = get(key)
	return Syntax.descriptor(effect, values)
