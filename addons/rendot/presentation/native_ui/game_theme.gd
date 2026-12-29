@tool
extends Theme
## Use the game's bundled default in the 2D editor and standalone game.
const Settings = preload("res://addons/rendot/runtime/playback_settings.gd")
@export_storage var game_settings: Settings:
	set(value):
		if game_settings != null and game_settings.changed.is_connected(refresh_font): game_settings.changed.disconnect(refresh_font)
		game_settings = value
		settings_path = value.resource_path if value != null and not value.is_built_in() else ""
		if game_settings != null:
			game_settings.changed.connect(refresh_font)
			refresh_font()

# Godot reads the project theme before the editor has imported the font files.
# The registration owns the settings resource. Resolve its path after the first scan.
@export_storage var settings_path := "":
	set(value):
		settings_path = value
		if value.is_empty() or game_settings != null and game_settings.resource_path == value: return
		if Engine.is_editor_hint(): bind_settings.call_deferred(value)
		else: bind_settings(value)

func bind_settings(path: String) -> void:
	if Engine.is_editor_hint() and Engine.has_singleton("EditorInterface"):
		var filesystem = Engine.get_singleton("EditorInterface").get_resource_filesystem()
		if filesystem != null and filesystem.is_scanning(): await filesystem.filesystem_changed
	if settings_path == path and ResourceLoader.exists(path):
		game_settings = load(path) as Settings

func refresh_font() -> void:
	default_font = game_settings.game_font()

func _validate_property(property: Dictionary) -> void:
	if property.name == "default_font" or property.name == "game_settings" and not settings_path.is_empty(): property.usage = PROPERTY_USAGE_NONE
