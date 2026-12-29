@tool
class_name RenDotDecoratedLabel
extends RichTextLabel
## RichTextLabel for native scenes and previews. Decorators can wrap Godot BBCode.

const Decorators = preload("res://addons/rendot/extensions/text_decorators/text_decorators.gd")
const Settings = Decorators.Settings
const Preset = Settings.Preset

@export_multiline var decorated_text := "":
	set(value):
		decorated_text = value
		if is_inside_tree(): refresh()
@export var decorators: Settings:
	set(value):
		decorators = value
		if is_inside_tree(): refresh()
@export var preset: Preset:
	set(value):
		if preset != null and preset.changed.is_connected(refresh): preset.changed.disconnect(refresh)
		preset = value
		if preset != null: preset.changed.connect(refresh)
		if is_inside_tree(): refresh()

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func _ready() -> void:
	bbcode_enabled = true
	refresh()

func refresh() -> void:
	var renderer := Decorators.new(decorators)
	var source := decorated_text
	if preset != null:
		var resolved := preset.descriptors()
		if resolved.has("error"):
			tooltip_text = resolved.error
			text = decorated_text
			return
		var map := Settings.new()
		map.chaos_fonts = renderer.settings.chaos_fonts
		map.animate_chaos = renderer.settings.animate_chaos
		map.presets["sample"] = preset
		renderer.settings = map
		source = "{decorate sample}" + source + "{/decorate}"
	tooltip_text = ""
	text = renderer.rich_text(source, self)
