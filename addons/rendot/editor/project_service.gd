@tool
extends RefCounted
## Native project creation, organization and compilation with optional media preparation.
const StoryCatalogImport = preload("res://addons/rendot/editor/story_catalog_import.gd")
const Catalog = preload("res://addons/rendot/runtime/asset_catalog.gd")
const Initialization = preload("res://addons/rendot/language/initialization.gd")
const FFmpegTools = preload("res://addons/rendot/editor/ffmpeg_tools.gd")
const NativeExtension = preload("res://addons/rendot/runtime/native_extension.gd")
const Config = preload("res://addons/rendot/runtime/game_config.gd")
const Document = preload("res://addons/rendot/language/source_document.gd")
const Compiler = preload("res://addons/rendot/language/native_compiler.gd")
const SourceUnit = preload("res://addons/rendot/editor/source_unit.gd")
const StoryProgram = preload("res://addons/rendot/runtime/story_program.gd")
const StoryBindings = preload("res://addons/rendot/editor/story_bindings.gd")
const StageCalls = preload("res://addons/rendot/runtime/stage_calls.gd")
const AudioClip = preload("res://addons/rendot/runtime/audio_clip.gd")
const ImageAttributes = preload("res://addons/rendot/runtime/image_attributes.gd")
const Endings = preload("res://addons/rendot/extensions/endings/ending_progress.gd")
const Achievements = preload("res://addons/rendot/extensions/achievements/achievements.gd")
const CGGallery = preload("res://addons/rendot/extensions/gallery/gallery.gd")
const BundledFonts = preload("res://addons/rendot/editor/bundled_fonts.gd")
const NativeScreen = preload("res://addons/rendot/presentation/native_ui/screen.gd")
const NativeScreens = preload("res://addons/rendot/editor/native_screen_registry.gd")
const NativeCatalogs = preload("res://addons/rendot/editor/native_catalogs.gd")
const GuiPublisher = preload("res://addons/rendot/editor/gui_scene_publisher.gd")
const WriterLock = preload("res://addons/rendot/runtime/writer_lock.gd")
const TEMPLATE := "res://addons/rendot/templates/game"
const STORY_DEPENDENCIES := "build/story_dependencies.tres"
const BUILD_JOURNAL := "res://.godot/rendot-build-recovery.json"
const STORY_EDIT_JOURNAL := "res://.godot/rendot-story-edit.json"
const IMPORT_REPORT := "build/import-report.json"
const CLI_EXPORT_RESULT := "rendot-export-result.json"
const CLI_EXPORT_ARGUMENT := "--rendot-export-result"
const STARTER_SCREENS := "res://addons/rendot/templates/screens"
const INTRO_COMMENT := "# Startup scenes before the main menu. Leave this file as comments to skip the intro.\n# Add label splashscreen: for a sequence that runs once per launch.\n# Add label before_main_menu: to prepare the menu each time it is entered.\n# End each sequence with return. Put the playable story in label start.\n"
const AssetIndex = preload("res://addons/rendot/editor/asset_index.gd")
const ASSET_FOLDERS := AssetIndex.FOLDERS
const IMAGES = Catalog.IMAGE_EXTENSIONS
const AUDIO := ["ogg", "wav", "mp3"]
const PREPARED_AUDIO := ["opus", "flac", "m4a", "aac", "aiff", "aif", "wma"]
const VIDEO := ["ogv", "webm", "mp4", "mkv", "mov", "avi", "mpeg", "mpg", "m4v"]
const LocalizedMedia = preload("res://addons/rendot/runtime/localized_media.gd")
const LocalizationIndex = preload("res://addons/rendot/editor/localization_index.gd")
const LocalizationReview = preload("res://addons/rendot/editor/localization_review.gd")
# Keep newly decoded resources alive until editor registration and its scan finish.
var imported_config: Resource

static func automatic_image_names(assets: Dictionary) -> PackedStringArray:
	return Catalog.image_names(assets)

static func asset_index(config: Resource, root: String, editor_tree := false) -> Dictionary:
	return AssetIndex.build(config, root, editor_tree)

static func accepts_asset(category: String, path: String) -> bool:
	var extension := path.get_extension().to_lower()
	match category:
		"music", "sounds", "audio": return extension in AUDIO + PREPARED_AUDIO
		"backgrounds", "sprites", "cg", "gui": return extension in IMAGES + VIDEO
		"images": return extension in IMAGES
		"fonts": return extension in ["ttf", "otf"]
		"video": return extension in VIDEO
	return false

static func interaction_scene_valid(scene: PackedScene) -> bool:
	if scene == null: return false
	var script = NativeCatalogs.actor_script(scene.get_state())
	return NativeCatalogs.script_derives(script, preload("res://addons/rendot/presentation/story_interaction.gd"))

var failures: Array[String] = []
var required_story_dependencies: Array = []

func run(request: Dictionary) -> Dictionary:
	failures.clear()
	var action: String = request.get("action", "create")
	if action not in ["create", "import", "build", "clean-build"]: return failure("Unknown project action: " + action)
	var root: String = request.get("root", "")
	if not root.begins_with("res://") or root.contains("..") or root == "res://": return failure("Choose a new game folder inside this Godot project.")
	if action == "build": return rebuild(root)
	if action == "clean-build": return clean_build(root)
	if FileAccess.file_exists(root) or DirAccess.dir_exists_absolute(root): return failure("Destination already exists. Choose a new folder.")
	var title: String = request.get("title", "").strip_edges()
	if title.is_empty(): return failure("Enter a game title.")
	var source: String = request.get("source", "")
	var import_inputs := {}
	var media_tools: FFmpegTools
	if action == "import":
		if DirAccess.dir_exists_absolute(source.path_join("game")): source = source.path_join("game")
		if not DirAccess.dir_exists_absolute(source): return failure("Choose a readable Ren'Py project or game folder.")
		var absolute_source := ProjectSettings.globalize_path(source).simplify_path()
		var destination := ProjectSettings.globalize_path(root).simplify_path()
		if destination.begins_with(absolute_source.trim_suffix("/") + "/") or absolute_source.begins_with(destination.trim_suffix("/") + "/") or destination == absolute_source:
			return failure("The Ren'Py source must be separate from the destination.")
		import_inputs = scan_import(source)
		if not failures.is_empty(): return failure("\n".join(failures))
		media_tools = FFmpegTools.new()
		var media_error := prepare_import_media(import_inputs.paths, media_tools)
		if not media_error.is_empty():
			return failure(media_error).merged({"media_setup": FFmpegTools.installation_help()})
	make_directory(root.trim_suffix("/").get_base_dir())
	if not failures.is_empty(): return failure("\n".join(failures))
	var claim := DirAccess.make_dir_absolute(root)
	if claim != OK: return failure("Cannot create " + root + ": " + error_string(claim))
	write_text(root.path_join(".rendot-import-incomplete"), "File ingestion is incomplete. Choose a new destination and import again.\n")
	scaffold(root, title)
	if not failures.is_empty(): return failure("\n".join(failures))
	var project_icon := ""
	var project_version := ""
	var import_issues := []
	if action == "import":
		var config := load(root.path_join("rendot_game.tres")) as Config
		imported_config = config
		var input := organize(config, source, root, import_inputs, media_tools)
		if not failures.is_empty(): return ingestion_failure(root)
		var converter := preload("res://addons/rendot/editor/native_project_conversion.gd").new()
		var converted: Dictionary = converter.convert(self, config, input.sources, input.origins, input.assets, source.path_join("bubble.json"), input.tables, input.font_inputs)
		if not converted.get("success", false): return failure(converted.get("message", "Cannot finish native conversion."))
		import_issues = input.issues + converted.issues
		write_asset_aliases(config, root, converted.asset_aliases)
		project_icon = converted.project_icon
		project_version = converted.version
	else:
		var native_config: Resource = load(root.path_join("rendot_game.tres"))
		imported_config = native_config
		var screens := {}
		var staging: String = native_config.gui_directory.path_join("screens")
		var screen_issues := install_starter_screens(native_config, screens, [], staging)
		if not screen_issues.is_empty(): return failure(screen_issues[0].message)
		var gui_error := publish_gui(native_config, screens, staging)
		if not gui_error.is_empty(): return failure(gui_error)
		native_config.characters = Config.Characters.new()
		var guide := Config.Characters.Character.new()
		guide.alias = "guide"
		guide.resource_name = "Guide"
		guide.display_name = "Guide"
		guide.name_color = "#a7d8ff"
		native_config.characters.characters.append(guide)
		native_config.settings = Config.Settings.new()
		native_config.initial_state = Config.State.new()
		native_config.initial_state.profile["completed"] = false
		for resource in [native_config.characters, native_config.initial_state, native_config.settings]:
			var target := root.path_join("characters.tres" if resource is Config.Characters else "config.tres" if resource is Config.Settings else "state.tres")
			var error := ResourceSaver.save(resource, target)
			if error != OK: return failure("Cannot save " + target + ": " + error_string(error))
			resource.take_over_path(target)
		var error := ResourceSaver.save(native_config, native_config.resource_path)
		if error != OK: return failure("Cannot save game configuration: " + error_string(error))
		write_text(root.path_join("scripts/story/start." + Document.STORY_EXTENSION), "# Opening scene.\nlabel start:\n    scene black\n    guide \"The road ends here.\"\n    guide \"There is a light beyond the trees.\"\n    menu:\n        \"Follow the light\":\n            guide \"A narrow path leads into the forest.\"\n        \"Wait by the road\":\n            guide \"We watch the light until dawn.\"\n    set persistent.completed = True\n    return\n")
	if not FileAccess.file_exists(root.path_join(Document.INTRO_PATH)): write_text(root.path_join(Document.INTRO_PATH), INTRO_COMMENT)
	if not failures.is_empty(): return ingestion_failure(root)
	var final_config := load(root.path_join("rendot_game.tres")) as Config
	var catalog_error: Error = preload("res://addons/rendot/editor/native_catalogs.gd").publish(final_config)
	if catalog_error == OK: catalog_error = ResourceSaver.save(final_config, final_config.resource_path)
	if catalog_error != OK: return failure("Cannot publish native catalogs: " + error_string(catalog_error))
	var result := build_registration(final_config.resource_path, BuildMode.BUILD, {"setup": true})
	if not result.get("success", false): return result
	if action == "import":
		if not project_icon.is_empty(): result["project_icon"] = project_icon
		if not project_version.is_empty(): result["project_version"] = project_version
		result["import_issues"] = import_issues
		# Conversion validates the generated scripts before Build runs. Merge
		# matching diagnostics once, keeping both per-stage reports intact.
		var report: Dictionary = result.report.duplicate(true)
		var overlap := {}
		for issue in report.issues:
			var key := JSON.stringify(issue)
			overlap[key] = overlap.get(key, 0) + 1
		for issue in import_issues:
			var key := JSON.stringify(issue)
			if overlap.get(key, 0) > 0:
				overlap[key] -= 1
				continue
			report.issues.append(issue)
			if issue.severity == "error": report.errors += 1
			else: report.warnings += 1
		if report.errors > 0:
			result["runnable"] = false
			result["message"] = "Import needs manual adaptation. Blocking errors: %d." % report.errors
		report.runnable = result.runnable
		result["report"] = report
		result["import_report_path"] = root.path_join(IMPORT_REPORT)
		write_json(result.import_report_path, report)
		if not failures.is_empty(): return ingestion_failure(root)
	var marker_error := DirAccess.remove_absolute(root.path_join(".rendot-import-incomplete"))
	if marker_error != OK: return failure("Cannot finish project setup: " + error_string(marker_error))
	result["created"] = true
	result["config"] = final_config.resource_path
	return result

func failure(message: String) -> Dictionary:
	return {"success": false, "message": message, "issues": []}

func ingestion_failure(root: String) -> Dictionary:
	return {"success": false, "runnable": false, "created": false, "root": root, "message": failures[0] + "\nImport stopped. Incomplete files remain in " + root + ". Choose a new destination after resolving the write error.", "issues": [diagnostic(root, 1, "import-write", failures[0], "error")]}

func make_directory(path: String) -> void:
	if not failures.is_empty(): return
	var error := DirAccess.make_dir_recursive_absolute(path)
	if error != OK: failures.append("Cannot create " + path + ": " + error_string(error))

func write_text(path: String, text: String) -> void:
	write_bytes(path, text.to_utf8_buffer())

func write_bytes(path: String, bytes: PackedByteArray) -> void:
	make_directory(path.get_base_dir())
	if not failures.is_empty(): return
	var error := preload("res://addons/rendot/runtime/file_output.gd").publish(path, bytes)
	if error != OK: failures.append("Cannot save " + path + ": " + error_string(error))

func with_build_writer(action: Callable) -> Variant:
	var directory := "res://.godot"
	var writer := WriterLock.new()
	var status := DirAccess.make_dir_recursive_absolute(directory)
	if status == OK: status = writer.acquire(directory.path_join("rendot-build-writer"))
	if status != OK:
		var message := "Another RenDot operation is writing this project. Retry when it finishes." if status == ERR_BUSY else "Cannot lock RenDot build outputs: " + error_string(status)
		failures.append(message)
		return failure(message)
	recover_build()
	if failures.is_empty(): recover_story_edit()
	var result = action.call() if failures.is_empty() else failure("\n".join(failures))
	writer.release()
	return result

func publish_build(outputs: Dictionary, expected_hashes := {}) -> void:
	with_build_writer(_publish_build.bind(outputs, expected_hashes))

func publish_story_edits(outputs: Dictionary, expected_hashes: Dictionary) -> void:
	if outputs.size() < 2:
		publish_build(outputs, expected_hashes)
	else:
		with_build_writer(_publish_story_edits.bind(outputs, expected_hashes))

func _publish_story_edits(outputs: Dictionary, expected_hashes: Dictionary) -> void:
	var originals := {}
	for path: String in outputs:
		var decoded := Document.decode_source(FileAccess.get_file_as_bytes(path))
		if decoded.is_empty() or not story_edit_path(path):
			failures.append("Cannot back up story source: " + path)
			return
		var original: String = ("\ufeff" if decoded.has_bom else "") + decoded.text
		if original.sha256_text() != expected_hashes.get(path):
			failures.append("Source changed before publication: " + path)
			return
		originals[path] = {"original": original, "replacement": outputs[path].sha256_text()}
	write_json(STORY_EDIT_JOURNAL, originals)
	if not failures.is_empty(): return
	_publish_build(outputs, expected_hashes)
	if failures.is_empty():
		remove_story_edit_journal()
	else:
		var publication_errors := failures.duplicate()
		failures.clear()
		recover_story_edit()
		failures.append_array(publication_errors)

func recover_story_edit() -> void:
	if not FileAccess.file_exists(STORY_EDIT_JOURNAL): return
	var originals := read_json(STORY_EDIT_JOURNAL)
	if originals.is_empty():
		failures.append("Cannot read the interrupted story edit at " + STORY_EDIT_JOURNAL)
		return
	var restore := {}
	var expected_hashes := {}
	for path: String in originals:
		var entry = originals[path]
		if not story_edit_path(path) or not entry is Dictionary or not entry.get("original") is String or not entry.get("replacement") is String:
			failures.append("Invalid recovery entry in " + STORY_EDIT_JOURNAL + ": " + path)
			return
		var current := FileAccess.get_sha256(path)
		if current == entry.original.sha256_text(): continue
		if current != entry.replacement:
			failures.append("Cannot restore the interrupted story edit because the source changed: " + path + ". The original is in " + STORY_EDIT_JOURNAL)
			return
		restore[path] = entry.original
		expected_hashes[path] = current
	if not restore.is_empty(): _publish_build(restore, expected_hashes)
	if failures.is_empty(): remove_story_edit_journal()

func remove_story_edit_journal() -> void:
	var status := DirAccess.remove_absolute(STORY_EDIT_JOURNAL)
	if status != OK: failures.append("Cannot finish the story edit at " + STORY_EDIT_JOURNAL + ": " + error_string(status))

static func story_edit_path(path: String) -> bool:
	return path.get_extension() == Document.STORY_EXTENSION and project_file_path(path)

static func project_file_path(path: String) -> bool:
	if not path.begins_with("res://") or path != path.simplify_path() \
			or "\\" in path or ":" in path.trim_prefix("res://"): return false
	var parent := "res://"
	for part: String in path.trim_prefix("res://").split("/", false):
		var directory := DirAccess.open(parent)
		if directory == null or directory.is_link(part): return false
		parent = parent.path_join(part)
	return parent == path

func _publish_build(outputs: Dictionary, expected_hashes := {}, source_set_current := Callable()) -> void:
	var pending := {}
	for path: String in outputs:
		if DirAccess.dir_exists_absolute(path):
			failures.append("Cannot write build output over a directory: " + path)
			break
		var staged := path.get_base_dir().path_join(".%s.rendot-next-%d-%d" % [path.get_file(), OS.get_process_id(), Time.get_ticks_usec()])
		if outputs[path] is Resource:
			staged += "." + path.get_extension()
			make_directory(path.get_base_dir())
			if not failures.is_empty(): break
			var error := ResourceSaver.save(outputs[path], staged, ResourceSaver.FLAG_COMPRESS if path.ends_with(".res") else 0)
			if error != OK: failures.append("Cannot save " + path + ": " + error_string(error))
		elif outputs[path] is String:
			write_text(staged, outputs[path])
		else:
			write_json(staged, outputs[path])
		pending[path] = staged
		if not failures.is_empty(): break
	var recovery := {}
	if failures.is_empty() and pending.size() > 1 and not FileAccess.file_exists(STORY_EDIT_JOURNAL):
		recovery = prepare_recovery(pending)
	if failures.is_empty():
		var problem := publication_input_error(expected_hashes, source_set_current)
		if not problem.is_empty(): failures.append(problem)
	if failures.is_empty() and not recovery.is_empty(): write_json(BUILD_JOURNAL, recovery)
	if failures.is_empty():
		for path: String in pending:
			var status := DirAccess.rename_absolute(pending[path], path)
			if status != OK:
				failures.append("Cannot publish " + path + ": " + error_string(status))
				break
		if not recovery.is_empty():
			if failures.is_empty(): finish_recovery(recovery)
			else:
				var problems := failures.duplicate()
				failures.clear()
				recover_build()
				failures.append_array(problems)
	if not FileAccess.file_exists(BUILD_JOURNAL):
		for entry: Dictionary in recovery.values():
			if FileAccess.file_exists(entry.backup): DirAccess.remove_absolute(entry.backup)
	for staged: String in pending.values():
		if FileAccess.file_exists(staged): DirAccess.remove_absolute(staged)

# The journal is visible only while the writer owns a pending set of renames.
# A crash before its removal rolls the whole set back on the next writer.
static func build_output_path(path: String) -> bool:
	return path.get_extension() in ["json", "res", "tres", "rds"] and not path.begins_with("res://.godot/") \
			and not path.begins_with("res://addons/rendot/") and project_file_path(path)

func prepare_recovery(pending: Dictionary) -> Dictionary:
	var records := {}
	for path: String in pending:
		if not build_output_path(path):
			failures.append("Cannot protect the build output: " + path)
			break
		var backup := BUILD_JOURNAL + "." + path.sha256_text()
		var after := FileAccess.get_sha256(pending[path])
		var before := ""
		records[path] = {"backup": backup, "before": before, "after": after}
		if FileAccess.file_exists(path):
			before = FileAccess.get_sha256(path)
			records[path].before = before
			if before.is_empty() or DirAccess.copy_absolute(path, backup) != OK or FileAccess.get_sha256(backup) != before:
				failures.append("Cannot back up build output: " + path)
				break
		if after.is_empty():
			failures.append("Cannot verify staged output: " + path)
			break
	return records

func finish_recovery(records: Dictionary) -> void:
	if DirAccess.remove_absolute(BUILD_JOURNAL) != OK:
		failures.append("Cannot finalize the build journal. Retry the build.")
		return
	for entry: Dictionary in records.values():
		if FileAccess.file_exists(entry.backup): DirAccess.remove_absolute(entry.backup)

func recover_build() -> void:
	if not FileAccess.file_exists(BUILD_JOURNAL): return
	var records := read_json(BUILD_JOURNAL)
	if records.is_empty():
		failures.append("Cannot read the interrupted build journal.")
		return
	var restore := []
	for path: String in records:
		var item = records[path]
		if not build_output_path(path) or not item is Dictionary or item.get("backup") != BUILD_JOURNAL + "." + path.sha256_text() \
				or not item.get("before") is String or not item.get("after") is String or item.after.length() != 64:
			failures.append("Invalid build recovery record: " + path)
			return
		var current := FileAccess.get_sha256(path) if FileAccess.file_exists(path) else ""
		if current == item.before: continue
		if current != item.after or not item.before.is_empty() and FileAccess.get_sha256(item.backup) != item.before:
			failures.append("Cannot safely restore the interrupted build. Check " + path + " and " + BUILD_JOURNAL)
			return
		restore.append(path)
	for path: String in restore:
		var item: Dictionary = records[path]
		if not item.before.is_empty():
			var bytes := FileAccess.get_file_as_bytes(item.backup)
			var digest := HashingContext.new()
			digest.start(HashingContext.HASH_SHA256)
			digest.update(bytes)
			if digest.finish().hex_encode() != item.before:
				failures.append("Cannot verify build backup: " + path)
				return
			write_bytes(path, bytes)
		elif DirAccess.remove_absolute(path) != OK: failures.append("Cannot remove partially published output: " + path)
		if not failures.is_empty(): return
	finish_recovery(records)

static func publication_input_error(expected_hashes: Dictionary, source_set_current: Callable) -> String:
	if source_set_current.is_valid() and not source_set_current.call():
		return "The story file list changed before publication. Rebuild the game."
	for path: String in expected_hashes:
		var current := FileAccess.get_sha256(path) if FileAccess.file_exists(path) else ""
		if current != expected_hashes[path]:
			return "Source changed before publication: " + path
	return ""

func write_json(path: String, data) -> void:
	write_text(path, JSON.stringify(data, "\t", true, true) + "\n")

static func read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path): return {}
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	return data if data is Dictionary else {}

func write_asset_aliases(config: Resource, root: String, bindings: Dictionary) -> void:
	var catalogs := {}
	for name: String in bindings:
		var file: String = bindings[name]
		var path := file if file.is_absolute_path() else root.path_join(file)
		var group := Catalog.Aliases.group_for(config.asset_root, path)
		if group.is_empty():
			failures.append("Cannot categorize asset alias '%s': %s" % [name, file])
			return
		if not catalogs.has(group):
			var destination := Catalog.Aliases.catalog_path(root, group)
			var catalog := Catalog.Aliases.new()
			if FileAccess.file_exists(destination):
				catalog = ResourceLoader.load(destination, "", ResourceLoader.CACHE_MODE_IGNORE) as Catalog.Aliases
			if catalog == null:
				failures.append("Cannot read alias catalog: " + destination)
				return
			catalogs[group] = catalog
		var entry := Catalog.Aliases.Entry.new()
		entry.alias = name
		var uid := ResourceLoader.get_resource_uid(path) if ResourceLoader.exists(path) else ResourceUID.INVALID_ID
		entry.file = ResourceUID.id_to_text(uid) if uid != ResourceUID.INVALID_ID else path
		catalogs[group].entries.append(entry)
	if catalogs.is_empty(): return
	make_directory(root.path_join("aliases"))
	if not failures.is_empty(): return
	for group: String in catalogs:
		var destination := Catalog.Aliases.catalog_path(root, group)
		var staged := destination.get_base_dir().path_join("." + group + ".tmp.tres")
		var status := ResourceSaver.save(catalogs[group], staged)
		if status == OK: status = DirAccess.rename_absolute(staged, destination)
		if status != OK:
			if FileAccess.file_exists(staged): DirAccess.remove_absolute(staged)
			failures.append("Cannot save %s: %s" % [destination, error_string(status)])
			return

func copy_file(source: String, target: String) -> void:
	make_directory(target.get_base_dir())
	if not failures.is_empty(): return
	var error := DirAccess.copy_absolute(source, target)
	if error != OK: failures.append("Cannot copy " + source + " to " + target + ": " + error_string(error))

# A fresh CLI import can build before EditorFileSystem has imported the fallback panel's textures.
func dialogue_effects(config: Config) -> Resource:
	var source := config.screen_source(config.screen_route("say"))
	if not source.is_empty() and source.scene != null:
		var nodes := NativeCatalogs.scene_nodes(source.scene.get_state())
		var screen_path := "." if source.path.is_empty() else NativeScreens.resolve_node_path(nodes, ".", source.path, ".")
		if nodes.has(screen_path): return nodes[screen_path].get("dialogue_effects") as Resource
	var dependencies := []
	var path := config.gui_directory.path_join("dialogue.tscn")
	if not ResourceLoader.exists(path): return null
	if not ResourceLoader.has_cached(path):
		var loader := preload("res://addons/rendot/editor/native_theme_import.gd").new()
		for entry in ResourceLoader.get_dependencies(path):
			var asset: String = entry.get_slice("::", entry.get_slice_count("::") - 1)
			if asset.get_extension().to_lower() not in Catalog.IMAGE_EXTENSIONS or loader.imported_resource_ready(asset): continue
			loader.assets[asset] = asset
			dependencies.append(loader.resource({"type": "Constant", "value": asset}, "texture"))
	return StoryCatalogImport.DialogueEffects.from_scene(load(path) as PackedScene)

# Copy only the starter screens the author needs and their shared scene dependencies.
func install_starter_screens(config: Resource, screens: Dictionary, source_names: Array, destination: String) -> Array:
	var issues := []
	var scene_files := {}
	var copied := {}
	var textures := preload("res://addons/rendot/editor/native_theme_import.gd").new()
	var game_root: String = config.gui_directory.get_base_dir()
	for group in ["dialogue", "menus", "overlays"]:
		var folder := STARTER_SCREENS.path_join(group)
		for filename in DirAccess.get_files_at(folder):
			var name := filename.get_basename()
			if filename.get_extension() != "tscn" or name in source_names or screens.has(name): continue
			var source := folder.path_join(filename)
			copy_starter_resource(source, destination, game_root, textures, copied)
			scene_files[name] = destination.path_join(group).path_join(filename)
	for message in failures + textures.errors:
		issues.append(diagnostic(destination, 1, "starter-screen", message, "error"))
	if not issues.is_empty(): return issues
	for name in scene_files:
		var scene := load(scene_files[name]) as PackedScene
		if scene == null or not scene.can_instantiate():
			issues.append(diagnostic(scene_files[name], 1, "starter-screen", "Cannot load editable starter screen.", "error"))
		else: screens[name] = scene
	return issues

func publish_gui(config: Resource, screens: Dictionary, staging: String, source_screens := {}) -> String:
	var groups := {"game_ui": {}, "menus": {}}
	var menu_names := ["main_menu", "game_menu", "save", "load", "file_slots", "history", "preferences", "about", "help"]
	collect_menu_targets(source_screens, menu_names)
	for name in screens:
		var is_menu: bool = name in menu_names or source_screens.get(name, [{}])[0].get("tag") == "menu"
		groups["menus" if is_menu else "game_ui"][name] = screens[name]
	var published := GuiPublisher.publish(config.gui_directory, groups)
	if published.has("error"): return published.error
	config.gui_scenes.assign(published.scenes)
	for scene in config.gui_scenes.values():
		for dependency: String in ResourceLoader.get_dependencies(scene.resource_path):
			var path := dependency.split("::")[-1]
			if path.begins_with(staging + "/") and path.get_extension() == "tscn":
				return "GUI scene %s still references staged scene %s." % [scene.resource_path, path]
	for path in Document.files(staging, "tscn"):
		var error := DirAccess.remove_absolute(path)
		if error != OK: return "Cannot remove staged GUI scene %s: %s" % [path, error_string(error)]
	return ""

func collect_menu_targets(value, targets: Array) -> void:
	if value is Array:
		for child in value: collect_menu_targets(child, targets)
	elif value is Dictionary:
		if value.get("type") == "Call" and value.get("func", {}).get("id") == "ShowMenu":
			var args: Array = value.get("args", [])
			if not args.is_empty() and args[0].get("type") == "Constant" and args[0].get("value") is String:
				if args[0].value not in targets: targets.append(args[0].value)
		for child in value.values(): collect_menu_targets(child, targets)

func copy_starter_resource(source: String, destination: String, game_root: String, textures: RefCounted, copied: Dictionary) -> void:
	if copied.has(source) or not failures.is_empty(): return
	copied[source] = true
	var target := destination.path_join(source.trim_prefix(STARTER_SCREENS + "/"))
	if FileAccess.file_exists(target):
		failures.append("Starter screen destination already exists: " + target)
		return
	for dependency in ResourceLoader.get_dependencies(source):
		var path: String = str(dependency).split("::")[-1]
		if path.begins_with(STARTER_SCREENS + "/"):
			copy_starter_resource(path, destination, game_root, textures, copied)
		elif path.begins_with(TEMPLATE + "/assets/") and path.get_extension() in IMAGES:
			# New game assets are readable before the editor imports their .import files.
			var game_path := game_root.path_join(path.trim_prefix(TEMPLATE + "/"))
			if not textures.imported_resource_ready(game_path):
				textures.assets[game_path] = game_path
				textures.resource({"type": "Constant", "value": game_path}, "texture")
	write_text(target, FileAccess.get_file_as_string(source).replace(STARTER_SCREENS + "/", destination + "/").replace(TEMPLATE + "/", game_root + "/"))

func scaffold(root: String, title: String) -> void:
	preload("res://addons/rendot/runtime/input_actions.gd").install(true)
	for folder in ASSET_FOLDERS + ["sounds/music", "sounds/sfx", "sounds/voice"]: make_directory(root.path_join("assets/" + folder))
	for folder in ["scripts/story", "build"]: make_directory(root.path_join(folder))
	for path in Document.files(TEMPLATE):
		var relative := path.trim_prefix(TEMPLATE + "/")
		if path.ends_with(".import"): continue
		if relative.begins_with("gui/") and relative != "gui/theme.tres":
			continue
		if path.get_extension() in ["tscn", "tres"]:
			var content := FileAccess.get_file_as_string(path).replace(TEMPLATE, root)
			var header := content.get_slice("\n", 0)
			var own_uid := RegEx.create_from_string(' uid="[^"]+"')
			write_text(root.path_join(relative), own_uid.sub(header, "") + content.substr(header.length()))
		else: copy_file(path, root.path_join(relative))
	var config := Config.new()
	config.audio_bus_layout = load(root.path_join("audio/buses.tres"))
	config.title = title
	config.entry_script = root.path_join("scripts/story/start." + Document.STORY_EXTENSION)
	config.source_root = root.path_join("scripts")
	config.asset_root = root.path_join("assets")
	config.main_scene = root.path_join("main.tscn")
	config.gui_directory = root.path_join("gui")
	config.gui_theme = root.path_join("gui/theme.tres")
	config.compiled_program = root.path_join("build/program.res")
	config.storage_id = root.get_file() + "_" + root.sha256_text().left(8)
	var error := ResourceSaver.save(config, root.path_join("rendot_game.tres"))
	if error != OK: failures.append("Cannot save game registration: " + error_string(error))
	write_text(root.path_join("main.tscn"), '[gd_scene format=3]\n[ext_resource type="Script" path="res://addons/rendot/runtime/program_player.gd" id="1"]\n[ext_resource type="PackedScene" path="' + TEMPLATE + '/gui/game_ui.tscn" id="2"]\n[ext_resource type="Resource" path="' + root + '/rendot_game.tres" id="3"]\n[ext_resource type="Theme" path="' + root + '/gui/theme.tres" id="4"]\n[node name="VisualNovel" type="Control"]\nlayout_mode = 3\nanchors_preset = 15\nanchor_right = 1.0\nanchor_bottom = 1.0\ngrow_horizontal = 2\ngrow_vertical = 2\nscript = ExtResource("1")\ngame_config = ExtResource("3")\n[node name="UI" parent="." instance=ExtResource("2")]\ntheme = ExtResource("4")\n')
	write_text(root.path_join("README.md"), "# " + title + "\n\nOpen ." + Document.STORY_EXTENSION + " story files from Godot's FileSystem dock. Use Godot's Play and Export commands to compile and run or package the game. Open the GUI scenes in Godot's 2D editor to edit their layout.\n\nIntro: scripts/intro.rds\nAssets: assets/\nCharacters: characters.tres\nStory and profile defaults: state.tres\n")

func scan_import(source: String) -> Dictionary:
	var issues := []
	var paths := Document.import_files(source, issues)
	var scripts := {}
	for path in paths:
		if path.get_extension() not in ["rpy", "rpym"]: continue
		var input := FileAccess.open(path, FileAccess.READ)
		if input == null:
			failures.append("Cannot read Ren'Py source: " + path)
			return {}
		var bytes := input.get_buffer(input.get_length())
		if bytes.size() != input.get_length():
			failures.append("Incomplete Ren'Py source: " + path)
			return {}
		var decoded := Document.decode_source(bytes)
		if decoded.is_empty():
			failures.append("Ren'Py source must contain valid UTF-8: " + path)
			return {}
		scripts[path.trim_prefix(source.trim_suffix("/") + "/")] = decoded.text
	var external_paths := {}
	var python_init := RegEx.create_from_string("^init\\s+(?:[+-]?\\d+\\s+)?python\\s*:$")
	var parser := preload("res://addons/rendot/language/expression_parser.gd").new()
	for relative: String in scripts:
		if relative.get_extension() != "rpy" or relative.begins_with("tl/"): continue
		var in_init := false
		var body_indent := 0
		for row in Document.rows(scripts[relative]):
			if row.indent == 0:
				in_init = python_init.search(row.text) != null or row.text == "python:"
				body_indent = 0
			elif in_init and body_indent == 0:
				body_indent = row.indent
			var direct: bool = row.indent == 0 and row.text.begins_with("$ ")
			if not direct and (not in_init or row.indent == 0 or row.indent != body_indent): continue
			var expression := parser.parse(row.text.trim_prefix("$ "))
			if not parser.error.is_empty(): continue
			var directory := preload("res://addons/rendot/language/import_initializers.gd").search_directory(expression)
			if directory.is_empty(): continue
			var location := source.get_base_dir().get_base_dir().path_join(directory)
			if not DirAccess.dir_exists_absolute(location):
				issues.append(diagnostic(relative, row.line, "asset-search", "External source asset directory is missing: " + location, "error"))
				continue
			for external in Document.import_files(location, issues):
				if external in paths: continue
				paths.append(external)
				external_paths[external] = external.trim_prefix(location + "/")
			issues.append(diagnostic(relative, row.line, "asset-search", "Copied external source assets from " + location + " into the game asset catalog.", "warning"))
	return {"paths": paths, "scripts": scripts, "external_paths": external_paths, "issues": issues}

static func prepare_import_media(paths: Array[String], tools: FFmpegTools) -> String:
	var audio := false
	for path in paths:
		var extension := path.get_extension().to_lower()
		if extension in VIDEO and extension != "ogv": return tools.ensure(true)
		if extension in PREPARED_AUDIO: audio = true
	return tools.ensure(false) if audio else ""

func organize(config: Config, source: String, root: String, inputs: Dictionary, tools: FFmpegTools) -> Dictionary:
	var translations := {}
	var sources := {}
	var original_scripts: Dictionary = inputs.scripts.duplicate()
	var director_origins := preload("res://addons/rendot/language/director_template.gd").new().convert(original_scripts)
	const ImportVersion = preload("res://addons/rendot/language/import_version.gd")
	var notice := original_scripts.values().any(func(script): return "renpy.license" in script)
	var release := {}
	if notice or original_scripts.values().any(func(script): return "renpy.version" in script):
		release = ImportVersion.read_release(source, notice)
	var report := {"issues": inputs.issues, "source_map": [], "asset_map": []}
	preload("res://addons/rendot/editor/function_import.gd").exclude_lint_stats(original_scripts, report.issues)
	var grouped := {}
	var grouped_lines := {}
	var story_targets := {}
	var assets: Dictionary = asset_index(config, root).assets
	# Ren'Py screen conversion can request PNG names before it publishes native scenes.
	for path in Document.files(config.asset_root.path_join("gui"), "svg"):
		var name := path.trim_prefix(config.asset_root + "/").get_basename() + ".png"
		assets.get_or_add(name, path)
	var source_paths: Array[String] = inputs.paths
	var stores := preload("res://addons/rendot/language/import_stores.gd").new()
	for relative: String in original_scripts: stores.collect(relative, original_scripts[relative])
	var commands := preload("res://addons/rendot/language/import_statements.gd").new()
	commands.collect(original_scripts)
	var imported_data := preload("res://addons/rendot/editor/import_data.gd").new()
	imported_data.collect(source, source_paths, original_scripts)
	var declarations := stores.declarations()
	if not declarations.is_empty():
		grouped["scripts/variables.rpy"] = PackedStringArray([declarations])
		grouped_lines["scripts/variables.rpy"] = declarations.count("\n")
	for relative: String in original_scripts:
		var content := ImportVersion.expand(original_scripts[relative], release)
		if not Document.has_script_payload(content): continue
		content = preload("res://addons/rendot/language/import_dialogue.gd").expand(content)
		# Stock Ren'Py explicitly loads this default-language catalog at startup.
		# Read its translation data through the same restricted catalog parser;
		# this does not enable arbitrary module execution.
		if relative == "tl/None/common.rpym":
			translations[relative] = content
			continue
		if relative.get_extension() == "rpym":
			report.issues.append(diagnostic(relative, 1, "module-source", "Ren'Py modules are not loaded automatically. Explicit module-loading calls require native adaptation.", "warning"))
			continue
		if relative.begins_with("tl/"):
			translations[relative] = content
			continue
		content = commands.expand(relative, stores.expand(relative, content), original_scripts[relative])
		if relative == "indepth_minigame.rpy":
			content = preload("res://addons/rendot/editor/tutorial_rally_import.gd").convert(original_scripts[relative], content, config, report.issues)
		content = imported_data.expand(content)
		var source_lines: Dictionary = commands.lines_by_file.get(relative, {})
		sources[relative] = content
		var spans := Document.blocks(content, true)
		var translation_lines := 0
		var story_target := ""
		var intro_scope := false
		var previous_label := {}
		var previous_target := ""
		for index in spans.size():
			var span: Dictionary = spans[index]
			if span.header.begins_with("translate "):
				# Preserve original locations for catalog diagnostics in mixed files.
				var original_line: int = source_lines.get(span.line, span.line)
				translations[relative] = translations.get(relative, "") + "\n".repeat(original_line - 1 - translation_lines) + span.text
				translation_lines = original_line - 1 + span.text.count("\n")
				continue
			var section := Document.category(span.header)
			# Leading comments accompany the first declaration or label. A file
			# containing only comments remains in preserved originals, not executable source.
			if span.header.is_empty():
				if index + 1 >= spans.size(): continue
				section = Document.category(spans[index + 1].header)
			var header: String = spans[index + 1].header if span.header.is_empty() else span.header
			var label := Document.label_name(header) if section == "story" else ""
			if not label.is_empty():
				if not label.begins_with("."): intro_scope = label in Document.INTRO_LABELS
				if intro_scope: section = "intro"
			if header.begins_with("testcase ") or header.begins_with("testsuite "):
				if not span.header.is_empty():
					report.issues.append(diagnostic(relative, source_lines.get(span.line, span.line), "development-source", "Ren'Py test automation is excluded from the game.", "warning"))
				continue
			var target := Document.catalog_target(section, relative)
			if section == "story":
				if story_target.is_empty():
					story_target = target
					var suffix := 2
					while story_targets.has(story_target.to_lower()):
						story_target = "%s-%d.%s" % [target.get_basename(), suffix, Document.STORY_EXTENSION]
						suffix += 1
					story_targets[story_target.to_lower()] = true
				target = story_target
			if not span.header.is_empty() and not label.is_empty():
				if not previous_target.is_empty() and previous_target != target:
					var fallthrough := intro_fallthrough(previous_label, label)
					grouped[previous_target].append(fallthrough)
					grouped_lines[previous_target] += fallthrough.count("\n")
				previous_label = span
				previous_target = target
			if not grouped.has(target):
				var header_text := INTRO_COMMENT + "\n" if section == "intro" else ""
				grouped[target] = PackedStringArray([header_text])
				grouped_lines[target] = header_text.count("\n")
			var start: int = grouped_lines[target] + 1
			var line_count: int = span.text.count("\n")
			grouped[target].append(span.text)
			grouped_lines[target] += line_count
			var line: int = source_lines.get(span.line, span.line)
			report.source_map.append({"source": director_origins.get(relative, relative), "line": line, "owner": commands.owners.get(relative, {}).get(line, line), "expanded": span.line, "target": target, "target_line": start, "line_count": line_count})
		if previous_target == Document.INTRO_PATH:
			var fallthrough := intro_fallthrough(previous_label)
			grouped[previous_target].append(fallthrough)
			grouped_lines[previous_target] += fallthrough.count("\n")
	var grouped_sources := {}
	for target in grouped:
		grouped_sources[Document.import_key(target)] = "".join(grouped[target])
	if not failures.is_empty(): return {}
	if sources.is_empty(): report.issues.append(diagnostic("", 1, "source", "No editable .rpy source was found. Compiled or archived source needs extraction before compilation.", "error"))
	var usage := preload("res://addons/rendot/editor/asset_usage.gd").new()
	var source_program: Dictionary = Compiler.new().compile(sources).program
	usage.analyze(source_program)
	var image_directories: Array = source_program.get("image_directories", ["images"])
	var claimed_targets := {}
	var external_paths: Dictionary = inputs.external_paths
	var localized_paths := {}
	var font_inputs := {}
	for existing in Document.files(root.path_join("assets")):
		claimed_targets[existing.trim_prefix(root + "/").to_lower()] = "the starter template"
	for path in source_paths:
		if not failures.is_empty(): return {}
		var relative: String = external_paths.get(path, path.trim_prefix(source.trim_suffix("/") + "/"))
		var extension := path.get_extension().to_lower()
		if extension in IMAGES or extension in ["xml", "fnt", "tga"]: font_inputs.get_or_add(relative, path)
		if relative.begins_with("tl/") and not relative.begins_with("tl/None/") and extension in IMAGES + AUDIO + PREPARED_AUDIO:
			localized_paths.get_or_add(relative, path)
			continue
		if relative.get_basename() in ["presplash", "presplash_foreground", "presplash_background", "android-presplash", "android-downloading", "web-presplash"]:
			report.issues.append(diagnostic(relative, 1, "presplash", "Preserved loading-screen artwork. Configure the Godot boot splash or the platform launcher separately.", "warning"))
		if extension in ["rpy", "rpym", "rpyc", "rpymc", "rpyb", "import", "pyc"]:
			if extension == "rpyc" and not FileAccess.file_exists(path.get_basename() + ".rpy"):
				report.issues.append(compiled_source_warning(relative))
			continue
		if extension not in IMAGES + AUDIO + PREPARED_AUDIO + VIDEO + ["ttf", "otf"]:
			if imported_data.converted.has(path): continue
			if extension in ["rpa", "py", "glsl", "shader"]:
				var reason := "Only directly imported local data tables can be converted from .py files." if extension == "py" else extension + " content is not executed or converted by the native importer."
				report.issues.append(diagnostic(relative, 1, "external-source", "Requires adaptation: " + reason, "error"))
			continue
		var category := classify_asset(relative, usage.shown_images, usage.uses)
		var source_roles: Array = usage.roles(relative).filter(func(role): return accepts_asset(role, relative))
		if source_roles.size() == 1 and (category == "images" or extension in AUDIO + PREPARED_AUDIO):
			category = source_roles[0]
		var filename: String = usage.relative_target(category, relative)
		if category == "music": filename = "music/" + filename
		if category in ["music", "audio"]: category = "sounds"
		var target := "assets/" + category + "/" + filename
		if claimed_targets.has(target.to_lower()):
			var normalized := target
			var suffix := 0
			while claimed_targets.has(target.to_lower()):
				target = normalized.get_basename() + "-" + (relative + ":" + str(suffix)).sha256_text().left(12) + "." + normalized.get_extension()
				suffix += 1
			report.issues.append(diagnostic(relative, 1, "asset-destination", "Normalized destination conflicts with " + str(claimed_targets[normalized.to_lower()]) + ". Preserved separately at " + target, "warning"))
		claimed_targets[target.to_lower()] = relative
		var converted := extension in PREPARED_AUDIO + VIDEO and extension != "ogv"
		if converted:
			target = target.get_basename() + (".wav" if extension in PREPARED_AUDIO else ".ogv")
			if FileAccess.file_exists(root.path_join(target)) or claimed_targets.has(target.to_lower()):
				target = target.get_basename() + "-" + relative.sha256_text().left(12) + "." + target.get_extension()
			claimed_targets[target.to_lower()] = relative
			make_directory(root.path_join(target).get_base_dir())
			if not failures.is_empty(): return {}
			var media := tools.convert(ProjectSettings.globalize_path(path), ProjectSettings.globalize_path(root.path_join(target)), extension in PREPARED_AUDIO)
			if media.has("error"):
				report.issues.append(diagnostic(relative, 1, "media-codec", media.error, "error"))
				continue
		else: copy_file(path, root.path_join(target))
		if not failures.is_empty(): return {}
		if category == "fonts" and BundledFonts.configure_import(root.path_join(target)) != OK:
			failures.append("Cannot configure the bundled font: " + target)
			return {}
		report.asset_map.append({"source": relative, "target": target})
		if extension in IMAGES and "@" in relative.get_file() and image_directories.any(func(directory): return relative.begins_with(directory + "/")):
			report.issues.append(diagnostic(relative, 1, "asset-scale", "Oversampled image scale requires a native Transform declaration.", "error"))
	report.issues.append_array(Catalog.populate(assets, report.asset_map, root, image_directories))
	var translated := preload("res://addons/rendot/language/translation_importer.gd").new().compile(translations, source_program)
	report.issues.append_array(translated.issues)
	import_localized_media(localized_paths, config, root, assets, translated.catalogs, source_program, report.issues, tools)
	if not failures.is_empty(): return {}
	var translation_error := preload("res://addons/rendot/editor/native_catalogs.gd").publish_translations(config, root, translated.catalogs)
	if translation_error != OK:
		failures.append("Cannot publish translations: " + error_string(translation_error))
		return {}
	report.issues.append_array(commands.issues)
	for path in director_origins:
		if path != director_origins[path] and commands.lines_by_file.has(path):
			commands.lines_by_file[director_origins[path]] = commands.lines_by_file[path]
	var origins := Initialization.origins(inputs.scripts, grouped_sources, report.source_map, commands.lines_by_file)
	return {"assets": assets, "issues": report.issues, "sources": grouped_sources, "origins": origins, "tables": imported_data.tables, "font_inputs":font_inputs}


func import_localized_media(paths: Dictionary, config: Config, root: String, assets: Dictionary, catalogs: Dictionary, program: Dictionary, issues: Array, tools: FFmpegTools) -> void:
	var translated_paths := {}
	var pattern = program.definitions.get("config.auto_voice", {}).get("value")
	var pattern_parts: PackedStringArray = pattern.split("{id}") if pattern is String else PackedStringArray()
	for relative: String in paths:
		var path: String = paths[relative]
		var parts := relative.split("/", false, 2)
		if parts.size() != 3: continue
		var extension := path.get_extension().to_lower()
		var language: String = parts[1]
		if language != language.validate_filename() or language in [".", ".."]: continue
		var name: String = parts[2]
		var canonical := Catalog.resolve(assets, name)
		var directory := root.path_join("localization").path_join(language)
		var target := directory.path_join("media").path_join(name)
		if canonical.begins_with(config.asset_root + "/"):
			target = directory.path_join("assets").path_join(canonical.trim_prefix(config.asset_root + "/"))
		elif pattern_parts.size() == 2:
			for alias in Catalog.aliases(name):
				if extension not in AUDIO + PREPARED_AUDIO or not alias.begins_with(pattern_parts[0]) or not alias.ends_with(pattern_parts[1]): continue
				var identifier: String = alias.trim_prefix(pattern_parts[0]).trim_suffix(pattern_parts[1])
				if identifier.is_valid_identifier(): target = directory.path_join("voice").path_join(identifier + "." + extension)
				break
		var target_extension := "wav" if extension in PREPARED_AUDIO else extension
		if target.get_extension() != target_extension: target = target.get_basename() + "." + target_extension
		if FileAccess.file_exists(target):
			issues.append(diagnostic(relative, 1, "localized-media", "Multiple translations target " + target, "error"))
			continue
		if extension in PREPARED_AUDIO:
			make_directory(target.get_base_dir())
			var conversion := tools.convert(ProjectSettings.globalize_path(path), ProjectSettings.globalize_path(target), true)
			if conversion.has("error"):
				issues.append(diagnostic(relative, 1, "media-codec", conversion.error, "error"))
				continue
		else: copy_file(path, target)
		var data: Dictionary = catalogs.get_or_add(language, {"strings": {}, "dialogue": {}})
		if canonical.begins_with(config.asset_root + "/") and target != directory.path_join("assets").path_join(canonical.trim_prefix(config.asset_root + "/")):
			data.get_or_add("media_files", {})[canonical] = target
		if canonical.is_empty():
			data.get_or_add("media_aliases", {})[name] = target
		var lookup: Dictionary = translated_paths.get_or_add(language, {})
		lookup[relative] = target
		for alias in Catalog.aliases(name): lookup.get_or_add(alias, target)
	for language: String in catalogs:
		for identifier in catalogs[language].dialogue:
			var segments: Array = catalogs[language].dialogue[identifier]
			for index in segments.size():
				var row: Dictionary = segments[index]
				if row.has("commands"):
					var key := "%s--%d" % [identifier, index + 1]
					var commands: Array = row.commands
					for command in commands:
						if command.has("asset") and Catalog.resolve_audio(assets, command.asset).is_empty():
							var cue := Catalog.resolve_audio(translated_paths.get(language, {}), command.asset)
							if cue.is_empty():
								issues.append(diagnostic(row.commands_file, command.line, "localized-media", "Missing translated audio: " + command.asset, "error"))
							else: command.asset = cue
						if command.op in ["show", "scene"] and command.image not in ["", "black"] and not program.images.has(command.image) and Catalog.resolve(assets, command.image).get_extension().to_lower() not in Catalog.IMAGE_EXTENSIONS:
							issues.append(diagnostic(row.commands_file, command.line, "localized-media", "Missing translated image: " + command.image, "error"))
						command.erase("line")
					catalogs[language].get_or_add("dialogue_commands", {})[key] = commands
					row.erase("commands")
					row.erase("commands_file")
				if not row.has("voice"): continue
				var path: String = translated_paths.get(language, {}).get(row.voice, Catalog.resolve_audio(assets, row.voice))
				if path.is_empty():
					issues.append(diagnostic(row.voice_location[0], row.voice_location[1], "localized-media", "Missing %s dialogue recording: %s" % [language, row.voice], "error"))
				else: catalogs[language].get_or_add("dialogue_voice", {})["%s--%d" % [identifier, index + 1]] = path
				row.erase("voice")
				row.erase("voice_location")

static func intro_fallthrough(span: Dictionary, label := "") -> String:
	# Moving a label into another file must preserve the implicit next label.
	var statements := Document.rows(span.text)
	if statements.size() < 2: return ""
	var indent: int = statements[1].indent
	for index in range(statements.size() - 1, 0, -1):
		if statements[index].indent != indent: continue
		if statements[index].text.get_slice(" ", 0) in ["return", "jump"]: return ""
		break
	return " ".repeat(indent) + ("return" if label.is_empty() else "jump " + label) + "\n"

static func classify_asset(path: String, shown_images: Dictionary, uses: Dictionary) -> String:
	var lower := path.to_lower()
	var name := lower.get_file().get_basename()
	var ext := lower.get_extension()
	if ext in ["ttf", "otf"]: return "fonts"
	if ext in VIDEO: return "video"
	if ext in AUDIO + PREPARED_AUDIO:
		if lower.begins_with("voice/") or "/voice/" in lower: return "sounds"
		for alias in Catalog.aliases(path):
			for role: String in uses.get(alias.to_lower(), []):
				if role in ["music", "sounds"]: return role
		if "music/" in lower or "bgm/" in lower: return "music"
		if "sound" in lower or RegEx.create_from_string("(^|/)sfx[^/]*/").search(lower): return "sounds"
		return "audio"
	if lower.begins_with("gui/") or "/gui/" in lower: return "gui"
	if ext in IMAGES:
		if name.begins_with("bg ") or name.begins_with("bg_") or "background" in lower or "/bg/" in lower: return "backgrounds"
		if name.begins_with("cg ") or name.begins_with("cg_") or "cg/" in lower: return "cg"
		if "sprite" in lower or "character" in lower: return "sprites"
		if shown_images.has(name): return "sprites"
	return "images"

static func diagnostic(path: String, number: int, code: String, message: String, severity := "warning") -> Dictionary:
	return {"file": path, "line": number, "code": code, "message": message, "severity": severity}

static func compiled_source_warning(path: String) -> Dictionary:
	return diagnostic(path, 1, "compiled-source", "RenDot ignores compiled Ren'Py files. Supply editable source if the game needs this file's behavior.")

func rebuild(root: String) -> Dictionary:
	return build_registration(root.path_join("rendot_game.tres"), BuildMode.BUILD)

func clean_build(root: String) -> Dictionary:
	failures.clear()
	return with_build_writer(_clean_build.bind(root))

static var module_filename := RegEx.create_from_string("^[0-9]+-[0-9a-f]{64}\\.res$")

static func generated_module(path: String) -> bool:
	if not module_filename.search(path.get_file()): return false
	var directory := DirAccess.open(path.get_base_dir())
	if directory == null or directory.is_link(path.get_file()): return false
	var module := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as StoryProgram.StoryModule
	return module != null and module.local_addresses and not module.source_file.is_empty()

func _clean_build(root: String) -> Dictionary:
	var result := _rebuild_registration(root.path_join("rendot_game.tres"), BuildMode.CLEAN)
	if not result.get("runnable", false): return result
	var config := load(result.config) as Config
	if config == null: return failure("Cannot read the game registration.")
	if config.compiled_program.get_extension() != "res": return result
	var program := StoryProgram.load_resource(config.compiled_program)
	if program == null or not program.ranges_valid(): return failure("Cannot read the current story modules.")
	var directory := config.compiled_program.get_basename().path_join("modules")
	var removed := 0
	for file in DirAccess.get_files_at(directory):
		var path := directory.path_join(file)
		if path in program.module_paths or not generated_module(path): continue
		var status := DirAccess.remove_absolute(path)
		if status != OK: return failure("Cannot remove obsolete story module: " + path + ": " + error_string(status))
		removed += 1
	result.message += " Removed %d obsolete story modules." % removed
	return result

enum BuildMode { BUILD, CLEAN, BINDINGS, LOCALIZATION, SPRITES, LIVE, PREVIEW }

func build_for_export(config_path: String, edits: Dictionary) -> Dictionary:
	# Export holds the project writer through dependency collection.
	return _rebuild_registration(config_path, BuildMode.BUILD, {"editor_tree": true, "edits": edits})

func rebuild_registration(config_path: String, editor_tree := false, completing_setup := false, source_edits := {}, bindings_only := false, localization_index := false, sprite_index := false, live_preview := false, expected_source_hashes := {}) -> Dictionary:
	failures.clear()
	var mode := BuildMode.BUILD
	for option in [[bindings_only, BuildMode.BINDINGS], [localization_index, BuildMode.LOCALIZATION], [sprite_index, BuildMode.SPRITES], [live_preview, BuildMode.LIVE]]:
		if not option[0]: continue
		if mode != BuildMode.BUILD: return failure("Choose one build operation.")
		mode = option[1]
	var request := {"editor_tree": editor_tree, "setup": completing_setup, "edits": source_edits, "hashes": expected_source_hashes}
	return build_registration(config_path, mode, request)

func build_registration(config_path: String, mode: BuildMode, request := {}) -> Dictionary:
	failures.clear()
	var build := _rebuild_registration.bind(config_path, mode, request)
	if mode == BuildMode.SPRITES and not FileAccess.file_exists(STORY_EDIT_JOURNAL) and not FileAccess.file_exists(BUILD_JOURNAL): return build.call()
	return with_build_writer(build)

func preview_registration(config_path: String, overlays: Dictionary, source_edits := {}) -> Dictionary:
	failures.clear()
	return _rebuild_registration(config_path, BuildMode.PREVIEW, {"editor_tree": true, "edits": source_edits, "overlays": overlays})

# Keep the background read private. Only the panel can request publication,
# after checking that the saved edits and the files still match this index.
class LocalizationPreparation:
	var config: Config
	var registration_hash: String
	var edits: Dictionary
	var inputs: Dictionary
	var source_set_current: Callable
	var outputs := {}
	var index := LocalizationIndex.new()

static func localization_draft(path: String, edits: Dictionary) -> LocalizationPreparation:
	if FileAccess.file_exists(BUILD_JOURNAL) or FileAccess.file_exists(STORY_EDIT_JOURNAL): return null
	var draft := LocalizationPreparation.new()
	draft.registration_hash = FileAccess.get_sha256(path)
	draft.config = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as Config
	if draft.config == null: return null
	draft.edits = edits
	return draft

static func prepare_localization(path: String, draft: LocalizationPreparation) -> LocalizationPreparation:
	var result := new()._rebuild_registration(path, BuildMode.LOCALIZATION, {"edits": draft.edits}, draft)
	if not result.success or draft.inputs[path] != draft.registration_hash: return null
	draft.index.collect_story(result, draft.config)
	return draft

static func localization_current(draft: LocalizationPreparation, path: String, edits: Dictionary) -> bool:
	if not draft.inputs.has(path) or draft.edits != edits or not draft.source_set_current.is_valid(): return false
	if FileAccess.file_exists(BUILD_JOURNAL) or FileAccess.file_exists(STORY_EDIT_JOURNAL): return false
	return publication_input_error(draft.inputs, draft.source_set_current).is_empty()

func publish_localization_bindings(draft: LocalizationPreparation) -> void:
	if not draft.outputs.is_empty():
		with_build_writer(_publish_build.bind(draft.outputs, draft.inputs, draft.source_set_current))

static func output_path_key(path: String, directory: DirAccess, case_sensitive: bool) -> String:
	var absolute := ProjectSettings.globalize_path(path)
	if not absolute.is_absolute_path(): absolute = ProjectSettings.globalize_path("res://").path_join(absolute)
	absolute = absolute.simplify_path()
	if directory != null:
		var parent := absolute.get_base_dir()
		var filename := absolute.get_file()
		# Renames replace a file link, but writes through a directory link land at its target.
		for _step in 256:
			var base := parent.get_base_dir()
			if parent.is_empty() or parent == base: break
			if directory.is_link(parent):
				var target := directory.read_link(parent)
				if not target.is_empty():
					parent = (target if target.is_absolute_path() else base.path_join(target)).simplify_path()
					continue
			filename = parent.get_file().path_join(filename)
			parent = base
		absolute = parent.path_join(filename)
	return absolute if case_sensitive else absolute.to_lower()

static func build_path_error(config: Config, config_path: String, report_path: String, bindings_path: String, publication_path: String) -> String:
	var root := config_path.get_base_dir()
	var directory := DirAccess.open(root)
	var case_sensitive := directory == null or directory.is_case_sensitive(ProjectSettings.globalize_path(root))
	var reserved := {}
	for path in [config_path, report_path, bindings_path, root.path_join(STORY_DEPENDENCIES), root.path_join(IMPORT_REPORT), root.path_join("build/assets.json"), root.path_join("project.json"), publication_path]:
		if path.is_empty(): continue
		reserved[output_path_key(path, directory, case_sensitive)] = path
	for output in [config.compiled_program, config.translation_path]:
		if output.is_empty(): continue
		var key := output_path_key(output, directory, case_sensitive)
		for other: String in reserved:
			if key == other or key.begins_with(other + "/") or other.begins_with(key + "/"):
				return "Build output path conflicts with %s: %s" % [reserved[other], output]
		reserved[key] = output
	return ""

func _rebuild_registration(config_path: String, mode: BuildMode, request := {}, draft: LocalizationPreparation = null) -> Dictionary:
	var editor_tree: bool = request.get("editor_tree", false)
	var completing_setup: bool = request.get("setup", false)
	var source_edits: Dictionary = request.get("edits", {})
	var expected_source_hashes: Dictionary = request.get("hashes", {})
	var source_overlays: Dictionary = request.get("overlays", {})
	var rebuild_modules := mode == BuildMode.CLEAN
	var bindings_only := mode == BuildMode.BINDINGS
	var localization_index := mode == BuildMode.LOCALIZATION
	var sprite_index := mode == BuildMode.SPRITES
	var live_preview := mode in [BuildMode.LIVE, BuildMode.PREVIEW]
	required_story_dependencies = []
	var root := config_path.get_base_dir()
	if not completing_setup and FileAccess.file_exists(root.path_join(".rendot-import-incomplete")):
		return failure("File ingestion is incomplete in " + root + ". Resolve the original write error and import into a new destination.")
	if not FileAccess.file_exists(config_path): return failure("Missing game registration: " + config_path)
	var registration_hash := FileAccess.get_sha256(config_path)
	var config: Resource = draft.config if draft != null else load(config_path)
	if config == null: return failure("Cannot read game registration: " + config_path)
	if not config is Config: return failure("Game registration must be a RenDot GameConfig resource: " + config_path)
	for language in config.deferred_translation_index:
		if config.translation_for(language) == null:
			return failure("Cannot read deferred translation catalog for '%s': %s" % [language, config.deferred_translation_index[language].path])
	if not is_finite(config.auto_forward_voice_delay) or config.auto_forward_voice_delay < 0: return failure("Auto-forward voice delay must be a finite nonnegative number.")
	var sources := {}
	var parsed_sources := {}
	var report_path := root.path_join("build/report.json")
	var bindings_path := root.path_join(StoryBindings.FILE_NAME)
	var publishes_build := mode in [BuildMode.BUILD, BuildMode.CLEAN]
	var translation_path: String = config.translation_path
	var translation_key := ""
	var translation_hash := ""
	var translation_outputs := {}
	var publication_path := ""
	var program_hash := ""
	if publishes_build:
		if not translation_path.is_empty():
			translation_key = ProjectSettings.localize_path(ProjectSettings.globalize_path(translation_path).simplify_path())
			publication_path = root.path_join("build/.rendot-translation-%s.json" % translation_key.sha256_text())
		var path_error := build_path_error(config, config_path, report_path, bindings_path, publication_path)
		if not path_error.is_empty(): return failure(path_error)
		var program_path: String = config.compiled_program
		if program_path.get_extension() not in ["res", "json"]: return failure("Choose a .res or .json path for the compiled program: " + program_path)
		if FileAccess.file_exists(program_path):
			program_hash = FileAccess.get_sha256(program_path)
			if program_hash.is_empty() or not compiled_output(program_path):
				return failure("Cannot replace an unrecognized compiled output: " + program_path + ". Choose a new output file.")
		var previous_report := read_json(report_path)
		var recorded = previous_report.get("translation_outputs")
		if recorded is Dictionary: translation_outputs = recorded
		if not translation_path.is_empty() and FileAccess.file_exists(translation_path):
			translation_hash = FileAccess.get_sha256(translation_path)
			var pending := read_json(publication_path)
			var generated := not translation_hash.is_empty() and translation_hash in [
				translation_outputs.get(translation_key), pending.get("previous"), pending.get("next")]
			if not generated and not recorded is Dictionary:
				# Before build reports recorded ownership, this was the scaffolded output path.
				generated = previous_report.get("compiler") == "godot-native-v1" \
					and translation_key == root.path_join("build/translations.json") and legacy_translation_output(translation_path)
			if not generated: return failure("Cannot replace an unrecognized translation output: " + translation_path + ". Choose a new output file.")
	var bindings_hash := FileAccess.get_sha256(bindings_path) if FileAccess.file_exists(bindings_path) else ""
	var bindings := ResourceLoader.load(bindings_path, "", ResourceLoader.CACHE_MODE_IGNORE) as StoryBindings if not bindings_hash.is_empty() else null
	var has_localizations: bool = config.translation_catalogs.keys().any(func(language): return not str(language).is_empty())
	if not sprite_index and bindings == null and (FileAccess.file_exists(bindings_path) or DirAccess.dir_exists_absolute(bindings_path)):
		return failure("Cannot read " + bindings_path + ". Restore the story bindings before rebuilding.")
	var updated_bindings := false
	var seed_catalogs := false
	if bindings == null and bindings_hash.is_empty() and (localization_index or has_localizations):
		bindings = StoryBindings.new()
	if bindings_only and bindings == null: return {"success": bindings_hash.is_empty()}
	var scan_issues := []
	var source_list := source_files(config, scan_issues)
	if not scan_issues.is_empty():
		var issue: Dictionary = scan_issues[0]
		var rejected := failure("%s: %s" % [issue.file, issue.message])
		rejected["issues"] = scan_issues
		if publishes_build:
			var report := {"schema": 1, "compiler": "godot-native-v1", "runnable": false,
				"errors": scan_issues.size(), "warnings": 0, "issues": scan_issues, "fidelity_verified": false}
			report["translation_outputs"] = translation_outputs
			write_json(report_path, report)
			if failures.is_empty(): rejected["report"] = report
			else: rejected.message += "\n" + "\n".join(failures)
		return rejected
	var source_set_current := func():
		var problems := []
		var current := source_files(config, problems)
		return problems.is_empty() and current == source_list
	var source_hashes := {config_path: registration_hash}
	for catalog in config.translation_catalogs.values():
		if catalog == null: continue
		var file_path: String = catalog.resource_path.get_slice("::", 0)
		if file_path.is_empty() or file_path == config_path: continue
		var digest := FileAccess.get_sha256(file_path)
		if digest.is_empty(): return failure("Cannot read translation catalog: " + file_path)
		source_hashes[file_path] = digest
	var digest_context := HashingContext.new()
	for relative in source_list:
		var source_path: String = config.source_root.path_join(relative)
		var file := FileAccess.open(source_path, FileAccess.READ)
		if file == null: return failure("Cannot read story script " + source_path + ": " + error_string(FileAccess.get_open_error()))
		var length := file.get_length()
		var bytes := file.get_buffer(length)
		if bytes.size() != length: return failure("Cannot read the complete story script: " + source_path)
		var decoded := Document.decode_source(bytes)
		if decoded.is_empty(): return failure("Story source must contain valid UTF-8: " + source_path)
		sources[relative] = decoded.text
		digest_context.start(HashingContext.HASH_SHA256)
		if not bytes.is_empty(): digest_context.update(bytes)
		source_hashes[source_path] = digest_context.finish().hex_encode()
	for relative in expected_source_hashes:
		var hash: String = sources[relative].sha256_text() if sources.has(relative) else ""
		if hash != expected_source_hashes[relative]: return failure("A script changed on disk during compilation.")
	if live_preview: sources.merge(source_overlays, true)
	if bindings_only and sources.size() == bindings.source_hashes.size() and sources.keys().all(func(path): return bindings.source_hashes.get(path) == sources[path].sha256_text()):
		return {"success": true}
	if editor_tree:
		for relative: String in sources: parsed_sources[relative] = SourceUnit.analyze(config.source_root.path_join(relative), sources[relative]).rows
	var native_calls := PackedStringArray()
	if not config.ending_ids.is_empty(): native_calls.append_array(Endings.CALLS)
	var achievement_calls := Achievements.names() if config.achievements != null else PackedStringArray()
	native_calls.append_array(achievement_calls)
	var cg_calls := CGGallery.names() if config.cg_gallery != null else PackedStringArray()
	native_calls.append_array(cg_calls)
	var catalog_issues := []
	var record_schemas := {}
	var function_signatures := {}
	var math_calls := {}
	for script in config.native_extensions:
		if NativeExtension.script_supported(script):
			var unresolved := []
			var names := PackedStringArray(preload("res://addons/rendot/editor/extension_names.gd").extension_names(script, unresolved))
			if script.get_base_script() == preload("res://addons/rendot/runtime/math_functions.gd"):
				math_calls.merge(script.get_script_constant_map().get("FUNCTIONS", {}))
			if script.get_base_script() == preload("res://addons/rendot/runtime/imported_functions.gd"):
				function_signatures.merge(script.get_script_constant_map().get("SIGNATURES", {}))
			if script.get_base_script() == preload("res://addons/rendot/runtime/record_factory.gd"):
				record_schemas.merge(script.get_script_constant_map().get("RECORDS", {}))
			if not unresolved.is_empty():
				if publishes_build: names = NativeExtension.legacy_call_names(script)
				else: catalog_issues.append(diagnostic(script.resource_path, 1, "native-extension", "Dynamic call_names is unavailable during analysis. Return a constant list of names for full checking.", "warning"))
			for name in names:
				if not config.ending_ids.is_empty() and name in Endings.CALLS:
					failures.append("Native extension conflicts with Endings: " + name)
				if name in achievement_calls: failures.append("Native extension conflicts with Achievements: " + name)
				if name in cg_calls: failures.append("Native extension conflicts with CG Gallery: " + name)
				native_calls.append(name)
		else: failures.append("Registered extension must inherit NativeExtension: " + (script.resource_path if script != null else "<unassigned>"))
	for id in config.interaction_scenes:
		if not interaction_scene_valid(config.interaction_scenes[id]):
			catalog_issues.append(diagnostic(config_path, 1, "interaction-scene", "Interaction Scenes require a StoryInteraction scene root: " + id, "error"))
	for role in config.story_wait_scenes:
		if role not in ["say", "nvl", "choice", "multiple_say"] or not interaction_scene_valid(config.story_wait_scenes[role]):
			catalog_issues.append(diagnostic(config_path, 1, "story-wait-scene", "Story Wait Scenes require a StoryInteraction scene for say, nvl, choice or multiple_say: " + role, "error"))
	if config.splash_scene != null:
		var catalogs := preload("res://addons/rendot/editor/native_catalogs.gd")
		var scene_script = catalogs.actor_script(config.splash_scene.get_state())
		if not catalogs.script_derives(scene_script, preload("res://addons/rendot/presentation/animation_interaction.gd")):
			catalog_issues.append(diagnostic(config.splash_scene.resource_path, 1, "native-splash", "Splash Scene requires an Animation Interaction root.", "error"))
	for channel in config.audio_channel_scenes:
		var scene: PackedScene = config.audio_channel_scenes[channel]
		var catalogs := preload("res://addons/rendot/editor/native_catalogs.gd")
		var script = catalogs.actor_script(scene.get_state()) if scene != null else null
		if channel.is_empty() or not catalogs.script_derives(script, preload("res://addons/rendot/presentation/audio_channel.gd")):
			catalog_issues.append(diagnostic(config_path, 1, "audio-channel-scene", "Audio channel requires a name and a scene with an AudioChannel root: " + channel, "error"))
	if config.mouse_cursors != null:
		var cursor_error: String = config.mouse_cursors.problem()
		if not cursor_error.is_empty(): catalog_issues.append(diagnostic(config_path, 1, "cursor", cursor_error, "error"))
	var ending_error := Endings.catalog_error(config.ending_ids)
	if not ending_error.is_empty(): catalog_issues.append(diagnostic(config_path, 1, "ending-catalog", ending_error, "error"))
	if config.text_decorators != null:
		for problem in config.text_decorators.errors(): catalog_issues.append(diagnostic(config_path, 1, "text-decorator", problem, "error"))
	if config.achievements != null:
		var achievements: Dictionary = config.achievements.catalog()
		if achievements.has("error"): catalog_issues.append(diagnostic(config_path, 1, "achievement", achievements.error, "error"))
	var catalog_records := StoryCatalogImport.records(config.characters, config.initial_state, catalog_issues, config.settings, dialogue_effects(config) if config.settings != null else null)
	var methods: Dictionary = config.story_method_catalog(native_calls)
	var indexed := asset_index(config, root, editor_tree)
	var assets: Dictionary = indexed.assets
	var cg_catalog = config.cg_gallery.catalog(config.asset_root, assets) if config.cg_gallery != null else null
	if cg_catalog is Dictionary and cg_catalog.has("error"):
		catalog_issues.append(diagnostic(config_path, 1, "cg-gallery", cg_catalog.error, "error"))
	var compiler := Compiler.new()
	var result := compiler.compile_sources(sources, {
		"profile": "rendot-v1", "native_calls": native_calls, "automatic_images": automatic_image_names(assets),
		"methods": methods.methods, "catalog_records": catalog_records, "catalog_endings": config.ending_ids,
		"decorator_settings": config.text_decorators, "achievements": config.achievements,
		"cg_gallery": cg_catalog, "parsed_sources": parsed_sources, "record_schemas": record_schemas, "function_signatures": function_signatures, "math_calls": math_calls,
	})
	if sprite_index:
		preload("res://addons/rendot/editor/native_catalogs.gd").bind_appearances(config, result)
		var index := read_story_index(result, compiler, sources, assets)
		if index.success: index["conflicts"] = indexed.conflicts
		if index.success and bindings != null and request.get("dialogue_ids", false):
			# Use the private bindings copy for translated previews without publishing an edit.
			bindings.bind(index.program, assets, config.automatic_voice_pattern, {}, {}, compiler.choice_lines)
		return index
	if bindings != null and not result.issues.any(func(issue): return issue.severity == "error"):
		var layouts := {}
		for file: String in sources:
			if bindings.source_hashes.get(file) == result.program.source_hashes[file] and bindings.source_layouts.has(file):
				layouts[file] = bindings.source_layouts[file]
			else:
				var rows: Array = parsed_sources[file] if parsed_sources.has(file) else Document.rows(sources[file])
				layouts[file] = StoryBindings.layout_hash(rows)
		var previous := [bindings.source_hashes, bindings.source_layouts, bindings.entries, bindings.unresolved]
		result.issues.append_array(bindings.bind(result.program, assets, config.automatic_voice_pattern, source_edits, layouts, compiler.choice_lines))
		# Keep the authored runtime pattern active until the game opts into bound voice.
		if not config.automatic_voice_pattern.is_empty():
			for op: Dictionary in result.program.instructions: op.erase("voice_asset")
		updated_bindings = previous != [bindings.source_hashes, bindings.source_layouts, bindings.entries, bindings.unresolved]
		seed_catalogs = completing_setup and has_localizations and bindings_hash.is_empty() and updated_bindings and not result.issues.any(func(issue): return issue.severity == "error")
		if updated_bindings and mode in [BuildMode.LOCALIZATION, BuildMode.BINDINGS, BuildMode.LIVE] and not result.issues.any(func(issue): return issue.severity == "error"):
			source_hashes[bindings_path] = bindings_hash
			if draft != null:
				draft.outputs[bindings_path] = bindings
			else:
				_publish_build({bindings_path: bindings}, source_hashes, source_set_current)
				if not failures.is_empty(): return failure(failures[0])
	if localization_index:
		if draft != null:
			source_hashes[bindings_path] = bindings_hash
			draft.inputs = source_hashes
			draft.source_set_current = source_set_current
		return read_story_index(result, compiler, sources, assets)
	if bindings_only:
		return {"success": not result.issues.any(func(issue): return issue.severity == "error"), "issues": result.issues}
	if config.initial_state != null:
		var state_schema: Dictionary = config.initial_state.field_values().schema
		if not state_schema.is_empty(): result.program["state_schema"] = state_schema
	var identity := {"name": config.title, "version": config.version}
	for record in result.program.native_initialization + result.program.native_defaults:
		if record.get("name") in ["config.name", "config.version"]:
			identity.erase(str(record.name).get_slice(".", 1))
	result.program["game_identity"] = identity
	var checked_fonts := {}
	if config.settings != null: BundledFonts.audit(config.settings.default_font, config.settings.resource_path, checked_fonts, catalog_issues)
	for screen in config.native_screens.values() + config.gui_scenes.values(): BundledFonts.audit(screen, config_path, checked_fonts, catalog_issues)
	# Freshly scaffolded template assets are imported by EditorFileSystem after setup.
	if (editor_tree or ResourceLoader.has_cached(config.main_scene)) and ResourceLoader.exists(config.main_scene):
		BundledFonts.audit(load(config.main_scene), config_path, checked_fonts, catalog_issues)
	result.issues.append_array(catalog_issues)
	for problem in methods.errors: result.issues.append(diagnostic(config_path, 1, "story-method", problem, "error"))
	NativeScreens.bind(config, result, NativeScreens.API.names() + native_calls + PackedStringArray(methods.methods.keys()))
	NativeCatalogs.bind_appearances(config, result)
	var world_errors := []
	var look_error := preload("res://addons/rendot/runtime/world_state.gd").look_error(config.parallax_settings())
	if not look_error.is_empty(): world_errors.append(look_error)
	var worlds := preload("res://addons/rendot/runtime/world_catalog.gd").index(config, world_errors)
	for problem in world_errors:
		result.issues.append(diagnostic(config_path, 1, "world3d", problem, "error"))
	if not worlds.is_empty(): result.program["world_catalog"] = worlds
	var world_views := {}
	for id in worlds:
		var metadata: Dictionary = worlds[id]
		world_views[id] = metadata.get("views", {}).keys()
		if not id.is_valid_unicode_identifier() or world_views[id].is_empty():
			result.issues.append(diagnostic(config_path, 1, "world3d", "Invalid 3D world or missing views: " + id, "error"))
		for path in metadata.get("regions", {}).values():
			if not ResourceLoader.exists(path, "PackedScene"):
				result.issues.append(diagnostic(config_path, 1, "world3d", "Missing 3D region: " + path, "error"))
		for path in metadata.get("view_resources", {}).values():
			if not ResourceLoader.exists(path):
				result.issues.append(diagnostic(config_path, 1, "world3d", "Missing 3D view resource: " + path, "error"))
	# Keep a small address index for prediction across unloaded story modules.
	if not world_views.is_empty():
		var shots := {}
		for address in result.program.instructions.size():
			var op: Dictionary = result.program.instructions[address]
			if op.op == "statement" and op.command in ["scene3d", "camera3d"]:
				shots[str(address)] = op.data
		result.program["world_shots"] = shots
	# Within a straight-line block a camera must belong to the selected scene.
	# After a branch, call or label the active scene may depend on runtime state.
	var selected_world := ""
	for op in result.program.instructions:
		if op.op in ["label", "jump", "return", "call", "branch", "menu", "scene", "noop"]:
			selected_world = ""
		if op.op != "statement" or op.command not in ["scene3d", "camera3d"]: continue
		if op.command == "scene3d": selected_world = op.data.world
		var exists: bool = world_views.get(selected_world, []).has(op.data.view) if not selected_world.is_empty() else world_views.values().any(func(names): return names.has(op.data.view))
		if not exists: result.issues.append(diagnostic(op.file, op.line, "world3d", "Unknown 3D world or view: " + selected_world + "/" + op.data.view, "error"))
	var environment_inputs := {}
	var environment_registry := {}
	for name in config.environment_scenes:
		var scene: PackedScene = config.environment_scenes[name]
		if name.is_empty():
			result.issues.append(diagnostic(config.resource_path, 1, "native-environment", "Environment scenes require non-empty names.", "error"))
			continue
		if scene == null:
			environment_registry[name] = ""
			result.issues.append(diagnostic(config.resource_path, 1, "native-environment", "Missing PackedScene for environment: " + name, "warning"))
			continue
		environment_registry[name] = scene.resource_path
		for path in preload("res://addons/rendot/editor/native_catalogs.gd").appearance_dependency_paths(scene): environment_inputs[path] = FileAccess.get_sha256(path)
	if not environment_inputs.is_empty(): result.program["native_environment_inputs"] = environment_inputs
	if not environment_registry.is_empty(): result.program["native_environments"] = environment_registry
	for op in result.program.instructions:
		if op.op != "invoke" or preload("res://addons/rendot/language/expressions.gd").new().call_name(op.call.func) != "stage.environment" or op.call.args.size() != 1: continue
		var argument: Dictionary = op.call.args[0]
		if argument.get("type") == "Constant" and argument.get("value") != null and not environment_registry.has(argument.value): result.issues.append(diagnostic(op.file, op.line, "native-environment", "Unknown environment scene: " + str(argument.value), "error"))
	var issues := []
	var stage_error := preload("res://addons/rendot/runtime/stage_state.gd").layer_error(config.stage_layers)
	if not stage_error.is_empty(): issues.append(diagnostic(config.resource_path, 1, "stage-layers", stage_error, "error"))
	issues.append_array(StageCalls.registry_issues(result.program, config.stage_layers, config.stage_scenes, indexed.conflicts))
	for op in result.program.instructions:
		if op.op in ["scene", "show", "hide"] and op.get("layer") is String and op.layer != "transient" and op.layer not in config.stage_layers: issues.append(diagnostic(op.file, op.line, "stage-layers", "Unknown stage layer: " + op.layer + ". Configure GameConfig.stage_layers.", "error"))
	issues.append_array(result.issues)
	var service_requirements := []
	var service_calls = preload("res://addons/rendot/presentation/optional_services.gd").CALLS
	for call in result.program.get("service_calls", []):
		var name: String = call.name
		if service_calls[name] not in native_calls:
			if service_calls[name] not in service_requirements: service_requirements.append(service_calls[name])
			issues.append(diagnostic(call.file, call.line, "native-service", name + " is disabled: synchronization provider missing. Register " + service_calls[name] + " in a NativeExtension.", "warning"))
	issues.append_array(indexed.issues)
	var image_names: Dictionary = result.program.images.duplicate()
	for name in result.program.get("automatic_images", []): image_names.get_or_add(name, {})
	for name in result.program.get("native_appearances", {}): image_names[name] = {"appearance": result.program.native_appearances[name]}
	for name in config.stage_scenes:
		if not image_names.has(name): image_names[name] = {}
	var gallery_paths := {}
	if cg_catalog is Dictionary and cg_catalog.has("entries"):
		var seen := {}
		for id in cg_catalog.order:
			for image in cg_catalog.entries[id]:
				if missing_image(image, image_names, assets):
					issues.append(diagnostic(config_path, 1, "cg-gallery", "Missing image for CG '%s': %s" % [id, image], "warning"))
				collect_story_images(image, result.program.images, assets, config.stage_scenes, gallery_paths, seen)
	for name in result.program.images:
		if config.stage_scenes.has(name): continue
		var image: Dictionary = result.program.images[name]
		for reference in declared_image_dependencies(image):
			if missing_image(reference, image_names, assets):
				issues.append(diagnostic(image.file, image.line, "missing-image", "Missing image in " + str(name) + ": " + reference, "error" if indexed.conflicts.has(reference) else "warning"))
		if image.has("movie"):
			for clip in [image.movie.play] + image.movie.get("queue", []):
				if not clip.is_empty() and Catalog.resolve(assets, clip).is_empty():
					issues.append(diagnostic(image.file, image.line, "missing-image", "Missing movie: " + clip, "warning"))
	for op in result.program.instructions:
		if op.op in ["show", "scene"]:
			var reference: String = op.image if op.image_expression == null else literal_image_reference(op.image_expression)
			if missing_image(reference, image_names, assets):
				var reason := "Missing declared or automatic image: " + reference
				if indexed.conflicts.has(reference): reason = "Ambiguous image '%s'. Choose a specific file: %s" % [reference, ", ".join(indexed.conflicts[reference])]
				issues.append(diagnostic(op.file, op.line, "missing-image", reason, "error" if indexed.conflicts.has(reference) else "warning"))
		if op.op == "invoke" and preload("res://addons/rendot/language/expressions.gd").new().call_name(op.call.func) == "media.cutscene" and op.call.args.size() == 1:
			var argument: Dictionary = op.call.args[0]
			if argument.get("type") == "Constant" and argument.get("value") is String:
				var video_path := Catalog.resolve(assets, argument.value)
				if video_path.is_empty():
					issues.append(diagnostic(op.file, op.line, "asset-video", "Missing cutscene: " + str(argument.value), "warning"))
				elif video_path.get_extension().to_lower() != "ogv":
					issues.append(diagnostic(op.file, op.line, "asset-video", "Cutscene requires Ogg Theora: " + str(argument.value), "error"))
		if op.has("audio"):
			for clip in AudioClip.literal_tracks(op.audio.file):
				if clip.has("error"):
					issues.append(diagnostic(op.file, op.line, "asset-audio", clip.error, "error"))
					continue
				if clip.has("silence"): continue
				var audio_path := Catalog.resolve_audio(assets, clip.file)
				if audio_path.is_empty():
					var reason := "Missing audio under assets/sounds/: " + str(clip.file)
					if indexed.conflicts.has(clip.file): reason = "Ambiguous audio '%s'. Choose a specific file: %s" % [clip.file, ", ".join(indexed.conflicts[clip.file])]
					issues.append(diagnostic(op.file, op.line, "asset-audio", reason, "error" if indexed.conflicts.has(clip.file) else "warning"))
				else:
					result.program.get_or_add("bound_audio", {})[clip.file] = audio_path
	var media_by_source := story_media(result.program, assets, config.stage_scenes, image_names, config.automatic_voice_pattern)
	var localized := LocalizedMedia.collect(config, assets, completing_setup)
	issues.append_array(localized.issues)
	if has_localizations:
		var index := LocalizationIndex.new()
		index.collect({"program": result.program, "assets": assets, "choice_lines": compiler.choice_lines}, config, false)
		# Setup records the new IDs in translation catalogs even if a screen or asset
		# blocks the first build. Preserve their bindings without publishing a program.
		if seed_catalogs and issues.any(func(issue): return issue.severity == "error"):
			source_hashes[bindings_path] = ""
			_publish_build({bindings_path: bindings}, source_hashes, source_set_current)
			if not failures.is_empty(): return failure(failures[0])
		var review := LocalizationReview.inspect(config, index, localized, completing_setup)
		# Setup records the original revisions in the new catalogs itself.
		for saved_path: String in review.get("published", {}):
			source_hashes[saved_path] = review.published[saved_path]
		issues.append_array(review.issues)
	result.program["localized_media"] = localized.languages
	result.program["localized_only_audio"] = localized.get("localized_only_audio", {})
	result.program["localized_audio_paths"] = localized.audio_paths
	for file in config.story_media:
		if not sources.has(file):
			issues.append(diagnostic(config_path, 1, "story-media", "Unknown story media source: " + file, "error"))
			continue
		var paths := PackedStringArray(media_by_source.get(file, []))
		for name in config.story_media[file]:
			var path := Catalog.resolve(assets, name)
			if path.is_empty(): issues.append(diagnostic(file, 1, "story-media", "Missing story media: " + name, "warning"))
			elif path not in paths: paths.append(path)
		media_by_source[file] = paths
	var errors := 0
	var warnings := 0
	var localization_warnings := 0
	for item in issues:
		if item.severity == "error": errors += 1
		else:
			warnings += 1
			if item.code in ["localization-review", "localized-media"]: localization_warnings += 1
	for message in failures:
		issues.append(diagnostic("", 1, "filesystem", message, "error"))
		errors += 1
	result.program.errors = []
	for item in issues:
		if item.severity == "error": result.program.errors.append("%s:%d: %s" % [item.file, item.line, item.message])
	result.program.hash = Compiler.fingerprint(result.program)
	var report := {"schema": 1, "compiler": "godot-native-v1", "runnable": errors == 0, "errors": errors, "warnings": warnings, "issues": issues, "source_hashes": result.program.source_hashes, "labels": result.program.labels.size(), "instructions": result.program.instructions.size(), "fidelity_verified": false}
	report["required_native_services"] = service_requirements
	report["localization_warnings"] = localization_warnings
	if errors == 0:
		var previous := StoryProgram.load_resource(config.compiled_program) if config.compiled_program.get_extension() == "res" else null
		result.program["continuations"] = preload("res://addons/rendot/runtime/save_continuations.gd").describe(
			result.program, config.legacy_save_contracts, config.storage_id, previous)
	if live_preview:
		if errors > 0: return failure(result.program.errors[0]).merged({"report": report})
		result.program["media_by_source"] = media_by_source
		return {"success": true, "program": result.program, "report": report}
	if errors == 0:
		var outputs := {}
		var required_assets: Dictionary = indexed.bindings.merged(localized.paths, true)
		for path in gallery_paths: required_assets[path] = path
		# Streamed scenes are referenced by path to keep them out of initial load.
		# Declare them for selected-resource exports without preloading them.
		var export_assets: Dictionary = required_assets if config.story_media_complete else assets.merged(localized.paths, true)
		for info in worlds.values():
			var paths_3d: Array = info.get("regions", {}).values() + info.get("view_resources", {}).values()
			if info.has("path"): paths_3d.append(info.path)
			for path in paths_3d:
				required_assets[path] = path
				export_assets[path] = path
		required_story_dependencies = story_dependency_paths(root, required_assets, media_by_source)
		outputs[root.path_join(STORY_DEPENDENCIES)] = story_dependencies(root, export_assets, media_by_source)
		var input_hashes := source_hashes.duplicate()
		input_hashes[bindings_path] = bindings_hash
		if updated_bindings: outputs[bindings_path] = bindings
		input_hashes[config.compiled_program] = program_hash
		if not translation_path.is_empty():
			var catalogs := preload("res://addons/rendot/editor/native_catalogs.gd").runtime_translations(config.translation_catalogs)
			var content := JSON.stringify(catalogs, "\t", true, true) + "\n"
			outputs[translation_path] = content
			input_hashes[translation_path] = translation_hash
			report["translation_outputs"] = translation_outputs.merged({translation_key: content.sha256_text()}, true)
		if config.compiled_program.get_extension() == "res":
			var native_program := StoryProgram.new()
			native_program.set_program(result.program)
			var end := 0
			for module in native_program.modules:
				module.localize(end)
				for path: String in media_by_source.get(module.source_file, []):
					var uid := ResourceLoader.get_resource_uid(path)
					module.media[path] = "" if uid == ResourceUID.INVALID_ID else ResourceUID.id_to_text(uid)
				var digest := JSON.stringify([module.instructions, module.media], "", true, true).sha256_text()
				var filename := "%d-%s.res" % [StoryProgram.StoryModule.FORMAT_VERSION, digest]
				var path: String = config.compiled_program.get_basename().path_join("modules").path_join(filename)
				end += module.instruction_count()
				native_program.modules_by_source[module.source_file] = native_program.module_paths.size()
				native_program.module_paths.append(path)
				native_program.module_ends.append(end)
				native_program.module_media.append(module.media)
				var cached := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as StoryProgram.StoryModule if not rebuild_modules and FileAccess.file_exists(path) else null
				if cached == null or cached.source_file != module.source_file or not cached.local_addresses \
						or cached.media != module.media or not cached.matches_instructions(module.instructions):
					module.encode()
					outputs[path] = module
			native_program.modules.clear()
			outputs[config.compiled_program] = native_program
		else:
			result.program["media_by_source"] = media_by_source
			outputs[config.compiled_program] = result.program
		if translation_path.is_empty(): report["translation_outputs"] = translation_outputs
		outputs[report_path] = report
		if not translation_path.is_empty():
			var next_hash: String = report.translation_outputs[translation_key]
			if next_hash != translation_hash:
				# Keep ownership recognizable if the JSON is published before the report.
				write_json(publication_path, {"previous": translation_hash, "next": next_hash})
		if failures.is_empty(): _publish_build(outputs, input_hashes, source_set_current)
		if failures.is_empty() and not publication_path.is_empty() and FileAccess.file_exists(publication_path):
			DirAccess.remove_absolute(publication_path)
	if not failures.is_empty():
		report.runnable = false
		for problem in failures:
			var issue := diagnostic("", 1, "filesystem", problem, "error")
			if issue in report.issues: continue
			report.issues.append(issue)
			report.errors += 1
	if not FileAccess.file_exists(BUILD_JOURNAL) and (errors > 0 or not failures.is_empty()):
		report["translation_outputs"] = translation_outputs
		var write_failures := failures.duplicate()
		failures.clear()
		write_json(report_path, report)
		failures.append_array(write_failures)
	var message := "Build complete."
	if not service_requirements.is_empty(): message = "Build complete with %d missing service integrations." % service_requirements.size()
	if localization_warnings > 0: message += " Localization warnings: %d." % localization_warnings
	if errors > 0: message = "Build failed. Blocking errors: %d." % errors
	if not failures.is_empty(): message = "\n".join(failures)
	return {"success": failures.is_empty(), "root": root, "config": config_path, "runnable": errors == 0 and failures.is_empty(), "report": report, "message": message}

static func compiled_output(path: String) -> bool:
	if path.get_extension() == "res": return StoryProgram.load_resource(path) != null
	var program := read_json(path)
	var fingerprint = program.get("hash")
	return program.get("version") == 2 and fingerprint is String and fingerprint.length() == 64 \
		and fingerprint.is_valid_hex_number() and program.get("labels") is Dictionary and program.get("instructions") is Array \
		and program.get("native_initialization") is Array and program.get("native_defaults") is Array

static func legacy_translation_output(path: String) -> bool:
	var json = JSON.parse_string(FileAccess.get_file_as_string(path))
	return json is Dictionary and json.values().all(func(catalog):
		return catalog is Dictionary and catalog.get("strings") is Dictionary and catalog.get("dialogue") is Dictionary \
			and catalog.keys().all(func(key): return key in ["strings", "dialogue", "gui", "window_title"]))

func read_story_index(result: Dictionary, compiler: Compiler, sources: Dictionary, assets: Dictionary) -> Dictionary:
	for issue: Dictionary in result.issues:
		if issue.severity == "error": return failure("%s:%d  %s" % [issue.file, issue.line, issue.message])
	return {"success": true, "program": result.program, "choice_lines": compiler.choice_lines,
		"branch_headers": compiler.branch_headers, "sources": sources, "assets": assets}

static func story_media(program: Dictionary, assets: Dictionary, scenes: Dictionary, image_names: Dictionary, voice_pattern := "") -> Dictionary:
	var by_source := {}
	var seen_by_source := {}
	var stage_candidates := {}
	var collect_stage := func(file: String, name: String) -> void:
		if name.is_empty(): return
		if not stage_candidates.has(name): stage_candidates[name] = stage_image_candidates(image_names, name)
		var paths: Dictionary = by_source.get_or_add(file, {})
		var seen: Dictionary = seen_by_source.get_or_add(file, {})
		for candidate: String in stage_candidates[name]:
			collect_story_images(candidate, program.images, assets, scenes, paths, seen)
	var expressions := preload("res://addons/rendot/language/expressions.gd").new()
	var definitions: Dictionary = program.get("definitions", {})
	var speaking = definitions.get("config.speaking_attribute", {}).get("value")
	var side_prefix = definitions.get("config.side_image_prefix_tag", {}).get("value", "side")
	var inline_image := RegEx.create_from_string("\\{image=([^}]+)\\}")
	var speakers := {}
	var speaker := ""
	for op: Dictionary in program.instructions:
		var paths: Dictionary = by_source.get_or_add(op.file, {})
		var audio: Dictionary = {}
		var transition = op.expression if op.op == "transition" else op.get("transition", op.get("screen_transition"))
		if transition != null:
			collect_transition_masks(transition, program.images, assets, scenes, paths, seen_by_source.get_or_add(op.file, {}))
		for line in [op] if op.op == "say" else op.get("choices", []):
			for tag in inline_image.search_all(line.text.replace("{{", "\u0004")):
				collect_story_images(tag.get_string(1), program.images, assets, scenes, paths, seen_by_source.get_or_add(op.file, {}))
		if op.op in ["show", "scene"]:
			if op.image_expression == null: collect_stage.call(op.file, op.image)
			else:
				var name := literal_image_reference(op.image_expression)
				var seen: Dictionary = seen_by_source.get_or_add(op.file, {})
				collect_story_images(name, program.images, assets, scenes, paths, seen)
		elif op.has("audio"):
			audio = op.audio.file
		elif op.op == "invoke":
			var function := expressions.call_name(op.call.func)
			if function in ["stage.transition", "stage.with_transition", "stage.queue_transition"]:
				collect_transition_masks(op.call, program.images, assets, scenes, paths, seen_by_source.get_or_add(op.file, {}))
			elif function == "media.cutscene" and op.call.args.size() == 1:
				var name := literal_image_reference(op.call.args[0])
				var path := Catalog.resolve(assets, name)
				if not path.is_empty(): paths[path] = true
			elif function in AudioClip.PLAY_ARGUMENTS or function in ["audio.play_effect", "audio.voice"]:
				if not op.call.args.is_empty(): audio = op.call.args[0]
				else:
					for keyword in op.call.keywords:
						if keyword.arg == AudioClip.PLAY_ARGUMENTS.get(function, ["filename"])[0]: audio = keyword.value
		elif op.op == "say":
			var path: String = op.get("voice_asset", "")
			if not op.has("voice_asset") and not voice_pattern.is_empty(): path = Catalog.resolve_audio(assets, voice_pattern.replace("{id}", str(op.identifier)))
			if not path.is_empty(): paths[path] = true
			if op.who != "extend": speaker = op.who if not op.who.is_empty() else "narrator"
			if not speakers.has(speaker):
				speakers[speaker] = StageCalls.character_binding(definitions, speaker).get("tag", "")
			if speakers[speaker].is_empty(): continue
			if side_prefix is String: collect_stage.call(op.file, side_prefix + " " + speakers[speaker])
			var temporary: Array = op.get("temporary_attributes", [])
			if speaking is String and op.get("interact", true): temporary = [speaking] + temporary
			for attributes: Array in [op.get("attributes", []), temporary]:
				if attributes.is_empty(): continue
				var request: String = speakers[speaker] + " " + " ".join(attributes)
				collect_stage.call(op.file, request)
				if side_prefix is String: collect_stage.call(op.file, side_prefix + " " + request)
		if audio.is_empty(): continue
		for clip in AudioClip.literal_tracks(audio):
			if clip.has("error") or clip.has("silence"): continue
			var path := Catalog.resolve_audio(assets, clip.file)
			if not path.is_empty(): paths[path] = true
	for call in program.get("stage_call_images", []): collect_stage.call(call.file, call.name)
	for file in by_source: by_source[file] = PackedStringArray(by_source[file].keys())
	return by_source

static func collect_transition_masks(node, images: Dictionary, assets: Dictionary, scenes: Dictionary, paths: Dictionary, seen: Dictionary) -> void:
	if not node is Dictionary: return
	if node.get("type") == "Call" and node.func.get("id") in ["ImageDissolve", "AlphaDissolve"] and not node.args.is_empty():
		collect_story_images(literal_image_reference(node.args[0]), images, assets, scenes, paths, seen)
	for child in node.get("args", node.get("elts", node.get("values", []))):
		collect_transition_masks(child, images, assets, scenes, paths, seen)
	for keyword in node.get("keywords", []):
		collect_transition_masks(keyword.value, images, assets, scenes, paths, seen)

static func stage_image_candidates(images: Dictionary, requested: String) -> PackedStringArray:
	var tag := requested.get_slice(" ", 0)
	if not ImageAttributes.flow_profile(images, tag).is_empty(): return PackedStringArray([tag])
	var result := PackedStringArray([requested])
	if images.has(requested) and not images[requested].has("appearance"): return result
	for candidate: String in images:
		if candidate == requested or candidate.get_slice(" ", 0) != tag: continue
		# The current tag can supply the candidate's omitted attributes.
		var selection := ImageAttributes.select({candidate: images[candidate]}, requested, candidate, false)
		if not selection.image.is_empty(): result.append(candidate)
	return result

static func collect_story_images(name: String, images: Dictionary, assets: Dictionary, scenes: Dictionary, paths: Dictionary, seen: Dictionary) -> void:
	var pending: Array[String] = [name]
	while not pending.is_empty():
		var image: String = pending.pop_back()
		if image.is_empty() or seen.has(image): continue
		seen[image] = true
		var scene: PackedScene = scenes.get(image)
		if scene != null and scene.resource_path.begins_with("res://"):
			paths[scene.resource_path] = true
			continue
		if images.has(image):
			var definition: Dictionary = images[image]
			for reference: String in declared_image_dependencies(definition): pending.append(reference)
			var movie: String = definition.get("movie", {}).get("play", "")
			if not movie.is_empty(): pending.append(movie)
			pending.append_array(definition.get("movie", {}).get("queue", []))
			continue
		var path := Catalog.resolve(assets, image)
		if not path.is_empty(): paths[path] = true

static func story_dependency_paths(root: String, assets: Dictionary, by_source: Dictionary) -> Array:
	var paths := {}
	for media in by_source.values():
		for path: String in media: paths[path] = true
	for path in assets.values():
		if path.begins_with("res://"): paths[path] = true
	for group in Catalog.Aliases.CATALOGS:
		var path := Catalog.Aliases.catalog_path(root, group)
		if FileAccess.file_exists(path): paths[path] = true
	return paths.keys()

static func story_dependencies(root: String, assets: Dictionary, by_source := {}) -> String:
	var ordered := story_dependency_paths(root, assets, by_source)
	ordered.sort()
	# External declarations expose the graph to ResourceLoader without loading media.
	var lines := PackedStringArray(['[gd_resource type="Resource" format=3]', ""])
	for path in ordered:
		var id := ResourceLoader.get_resource_uid(path)
		var uid := "" if id == ResourceUID.INVALID_ID else " uid=" + JSON.stringify(ResourceUID.id_to_text(id))
		var type := "VideoStream" if path.get_extension().to_lower() == "ogv" else "Resource"
		lines.append('[ext_resource type="%s"%s path=%s id="%d"]' % [type, uid, JSON.stringify(path), lines.size() - 1])
	lines.append_array(["", "[resource]", ""])
	return "\n".join(lines)

static func declared_image_dependencies(definition: Dictionary) -> Array:
	if definition.has("composition"):
		return preload("res://addons/rendot/editor/native_composition_import.gd").references(definition.composition)
	if definition.has("proxy"): return [definition.proxy.target]
	var dependencies := []
	for entry in definition.get("parts", []):
		for part in entry.get("conditions", [entry]):
			dependencies.append(literal_image_reference(part.image))
	if definition.has("frame_animation"):
		for clip in [definition.frame_animation] + definition.frame_animation.get("parallel_clips", []):
			for frame in clip.frames:
				if frame is String: dependencies.append(frame)
	if definition.has("movie"):
		for key in ["start_image", "image"]:
			if definition.movie.get(key) is String: dependencies.append(definition.movie[key])
	dependencies.append(literal_image_reference(definition.get("expression")))
	return dependencies

static func literal_image_reference(expression) -> String:
	return SourceUnit.literal_image(expression)

static func missing_image(name: String, images: Dictionary, assets: Dictionary) -> bool:
	return not name.is_empty() and name != "black" and not name.begins_with("#") and Catalog.resolve(assets, name).get_extension().to_lower() not in IMAGES and not ImageAttributes.possible(images, name)

static func source_files(config: Resource, issues := []) -> Array[String]:
	var result: Array[String] = []
	for path in Document.files(config.source_root, Document.STORY_EXTENSION, 0, issues):
		var relative := path.trim_prefix(config.source_root.trim_suffix("/") + "/")
		if not relative.begins_with("tl/"): result.append(relative)
	return result
