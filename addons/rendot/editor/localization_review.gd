@tool
extends RefCounted
## Reviews compare the published localization with the original it was approved against.
const Catalog = preload("res://addons/rendot/editor/localization_catalog.gd")
const Assets = preload("res://addons/rendot/runtime/asset_catalog.gd")
const Expressions = preload("res://addons/rendot/language/expressions.gd")

static func inspect(config: Resource, index, media: Dictionary, importing := false, include_text := true) -> Dictionary:
	var result := {"issues": [], "media": {}}
	var voices := dialogue_sources(index, config.automatic_voice_pattern)
	var hashes := {}
	for language: String in config.translation_catalogs:
		var catalog: Translation = config.translation_catalogs[language]
		if language.is_empty() or catalog == null: continue
		var entries := media_entries(media.languages.get(language, {}), voices, hashes)
		result.media[language] = entries
		if importing:
			var text_revisions := {}
			var legacy_revisions := {}
			var media_revisions := {}
			for entry in index.entries.values():
				if not Catalog.has_text(Catalog.reading(catalog, entry)): continue
				text_revisions[entry.key] = entry.source.sha256_text()
				if entry.kind == "dialogue" and entry.legacy is String: legacy_revisions[entry.legacy] = text_revisions[entry.key]
			for key: String in entries:
				if not entries[key].fingerprint.is_empty(): media_revisions[key] = entries[key].fingerprint
			if not text_revisions.is_empty() or not media_revisions.is_empty():
				var snapshot := Catalog.save_snapshot(config, language)
				var problem: String = snapshot.get("error", "")
				if problem.is_empty():
					var updated: Translation = snapshot.catalog.duplicate()
					updated.set_meta(Catalog.FINGERPRINTS, text_revisions)
					updated.set_meta(Catalog.LEGACY_FINGERPRINTS, legacy_revisions)
					updated.set_meta(Catalog.MEDIA_FINGERPRINTS, media_revisions)
					problem = Catalog.publish_snapshot(config, language, updated, snapshot)
				if not problem.is_empty(): result.issues.append(diagnostic(catalog.resource_path, 1, problem, "error"))
				else:
					catalog = config.translation_catalogs[language]
					result.get_or_add("published", {})[catalog.resource_path] = FileAccess.get_sha256(catalog.resource_path)
		var reported := {}
		for entry: Dictionary in index.entries.values() if include_text else []:
			var state := Catalog.review_state(catalog, entry)
			if state.is_empty(): continue
			var address: String = entry.id if entry.kind == "interface" and state == "stale" else entry.key
			if reported.has(address): continue
			reported[address] = true
			var file: String = entry.file if entry.kind == "interface" else config.source_root.path_join(entry.file)
			var description: String = (entry.slot + " · " if entry.kind == "interface" else "") + entry.source
			result.issues.append(diagnostic(file, maxi(1, entry.line), message(language, state, description)))
		var fingerprints: Dictionary = catalog.get_meta(Catalog.FINGERPRINTS, {})
		for key: String in fingerprints if include_text else {}:
			if (key.begins_with("dialogue/") or key.begins_with("choice/")) and not index.entries.has(key):
				result.issues.append(diagnostic(catalog.resource_path, 1, message(language, "stale", "original no longer exists: " + key)))
		if include_text:
			var captions: Dictionary = catalog.get_meta(&"rendot_native_captions", {})
			for file: String in captions:
				for slot: String in captions[file]:
					if not index.entries.has(file + ":" + slot) and not str(catalog.get_message(captions[file][slot])).is_empty():
						result.issues.append(diagnostic(file, 1, message(language, "stale", "original field no longer exists: " + slot)))
		var approved: Dictionary = catalog.get_meta(Catalog.MEDIA_FINGERPRINTS, {})
		for key: String in entries:
			var entry: Dictionary = entries[key]
			entry.state = "stale" if entry.fingerprint.is_empty() else ("" if approved[key] == entry.fingerprint else "stale") if approved.has(key) else "unverified"
			if not entry.state.is_empty():
				result.issues.append(diagnostic(entry.path, 1, message(language, entry.state, entry.original)))
	return result

static func media_entries(media: Dictionary, voices: Dictionary, hashes: Dictionary) -> Dictionary:
	var result := {}
	var spoken := {}
	for voice: Dictionary in voices.values():
		if not voice.recording.is_empty(): spoken.get_or_add(voice.recording, {})[voice.id] = [voice.text, voice.who]
	for source: String in media.get("files", {}):
		var path: String = media.files[source]
		var hash := resource_hash(source, hashes)
		if not hash.is_empty() and spoken.has(source): hash = JSON.stringify([hash, spoken[source]], "", true).sha256_text()
		result["file/" + source] = {"path": path, "original": source, "fingerprint": hash}
	for group: String in ["voices", "voice_overrides"]:
		for key: String in media.get(group, {}):
			var id := key.get_slice("--", 0)
			var voice: Dictionary = voices.get(id, {})
			var original: String = voice.get("id", id)
			var fingerprint := ""
			if not voice.is_empty():
				var recording: String = voice.recording
				fingerprint = JSON.stringify([voice.text, voice.who, resource_hash(recording, hashes)], "", true).sha256_text()
			result["voice/" + key] = {"path": media[group][key], "original": original, "fingerprint": fingerprint}
	return result

static func dialogue_sources(index, pattern: String) -> Dictionary:
	var result := {}
	var pending := ""
	var names := Expressions.new()
	for op: Dictionary in index.program.instructions:
		if op.op in ["label", "branch", "jump", "menu", "return"]: pending = ""
		if op.op == "invoke" and names.call_name(op.call.func) == "audio.voice":
			var argument: Dictionary = op.call.args.front() if not op.call.args.is_empty() else {}
			if argument.get("type") == "Constant" and argument.get("value") is String: pending = Assets.resolve_audio(index.assets, argument.value)
		elif op.has("audio") and (op.command == "play voice" or op.get("data", {}).get("dialogue_voice", false)):
			var argument: Dictionary = op.audio.file
			if argument.get("type") == "Constant" and argument.get("value") is String: pending = Assets.resolve_audio(index.assets, argument.value)
		if op.op != "say": continue
		var legacy: String = str(op.get("identifier", ""))
		var stable: String = str(op.get("story_id", ""))
		var asset: String = op.get("voice_asset", "")
		if asset.is_empty() and not pattern.is_empty(): asset = pattern.replace("{id}", legacy)
		var voice := {"id": "dialogue/" + (stable if not stable.is_empty() else legacy), "text": op.text, "who": op.who,
			"recording": pending if not pending.is_empty() else Assets.resolve_audio(index.assets, asset)}
		if not legacy.is_empty(): result[legacy] = voice
		if not stable.is_empty(): result[stable] = voice
		pending = ""
	return result

static func resource_hash(path: String, hashes: Dictionary) -> String:
	if path.is_empty() or not FileAccess.file_exists(path): return ""
	if hashes.has(path): return hashes[path]
	var files := {}
	var pending := [path]
	while not pending.is_empty():
		var file: String = pending.pop_back()
		if files.has(file): continue
		files[file] = FileAccess.get_sha256(file) if FileAccess.file_exists(file) else ""
		if file.get_extension().to_lower() not in ["tscn", "scn", "tres", "res"]: continue
		for dependency: String in ResourceLoader.get_dependencies(file):
			var target := dependency.split("::")[-1]
			if target.begins_with("res://"): pending.append(target)
			elif target.begins_with("uid://"): pending.append(ResourceUID.uid_to_path(target))
	if str(files[path]).is_empty(): return ""
	var digest := JSON.stringify(files, "", true).sha256_text()
	hashes[path] = digest
	return digest

static func confirm_media(config: Resource, language: String, key: String, fingerprint: String) -> String:
	var snapshot := Catalog.save_snapshot(config, language)
	if snapshot.has("error"): return snapshot.error
	var catalog: Translation = snapshot.catalog.duplicate()
	var approved: Dictionary = catalog.get_meta(Catalog.MEDIA_FINGERPRINTS, {}).duplicate()
	approved[key] = fingerprint
	catalog.set_meta(Catalog.MEDIA_FINGERPRINTS, approved)
	return Catalog.publish_snapshot(config, language, catalog, snapshot)

static func diagnostic(file: String, line: int, detail: String, severity := "warning") -> Dictionary:
	return {"file": file, "line": line, "code": "localization-review", "message": detail, "severity": severity}

static func message(language: String, state: String, detail: String) -> String:
	return "[%s] %s localization: %s" % [language, "Stale" if state == "stale" else "Unverified", detail]
