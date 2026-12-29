@tool
extends RefCounted
## Editing native Translation resources without replacing other messages or language data.

const Sequence = preload("res://addons/rendot/runtime/dialogue_translation.gd")
const Substitution = preload("res://addons/rendot/language/text_substitution.gd")
const Alternatives = preload("res://addons/rendot/language/text_alternatives.gd")
const WriterLock = preload("res://addons/rendot/runtime/writer_lock.gd")
const FINGERPRINTS := &"rendot_source_fingerprints"
const LEGACY_FINGERPRINTS := &"rendot_legacy_source_fingerprints"
const MEDIA_FINGERPRINTS := &"rendot_media_fingerprints"

static func reading(catalog: Translation, entry: Dictionary) -> Array[Dictionary]:
	if catalog == null: return [{"text": ""}]
	var text := str(catalog.get_message(entry.key))
	if not text.is_empty(): return [{"text": text}]
	if entry.kind == "dialogue":
		var legacy: String = entry.legacy
		var sequences: Dictionary = catalog.get_meta(&"rendot_dialogue", {})
		var stable = sequences.get(entry.key.trim_prefix("dialogue/"))
		if stable != null: return segments(stable)
		var old_key := "dialogue/" + legacy
		text = str(catalog.get_message(old_key))
		if not text.is_empty(): return [{"text": text}]
		if sequences.has(legacy): return segments(sequences[legacy])
		text = str(catalog.get_message(entry.source, old_key))
	elif entry.kind == "choice":
		text = str(catalog.get_message(entry.source))
	elif entry.kind == "interface":
		var old := previous_caption(catalog, entry)
		if not old.is_empty(): text = str(catalog.get_message(old))
	return [{"text": text}]

static func segments(value: Variant) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if value is Sequence: value = value.segments
	if value is Array: result.assign(value.duplicate(true))
	if value is String: result.append({"text": value})
	return result if not result.is_empty() else [{"text": ""}]

static func has_text(values: Array) -> bool:
	return values.any(func(segment): return not str(segment.get("text", "")).strip_edges().is_empty())

static func needs_review(catalog: Translation, entry: Dictionary) -> bool:
	return review_state(catalog, entry) != ""

static func review_state(catalog: Translation, entry: Dictionary) -> String:
	if catalog == null: return ""
	if entry.kind == "interface" and not previous_caption(catalog, entry).is_empty(): return "stale"
	var fingerprints: Dictionary = catalog.get_meta(FINGERPRINTS, {})
	if fingerprints.has(entry.key): return "" if fingerprints[entry.key] == entry.source.sha256_text() else "stale"
	if entry.kind == "dialogue":
		var legacy: Dictionary = catalog.get_meta(LEGACY_FINGERPRINTS, {})
		if legacy.has(entry.legacy): return "" if legacy[entry.legacy] == entry.source.sha256_text() else "stale"
	return "unverified" if has_text(reading(catalog, entry)) else ""

static func previous_caption(catalog: Translation, entry: Dictionary) -> String:
	var captions: Dictionary = catalog.get_meta(&"rendot_native_captions", {})
	var slot: String = entry.get("slot", "")
	var file: String = entry.get("file", "")
	if not slot.is_empty() and not file.is_empty():
		var previous: String = captions.get(file, {}).get(slot, "")
		if previous != entry.source and not str(catalog.get_message(previous)).is_empty(): return previous
	return ""

static func validation(entry: Dictionary, values: Array[Dictionary]) -> String:
	if values.is_empty() or values.any(func(segment): return str(segment.get("text", "")).strip_edges().is_empty()): return "Enter the translation for every part."
	if entry.kind == "interface" and entry.get("property", "text") != "text": return ""
	var scanner := Substitution.new()
	var expected := field_tokens(scanner, entry.source)
	var actual := []
	for segment in values:
		var text: String = segment.text
		actual.append_array(field_tokens(scanner, text))
		if not scanner.error.is_empty(): return scanner.error
		var problem: String = Alternatives.split(text).get("error", "")
		if not problem.is_empty(): return problem
	for token in expected:
		if token not in actual: return "Keep %s in the translation." % token
		actual.erase(token)
	return "Unexpected substitution %s." % actual[0] if not actual.is_empty() else ""

static func field_tokens(scanner: RefCounted, text: String) -> Array:
	return scanner.fields(text).map(func(field): return text.substr(field.start, field.end - field.start))

static func locale_name(locale: String) -> String:
	var name := TranslationServer.get_language_name(locale.get_slice("_", 0))
	if name.is_empty(): return locale
	return "%s (%s)" % [name, locale] if "_" in locale else name

static func normalized_locale(value: String) -> String:
	var code := value.strip_edges().replace("-", "_")
	if RegEx.create_from_string("^[a-zA-Z]{2,3}(_[a-zA-Z]{4})?(_([a-zA-Z]{2}|[0-9]{3}))?$").search(code) == null: return ""
	if code.get_slice("_", 0).to_lower() not in TranslationServer.get_all_languages(): return ""
	return TranslationServer.standardize_locale(code)

static func has_language(catalogs: Dictionary, locale: String) -> bool:
	if catalogs.has(locale): return true
	for key in catalogs:
		if not str(key).is_empty() and catalogs[key] != null and catalogs[key].locale == locale: return true
	return false

static func add_language(config: Resource, locale: String) -> String:
	if locale.is_empty(): return "Enter a locale such as en, fr or pt_BR."
	if has_language(config.translation_catalogs, locale): return "This language is already registered."
	var catalog := Translation.new()
	catalog.locale = locale
	return publish_new(config, locale, catalog, true)

static func save(config: Resource, language: String, entry: Dictionary, values: Array[Dictionary], expected: Array[Dictionary]) -> String:
	return save_entries(config, language, [{"entry": entry, "values": values, "baseline": expected}])

static func save_snapshot(config: Resource, language: String) -> Dictionary:
	var live: Translation = config.translation_catalogs.get(language)
	if live == null: return {"error": "Select a target language."}
	var path := live.resource_path
	var registration_hash := FileAccess.get_sha256(config.resource_path)
	if registration_hash.is_empty(): return {"error": "Could not read the game registration."}
	var latest := ResourceLoader.load(config.resource_path, "", ResourceLoader.CACHE_MODE_IGNORE)
	if latest == null: return {"error": "Could not read the game registration."}
	var changed := {"error": "The target catalog changed. Reload the game registration before saving."}
	if path.is_empty() or path.contains("::"):
		var embedded: Translation = latest.translation_catalogs.get(language)
		if embedded == null or embedded.locale != live.locale or not (embedded.resource_path.is_empty() or embedded.resource_path.contains("::")):
			return changed
		return {"catalog": embedded, "path": path, "hash": registration_hash, "registration": latest, "config_hash": registration_hash}
	var option: Dictionary = latest.translation_options().get(language, {})
	if option.get("path") != path or option.get("locale") != live.locale: return changed
	var hash := FileAccess.get_sha256(path) if FileAccess.file_exists(path) else ""
	if hash.is_empty(): return {"error": "Could not read the target catalog."}
	var on_disk := ResourceLoader.load(path, "Translation", ResourceLoader.CACHE_MODE_IGNORE) as Translation
	if on_disk == null or on_disk.locale != live.locale: return changed
	return {"catalog": on_disk, "path": path, "hash": hash, "registration": latest, "config_hash": registration_hash}

static func save_entries(config: Resource, language: String, changes: Array, snapshot := {}) -> String:
	if changes.is_empty(): return ""
	if snapshot.is_empty(): snapshot = save_snapshot(config, language)
	if snapshot.has("error"): return snapshot.error
	var on_disk: Translation = snapshot.catalog
	for change: Dictionary in changes:
		var error := validation(change.entry, change.values)
		if not error.is_empty(): return error
		if reading(on_disk, change.entry) != change.baseline: return "This translation changed on disk. Review it again before saving."
	var catalog := on_disk.duplicate() as Translation
	write_entries(catalog, changes)
	return publish_snapshot(config, language, catalog, snapshot)

static func publish_snapshot(config: Resource, language: String, catalog: Translation, snapshot: Dictionary) -> String:
	var path: String = snapshot.path
	if path.get_extension() != "tres" or path.contains("::") or snapshot.hash.is_empty():
		return publish_new(config, language, catalog, false, snapshot)
	var registration := config.resource_path
	var writer := WriterLock.new()
	var status := writer.acquire(lock_path(registration))
	if status != OK: return "Could not lock the game registration. " + error_string(status)
	if FileAccess.get_sha256(registration) != snapshot.config_hash:
		writer.release()
		return "The game registration changed. Reload before saving."
	var target_writer := WriterLock.new()
	var published := {}
	status = target_writer.acquire(lock_path(path))
	if status == OK: status = save_resource(catalog, path, snapshot.hash, target_writer, published)
	var latest: Resource = snapshot.registration
	if status == OK and latest.can_defer_translations():
		var options: Dictionary = latest.translation_options()
		var updated: Dictionary = latest.translation_option(catalog, path)
		if options[language] != updated:
			options[language] = updated
			latest.deferred_translation_index = options
			status = save_resource(latest, registration, snapshot.config_hash, writer)
			if status != OK:
				var restored := save_resource(snapshot.catalog, path, published.hash, target_writer)
				if restored != OK:
					target_writer.release()
					writer.release()
					return "The language index could not be updated and the catalog could not be restored. Reload before editing."
	target_writer.release()
	writer.release()
	if status != OK: return "Could not save the translation. " + error_string(status)
	catalog.take_over_path(path)
	config.translation_catalogs[language] = catalog
	config.emit_changed()
	return ""

static func write_entry(catalog: Translation, entry: Dictionary, values: Array[Dictionary]) -> void:
	write_entries(catalog, [{"entry": entry, "values": values}])

static func write_entries(catalog: Translation, changes: Array) -> void:
	for change in changes:
		if change.values.is_empty(): return
	var sequences: Dictionary = catalog.get_meta(&"rendot_dialogue", {}).duplicate()
	var captions: Dictionary = catalog.get_meta(&"rendot_native_captions", {}).duplicate(true)
	var fingerprints: Dictionary = catalog.get_meta(FINGERPRINTS, {}).duplicate()
	for change: Dictionary in changes:
		var entry: Dictionary = change.entry
		var values: Array[Dictionary] = change.values
		catalog.erase_message(entry.key)
		if entry.kind == "dialogue": sequences.erase(entry.key.trim_prefix("dialogue/"))
		if entry.kind == "dialogue" and (values.size() > 1 or values[0].keys().size() > 1):
			var sequence := Sequence.new()
			sequence.segments.assign(values.duplicate(true))
			sequences[entry.key.trim_prefix("dialogue/")] = sequence
		else:
			catalog.add_message(entry.key, values[0].text)
		if entry.kind == "interface":
			for placement in entry.placements: captions.get_or_add(placement[0], {})[placement[1]] = entry.key
		fingerprints[entry.key] = entry.source.sha256_text()
	if sequences.is_empty(): catalog.remove_meta(&"rendot_dialogue")
	else: catalog.set_meta(&"rendot_dialogue", sequences)
	if not captions.is_empty(): catalog.set_meta(&"rendot_native_captions", captions)
	catalog.set_meta(FINGERPRINTS, fingerprints)

static func publish_new(config: Resource, language: String, catalog: Translation, adding_language := false, snapshot := {}) -> String:
	var path: String = config.resource_path.get_base_dir().path_join("localization").path_join(language.validate_filename() + ".tres")
	if FileAccess.file_exists(path): return "A translation resource already exists at " + path
	var latest: Resource = snapshot.get("registration")
	var config_hash: String = snapshot.get("config_hash", "")
	if latest == null:
		config_hash = FileAccess.get_sha256(config.resource_path)
		latest = ResourceLoader.load(config.resource_path, "", ResourceLoader.CACHE_MODE_IGNORE)
	if latest == null: return "Could not read the game registration."
	var index: Dictionary = latest.deferred_translation_index
	for key in index:
		var file: String = index[key].path
		var stored := ResourceLoader.load(file, "Translation", ResourceLoader.CACHE_MODE_IGNORE) as Translation if FileAccess.file_exists(file) else null
		if stored == null:
			return "Cannot read deferred translation catalog for '%s': %s" % [key, file]
		var live: Translation = latest.translation_for(key)
		if live == null or latest.translation_option(live, file) != latest.translation_option(stored, file):
			return "The translation catalog changed. Reload before saving: " + file
	if adding_language and has_language(latest.translation_catalogs, language): return "This language is already registered."
	var status := DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var published := {}
	if status == OK: status = save_resource(catalog, path, "", null, published)
	if status != OK: return "Could not create the catalog. " + error_string(status)
	catalog.take_over_path(path)
	latest.translation_catalogs[language] = catalog
	status = save_resource(latest, config.resource_path, config_hash)
	if status != OK:
		if FileAccess.file_exists(path) and FileAccess.get_sha256(path) == published.hash:
			DirAccess.remove_absolute(path)
		return "Could not register the language. " + error_string(status)
	config.translation_catalogs = latest.translation_catalogs
	config.emit_changed()
	return ""

static func lock_path(path: String) -> String:
	return path.get_base_dir().path_join("." + path.get_file() + ".rendot-writer")

static func save_resource(resource: Resource, path: String, expected: String, held: WriterLock = null, published: Variant = null) -> Error:
	# ResourceSaver notifies the editor about saved paths. Keep staging outside its index.
	var directory := path.get_base_dir().path_join(".rendot-localization-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	var status := DirAccess.make_dir_absolute(directory)
	if status != OK: return status
	var pending := directory.path_join(path.get_file())
	var uid := saved_uid(path) if not expected.is_empty() else ResourceUID.INVALID_ID
	status = ResourceSaver.save(resource, pending)
	if status == OK and uid != ResourceUID.INVALID_ID:
		status = ResourceSaver.set_uid(pending, uid)
		if status == OK and saved_uid(pending) != uid: status = ERR_FILE_CORRUPT
	# A rollback must match our own bytes, even if another editor has since replaced them.
	if status == OK and published != null:
		published.hash = FileAccess.get_sha256(pending)
		if published.hash.is_empty(): status = ERR_FILE_CANT_READ
	if status == OK:
		var writer := WriterLock.new() if held == null else held
		if held == null: status = writer.acquire(lock_path(path))
		if status == OK:
			var actual := FileAccess.get_sha256(path) if FileAccess.file_exists(path) else ""
			status = DirAccess.rename_absolute(pending, path) if actual == expected else ERR_BUSY
			if held == null: writer.release()
	if status == OK and Engine.is_editor_hint():
		EditorInterface.get_resource_filesystem().update_file.call_deferred(path)
	if FileAccess.file_exists(pending): DirAccess.remove_absolute(pending)
	if FileAccess.file_exists(pending + ".uidren"): DirAccess.remove_absolute(pending + ".uidren")
	DirAccess.remove_absolute(directory)
	return status

static func saved_uid(path: String) -> int:
	if Engine.is_editor_hint() or path.get_extension().to_lower() != "tres": return ResourceLoader.get_resource_uid(path)
	# Outside the editor, ResourceLoader looks in the UID cache instead of reading the file.
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null: return ResourceUID.INVALID_ID
	var uid := file.get_line().get_slice(' uid="', 1).get_slice('"', 0)
	return ResourceUID.text_to_id(uid)
