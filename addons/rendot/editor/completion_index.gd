@tool
extends RefCounted
## Static project symbols. Indexing never instantiates extensions or compiles a game.
const Worlds = preload("res://addons/rendot/runtime/world_catalog.gd")
const Document = preload("res://addons/rendot/language/source_document.gd")
const Service = preload("res://addons/rendot/editor/project_service.gd")
const API = preload("res://addons/rendot/language/native_api.gd")
const Runner = preload("res://addons/rendot/runtime/program_runner.gd")
const Endings = preload("res://addons/rendot/extensions/endings/ending_progress.gd")
const Achievements = preload("res://addons/rendot/extensions/achievements/achievements.gd")
const CGGallery = preload("res://addons/rendot/extensions/gallery/gallery.gd")
const BUILTIN_VARIABLES := ["persistent", "audio", "config", "gui", "preferences", "build", "bubble", "store", "nvl", "nvl_menu", "director", "director_readonly", "_return", "_last_say_who", "_in_replay"]
var config: Resource
var files: Dictionary = {}
var symbols: Dictionary = {}
var label_locations: Dictionary = {}
var story_methods := {}
var assets: Dictionary = {}
var channels: Array = []
var world_cache := {}
var generation := 0
var parse_count := 0

func camera_names(id: String, item: Dictionary) -> Dictionary:
	var path: String = item.path
	var aliases: Dictionary = item.entry.cameras if item.entry is Worlds.World else {}
	var stamp := [path, FileAccess.get_modified_time(path) if not path.is_empty() else 0, item.scene, aliases.hash(), item.get("placed_views", {}).hash()]
	if not world_cache.has(id) or world_cache[id].stamp != stamp:
		var info := Worlds.inspect(item, [])
		world_cache[id] = {"stamp": stamp, "names": info.get("views", {})}
	return world_cache[id].names

func configure(game: Resource) -> void:
	config = game
	files.clear()
	assets.clear()
	refresh()

func refresh(drafts: Dictionary = {}) -> void:
	if config == null: rebuild(); return
	var retained := {}
	for relative in Service.source_files(config):
		var path: String = config.source_root.path_join(relative).simplify_path()
		var source := FileAccess.get_file_as_string(path)
		var is_draft: bool = drafts.has(path) and drafts[path].text != drafts[path].saved
		if is_draft: source = drafts[path].text
		update_file(path, source, false)
		retained[path] = true
	for path in files.keys():
		if not retained.has(path): files.erase(path)
	channels = config.audio_channel_mixers.keys()
	refresh_assets()

func refresh_assets() -> void:
	world_cache.clear()
	assets = Service.asset_index(config, config.resource_path.get_base_dir(), true).assets
	rebuild()

func update_file(path: String, source: String, rebuild_now := true) -> bool:
	if files.has(path) and files[path].text == source: return false
	# Opened archive/report files are not part of the active project index.
	if rebuild_now and not files.has(path): return false
	parse_count += 1
	var unit := Service.SourceUnit.analyze(path, source)
	files[path] = {"text": source, "records": unit.symbols}
	if rebuild_now: rebuild()
	return true

func record(kind: String, key: String, path := "", line := 1) -> Dictionary:
	return {"kind": kind, "name": key, "path": path, "line": line}

func rebuild() -> void:
	symbols = {"label": {}, "character": {}, "image": {}, "audio": {}, "variable": {}, "transform": {}, "transition": {}, "screen": {}, "service": {}}
	label_locations.clear()
	story_methods = {}
	for key in BUILTIN_VARIABLES: symbols.variable[key] = record("variable", key)
	for key in Runner.BUILTIN_CONFIG.keys() + Runner.ReadingSettings.CONFIG.keys() + ["afm_voice_delay", "menu_include_disabled"]:
		var name := "config." + str(key)
		symbols.variable[name] = record("variable", name)
	for key in ["adv", "name_only", "nvl_narrator"]: symbols.character[key] = record("character", key)
	for key in Runner.BUILTIN_POSITIONS: symbols.transform[key] = record("transform", key)
	for key in Runner.BUILTIN_TRANSITIONS: symbols.transition[key] = record("transition", key)
	for key in API.names(): symbols.service[key] = record("service", key)
	for file in files.values():
		for item in file.records:
			symbols[item.kind][item.name] = item
			if item.has("also"): symbols[item.also][item.name] = item
			if item.has("qualified"): label_locations[item.qualified] = item
	for alias in assets:
		var extension := str(assets[alias]).get_extension().to_lower()
		if str(alias).get_extension().is_empty() and extension in Service.IMAGES and not symbols.image.has(alias):
			symbols.image[alias] = record("image", alias, assets[alias])
		elif str(alias).begins_with("audio.") and extension in Service.AUDIO and not symbols.audio.has(alias):
			symbols.audio[alias] = record("audio", alias, assets[alias])
	if config != null:
		if config.characters:
			for character in config.characters.characters:
				if character != null: symbols.character[character.alias] = record("character", character.alias, config.characters.resource_path)
		if config.initial_state:
			var groups: Dictionary = config.initial_state.field_values().groups
			for group in ["constants", "new_game", "profile"]:
				for key in groups[group]:
					var name: String = "persistent." + key if group == "profile" else key
					symbols.variable[name] = record("variable", name, config.initial_state.resource_path)
		for key in config.screen_names(): symbols.screen[key] = record("screen", key)
		for key in config.gui_screen_routes: symbols.screen[key] = record("screen", key)
		if config.achievements != null:
			for key in Achievements.names(): symbols.service[key] = record("service", key, config.achievements.resource_path)
			if not symbols.screen.has(Achievements.MENU): symbols.screen[Achievements.MENU] = record("screen", Achievements.MENU)
		if config.cg_gallery != null:
			var path: String = config.cg_gallery.resource_path
			for key in CGGallery.names(): symbols.service[key] = record("service", key, path)
			symbols.screen.get_or_add(CGGallery.MENU, record("screen", CGGallery.MENU))
			var catalog: Dictionary = config.cg_gallery.catalog(config.asset_root, assets)
			symbols.cg = {}
			for id in catalog.get("order", []): symbols.cg[id] = record("cg", id, path)
		for key in config.stage_scenes: symbols.image[key] = record("image", key)
		for extension in config.native_extensions:
			if extension == null: continue
			for key in extension_names(extension): symbols.service[key] = record("service", key, extension.resource_path)
		var methods: Dictionary = config.story_method_catalog(PackedStringArray(symbols.service.keys()))
		story_methods = methods.methods
		for binding in methods.bindings:
			if binding != null and methods.methods.has(binding.call_name):
				symbols.service[binding.call_name] = record("service", binding.call_name, binding.target_script.resource_path)
	else: channels = ["music", "sound", "voice"]
	generation += 1

func label_location(name: String, path: String, line: int) -> Dictionary:
	if name.begins_with("."):
		var scope := ""
		for item in files.get(path, {}).get("records", []):
			if item.line > line: break
			if item.has("qualified"): scope = item.qualified
		name = Document.qualify_label(name, scope)
	return label_locations.get(name, {})

static func extension_names(extension: Script) -> Array:
	return preload("res://addons/rendot/editor/extension_names.gd").extension_names(extension)

func names(kind: String, categories: Array = []) -> Array:
	var result: Array = symbols.get(kind, {}).keys()
	if not categories.is_empty():
		result = result.filter(func(key): return symbol_category(symbols[kind][key]) in categories)
	result.sort()
	return result

func symbol_category(item: Dictionary) -> String:
	var path: String = item.path
	if item.has("reference"):
		path = Service.Catalog.resolve_audio(assets, item.reference) if item.kind == "audio" else Service.Catalog.resolve(assets, item.reference)
	var category := asset_category(path)
	if not category.is_empty(): return category
	if item.kind == "audio": return "audio"
	match str(item.name).get_slice(" ", 0):
		"bg": return "backgrounds"
		"cg": return "cg"
		"side": return "sprites"
	return "images"

func asset_category(path: String) -> String:
	if config == null or not path.begins_with(config.asset_root + "/"): return ""
	var relative: String = path.trim_prefix(config.asset_root + "/")
	var folder := relative.get_slice("/", 0)
	if folder != "sounds": return folder
	var role := relative.get_slice("/", 1)
	if role in ["music", "voice"]: return role
	if role.begins_with("sfx") or role in ["sound", "sounds"]: return "sound"
	return "audio"

func audio_categories(channel: String) -> Array:
	var mixer: String = config.audio_channel_mixers.get(channel, channel) if config != null else channel
	if mixer == "voice" or (config != null and channel == config.dialogue_voice_channel): return ["voice"]
	if mixer == "music": return ["music", "audio"]
	if mixer in ["sound", "sfx"]: return ["sound", "audio"]
	return ["music", "sound", "audio"]

func paths(kind: String, prefix := "", asset_relative := false, categories: Array = []) -> Array:
	var by_resource := {}
	var query := prefix.to_lower()
	for alias in assets:
		var path: String = assets[alias]
		var extension := path.get_extension().to_lower()
		if kind == "audio" and extension in Service.AUDIO or kind == "image" and extension in Service.IMAGES or kind == "font" and (extension in ["ttf", "otf", "fnt", "fontdata"] or path.ends_with(".bitmapfont.res")) or kind == "video" and extension == "ogv":
			if not categories.is_empty() and asset_category(path) not in categories: continue
			# An unquoted image alias is a displayable name, not a filename.
			if kind != "font" and str(alias).get_extension().is_empty(): continue
			var canonical := ""
			if config != null:
				var root: String = config.asset_root if asset_relative else config.resource_path.get_base_dir()
				canonical = path.trim_prefix(root + "/")
			var filename_match: bool = asset_relative and alias == canonical and path.get_file().to_lower().begins_with(query)
			if not filename_match and not str(alias).to_lower().begins_with(query): continue
			var previous: String = by_resource.get(path, "")
			# Present one spelling per resource. Prefer its authored location;
			# an explicitly typed original alias prefix remains completable.
			if previous.is_empty() or alias == canonical or previous != canonical and (str(alias).length() < previous.length() or str(alias).length() == previous.length() and alias < previous): by_resource[path] = alias
	var result: Array = by_resource.values()
	result.sort()
	return result

func service_names(allow_commands: bool, initializing := false) -> Array:
	var result := []
	for service in names("service"):
		if service in ["storage.shared_set","storage.shared_save"] and (not allow_commands or initializing): continue
		if not allow_commands:
			if service in API.SUSPENDING or service in API.FILTER_COMMANDS: continue
			if config != null and config.achievements != null and service in Achievements.COMMANDS: continue
			if config != null and config.cg_gallery != null and service in CGGallery.COMMANDS: continue
		if initializing:
			var signature: Dictionary = story_methods.get(service, {})
			if service in API.SUSPENDING or service in ["story.exit", "story.set_return_stack", Endings.LOCK, Endings.UNLOCK]: continue
			if service in Achievements.COMMANDS or service in CGGallery.COMMANDS: continue
			if not signature.is_empty() and not signature.get("static", false): continue
		result.append(service)
	return result
