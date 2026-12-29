@tool
class_name RenDotCharacterDefinition
extends Resource

const Pose = preload("res://addons/rendot/runtime/character_pose.gd")

## Short identifier used for this speaker in dialogue.
@export var alias := "":
	set(value):
		alias = value
		emit_changed()
## Name shown above this speaker's dialogue.
@export var display_name := ""
## Color of the speaker’s name in dialogue. Reset to use the inherited or default color.
@export var name_color := ""
@export_storage var name_color_keyword := "color"
## Dialogue shows one line at a time. NVL groups lines in a text window.
@export_enum("Dialogue", "NVL") var dialogue_mode := 0
## Optional stage name for show, hide and dialogue expressions. New characters default to their alias.
@export var image_tag := "":
	set(value):
		image_tag = value
		emit_changed()

@export_group("Advanced")
## Copy dialogue settings from this speaker alias. Local values override inherited ones.
@export var inherit_settings_from := "":
	set(value):
		inherit_settings_from = value
		notify_property_list_changed()
## Use the parent speaker's display name. Turn off to supply a different name or leave it blank.
@export var use_parent_name := false:
	set(value):
		use_parent_name = value
		notify_property_list_changed()
## Identifier used for per-speaker voice playback.
@export var voice_tag := ""
## Extra source dialogue options, for example what_size or what_prefix.
@export var dialogue_style_overrides: Dictionary[String, Variant] = {}
## Set only to choose a different folder under this game's sprites directory.
@export_dir var custom_sprite_folder := "":
	set(value):
		custom_sprite_folder = value
		emit_changed()
## Optional story names for individual textures, for example happy for sprite1.png.
@export var sprite_name_overrides: Array[Pose] = []

func stage_tag() -> String:
	return alias if image_tag.is_empty() else image_tag

func _validate_property(property: Dictionary) -> void:
	if property.name == "use_parent_name" and inherit_settings_from.is_empty():
		property.usage &= ~PROPERTY_USAGE_EDITOR
	if property.name == "display_name" and not inherit_settings_from.is_empty() and use_parent_name:
		property.usage &= ~PROPERTY_USAGE_EDITOR


# Read previously saved native entries when the Inspector field names change.
func _set(property: StringName, value: Variant) -> bool:
	match property:
		"story_id": alias = value
		"base_character": inherit_settings_from = value
		"inherit_display_name": use_parent_name = value
		"properties": dialogue_style_overrides.assign(value)
		"sprite_folder": custom_sprite_folder = value
		"poses": sprite_name_overrides.assign(value)
		_: return false
	return true
