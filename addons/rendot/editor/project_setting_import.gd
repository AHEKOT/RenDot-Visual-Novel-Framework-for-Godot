@tool
extends RefCounted

const Settings = preload("res://addons/rendot/runtime/playback_settings.gd")
const Catalog = preload("res://addons/rendot/runtime/asset_catalog.gd")
const FIELDS := {
	"config.default_music_volume": "music_volume", "config.default_sfx_volume": "sound_volume", "config.default_voice_volume": "voice_volume",
	"config.has_music": "show_music_controls", "config.has_sound": "show_sound_controls", "config.has_voice": "voice_enabled",
	"preferences.text_cps": "text_speed", "preferences.afm_time": "auto_time", "preferences.wait_voice": "wait_for_voice", "preferences.voice_sustain": "sustain_voice",
	"config.auto_choice_delay": "auto_choice_delay", "config.afm_characters": "afm_characters", "config.afm_bonus": "afm_bonus", "config.allow_skipping": "allow_skipping", "config.fast_skipping": "fast_skipping", "config.skip_delay": "skip_delay",
	"preferences.afm_enable": "auto_forward_enabled", "preferences.afm_after_click": "auto_forward_after_click",
	"preferences.skip_unseen": "skip_unseen", "preferences.skip_after_choices": "skip_after_choices",
	"config.history_length": "history_entries", "config.nvl_list_length": "nvl_page_lines", "config.window": "dialogue_window",
	"config.autosave_slots": "autosave_slots", "config.quicksave_slots": "quicksave_slots",
}
const SOURCE_ONLY := ["build.name", "config.save_directory", "config.check_conflicting_properties", "config.allow_underfull_grids", "config.window_icon"]

# Native project and scene values are available before scripted initialization.
static func reads_before_declaration(records: Array) -> Dictionary:
	var pending := ["config.name", "config.version", "config.thumbnail_width", "config.thumbnail_height"]
	var reads := {}
	for record in records:
		if record.kind in ["screen", "image", "transform"]: continue
		for key in ["value", "test", "call", "target"]:
			if record.has(key): collect_pending_reads(record[key], pending, reads)
		if record.kind == "define" and not record.has("guards"): pending.erase(record.name)
		if pending.is_empty(): break
	return reads

static func collect_pending_reads(node: Variant, pending: Array, reads: Dictionary) -> void:
	if node is Array:
		for child in node: collect_pending_reads(child, pending, reads)
	elif node is Dictionary:
		if node.get("type") == "Attribute" and node.value == {"type": "Name", "id": "config"}:
			var key: String = "config." + node.attr
			if key in pending: reads[key] = true
		elif node == {"type": "Name", "id": "config"}:
			for key in pending: reads[key] = true
		else:
			for child in node.values(): collect_pending_reads(child, pending, reads)

# Retain source-only values when the project itself reads them, including indirect
# namespace access. Strip only declaration targets before looking for consumers.
static func source_reads(sources: Dictionary) -> Dictionary:
	var declaration := RegEx.create_from_string("(?m)^[ \\t]*(?:define|default)\\s+(?:-?\\d+\\s+)?(?:config|build)\\s*\\.\\s*\\w+\\s*=")
	var access := RegEx.create_from_string("\\b(config|build)\\b(?:\\s*\\.\\s*([A-Za-z_]\\w*))?")
	var reads := {}
	for source: String in sources.values():
		for row in preload("res://addons/rendot/language/source_document.gd").rows(source):
			for found in access.search_all(declaration.sub(row.text, "", true)):
				var field := found.get_string(2)
				reads[found.get_string(1) + "." + (field if not field.is_empty() else "*")] = true
	return reads

static func read_literal(kind: String, name: String, value: Variant, settings: Settings, order: int, origin: Dictionary, migration: Dictionary) -> bool:
	if FIELDS.has(name):
		if kind != ("default" if name.begins_with("preferences.") else "define"): return false
		var field: String = FIELDS[name]
		if not supported(field, value): return false
		settings.set(field, -1 if value == null else value)
		settings.initialization_order[name] = order
		return true
	if kind != "define": return false
	match name:
		"config.layers":
			var layers := preload("res://addons/rendot/runtime/stage_state.gd").stage_list(value)
			if layers.is_empty(): return false
			if migration.registration.has("stage_layers"): return true
			migration.registration.stage_layers = PackedStringArray(layers)
			return value == layers + preload("res://addons/rendot/runtime/stage_state.gd").INTERFACE_LAYERS or not migration.reads.has(name) and not migration.reads.has("config.*")
		"config.name", "config.version":
			if not value is String or value.is_empty(): return false
			migration.registration["title" if name == "config.name" else "version"] = value
			return not migration.init_reads.has(name)
		"config.thumbnail_width", "config.thumbnail_height":
			if not value is int or value < 1 or value > 8192 or migration.init_reads.has(name): return false
			migration.thumbnail_dimensions[name.trim_prefix("config.thumbnail_")] = value
			return true
		"config.window_icon":
			if not value is String: return false
			var path := Catalog.resolve(migration.assets, value)
			if path.get_extension().to_lower() not in ["png", "svg"]:
				migration.issues.append({"file": origin.file, "line": origin.line, "severity": "warning", "code": "project-icon", "message": "Choose a Godot project icon (PNG or SVG). Source icon: " + value})
				return false
			migration.project_icon = path
	if name in SOURCE_ONLY:
		return not migration.reads.has(name) and not migration.reads.has(name.get_slice(".", 0) + ".*")
	return false

static func supported(field: String, value: Variant) -> bool:
	match field:
		"music_volume", "sound_volume", "voice_volume":
			return (value is int or value is float) and value >= 0 and value <= 1
		"afm_characters", "afm_bonus", "skip_delay", "auto_choice_delay":
			return value != null and preload("res://addons/rendot/runtime/reading_settings.gd").error("config." + field, value).is_empty()
		"text_speed", "auto_time":
			return (value is int or value is float) and value >= 0 and value <= (200 if field == "text_speed" else 30)
		"autosave_slots", "quicksave_slots":
			return value is int and value >= 0 and value <= 1000
		"history_entries", "nvl_page_lines":
			return value == null or (value is int and value >= 0)
		"dialogue_window":
			return value in ["auto", "show", "hide"]
		_: return value is bool
