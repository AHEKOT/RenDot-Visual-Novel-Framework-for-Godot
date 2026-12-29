@tool
class_name RenDotAchievement
extends Resource

@export var id := ""
@export var title := ""
@export_multiline var description := ""
@export var icon: Texture2D
@export var locked_icon: Texture2D
@export var hidden := false
@export var locked_title := "Hidden achievement"
@export_multiline var locked_description := ""
@export_range(1, 2147483647, 1) var target := 1
## Automatically grant this achievement once all listed IDs are unlocked.
@export var requires: PackedStringArray = []
## Published Steamworks API names.
@export var steam_achievement := ""
@export var steam_stat := ""
