@tool
extends RefCounted
## One shared story compilation for the character and sprite tabs.
const Story = preload("story_index.gd")
const Retag = preload("retag.gd")
const Project = preload("../../editor/project_service.gd")
const References = preload("references.gd")
const Portrait = preload("side_portrait.gd")
const Batch = preload("batch.gd")
const Catalog = preload("../../editor/localization_catalog.gd")
# VNCCS Emotion Studio defaults, also available when the server is offline.
const EMOTIONS := "res://addons/rendot/extensions/vnccs_sprites/emotions.json"
const PREFS := "vnccs_costumes"
var game: Resource
var compiled := {}
var unsaved_sources: Callable
signal source_saved(path: String, previous: String, updated: String)
signal sides_indexed
var entries := {}
var side_entries := {}
var portrait_checks := {}
var actors := {}
var costumes := {}
var settings := {}
var edits := {}
var emotions := {}
var emotion_tags := {}
var presets_by_tag := {}
var scanned := false
var pose_progress := {}
var cyrillic := RegEx.create_from_string("[\\x{0400}-\\x{04FF}]")

func _init() -> void:
	read_emotions({})

func set_game(value: Resource) -> void:
	if value == game: return
	game = value
	compiled = {}
	entries.clear()
	side_entries.clear()
	portrait_checks.clear()
	actors.clear()
	costumes.clear()
	edits.clear()
	scanned = false
	settings = EditorInterface.get_editor_settings().get_project_metadata("rendot", PREFS, {})

func scan() -> String:
	if game == null or game.characters == null: return "Register a game with stage characters."
	var result := Project.new().build_registration(game.resource_path, Project.BuildMode.SPRITES, {"dialogue_ids": true})
	if not result.success: return result.message
	compiled = result
	entries.clear()
	side_entries.clear()
	actors.clear()
	costumes.clear()
	for actor: Resource in game.characters.characters:
		if actor == null or actor.alias.is_empty(): continue
		var tag: String = actor.stage_tag()
		if tag.is_empty() or actors.has(tag): continue
		var story := Story.new()
		story.include_existing = true
		story.include_sides = true
		story.index_story(game, compiled, tag, actor.alias)
		actors[tag] = actor
		var outfits: Array = story.costumes.keys()
		for id: String in story.entries:
			var entry: Dictionary = story.entries[id]
			if Story.is_side_asset(actor.custom_sprite_folder) and not entry.get("side", false): continue
			if entry.costume.to_lower() not in outfits: outfits.append(entry.costume.to_lower())
			entries[id] = {"story": story, "entry": entry, "file": story.existing.get(id, "")}
		outfits.sort()
		costumes[tag] = outfits if not outfits.is_empty() else ["default"]
	order_by_story(compiled.program)
	for id: String in entries.keys():
		if entries[id].entry.get("side", false):
			side_entries[id] = entries[id]
			entries.erase(id)
	scanned = true
	sides_indexed.emit()
	return ""

func item_for(id: String) -> Dictionary:
	return entries.get(id, side_entries.get(id, {}))

func order_by_story(program: Dictionary) -> void:
	if entries.is_empty(): return
	var index := Story.LocalizationIndex.new()
	index.program = program
	var ranks := {}
	for label in index.ordered_story_labels(game):
		ranks[program.labels[label]] = ranks.size()
	var scopes: Dictionary = entries.values()[0].story.scopes
	var earlier := func(a: int, b: int) -> bool:
		var left: int = ranks.get(scopes[a], ranks.size())
		var right: int = ranks.get(scopes[b], ranks.size())
		return a < b if left == right else left < right
	for item: Dictionary in entries.values(): item.entry.uses.sort_custom(earlier)
	var ids := entries.keys()
	ids.sort_custom(func(a, b): return earlier.call(entries[a].entry.uses[0], entries[b].entry.uses[0]))
	var ordered := {}
	for id in ids: ordered[id] = entries[id]
	entries = ordered

func costume(tag: String, outfit: String) -> Dictionary:
	return settings.get_or_add(tag, {}).get_or_add(outfit.to_lower(), {})

func save_settings() -> void:
	EditorInterface.get_editor_settings().set_project_metadata("rendot", PREFS, settings)

func costume_reference(tag: String, outfit: String) -> Dictionary:
	return References.candidate(costume(tag, outfit))

func side_reference(tag: String, outfit: String, model_name: String, resolution: float) -> Dictionary:
	var data := costume(tag, outfit)
	var extra: String = data.get("extra", "")
	var path := References.resolve(extra)
	if not path.is_empty():
		if not portrait_checks.has(extra):
			portrait_checks[extra] = Portrait.suitable(Batch.read_source_image(path))
		if portrait_checks[extra]: return {"path": extra}
	var base: String = data.get("base", "")
	var key := JSON.stringify([base, model_name, resolution])
	var saved: Dictionary = data.get("side_portrait", {})
	if saved.get("source") == key and not References.resolve(saved.get("image", "")).is_empty():
		return {"path": saved.image}
	if References.resolve(base).is_empty(): return {}
	return {"path": base, "portrait_source": key}

func remember_portrait(tag: String, outfit: String, source: String, image: String) -> void:
	costume(tag, outfit).side_portrait = {"source": source, "image": image}
	if Engine.is_editor_hint(): save_settings()

func reference_snapshot(id: String, row: Dictionary) -> String:
	var reference: Dictionary = row.get("reference", {})
	var snapshot: String = reference.get("snapshot", reference.get("path", ""))
	if not References.resolve(snapshot).is_empty(): return snapshot
	var item: Dictionary = entries[id]
	var data := costume(item.story.tag, item.entry.costume)
	snapshot = data.get("pose_sources", {}).get(id, "")
	# Legacy entries can contain a game path. Only use stored Connector snapshots.
	return snapshot if not References.resolve(snapshot).is_empty() else ""

func character_age(tag: String, outfit: String) -> int:
	var data := costume(tag, outfit)
	var actor: Resource = actors[tag]
	var age = data.get("age", data.get("creator", {}).get("info", {}).get("age",
		actor.get_meta("vnccs_age", actor.get_meta("age", 25))))
	return clampi(int(age), 1, 100) if str(age).is_valid_float() and float(age) > 0 else 25

func character_sex(tag: String, outfit: String) -> String:
	var data := costume(tag, outfit)
	var actor: Resource = actors[tag]
	var sex := str(data.get("sex", data.get("creator", {}).get("info", {}).get("sex",
		actor.get_meta("vnccs_sex", actor.get_meta("sex", "female"))))).strip_edges().to_lower()
	return sex if sex in ["male", "female"] else "female"

func pose_context(id: String, row: Dictionary) -> Dictionary:
	var item: Dictionary = entries[id]
	var tag: String = item.story.tag
	var outfit: String = item.entry.costume
	var data := costume(tag, outfit)
	var age := character_age(tag, outfit)
	var sex := character_sex(tag, outfit)
	var path := References.resolve(data.get("base", ""))
	if path.is_empty(): path = References.resolve(reference_snapshot(id, row))
	return {"path": path, "age": age, "sex": sex, "source": [path, age, sex],
		"frame_policy":actors[tag].get_meta("vnccs_frame",{})}

func studio_pose(id: String) -> Dictionary:
	var item: Dictionary = entries[id]
	return costume(item.story.tag, item.entry.costume).get("poses", {}).get(id, {})

func pose_ready(id: String) -> bool:
	if not entries.has(id): return false
	var state := studio_pose(id)
	# Older poses only kept a draft while queued for generation.
	return state.has("draft") and state.get("prepared", true)

func save_pose(id: String, state: Dictionary, persist := true) -> void:
	var item: Dictionary = entries[id]
	var poses: Dictionary = costume(item.story.tag, item.entry.costume).get_or_add("poses", {})
	var previous: Dictionary = poses.get(id, {})
	if not state.has("draft") and previous.has("draft"):
		state.draft = previous.draft
		state.prepared = pose_ready(id)
	poses[id] = state
	if persist: save_settings()

func read_emotions(catalog: Dictionary) -> void:
	var bundled := Project.read_json(EMOTIONS)
	var natural_prompts := {}
	emotions.clear()
	emotion_tags.clear()
	presets_by_tag.clear()
	for category in bundled.values() + catalog.values():
		if not category is Array: continue
		for item in category:
			if not item is Dictionary or not item.get("safe_name") is String: continue
			var preset: String = item.safe_name
			var natural: String = item.natural_prompt.strip_edges() if item.get("natural_prompt") is String else ""
			var tags: String = item.description.strip_edges() if item.get("description") is String else ""
			if preset.is_empty() or (natural.is_empty() and tags.is_empty()): continue
			# Older servers may send only tags for a built-in Emotion Studio preset.
			if natural.is_empty(): natural = natural_prompts.get(preset, "The character expresses " + preset.replace("-", " ") + ".")
			natural_prompts[preset] = natural
			emotion_tags[preset] = tags
			emotions[preset] = natural if tags.is_empty() else natural + "\n\nEmotion Tags: " + tags
			presets_by_tag.get_or_add(emotion_tag(preset), preset)

static func emotion_tag(preset: String) -> String:
	# A trailing digit in a preset name belongs to the expression, not the pose.
	var tag := preset.to_lower().replace("-", "_").replace(" ", "_")
	var digits := ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine"]
	for i in digits.size(): tag = tag.replace(str(i), digits[i])
	return tag

func story_saved(paths: Array) -> void:
	for path: String in paths:
		var file := path.trim_prefix(game.source_root.trim_suffix("/") + "/")
		var previous: String = compiled.sources[file]
		var updated := FileAccess.get_file_as_string(path)
		source_saved.emit(path, previous.replace("\r\n", "\n").trim_prefix("\ufeff"), updated.replace("\r\n", "\n").trim_prefix("\ufeff"))

func choose_preset(id: String, occurrence: int, preset: String, row: Dictionary) -> Dictionary:
	if not emotions.has(preset): return {"error": "Choose a current sprite and emotion."}
	return rename_emotion(id, occurrence, emotion_tag(preset), row, preset)

func rename_emotion(id: String, occurrence: int, tag: String, row: Dictionary, preset := "") -> Dictionary:
	if not entries.has(id): return {"error": "Choose a current sprite."}
	if Retag.emotion_name.search(tag) == null:
		return {"error": "Use lowercase English emotion words joined by underscores, without a pose number."}
	var item: Dictionary = entries[id]
	if occurrence < 0 or occurrence >= item.entry.uses.size(): return {"error": "Select a story occurrence."}
	var values := prompt(id, true, row)
	var description := expression(values) if preset.is_empty() else str(emotions[preset])
	values.preset = preset
	values.emotion = description
	if preset.is_empty(): values.custom = description
	# A choice belongs to the draft until a specific render is imported.
	values.erase("retag")
	if tag != item.entry.emotion:
		var address: int = item.entry.uses[occurrence]
		var op: Dictionary = item.story.code[address]
		values.retag = {"tag": tag, "address": address, "file": op.file, "line": item.story.source_line(op)}
	remember_prompt(id, true, values)
	if Engine.is_editor_hint(): save_settings()
	return {"id": id, "occurrence": occurrence}

func import_accepted(batch: Batch, ids: Array, progress := Callable()) -> Dictionary:
	ids = ids.filter(func(id): return batch.result_for(id).get("accepted", false))
	if ids.is_empty(): return {}
	if not scanned and ids.any(func(id): return not batch.result_for(id).get("retag", {}).is_empty()):
		var error := scan()
		if not error.is_empty():
			for id in ids: batch.result_for(id).error = error
			return {}
	var writer := Retag.new()
	writer.unsaved_sources = unsaved_sources
	writer.sources_changed = story_saved
	writer.import_sources = compiled
	await batch.save(ids, progress, writer)
	var persist := false
	# A restored batch can predate persistent fields. Never replace a later edit.
	for id: String in ids:
		if writer.renamed.has(id): continue
		var row := batch.result_for(id)
		if row.get("status") != "saved" or not row.has("emotion"): continue
		var data := costume(row.story.tag, row.entry.costume)
		if row.get("advanced", false):
			var state: Dictionary = data.get("poses", {}).get(id, {})
			if state.is_empty() or state.has("draft"): continue
			state.draft = imported_fields(row)
			state.prepared = false
		else:
			if data.get("prompts", {}).has(id): continue
			data.get_or_add("prompts", {})[id] = imported_fields(row)
		persist = true
	for id: String in writer.renamed:
		var item: Dictionary = entries[id]
		var next: String = writer.renamed[id].id
		var data := costume(item.story.tag, item.entry.costume)
		var row := batch.result_for(next)
		var snapshot := reference_snapshot(id, row)
		var pose := studio_pose(id)
		if not snapshot.is_empty(): data.get_or_add("pose_sources", {})[next] = snapshot
		if not pose.is_empty():
			var renamed := pose.duplicate(true)
			# Only edits for the renamed occurrence follow it to the new ID.
			if pose.get("draft", {}).get("retag", {}).get("address") == writer.renamed[id].address:
				pose.draft.erase("retag")
				if renamed.draft.retag.tag == row.entry.emotion: renamed.draft.erase("retag")
			else:
				renamed.draft = imported_fields(row)
			renamed.prepared = false
			data.get_or_add("poses", {})[next] = renamed
		if data.get("prompts", {}).has(id): data.prompts[next] = data.prompts[id].duplicate(true)
		persist = true
		edits.erase(next)
	if persist and Engine.is_editor_hint(): save_settings()
	if writer.renamed.is_empty(): return {}
	var issue := scan()
	if not issue.is_empty(): batch.issue = "Scan Story to refresh imported sprites. " + issue
	for change: Dictionary in writer.renamed.values():
		if not entries.has(change.id): continue
		var item: Dictionary = entries[change.id]
		var row := batch.result_for(change.id)
		row.story = item.story
		row.entry = item.entry.duplicate(true)
		change.occurrence = maxi(0, item.entry.uses.find(change.address))
	return writer.renamed

static func imported_fields(row: Dictionary) -> Dictionary:
	var fields: Dictionary = row.get("prompt_fields", {})
	if not fields.is_empty(): return fields.duplicate(true)
	return {"pose": row.get("pose", ""), "emotion": row.emotion, "preset": row.get("preset", "")}

func remember_prompt(id: String, advanced: bool, values: Dictionary) -> void:
	if advanced:
		var state := studio_pose(id)
		if state.is_empty(): return
		if not state.has("draft"): state.prepared = false
		state.draft = values
	else:
		var item := item_for(id)
		costume(item.story.tag, item.entry.costume).get_or_add("prompts", {})[id] = values

func prompt(id: String, advanced: bool, row: Dictionary) -> Dictionary:
	var item := item_for(id)
	var outfit := costume(item.story.tag, item.entry.costume)
	var saved: Dictionary = studio_pose(id).get("draft", {}) if advanced else outfit.get("prompts", {}).get(id, {})
	if not saved.is_empty():
		edits.get_or_add(id, {})[advanced] = saved
		return saved
	var data: Dictionary = edits.get_or_add(id, {}).get_or_add(advanced, {})
	var tag: String = item.entry.emotion
	if not data.has("pose"):
		var same: bool = row.get("advanced", false) == advanced
		var pose: String = row.get("pose", "") if same else ""
		if pose.is_empty() and same: pose = Batch.pose_description(row.get("prompt", ""))
		if item.entry.get("side", false): data.pose = ""
		else: data.pose = pose if not pose.is_empty() else "Standing upright with relaxed shoulders and arms at the sides."
		if same and not str(row.get("emotion", "")).is_empty(): data.emotion = row.emotion
		if same and not row.get("retag", {}).is_empty(): data.retag = row.retag.duplicate()
		data.preset = row.get("preset", tag) if same else tag
		data.preset = presets_by_tag.get(data.preset, data.preset)
	return data

func describe(id: String, advanced: bool, row: Dictionary) -> String:
	return expression(prompt(id, advanced, row))

func expression(data: Dictionary) -> String:
	var preset: String = data.get("preset", "")
	# Resolve old tags-only drafts without rewriting the saved draft or a custom edit.
	if emotions.has(preset) and (not data.has("emotion") or data.emotion == emotion_tags[preset]):
		return emotions[preset]
	return data.get("emotion", preset.replace("_", " "))

func generate(batch: Batch, ids: Array, advanced: bool, resolution: float, address: String, side_drafts := {}) -> String:
	if not pose_progress.is_empty(): return "Wait for mannequin preparation to finish."
	if not ids.is_empty() and side_entries.has(ids[0]): advanced = false
	var plans := []
	var items := []
	var fields := {}
	for id: String in ids:
		var item := item_for(id)
		var story: Story = item.story
		var row := batch.result_for(id)
		var outfit: String = item.entry.costume.to_lower()
		if item.entry.get("side", false):
			var reference := side_reference(story.tag, outfit, batch.default_model_name, resolution)
			if reference.is_empty(): return "Set a portrait or costume base for %s / %s in Characters." % [story.tag, outfit]
			var draft: Dictionary = side_drafts[id] if side_drafts.has(id) else prompt(id, false, row)
			var expression_text := expression(draft).strip_edges()
			if expression_text.is_empty() or expression_text.to_utf8_buffer().size() > Batch.MAX_PROMPT_BYTES:
				return "Check the expression for " + id
			plans.append({"index": story, "references": {outfit: reference}, "sprite_ids": [id], "direct": true, "side": true})
			fields[id] = draft
			items.append({"id": id, "pose": "", "emotion": expression_text})
			continue
		var base := costume_reference(story.tag, outfit)
		if base.is_empty():
			base = References.candidate({"base": reference_snapshot(id, row)})
		if base.is_empty() and batch.rows.has(id) and batch.client.address == address:
			var reference: Dictionary = row.reference
			if reference.get("path", "").begins_with("/"): base = reference
		if base.is_empty(): return "Set a base sprite for %s / %s in Characters." % [story.tag, outfit]
		# A reused character snapshot may predate adding or removing the portrait.
		base = base.merged({"extra": costume(story.tag, outfit).get("extra", "")}, true)
		var pose_state := studio_pose(id) if advanced else {}
		var mannequin := ""
		if advanced:
			if pose_state.is_empty() or pose_state.source != pose_context(id, row).source or References.resolve(pose_state.get("image", "")).is_empty():
				return "Reopen Pose Studio to update the mannequin for " + id
			mannequin = pose_state.image
		plans.append({"index": story, "references": {outfit: base}, "sprite_ids": [id],
			"direct": true, "advanced": advanced, "mannequin": mannequin, "registration":pose_state.get("registration",{})})
		var data := prompt(id, advanced, row)
		fields[id] = data
		var pose: String = data.pose.strip_edges()
		if not mannequin.is_empty():
			pose = "Match the 3D mannequin's full-body pose, including both hands and the head angle."
		var emotion := expression(data).strip_edges()
		if pose.is_empty() or emotion.is_empty() or pose.length() > Batch.MAX_POSE_CHARS or (pose + emotion).to_utf8_buffer().size() > Batch.MAX_PROMPT_BYTES:
			return "Check the pose and emotion prompts for " + id
		items.append({"id": id, "pose": pose, "emotion": emotion, "standing": mannequin.is_empty()})
	if items.is_empty(): return "Select a sprite."
	var issue := batch.start_many(plans, resolution, address)
	if not issue.is_empty(): return issue
	for item in items:
		var draft: Dictionary = fields[item.id]
		batch.rows[item.id].preset = draft.preset
		if draft.has("retag"):
			batch.rows[item.id].retag = draft.retag.duplicate()
			batch.rows[item.id].prompt_fields = draft.duplicate(true)
			batch.rows[item.id].prompt_fields.erase("retag")
	var submitted := batch.submit(items)
	if submitted.has("error"): return submitted.error
	for id in ids:
		var values: Dictionary = fields[id]
		if not values.has("emotion"): values.emotion = expression(values)
		remember_prompt(id, advanced, values)
		if advanced: studio_pose(id).prepared = false
	if Engine.is_editor_hint(): save_settings()
	return ""

func english_line(op: Dictionary) -> Dictionary:
	var actor: Resource = game.characters.by_alias(op.who)
	var speaker: String = actor.stage_tag().capitalize() if actor != null else str(op.who).capitalize()
	if speaker.is_empty(): speaker = "Narration"
	if cyrillic.search(speaker) != null: speaker = "Speaker"
	var catalog: Translation = game.translation_for("en")
	var line := ""
	if catalog != null:
		var entry := {"kind": "dialogue", "key": "dialogue/" + str(op.get("story_id", "")),
			"legacy": op.get("identifier", ""), "source": op.text}
		var segments := Catalog.reading(catalog, entry)
		line = " ".join(segments.map(func(part): return part.text)).strip_edges()
		if line.is_empty(): line = str(catalog.get_message(op.text))
	if line.is_empty(): line = op.text
	if cyrillic.search(line) != null: line = "English translation unavailable."
	return {"speaker": speaker, "text": Story.TextTags.tags.sub(line.replace("{{", "\u0004"), "", true).replace("\u0004", "{")}

func dialogue(id: String, occurrence: int) -> Dictionary:
	var item := item_for(id)
	var index: Story = item.story
	var address: int = item.entry.uses[occurrence]
	var op: Dictionary = index.code[address]
	var before := []
	var after := []
	var reached := false
	for event: Dictionary in index.scene_events(address, 2, 3, english_line):
		if event.get("sprite_here", false): reached = true
		if not event.has("text"): continue
		if reached: after.append(event)
		else: before.append(event)
	return {"file": op.file, "line": index.source_line(op), "before": before.slice(maxi(0, before.size() - 2)), "after": after.slice(0, 3)}
