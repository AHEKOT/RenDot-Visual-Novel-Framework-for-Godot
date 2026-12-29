@tool
class_name RenDotLocalizedMedia
extends Resource
## Optional Inspector overrides for one registered language.
@export var voices: Dictionary[String, AudioStream] = {}
@export var textures: Dictionary[String, Texture2D] = {}
@export var audio: Dictionary[String, AudioStream] = {}
@export var scenes: Dictionary[String, PackedScene] = {}

const Assets = preload("res://addons/rendot/runtime/asset_catalog.gd")
const Document = preload("res://addons/rendot/language/source_document.gd")
const AUDIO := ["ogg", "wav", "mp3"]

static func collect(config: Resource, base_assets: Dictionary, imported := false) -> Dictionary:
	var result := {"languages": {}, "paths": {}, "audio_paths": {}, "issues": []}
	var root: String = config.resource_path.get_base_dir()
	for name: String in config.localized_only_audio:
		var base := original_path(name, base_assets, config.asset_root, root, imported)
		if base.is_empty() or (type_for(base) != "AudioStream" and not ResourceLoader.exists(base, "AudioStream")):
			issue(result, config.resource_path, "Unknown localized-only audio: " + name, "warning" if base.is_empty() else "error")
		else: result.get_or_add("localized_only_audio", {})[base] = true
	var languages: Array = config.translation_catalogs.keys()
	for language in config.localized_media:
		if language not in languages: languages.append(language)
	for language: String in languages:
		if language.is_empty() or language != language.validate_filename() or language in [".", ".."]: continue
		var profile = config.localized_media.get(language)
		var directory := root.path_join("localization").path_join(language)
		var media := {"voices": {}, "voice_overrides": {}, "files": {}}
		for path: String in Document.files(directory.path_join("voice")):
			if path.get_extension().to_lower() not in AUDIO: continue
			var id := path.get_file().get_basename()
			if media.voices.has(id) and (profile == null or not profile.voices.has(id)):
				issue(result, path, "Multiple automatic recordings for dialogue " + id)
			else: media.voices[id] = path
		var folder := directory.path_join("assets")
		for path: String in Document.files(folder):
			if type_for(path).is_empty(): continue
			var key: String = config.asset_root.path_join(path.trim_prefix(folder + "/"))
			if exists(key, imported): media.files[key] = path
			else: issue(result, path, "No original resource at " + key, "warning")
		var catalog: Translation = config.translation_catalogs.get(language)
		if catalog != null:
			var imported_files: Dictionary = catalog.get_meta("rendot_media_files", {})
			for key: String in imported_files:
				var path: String = imported_files[key]
				if exists(path, imported): media.files[key] = path
				else: issue(result, path, "Missing imported localized resource", "warning")
			var aliases: Dictionary = catalog.get_meta("rendot_media_aliases", {})
			for key: String in aliases:
				var path: String = aliases[key]
				if not type_for(path).is_empty() and exists(path, imported):
					media.get_or_add("aliases", {})[key] = path
			var recordings: Dictionary = catalog.get_meta("rendot_dialogue_voice", {})
			for id: String in recordings:
				var path: String = recordings[id]
				if exists(path, imported) and type_for(path) == "AudioStream": media.voice_overrides[id] = path
				else: issue(result, path, "Missing recording in translated dialogue", "warning" if not exists(path, imported) else "error")
		if profile != null:
			for id: String in profile.voices:
				var path := resource_path(profile.voices[id])
				if path.is_empty(): issue(result, profile.resource_path, "Assign an external recording to " + id, "warning" if profile.voices[id] == null else "error")
				else: media.voice_overrides[id] = path
			var classes := {"textures": "Texture2D", "audio": "AudioStream", "scenes": "PackedScene"}
			for field in classes:
				for name: String in profile.get(field):
					var base := original_path(name, base_assets, config.asset_root, root, imported)
					var path := resource_path(profile.get(field)[name])
					if base.is_empty() or path.is_empty(): issue(result, profile.resource_path, "Assign an existing original and external replacement for " + name, "warning" if base.is_empty() or profile.get(field)[name] == null else "error")
					elif type_for(base) != classes[field] and not ResourceLoader.exists(base, classes[field]): issue(result, path, "Replacement has a different resource type from " + base)
					else: media.files[base] = path
					if field == "audio" and not path.is_empty(): result.audio_paths[path] = path
		if not media.voices.is_empty() or not media.voice_overrides.is_empty() or not media.files.is_empty() or media.has("aliases"): result.languages[language] = media
		var voice_paths: Array = media.voices.values() + media.voice_overrides.values()
		for path in voice_paths: result.audio_paths[path] = path
		for path in voice_paths + media.files.values() + media.get("aliases", {}).values():
			result.paths[path] = path
			if type_for(path) == "AudioStream": result.audio_paths[path] = path
	return result

# The preference selects an indexed resource prefix, independently of text.
# Match entire path components and keep the most specific match across aliases.
static func path_replacements(assets: Dictionary, languages: Dictionary, mappings: Dictionary) -> Dictionary:
	if mappings.is_empty(): return {}
	var paths := {}
	for name: String in assets:
		if not name.is_absolute_path() and not type_for(name).is_empty(): paths[name] = assets[name]
	for language: String in languages:
		var media: Dictionary = languages[language]
		var prefix := "tl/" + language + "/"
		for name: String in media.get("aliases", {}):
			paths[prefix + name] = media.aliases[name]
		for name: String in assets:
			if paths.has(name) and media.files.has(assets[name]): paths[prefix + name] = media.files[assets[name]]
	var prefixes := {}
	for key: String in mappings:
		var source := "/".join(key.split("/", false))
		var destination := "/".join(str(mappings[key]).split("/", false))
		if not source.is_empty() and not destination.is_empty(): prefixes[source] = destination
	var replacements := {}
	var lengths := {}
	for name: String in paths:
		var cursor := name
		while not cursor.is_empty() and not prefixes.has(cursor):
			cursor = cursor.get_base_dir()
		if cursor.is_empty(): continue
		var original: String = paths[name]
		if cursor.length() <= lengths.get(original, 0): continue
		var replacement: String = paths.get(prefixes[cursor] + name.substr(cursor.length()), "")
		if not replacement.is_empty() and type_for(original) == type_for(replacement):
			replacements[original] = replacement
			lengths[original] = cursor.length()
	return replacements

static func original_path(name: String, assets: Dictionary, asset_root: String, root: String, imported: bool) -> String:
	var indexed := Assets.resolve(assets, name)
	if not indexed.is_empty(): return indexed
	var paths := [name] if name.begins_with("res://") else [asset_root.path_join(name), root.path_join(name)]
	for path: String in paths:
		if exists(path, imported): return path
	return ""

static func resource_path(resource: Resource) -> String:
	return resource.resource_path if resource != null and resource.resource_path.begins_with("res://") and not resource.resource_path.contains("::") else ""

static func exists(path: String, imported: bool) -> bool:
	return ResourceLoader.exists(path) or (imported and FileAccess.file_exists(path))

static func type_for(path: String) -> String:
	var extension := path.get_extension().to_lower()
	if extension in Assets.IMAGE_EXTENSIONS: return "Texture2D"
	if extension in AUDIO: return "AudioStream"
	return "PackedScene" if extension in ["tscn", "scn"] else ""

static func issue(result: Dictionary, path: String, message: String, severity := "error") -> void:
	result.issues.append({"file": path, "line": 1, "code": "localized-media", "message": message, "severity": severity})
