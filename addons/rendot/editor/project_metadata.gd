@tool
extends RefCounted
## Keep project identity in native Godot settings and game identity in GameConfig.
const Config = preload("res://addons/rendot/runtime/game_config.gd")
const PREFIX := "application/config/"

static func value(config: Config, key: String) -> String:
	if key in ["title", "author"]: return str(config.get(key)) if config != null else ""
	var setting := str(ProjectSettings.get_setting(PREFIX + key, ""))
	if key == "version" and setting.is_empty() and config != null: return config.version
	return setting

static func save_changes(config: Config, changes: Dictionary) -> String:
	var old_project_values := {}
	var game_values := {}
	var project_values := changes.duplicate()
	if config != null:
		if not changes.has("version") and str(ProjectSettings.get_setting(PREFIX + "version", "")).is_empty():
			project_values["version"] = config.version
		for key in ["title", "version", "author"]:
			if changes.has(key) and config.get(key) != changes[key]: game_values[key] = config.get(key)
	project_values.erase("title")
	project_values.erase("author")
	if project_values.has("name") and project_values.name != value(config, "name"):
		pin_user_directory(project_values)
	for key in game_values: config.set(key, changes[key])
	if not game_values.is_empty():
		var error := ResourceSaver.save(config)
		if error != OK:
			for key in game_values: config.set(key, game_values[key])
			return "Unable to save the game configuration: " + error_string(error)
	if project_values.is_empty(): return ""
	for key in project_values:
		var path := PREFIX + str(key)
		old_project_values[path] = ProjectSettings.get_setting(path)
		var setting = project_values[key]
		ProjectSettings.set_setting(path, null if setting is String and setting.is_empty() and key.contains(".") else setting)
	var error := ProjectSettings.save()
	if error == OK: return ""
	for path in old_project_values: ProjectSettings.set_setting(path, old_project_values[path])
	for key in game_values: config.set(key, game_values[key])
	var rollback := ResourceSaver.save(config) if not game_values.is_empty() else OK
	var message := "Unable to save Godot project settings: " + error_string(error)
	if rollback != OK: message += ". Unable to restore the previous game configuration: " + error_string(rollback)
	return message

static func pin_user_directory(settings: Dictionary) -> void:
	var custom: bool = ProjectSettings.get_setting(PREFIX + "use_custom_user_dir", false)
	var directory := str(ProjectSettings.get_setting(PREFIX + "custom_user_dir_name", ""))
	if custom and not directory.is_empty(): return
	var name := OS.get_user_data_dir().get_file().replace("..", "-")
	if custom:
		settings["custom_user_dir_name"] = name
		return
	# Match the platform-specific casing of Godot's existing data directory.
	settings["use_custom_user_dir"] = true
	settings["custom_user_dir_name"] = "godot/app_userdata/" + name
	settings["custom_user_dir_name.windows"] = "Godot/app_userdata/" + name
	settings["custom_user_dir_name.macos"] = "Godot/app_userdata/" + name
