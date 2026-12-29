extends RefCounted
## Share identical dialogue records across saved snapshots while retaining each journal's order.
const Numbers = preload("res://addons/rendot/runtime/json_numbers.gd")
const PREVIEW_FIELDS := ["saved_at", "saved_at_offset", "save_name", "thumbnail_sha256"]
var rows := []
var indices := {}
var journal_groups := {}

# Slot writers may refer to an unchanged collection in the current state.
# Keep small payloads in schema 3 and bound the work of expanding untrusted saves.
const MIN_SHARED_BYTES := 32 * 1024
const MAX_SHARED_ITEMS := 4 * 1024 * 1024
var variable_bytes := {}
var variable_costs := {}
var shared_items := 0

static func collection_cost(value, depth := 0) -> int:
	if depth > 128: return MAX_SHARED_ITEMS + 1
	var count: int = 1 + value.size()
	for key in range(value.size()) if value is Array else value:
		var child = value[key]
		if child is Array or child is Dictionary:
			count += collection_cost(child, depth + 1)
			if count > MAX_SHARED_ITEMS: break
	return count

func index_variables(variables: Dictionary) -> void:
	for key in variables:
		var value = variables[key]
		if not (value is Array or value is Dictionary): continue
		var bytes := var_to_bytes(value)
		if bytes.size() < MIN_SHARED_BYTES: continue
		variable_bytes[key] = bytes
		variable_costs[key] = collection_cost(value)

func share_variables(state: Dictionary) -> void:
	var names := []
	for key in variable_bytes:
		if not state.variables.has(key) or shared_items + variable_costs[key] > MAX_SHARED_ITEMS: continue
		# Dictionary equality ignores key order. Nested numbers can compare equal
		# across types. Compare the exact native encoding instead.
		if var_to_bytes(state.variables[key]) != variable_bytes[key]: continue
		if names.is_empty(): state.variables = state.variables.duplicate()
		state.variables[key] = null
		names.append(key)
		shared_items += variable_costs[key]
	if not names.is_empty(): state["shared_variables"] = names

static func restore_variables(data: Dictionary) -> bool:
	if not data.get("state") is Dictionary or not data.state.get("variables") is Dictionary: return false
	var costs := {}
	var remaining := MAX_SHARED_ITEMS
	for state in data.checkpoints + data.future:
		if not state is Dictionary or not state.get("variables") is Dictionary: return false
		if not state.has("shared_variables"): continue
		if not state.shared_variables is Array: return false
		for key in state.shared_variables:
			if not key is String or not state.variables.has(key) or state.variables[key] != null: return false
			var value = data.state.variables.get(key)
			if not (value is Array or value is Dictionary): return false
			if not costs.has(key): costs[key] = collection_cost(value)
			remaining -= costs[key]
			if remaining < 0: return false
			# Each snapshot has its own collection aliases, restored separately.
			state.variables[key] = value.duplicate(true)
		state.erase("shared_variables")
	return true

class JournalRow extends RefCounted:
	var data: Dictionary

	func _init(entry: Dictionary) -> void:
		data = entry.duplicate(true)

class Journal extends RefCounted:
	const PAGE_SIZE := 128
	var pages := []
	var tail := []
	var first := 0

	func fork() -> Journal:
		var version := Journal.new()
		# Full pages are immutable. A new version only copies the unfinished page.
		version.pages = pages
		version.tail = tail.duplicate()
		version.first = first
		return version

	func append(entry: Dictionary) -> void:
		if tail.size() == PAGE_SIZE:
			pages = pages.duplicate()
			pages.append(tail)
			tail = []
		tail.append(JournalRow.new(entry))

	func refresh_last(entry: Dictionary) -> void:
		if tail.back().data != entry: tail[-1] = JournalRow.new(entry)

	func pop_back() -> void:
		tail.pop_back()
		if tail.is_empty() and not pages.is_empty():
			pages = pages.duplicate()
			tail = pages.pop_back().duplicate()
		if pages.is_empty() and tail.size() == first:
			tail.clear()
			first = 0

	@warning_ignore("integer_division")
	func drop(count: int) -> void:
		first += count
		if first == pages.size() * PAGE_SIZE + tail.size():
			pages = []
			tail = []
			first = 0
			return
		var discarded := first / PAGE_SIZE
		if discarded > 0:
			pages = pages.slice(discarded)
			first %= PAGE_SIZE

	func entries() -> Array:
		var result := []
		for index in pages.size():
			result.append_array(pages[index].slice(first) if index == 0 and first > 0 else pages[index])
		result.append_array(tail.slice(first) if pages.is_empty() and first > 0 else tail)
		return result

	func records() -> Array:
		return entries().map(func(row: JournalRow): return row.data)

static func records(state: Dictionary) -> Array:
	var journal = state.history
	return journal.records() if journal is Journal else journal

func pack(snapshot: Dictionary, path: Array, number_paths: Array) -> Dictionary:
	var state := snapshot.duplicate()
	if not variable_bytes.is_empty(): share_variables(state)
	var journal = state.history
	var entries: Array = journal.entries() if journal is Journal else journal
	state.erase("history")
	Numbers.collect(state, path, number_paths)
	var used := {}
	var history := []
	for entry in entries:
		var shared := entry is JournalRow
		var row: Dictionary = entry.data if shared else entry
		var matches = journal_groups.get(entry) if shared else null
		if matches == null:
			# Encode each immutable checkpoint row once, preserving exact numeric bits.
			matches = indices.get_or_add(var_to_bytes(row), [])
			if shared: journal_groups[entry] = matches
		var group: int = rows.size() if matches.is_empty() else matches[0]
		var occurrence: int = used.get(group, 0)
		if occurrence == matches.size():
			matches.append(rows.size())
			rows.append(row)
		history.append(matches[occurrence])
		used[group] = occurrence + 1
	state.history = history
	return state

func finish(data: Dictionary, number_paths: Array) -> void:
	if shared_items > 0: data.schema = 4
	data["history_table"] = rows
	Numbers.collect(rows, ["history_table"], number_paths)
	if data.has("extra_json"): Numbers.collect(data.extra_json, ["extra_json"], number_paths)
	data["integer_paths"] = number_paths

# The next point is at the back. A fixed choice needs its entire path
# through the first point where normal play can resume.
static func fixed_future_count(data: Dictionary) -> int:
	if not data.state.get("fixed_rollback", false): return 0
	for count in range(1, data.future.size() + 1):
		if not data.future[-count].get("fixed_rollback", false): return count
	return data.future.size()

func fit(data: Dictionary, max_bytes: int) -> PackedByteArray:
	var required := fixed_future_count(data)
	var best := encode_with_timeline(data, required, max_bytes)
	if best.is_empty(): return best
	var low := required + 1
	var high: int = data.checkpoints.size() + data.future.size() - 1
	while low <= high:
		var count := (low + high) >> 1
		var candidate := encode_with_timeline(data, count, max_bytes)
		if not candidate.is_empty():
			best = candidate
			low = count + 1
		else:
			high = count - 1
	return best

func encode_with_timeline(data: Dictionary, count: int, max_bytes: int) -> PackedByteArray:
	var candidate := data.duplicate()
	var required := fixed_future_count(data)
	if count < required: return PackedByteArray()
	var checkpoints := mini(count - required, data.checkpoints.size())
	candidate.checkpoints = data.checkpoints.slice(data.checkpoints.size() - checkpoints)
	candidate.future = data.future.slice(data.future.size() - (count - checkpoints))
	rows.clear()
	indices.clear()
	journal_groups.clear()
	var paths := []
	var table: Array = data.history_table
	var remapped := {}
	candidate.state = repack(data.state, table, remapped, ["state"], paths)
	for key in ["checkpoints", "future"]:
		for index in candidate[key].size():
			candidate[key][index] = repack(candidate[key][index], table, remapped, [key, index], paths)
	finish(candidate, paths)
	return encode_bounded(candidate, max_bytes)

func repack(snapshot: Dictionary, table: Array, remapped: Dictionary, path: Array, number_paths: Array) -> Dictionary:
	var state := snapshot.duplicate()
	state.erase("history")
	Numbers.collect(state, path, number_paths)
	var history := []
	for index in snapshot.history:
		if not remapped.has(index):
			remapped[index] = rows.size()
			rows.append(table[index])
		history.append(remapped[index])
	state.history = history
	return state

static func read_preview(file: FileAccess) -> Dictionary:
	var bytes := PackedByteArray()
	var end := -1
	for limit in [4096, 256 * 1024, 1024 * 1024]:
		file.seek(0)
		bytes = file.get_buffer(mini(file.get_length(), limit))
		# Find the byte boundary before decoding a possibly truncated UTF-8 string.
		var prefix := bytes.get_string_from_ascii()
		end = prefix.find(',"state":')
		# Older saves put the preview after state, before the rollback timeline.
		if end >= 0 and not prefix.left(end).contains(',"saved_at":'):
			end = prefix.find(',"checkpoints":[')
		if end >= 0 or bytes.size() == file.get_length(): break
	if end < 0: return {}
	var json := JSON.new()
	if json.parse(bytes.slice(0, end).get_string_from_utf8() + "}") != OK or not json.data is Dictionary: return {}
	var data: Dictionary = json.data
	if data.get("schema") != 3 and data.get("schema") != 4: return {}
	if not data.get("saved_at") is float or not is_finite(data.saved_at) or not data.get("save_name", "") is String: return {}
	var preview := {}
	for field in PREVIEW_FIELDS:
		if data.has(field): preview[field] = data[field]
	return preview

static func encode_bounded(data: Dictionary, max_bytes: int) -> PackedByteArray:
	# Check the timeline incrementally so a large save never builds an oversized JSON string.
	# Keep display fields ahead of the potentially large story state.
	var header := {}
	for field in ["schema", "program_hash"] + PREVIEW_FIELDS:
		if data.has(field): header[field] = data[field]
	header.merge(data)
	header.erase("checkpoints")
	header.erase("future")
	# Dictionary iteration is observable in story expressions and screen bindings.
	var encoded := JSON.stringify(header, "", false, true).to_utf8_buffer()
	if encoded.size() > max_bytes: return PackedByteArray()
	encoded.resize(encoded.size() - 1)
	for key in ["checkpoints", "future"]:
		encoded.append_array((",\"%s\":[" % key).to_ascii_buffer())
		var first := true
		for state in data[key]:
			var part := JSON.stringify(state, "", false, true).to_utf8_buffer()
			if encoded.size() + part.size() > max_bytes: return PackedByteArray()
			if not first: encoded.append(44) # Comma
			encoded.append_array(part)
			first = false
		encoded.append(93) # Closing bracket
	encoded.append(125) # Closing brace
	return encoded if encoded.size() <= max_bytes else PackedByteArray()

static func unpack(data: Dictionary) -> bool:
	var table = data.get("history_table")
	if not table is Array or not data.get("checkpoints") is Array or not data.get("future") is Array: return false
	for state in [data.get("state")] + data.checkpoints + data.future:
		if not state is Dictionary or not state.get("history") is Array or state.history.size() > table.size(): return false
		var history := []
		var used := {}
		for index in state.history:
			if not (index is int or index is float) or not is_finite(float(index)) or index < 0 or index >= table.size() or index != int(index): return false
			var row := int(index)
			if used.has(row): return false
			used[row] = true
			history.append(table[row])
		state.history = history
	return true
