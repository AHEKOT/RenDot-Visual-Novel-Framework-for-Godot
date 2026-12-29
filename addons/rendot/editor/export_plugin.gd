@tool
extends EditorExportPlugin
## Compile the current game and include its data in the native Godot export.
const Model = preload("res://addons/rendot/editor/project_model.gd")
const Config = preload("res://addons/rendot/runtime/game_config.gd")
const Service = preload("res://addons/rendot/editor/project_service.gd")
const NativeCatalogs = preload("res://addons/rendot/editor/native_catalogs.gd")
const ProgramPlayer = preload("res://addons/rendot/runtime/program_player.gd")
const AUTHORING_FILES := ["project.json", "aliases/worlds.tres", "build/assets.json", "build/import-report.json", "build/report.json", Service.STORY_DEPENDENCIES, Service.StoryBindings.FILE_NAME]

var setup_in_progress: Callable
var source_edits: Callable
var included := {}
var excluded := {}
var exclude_patterns := PackedStringArray()
var include_patterns := PackedStringArray()
var game_root := ""
var module_root := ""
var export_failed := false
var package_path := ""
var previous_outputs := {}
var protect_package := false
var block_executable := false
var block_app := false
var blocked_destination := false
var export_build_result := {}

# Godot sorts export plugins by name. Skip authoring scripts before GDScript turns them into .gdc files.
func _get_name() -> String: return "0RenDotGameData"

func _export_begin(_features: PackedStringArray, _debug: bool, destination: String, _flags: int) -> void:
	included.clear()
	excluded.clear()
	export_failed = false
	export_build_result.clear()
	var extension := destination.get_extension().to_lower()
	var archive := extension in ["pck", "zip", "apk", "aab", "ipa"]
	var platform := get_export_platform().get_os_name()
	block_executable = not archive and platform in ["Linux", "Windows"]
	block_app = extension == "app" and platform == "macOS"
	package_path = ProjectSettings.globalize_path(destination) if archive or block_executable or block_app else ""
	previous_outputs.clear()
	protect_package = false
	blocked_destination = false
	game_root = ""
	module_root = ""
	if not package_path.is_empty():
		var paths := [package_path]
		if block_app: paths.append(package_path.get_basename() + ".command")
		for path: String in paths:
			var recovery := restore_interrupted_output(path)
			if not recovery.is_empty():
				get_export_platform().add_message(EditorExportPlatform.EXPORT_MESSAGE_ERROR, "RenDot", recovery)
				export_failed = true
				return
	var registration := Model.registration()
	if registration.is_empty():
		var main_path := ResourceUID.ensure_path(str(ProjectSettings.get_setting("application/run/main_scene", "")))
		if not main_path.is_empty() and ResourceLoader.exists(main_path, "PackedScene"):
			var main := ResourceLoader.load(main_path, "PackedScene") as PackedScene
			if main != null and NativeCatalogs.script_derives(NativeCatalogs.actor_script(main.get_state()), ProgramPlayer):
				report_error("Register the RenDot game before exporting.")
		return
	var config := load(registration) as Config
	if config == null:
		report_error("Invalid game registration: " + registration)
		return
	var root := registration.get_base_dir()
	game_root = root
	for file in AUTHORING_FILES: excluded[root.path_join(file)] = true
	var preset := get_export_preset()
	include_patterns = preset.get_include_filter().split(",", false)
	exclude_patterns = preset.get_exclude_filter().split(",", false)
	for index in exclude_patterns.size(): exclude_patterns[index] = exclude_patterns[index].strip_edges()
	var files: Array[String] = [config.compiled_program, config.translation_path]
	if files.any(preset_excludes):
		report_error("Export preset excludes required data: " + ", ".join(files.filter(preset_excludes)))
		return
	if setup_in_progress.is_valid() and setup_in_progress.call():
		report_error("Wait for RenDot project setup to finish.")
		return
	EditorInterface.get_script_editor().save_all_scripts()
	var edits: Dictionary = source_edits.call(config) if source_edits.is_valid() else {}
	var service := Service.new()
	var lock_failure = service.with_build_writer(collect_game_data.bind(service, registration, config, edits, files, preset))
	if lock_failure is Dictionary: report_error(lock_failure.message)

func collect_game_data(service: Service, registration: String, config: Config, edits: Dictionary,
		files: Array[String], preset: EditorExportPreset) -> void:
	var root := registration.get_base_dir()
	var result := service.build_for_export(registration, edits)
	export_build_result = result
	if not result.get("runnable", false):
		var message: String = result.message
		if result.has("report"): message += " Report: " + root.path_join("build/report.json")
		report_error(message)
		return
	var localization_warnings: int = result.report.get("localization_warnings", 0)
	if localization_warnings > 0:
		get_export_platform().add_message(EditorExportPlatform.EXPORT_MESSAGE_WARNING, "RenDot",
			"%d localization warnings. Review %s." % [localization_warnings, root.path_join("build/report.json")])
	var selected := preset.get_export_filter() in [EditorExportPreset.EXPORT_SELECTED_SCENES, EditorExportPreset.EXPORT_SELECTED_RESOURCES]
	var registered := PackedStringArray([registration, config.main_scene])
	# Generated extensions are subresources. Godot does not list the external
	# script they extend in the registration's resource dependencies.
	for extension in config.native_extensions:
		var script: Script = extension
		while script != null and script.is_built_in(): script = script.get_base_script()
		if script != null and script.resource_path not in registered: registered.append(script.resource_path)
	# Scenes loaded by the story can have scripts with their own preloads.
	if selected:
		var graph_path := root.path_join(Service.STORY_DEPENDENCIES)
		if not FileAccess.file_exists(graph_path):
			report_error("Cannot read the compiled story dependencies.")
			return
		for dependency in ResourceLoader.get_dependencies(graph_path):
			registered.append(native_dependency_path(dependency))
	elif not exclude_patterns.is_empty():
		registered.append_array(PackedStringArray(service.required_story_dependencies))
	for option in config.deferred_translation_index.values(): registered.append(option.path)
	if not exclude_patterns.is_empty():
		var main_path := str(preset.get_project_setting("application/run/main_scene"))
		include_script_dependencies(PackedStringArray([main_path]), registered, true)
		if export_failed: return
	if selected:
		include_script_dependencies(preset.get_files_to_export(), registered)
		if export_failed: return
	if config.compiled_program.get_extension() == "res":
		module_root = config.compiled_program.get_basename().path_join("modules")
		var program := Service.StoryProgram.load_resource(config.compiled_program)
		if program != null:
			for path in program.module_paths:
				if require_export_path(path): files.append(path)
	var assets: Dictionary = Service.asset_index(config, root, true).assets
	for image in Service.StoryProgram.read(config.compiled_program, true).get("images", {}).values():
		for reference in preload("res://addons/rendot/editor/native_composition_import.gd").references(image.get("composition", {}), true):
			var path := Service.Catalog.resolve(assets, reference)
			var source := path + ".rendot-source"
			if path.get_extension().to_lower() != "svg" or included.has(source): continue
			if not require_export_path(path) or not require_export_path(source): continue
			add_file(source, FileAccess.get_file_as_bytes(path), false)
			included[source] = true
	for file in files:
		if file.is_empty() or included.has(file) or excluded.has(file): continue
		if not FileAccess.file_exists(file):
			report_error("Missing required data: " + file)
			continue
		add_file(file, FileAccess.get_file_as_bytes(file), false)
		included[file] = true

func include_script_dependencies(roots: PackedStringArray, registered: PackedStringArray, validate_only := false) -> void:
	for property in ProjectSettings.get_property_list():
		if property.name.begins_with("autoload/"):
			roots.append(str(ProjectSettings.get_setting(property.name)).trim_prefix("*"))
	var native := {}
	for path in roots: collect_native_dependencies(ResourceUID.ensure_path(path), native)
	var dependencies := native.duplicate()
	# An embedding scene can read both paths at runtime. Only the preset roots
	# and their static dependencies are already packaged by Godot.
	for path in registered: collect_native_dependencies(ResourceUID.ensure_path(path), dependencies)
	# The project theme can be referenced only by project settings.
	var theme := ResourceUID.ensure_path(str(get_export_preset().get_project_setting("gui/theme/custom")))
	if not theme.is_empty() and require_export_path(theme): collect_native_dependencies(theme, dependencies)
	var pending := dependencies.keys()
	# Godot's resource dependency list omits GDScript preloads and script inheritance.
	# Consume comments and other strings so example code does not become a dependency.
	var load_calls := "preload|load"
	var references := RegEx.create_from_string(
		"(?m)(?:^\\h*extends\\h+|(?:\\bResourceLoader\\.|(?<![.\\w]))(?:" + load_calls + ")\\s*\\(\\s*)([\"'])([^\\r\\n]+?)\\1"
		+ "|#[^\\r\\n]*|(?s:\"{3}.*?\"{3}|'{3}.*?'{3})|\"(?:\\\\.|[^\"\\\\])*\"|'(?:\\\\.|[^'\\\\])*'"
	)
	while not pending.is_empty():
		var path: String = pending.pop_back()
		if path.get_extension() != "gd": continue
		var source := FileAccess.get_file_as_string(path)
		var rewritten := false
		var matches := references.search_all(source)
		matches.reverse()
		for reference in matches:
			var literal := reference.get_string(2).c_unescape()
			if literal.is_empty(): continue
			var target := ResourceUID.ensure_path(literal) if literal.begins_with("uid://") or literal.is_absolute_path() else path.get_base_dir().path_join(literal).simplify_path()
			if not target.begins_with("res://") or not ResourceLoader.exists(target): continue
			var added := {}
			collect_native_dependencies(target, dependencies, added)
			pending.append_array(added.keys())
			if not validate_only and literal.begins_with("uid://") and not native.has(target):
				source = source.substr(0, reference.get_start(2)) + target.c_escape() + source.substr(reference.get_end(2))
				rewritten = true
		if rewritten and require_export_path(path):
			add_file(path, source.to_utf8_buffer(), false)
			included[path] = true
	for path in dependencies:
		if validate_only:
			if not require_export_path(path): break
		elif not native.has(path): include_media(path)

func collect_native_dependencies(path: String, collected: Dictionary, added := {}) -> void:
	if path.is_empty() or collected.has(path) or authoring_only(path): return
	collected[path] = true
	added[path] = true
	for dependency in ResourceLoader.get_dependencies(path):
		collect_native_dependencies(native_dependency_path(dependency), collected, added)

static func native_dependency_path(dependency: String) -> String:
	var sections := dependency.split("::")
	var uid := ResourceUID.text_to_id(sections[0]) if sections[0].begins_with("uid://") else ResourceUID.INVALID_ID
	return ResourceUID.get_id_path(uid) if ResourceUID.has_id(uid) else sections[-1]

func include_media(path: String) -> void:
	if included.has(path) or not require_export_path(path): return
	var metadata := ConfigFile.new()
	var sidecar := path + ".import"
	if not FileAccess.file_exists(sidecar):
		add_media_bytes(path)
		if FileAccess.file_exists(path + ".uid"): add_media_bytes(path + ".uid")
		return
	if not require_export_path(sidecar): return
	if metadata.load(sidecar) != OK or not metadata.has_section("remap"):
		report_error("Invalid import metadata for story media: " + path)
		return
	# Godot loads .import remaps in a PCK. Texture imports can have multiple
	# device-format variants. Keep each remap and the artifact it references.
	var dependencies: Array = Array(metadata.get_value("deps", "dest_files", []))
	for key in metadata.get_section_keys("remap"):
		if key == "path" or key.begins_with("path."):
			dependencies.append(metadata.get_value("remap", key))
	for resource in dependencies:
		if not resource is String or not resource.begins_with("res://.godot/imported/") or ".." in resource.split("/"):
			report_error("Invalid imported media destination: " + str(resource))
			return
		add_media_bytes(resource)
	for section in metadata.get_sections():
		if section != "remap": metadata.erase_section(section)
	add_file(sidecar, metadata.encode_to_text().to_utf8_buffer(), false)
	included[sidecar] = true
	included[path] = true

func add_media_bytes(path: String) -> void:
	if included.has(path) or not require_export_path(path): return
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		report_error("Missing export media: " + path)
		return
	add_file(path, file.get_buffer(file.get_length()), false)
	included[path] = true

func preset_excludes(path: String) -> bool:
	if path.is_empty(): return false
	var relative := path.trim_prefix("res://")
	for pattern in exclude_patterns:
		if path.matchn(pattern) or relative.matchn(pattern): return true
	return false

func require_export_path(path: String) -> bool:
	if not preset_excludes(path): return true
	report_error("Export preset excludes required data: " + path)
	return false

func report_error(message: String) -> void:
	get_export_platform().add_message(EditorExportPlatform.EXPORT_MESSAGE_ERROR, "RenDot", message)
	if export_failed: return
	export_failed = true
	if package_path.is_empty(): return
	if not block_app and DirAccess.dir_exists_absolute(package_path): return
	if not preserve_output(package_path): return
	protect_package = true
	var status := OK
	# A plugin error alone can leave --export-pack with exit code zero.
	# Reserve the failed target until _export_end restores the prior output.
	var block_pack := "--export-pack" in OS.get_cmdline_args() and package_path.get_extension().to_lower() in ["pck", "zip"]
	if block_pack:
		status = DirAccess.make_dir_absolute(package_path)
	elif block_executable:
		# PC exporters copy the executable before writing its companion PCK.
		status = DirAccess.make_dir_recursive_absolute(package_path)
	elif block_app:
		var launcher := package_path.get_basename() + ".command"
		if not DirAccess.dir_exists_absolute(launcher): preserve_output(launcher)
		var blocker := FileAccess.open(package_path, FileAccess.WRITE)
		if blocker == null: status = FileAccess.get_open_error()
		else: blocker.close()
	blocked_destination = (block_pack or block_executable or block_app) and status == OK
	if status != OK:
		get_export_platform().add_message(EditorExportPlatform.EXPORT_MESSAGE_ERROR, "RenDot", "Cannot block the failed export: " + error_string(status))

static func recovery_path(path: String) -> String:
	return "res://.godot/rendot-export-" + path.sha256_text() + ".json"

static func restore_interrupted_output(path: String) -> String:
	var journal := recovery_path(path)
	if not FileAccess.file_exists(journal): return ""
	var record := Service.read_json(journal)
	var suffix := str(record.get("suffix", ""))
	if suffix.length() != 32 or not suffix.is_valid_hex_number(): return "Invalid export recovery record: " + journal
	var backup := path + ".rendot-" + suffix
	if FileAccess.file_exists(backup) or DirAccess.dir_exists_absolute(backup):
		if FileAccess.file_exists(path) or DirAccess.dir_exists_absolute(path):
			# The destination may have been edited after the interruption.
			var partial := backup + ".incomplete"
			if FileAccess.file_exists(partial) or DirAccess.dir_exists_absolute(partial) or DirAccess.rename_absolute(path, partial) != OK:
				return "Cannot preserve the interrupted export. The earlier output is at " + backup
			push_warning("Preserved the interrupted export at " + partial)
		if DirAccess.rename_absolute(backup, path) != OK: return "Restore the earlier export from " + backup
	return "" if DirAccess.remove_absolute(journal) == OK else "Cannot finish export recovery: " + journal

func preserve_output(path: String) -> bool:
	var directory := DirAccess.open(path.get_base_dir())
	if not FileAccess.file_exists(path) and not DirAccess.dir_exists_absolute(path) and (directory == null or not directory.is_link(path.get_file())):
		return true
	var suffix := Crypto.new().generate_random_bytes(16).hex_encode()
	var backup := path + ".rendot-" + suffix
	var journal := recovery_path(path)
	var status := preload("res://addons/rendot/runtime/file_output.gd").publish(journal, JSON.stringify({"suffix": suffix}).to_utf8_buffer())
	if status != OK:
		get_export_platform().add_message(EditorExportPlatform.EXPORT_MESSAGE_ERROR, "RenDot", "Cannot prepare recovery for " + path)
		return false
	# Renaming keeps the original entry even when there is no room for a copy.
	status = DirAccess.rename_absolute(path, backup)
	if status != OK:
		DirAccess.remove_absolute(journal)
		get_export_platform().add_message(EditorExportPlatform.EXPORT_MESSAGE_ERROR, "RenDot", "Cannot preserve " + path + ": " + error_string(status))
		return false
	previous_outputs[path] = backup
	return true

func authoring_only(path: String) -> bool:
	if path.begins_with("res://addons/rendot/editor/"): return true
	if path in ["res://addons/rendot/language/native_compiler.gd", "res://addons/rendot/extensions/text_decorators/inspector_preview.gd"]: return true
	if path.begins_with("res://addons/rendot/extensions/localization_mcp/"): return true
	if path.begins_with("res://addons/rendot/extensions/development_mcp/"): return true
	if path.begins_with("res://addons/rendot/extensions/vnccs_flow/editor/"): return true
	if path.begins_with("res://addons/rendot/extensions/vnccs_sprites/"): return true
	if path.begins_with("res://addons/rendot/extensions/kanban/") or path == "res://rendot_kanban.json": return true
	if path.begins_with("res://.rendot-kanban-images/"): return true
	return excluded.has(path) or path.ends_with(".playtest.tres") or (not module_root.is_empty() and path.get_base_dir() == module_root and Service.generated_module(path))

func _export_file(path: String, _type: String, _features: PackedStringArray) -> void:
	if export_failed or included.has(path) or authoring_only(path):
		skip()
		return
	if game_root.is_empty() or not path.begins_with(game_root + "/") or path.get_extension().to_lower() not in ["json", "rds"]: return
	for raw in include_patterns:
		var pattern := raw.strip_edges()
		if path.matchn(pattern) or path.trim_prefix("res://").matchn(pattern): return
	skip()

func _export_end() -> void:
	if protect_package and (blocked_destination or (not previous_outputs.has(package_path) and FileAccess.file_exists(package_path))):
		var status := DirAccess.remove_absolute(package_path)
		if status != OK:
			get_export_platform().add_message(EditorExportPlatform.EXPORT_MESSAGE_ERROR, "RenDot", "Cannot discard " + package_path + ": " + error_string(status))
	for path: String in previous_outputs:
		var backup: String = previous_outputs[path]
		var status := DirAccess.rename_absolute(backup, path)
		if status == OK: DirAccess.remove_absolute(recovery_path(path))
		if status != OK:
			get_export_platform().add_message(EditorExportPlatform.EXPORT_MESSAGE_ERROR, "RenDot", "Cannot restore " + path + ": " + error_string(status) + ". The original is at " + backup)
	if not package_path.is_empty() and not export_build_result.is_empty() and OS.get_cmdline_user_args().has(Service.CLI_EXPORT_ARGUMENT) \
			and (not export_failed or not export_build_result.get("runnable", false)):
		Service.new().write_json(package_path.get_base_dir().path_join(Service.CLI_EXPORT_RESULT), export_build_result)
	included.clear()
	excluded.clear()
