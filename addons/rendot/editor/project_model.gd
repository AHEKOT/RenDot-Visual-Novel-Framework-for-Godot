@tool
extends RefCounted
## One game per Godot project.
const Config = preload("res://addons/rendot/runtime/game_config.gd")
const Document = preload("res://addons/rendot/language/source_document.gd")
const GameTheme = preload("res://addons/rendot/presentation/native_ui/game_theme.gd")
const TEXT_EXTENSIONS := "docks/filesystem/textfile_extensions"

static func enable_story_text_files(fallback := "txt,md,cfg,ini,log,json,yml,yaml,toml,xml,rpy") -> bool:
	var key := "editor_overrides/" + TEXT_EXTENSIONS
	var extensions := str(ProjectSettings.get_setting(key, fallback)).split(",", false)
	if Document.STORY_EXTENSION in extensions: return false
	extensions.append(Document.STORY_EXTENSION)
	ProjectSettings.set_setting(key, ",".join(extensions))
	return true

static func registration() -> String:
	return str(ProjectSettings.get_setting("rendot/game", ""))

static func registrations() -> Array:
	var current := registration()
	return [] if current.is_empty() else [current]

static func can_register(path: String) -> String:
	var current := registration()
	if not current.is_empty() and current != path:
		return "This Godot project already contains a game. Create a separate Godot project for another game."
	return ""

static func register_game(path: String, persist := true, import_result := {}) -> String:
	var error := can_register(path)
	if not error.is_empty(): return error
	var config: Resource = load(path)
	if config == null or config.get_script() != Config: return "Invalid game configuration: " + path
	var previous := {}
	for key in ["gui/theme/custom", "rendot/game", "internationalization/locale/include_text_server_data", "application/config/icon", "application/config/version", "rendot/story", "editor_overrides/" + TEXT_EXTENSIONS, "application/run/main_scene", "display/window/size/viewport_width", "display/window/size/viewport_height", "display/window/stretch/mode"]:
		previous[key] = ProjectSettings.get_setting(key)
	var theme_backup := ""
	# Selected screens also inherit this game's font in the standalone 2D editor.
	if config.settings != null and str(ProjectSettings.get_setting("gui/theme/custom", "")) in ["", config.gui_theme] and ResourceLoader.exists(config.gui_theme):
		var theme := ResourceLoader.load(config.gui_theme, "", ResourceLoader.CACHE_MODE_IGNORE) as Theme
		if theme != null and (theme.get_script() == null or theme.get_script() == GameTheme):
			theme.set_script(GameTheme)
			theme.set("game_settings", config.settings)
			theme_backup = config.gui_theme + ".rendot-previous-%d" % Time.get_ticks_usec()
			if DirAccess.copy_absolute(config.gui_theme, theme_backup) != OK: return "Cannot preserve game theme: " + config.gui_theme
			if ResourceSaver.save(theme, config.gui_theme) != OK:
				if DirAccess.rename_absolute(theme_backup, config.gui_theme) != OK: return "Cannot restore game theme. Original at " + theme_backup
				return "Cannot save game theme: " + config.gui_theme
			ProjectSettings.set_setting("gui/theme/custom", config.gui_theme)
	ProjectSettings.set_setting("rendot/game", path)
	ProjectSettings.set_setting("internationalization/locale/include_text_server_data", true)
	if not str(import_result.get("project_icon", "")).is_empty():
		ProjectSettings.set_setting("application/config/icon", import_result.project_icon)
	if import_result.has("project_version") or str(ProjectSettings.get_setting("application/config/version", "")).is_empty():
		ProjectSettings.set_setting("application/config/version", config.version)
	ProjectSettings.set_setting("rendot/story", config.entry_script)
	if config.entry_script.get_extension() == Document.STORY_EXTENSION: enable_story_text_files()
	ProjectSettings.set_setting("application/run/main_scene", config.main_scene)
	ProjectSettings.set_setting("display/window/size/viewport_width", int(config.design_size.x))
	ProjectSettings.set_setting("display/window/size/viewport_height", int(config.design_size.y))
	ProjectSettings.set_setting("display/window/stretch/mode", "canvas_items")
	var status := ProjectSettings.save() if persist else OK
	if status == OK:
		if not theme_backup.is_empty():
			DirAccess.remove_absolute(theme_backup)
			ResourceLoader.load(config.gui_theme, "", ResourceLoader.CACHE_MODE_REPLACE)
		return ""
	for key in previous: ProjectSettings.set_setting(key, previous[key])
	var message := "Cannot save project settings: " + error_string(status)
	if not theme_backup.is_empty() and DirAccess.rename_absolute(theme_backup, config.gui_theme) != OK:
		message += ". Cannot restore game theme. Original at " + theme_backup
	return message
