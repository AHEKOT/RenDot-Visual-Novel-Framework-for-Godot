@tool
extends Resource
## Persistent dialogue identity and voice bindings for editable RDS sources.

const FILE_NAME := "story_bindings.tres"
const Assets = preload("res://addons/rendot/runtime/asset_catalog.gd")

@export_storage var source_hashes: Dictionary = {}
@export_storage var source_layouts: Dictionary = {}
@export_storage var entries: Array[Dictionary] = []
@export_storage var unresolved: Array[Dictionary] = []

static var separators := RegEx.create_from_string("[^\\p{L}\\p{N}]+")

func bind(program: Dictionary, assets: Dictionary, legacy_pattern: String, edits: Dictionary, layouts := {}, choice_lines := {}) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var operations: Array[Dictionary] = []
	var legacy_shapes := {}
	var file := ""
	var scope := ""
	for op: Dictionary in program.instructions:
		if op.file != file:
			file = op.file
			scope = ""
		if op.op == "label": scope = op.name
		if op.op == "say":
			var shape := JSON.stringify([op.who, op.interact]).sha256_text()
			# Recognize catalogs saved before sprite attributes were removed from the signature.
			var legacy_shape := JSON.stringify([op.who, op.get("attributes", []), op.get("temporary_attributes", []), op.interact]).sha256_text()
			legacy_shapes[legacy_shape] = shape
			rows.append(source_row(file, op.line, scope, shape, op.text))
			operations.append({"op": op})
		elif op.op == "menu" and not choice_lines.is_empty():
			var ids: Array[String] = []
			ids.resize(op.choices.size())
			op["choice_story_ids"] = ids
			for index in op.choices.size():
				var choice: Dictionary = op.choices[index]
				var choice_line: int = choice_lines.get(choice.target, 0)
				if choice_line <= 0: continue
				rows.append(source_row(file, choice_line, scope, "choice", choice.text))
				operations.append({"op": op, "choice": index})
	var locations := {}
	var ordered_locations := {}
	for index in rows.size():
		var row := rows[index]
		var location := slot(row)
		locations[location] = -1 if locations.has(location) else index
		ordered_locations.get_or_add(file_kind(row), []).append(index)
		var neighbors := PackedStringArray()
		for adjacent in [index - 1, index + 1]:
			var neighbor := rows[adjacent] if adjacent >= 0 and adjacent < rows.size() else {}
			neighbors.append(neighbor.text if neighbor.get("file") == row.file and neighbor.get("scope") == row.scope else "")
		row["context"] = "|".join(neighbors).sha256_text()

	var hashes: Dictionary = program.source_hashes
	var previous: Array[Dictionary] = entries.duplicate()
	previous.append_array(unresolved)
	for index in previous.size():
		var entry := previous[index]
		if legacy_shapes.has(entry.shape):
			entry = entry.duplicate()
			entry.shape = legacy_shapes[entry.shape]
			previous[index] = entry
	var previous_order := {}
	for index in entries.size():
		previous_order.get_or_add(file_kind(previous[index]), []).append(index)
	var matched := {}
	var used := {}
	for kind: Array in previous_order:
		var path: String = kind[0]
		var old_hash: String = source_hashes.get(path, "")
		var new_hash: String = hashes.get(path, "")
		var edit: Dictionary = edits.get(path, {})
		var before: Array = previous_order[kind]
		var after: Array = ordered_locations.get(kind, [])
		var same_layout: bool = layouts.has(path) and layouts[path] == source_layouts.get(path)
		var tracked_edit: bool = edit.get("before") == old_hash and edit.get("after") == new_hash
		# A block edit can discard tracked line origins while preserving the entire dialogue sequence.
		var use_order := same_layout or (old_hash != new_hash
			and unchanged_dialogue_order(previous, rows, before, after))
		for offset in before.size():
			var old_index: int = before[offset]
			var entry := previous[old_index]
			var index := -1
			if old_hash == new_hash:
				index = locations.get(slot(entry), -1)
			elif use_order:
				if offset < after.size(): index = after[offset]
			elif tracked_edit:
				index = locations.get([path, edit.lines.get(entry.line, 0), kind[1]], -1)
			if index >= 0 and rows[index].shape == entry.shape and not matched.has(index):
				matched[index] = old_index
				used[old_index] = true

	match_unique(previous, rows, matched, used, func(row): return [row.file, row.scope, row.shape, row.text])
	match_unique(previous, rows, matched, used, func(row): return [row.file, row.scope, row.shape, row.text, row.get("context", "")])
	match_unique(previous, rows, matched, used, func(row): return [row.shape, row.text])
	match_unique(previous, rows, matched, used, func(row):
		return null if row.words.is_empty() else [row.file, row.scope, row.shape, row.words])

	# A rewritten line can keep its save address even when assigning its
	# translation or recording to the new speaker would be wrong.
	var resume_matches := match_replacements(entries, rows, matched, used)
	var issues: Array[Dictionary] = []
	var missing: Array[Dictionary] = []
	for old_index in previous.size():
		if not used.has(old_index): missing.append(previous[old_index])
	for entry: Dictionary in missing:
		if entry.has("voice"):
			issues.append(issue(entry, "Voice binding needs a source match. Kept recording: " + entry.voice.path))

	var crypto := Crypto.new()
	for index in rows.size():
		var row := rows[index]
		var record := operations[index]
		var op: Dictionary = record.op
		if matched.has(index):
			var entry: Dictionary = previous[matched[index]]
			row["id"] = entry.id
			if entry.has("voice"): row["voice"] = entry.voice
		else:
			row["id"] = "r_" + crypto.generate_random_bytes(16).hex_encode()
			if not record.has("choice") and source_hashes.is_empty() and not legacy_pattern.is_empty():
				var path := Assets.resolve_audio(assets, legacy_pattern.replace("{id}", str(op.identifier)))
				if not path.is_empty():
					var uid := ResourceLoader.get_resource_uid(path)
					row["voice"] = {"path": path, "uid": "" if uid == ResourceUID.INVALID_ID else ResourceUID.id_to_text(uid)}
		if record.has("choice"):
			op.choice_story_ids[record.choice] = row.id
			continue
		var prior: int = resume_matches.get(index, matched.get(index, -1))
		if prior >= 0 and prior < entries.size():
			var old := entries[prior]
			var resume_id: String = old.get("resume_id", old.id)
			if resume_id != row.id:
				row["resume_id"] = resume_id
				if program.dialogue_ids.has(op.identifier): program.dialogue_ids[op.identifier]["resume_id"] = resume_id
		op["story_id"] = row.id
		op["voice_asset"] = ""
		if row.has("voice"):
			var voice_path := Assets.resolve_audio(assets, row.voice.uid)
			if voice_path.is_empty(): voice_path = Assets.resolve_audio(assets, row.voice.path)
			if voice_path.is_empty() and ResourceLoader.exists(row.voice.path, "AudioStream"): voice_path = row.voice.path
			if voice_path.is_empty(): issues.append(issue(row, "Voice recording is unavailable: " + row.voice.path))
			op["voice_asset"] = voice_path
	source_hashes = hashes
	source_layouts = layouts
	entries = rows
	unresolved = missing
	return issues

# Match a single gap bounded by the same known neighbors or label edges.
# Count choice rows as boundaries. Never infer a move from a line number.
static func match_replacements(before: Array, after: Array, matched: Dictionary, used: Dictionary) -> Dictionary:
	var candidates := {}
	var result := {}
	for index in before.size():
		if used.has(index) or before[index].shape == "choice": continue
		var key := neighbors(before, index, {})
		candidates[key] = index
	for index in after.size():
		if matched.has(index) or after[index].shape == "choice": continue
		var key := neighbors(after, index, matched)
		if -1 not in key and candidates.has(key): result[index] = candidates[key]
	return result

static func neighbors(rows: Array, index: int, matched: Dictionary) -> Array:
	var row: Dictionary = rows[index]
	var key := [row.file, row.scope]
	for offset in [index - 1, index + 1]:
		if offset < 0 or offset >= rows.size() or rows[offset].file != row.file or rows[offset].scope != row.scope:
			key.append(null)
		else:
			key.append(offset if rows[offset].has("id") else matched.get(offset, -1))
	return key

static func slot(row: Dictionary) -> Array:
	return [row.file, row.line, row.shape == "choice"]

static func file_kind(row: Dictionary) -> Array:
	return [row.file, row.shape == "choice"]

static func unchanged_dialogue_order(previous: Array[Dictionary], rows: Array[Dictionary], before: Array, after: Array) -> bool:
	if before.size() != after.size(): return false
	for offset in before.size():
		var entry := previous[before[offset]]
		var row := rows[after[offset]]
		if entry.scope != row.scope or entry.shape != row.shape or entry.text != row.text: return false
	return true

static func source_row(file: String, line: int, scope: String, shape: String, text: String) -> Dictionary:
	var words := separators.sub(text.to_lower(), " ", true).strip_edges()
	return {"file": file, "line": line, "scope": scope, "shape": shape, "text": text.sha256_text(),
		"words": words.sha256_text() if not words.is_empty() else ""}

static func layout_hash(source_rows: Array, include_positions := false) -> String:
	var layout := []
	for row: Dictionary in source_rows:
		layout.append([row.indent, row.text, row.line] if include_positions else [row.indent, row.text])
	return JSON.stringify(layout).sha256_text()

static func issue(row: Dictionary, message: String) -> Dictionary:
	return {"file": row.file, "line": row.line, "code": "story-voice", "severity": "warning", "message": message}

static func match_unique(old: Array[Dictionary], rows: Array[Dictionary], matched: Dictionary, used: Dictionary, key_for: Callable) -> void:
	var previous := {}
	var current := {}
	for index in old.size():
		if used.has(index): continue
		var key = key_for.call(old[index])
		if key != null: previous[key] = -1 if previous.has(key) else index
	for index in rows.size():
		if matched.has(index): continue
		var key = key_for.call(rows[index])
		if key != null: current[key] = -1 if current.has(key) else index
	for key in current:
		var index: int = current[key]
		var old_index: int = previous.get(key, -1)
		if index < 0 or old_index < 0: continue
		matched[index] = old_index
		used[old_index] = true

static func disk_line_origins(before: PackedStringArray, after: PackedStringArray, origins: PackedInt32Array) -> PackedInt32Array:
	var result := PackedInt32Array()
	result.resize(after.size())
	var start := 0
	while start < mini(before.size(), after.size()) and before[start] == after[start]:
		result[start] = origins[start]
		start += 1
	var old_end := before.size()
	var new_end := after.size()
	while old_end > start and new_end > start and before[old_end - 1] == after[new_end - 1]:
		old_end -= 1
		new_end -= 1
		result[new_end] = origins[old_end]

	# Anchor separate edits on unchanged lines that occur once in each changed range.
	var old_unique := {}
	var new_unique := {}
	for line in range(start, old_end):
		old_unique[before[line]] = -1 if old_unique.has(before[line]) else line
	for line in range(start, new_end):
		new_unique[after[line]] = -1 if new_unique.has(after[line]) else line
	var anchors: Array[Vector2i] = []
	var last_new := start - 1
	for old_line in range(start, old_end):
		if old_unique[before[old_line]] != old_line: continue
		var new_line: int = new_unique.get(before[old_line], -1)
		if new_line < 0: continue
		# Reordered blocks have no reliable positional correspondence.
		if new_line <= last_new: return result
		anchors.append(Vector2i(old_line, new_line))
		last_new = new_line
	anchors.append(Vector2i(old_end, new_end))
	var previous := Vector2i(start - 1, start - 1)
	for anchor in anchors:
		if anchor.x - previous.x == anchor.y - previous.y:
			for offset in range(1, anchor.x - previous.x):
				result[previous.y + offset] = origins[previous.x + offset]
		if anchor.x < old_end: result[anchor.y] = origins[anchor.x]
		previous = anchor
	return result

static func update_line_origins(before: PackedStringArray, after: PackedStringArray, origins: PackedInt32Array, from: int, to: int, column: int) -> PackedInt32Array:
	var start := mini(from, to)
	var result := PackedInt32Array()
	if start < 0 or from >= before.size() or to >= after.size() or after.size() - before.size() != to - from:
		result.resize(after.size())
		return result
	if from == to: return origins
	result = origins.slice(0, start)
	result.resize(to + 1)
	if from < to:
		if after[to] == before[from] and (after[from] != before[from] or column == 0): result[to] = origins[from]
		elif after[from] == before[from]: result[from] = origins[from]
	elif after[to] == before[from] and (after[to] != before[to] or column == 0):
		result[to] = origins[from]
	elif after[to] == before[to]: result[to] = origins[to]
	result.append_array(origins.slice(from + 1))
	return result
