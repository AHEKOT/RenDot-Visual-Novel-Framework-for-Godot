extends RefCounted
## Rebind a debug run at an interaction without rerunning story statements.
const StoryProgram = preload("res://addons/rendot/runtime/story_program.gd")
const Continuations = preload("res://addons/rendot/runtime/save_continuations.gd")
const DebugLaunch = preload("res://addons/rendot/runtime/debug_launch.gd")
const Runner = preload("res://addons/rendot/runtime/program_runner.gd")
const SaveHistory = preload("res://addons/rendot/runtime/save_history.gd")
const CACHE_PREFIX := "rendot-live-"

static func addresses(before: Array, after: Array, old_hashes: Dictionary, new_hashes: Dictionary, edits: Dictionary) -> Dictionary:
	var by_site := {}
	for index in after.size():
		var op: Dictionary = after[index]
		by_site.get_or_add([op.file, op.line, op.op], []).append(index)
	var old_sites := {}
	for index in before.size():
		var op: Dictionary = before[index]
		var line: int = op.line
		if old_hashes.get(op.file) != new_hashes.get(op.file):
			var edit: Dictionary = edits.get(op.file, {})
			if edit.get("before") != old_hashes.get(op.file) or edit.get("after") != new_hashes.get(op.file): continue
			line = edit.lines.get(line, 0)
		if line > 0: old_sites.get_or_add([op.file, line, op.op], []).append(index)
	var result := {}
	for site in old_sites:
		var prior: Array = old_sites[site]
		var next: Array = by_site.get(site, [])
		if prior.size() == next.size():
			for index in prior.size(): result[prior[index]] = next[index]
	return result

static func payload(op: Dictionary, ignored: Array) -> Dictionary:
	var result := op.duplicate()
	for key in ["id", "file", "line", "next", "origin"] + ignored: result.erase(key)
	return result

static func apply(player, next: Dictionary, edits: Dictionary, sources: Dictionary) -> Dictionary:
	var runner: Runner = player.vm
	if runner.context_depth() > 0:
		return {"error": "Saved. Return from the current context to update the running game.", "retry": true}
	var old := runner.program
	for field in ["native_initialization", "native_defaults"]:
		var before_records: Array = old.get(field, []).map(func(record): return payload(record, []))
		var after_records: Array = next.get(field, []).map(func(record): return payload(record, []))
		if before_records != after_records: return {"error": "Saved. Restart the game to apply initialization changes."}
	for field in ["definitions", "default_expressions", "state_schema", "game_identity"]:
		if old.get(field) != next.get(field): return {"error": "Saved. Restart the game to apply initialization changes."}
	var before := StoryProgram.materialize(old)
	var after: Array = next.instructions
	var mapped := addresses(before, after, old.get("source_hashes", {}), next.source_hashes, edits)
	if old.has("debug_launch"):
		var request: Dictionary = old.debug_launch.duplicate()
		if request.has("file") or request.has("instruction"):
			var entry: int = mapped.get(old.labels.get(DebugLaunch.ENTRY, -1), -1)
			if entry < 0: return {"error": "Saved. The debug entry point changed. Restart from the script."}
			request.erase("instruction")
			request.merge({"file": after[entry].file, "line": after[entry].line}, true)
		next = DebugLaunch.prepare(request, next).program
		after = next.instructions
		mapped = addresses(before, after, old.get("source_hashes", {}), next.source_hashes, edits)
	var positions := {}
	for index in mapped: positions[str(index)] = mapped[index]
	var wait := runner.waiting.duplicate(true)
	var stack := runner.stack.duplicate()
	var old_id: String = wait.get("id", "")
	var old_index := Continuations.instruction_index(old_id)
	var active_index: int = mapped.get(old_index, -1)
	var dialogue_changed := false
	var attributes_changed := false
	if runner.running:
		if active_index < 0 or before[old_index].id != old_id:
			return {"error": "Saved. Advance past the edited statement to update the running game.", "retry": true}
		var old_op: Dictionary = before[old_index]
		var new_op: Dictionary = after[active_index]
		if wait.op == "say":
			var text_fields := ["text", "identifier", "translation_index", "story_id", "voice_asset"]
			attributes_changed = old_op.get("attributes", []) != new_op.get("attributes", [])
			if attributes_changed and (new_op.get("attributes", []).is_empty() or new_op.has("temporary_attributes")):
				return {"error": "Saved. Advance past this dialogue to apply changes to its image attributes.", "retry": true}
			if payload(old_op, text_fields + ["attributes"]) != payload(new_op, text_fields + ["attributes"]):
				return {"error": "Saved. Advance past this dialogue to apply changes to its speaker or behavior.", "retry": true}
			if attributes_changed: wait.attributes = new_op.attributes
			dialogue_changed = old_op.text != new_op.text or old_op.get("story_id") != new_op.get("story_id")
			if dialogue_changed:
				wait.text = wait.get("extend_prefix", "") + new_op.text
				for field in text_fields.slice(1):
					wait.erase(field)
					if new_op.has(field): wait[field] = new_op[field]
				# Keep the speaker and values captured by expression and occurrence.
				# Rendering evaluates only substitutions added by this edit.
				wait.get_or_add("substitutions", {})
			elif new_op.has("identifier"): wait["identifier"] = new_op.identifier
		elif old_op.op == "menu":
			var prior := menu_payload(old_op)
			var updated := menu_payload(new_op)
			if prior != updated: return {"error": "Saved. Continue past this choice to apply the edited menu.", "retry": true}
		elif payload(old_op, []) != payload(new_op, []):
			return {"error": "Saved. Continue past this interaction to apply the edited statement.", "retry": true}
		if not Continuations.remap_wait(wait, stack, new_op, positions):
			return {"error": "Saved. Continue past the current choice or call before updating the game.", "retry": true}
		if wait.op == "cg_gallery" and wait.id != old_id:
			return {"error": "Saved. Close the gallery to apply edits that move this statement.", "retry": true}

	# Resolve replacements on a detached stage so an invalid attribute leaves the running game intact.
	var stage_changed := false
	var updated_sources := {}
	var probe := Runner.new()
	probe.program = next
	probe.program.characters = old.characters.duplicate(true)
	probe.native_image_names = runner.native_image_names
	probe.stage_layers = runner.stage_layers
	probe.variables.config = runner.variables.config.duplicate(true)
	probe.available_assets = runner.available_assets
	probe.character_stage_tags = runner.character_stage_tags
	probe.index_program()
	probe.stage = runner.stage.duplicate(true)
	probe.character_attributes = runner.character_attributes.duplicate(true)
	for key in sources:
		var site: Dictionary = sources[key]
		var prior_index := Continuations.instruction_index(site.id)
		var index: int = mapped.get(prior_index, -1)
		if index < 0 or before[prior_index].id != site.id or runner.stage_image(key) != site.image: continue
		var old_image := literal_image(before[prior_index])
		var new_image := literal_image(after[index])
		if old_image.is_empty() or new_image.is_empty(): continue
		var image: String = site.image
		if old_image != new_image:
			var target: Dictionary = after[index]
			if target.get("tag") == null and old_image.get_slice(" ", 0) != new_image.get_slice(" ", 0): continue
			image = probe.resolve_image_attributes(new_image, site.image, true)
			if not probe.error.is_empty(): return {"error": "Saved. " + probe.error}
			if image != site.image:
				probe.set_say_image(key, image, target)
				if not probe.error.is_empty(): return {"error": "Saved. " + probe.error}
				stage_changed = true
		updated_sources[key] = {"id": after[index].id, "image": probe.stage_image(key), "layer": site.layer}
	if attributes_changed:
		probe.apply_say_attributes(wait)
		if not probe.error.is_empty(): return {"error": "Saved. " + probe.error}
		stage_changed = true

	var ids := {}
	var untranslated := {}
	for index in mapped:
		var id: String = before[index].id
		var revised: Dictionary = after[mapped[index]]
		ids[id] = revised.id
		if revised.op == "say" and (revised.text != before[index].text or player.live_dialogue.has(id)): untranslated[revised.id] = true
	next.defaults = old.defaults
	for name in next.get("literal_names", {}):
		if next.characters.has(name): continue
		var character: Dictionary = next.characters.get("name_only", {}).duplicate(true)
		character.name = next.literal_names[name]
		next.characters[name] = character
	player.live_dialogue = untranslated
	player.compiled = next
	var old_seen_key := runner.seen_key(runner.waiting) if runner.running else ""
	runner.program = next
	runner.index_program()
	if stage_changed:
		runner.stage = probe.stage
		runner.character_attributes = probe.character_attributes
	var checkpoints := []
	for checkpoint: Dictionary in runner.checkpoints.slice(0, -1):
		var prior_index := Continuations.instruction_index(checkpoint.waiting.get("id", ""))
		var index: int = mapped.get(prior_index, -1)
		if index < 0 or payload(before[prior_index], []) != payload(after[index], []):
			checkpoints.clear()
			continue
		var rebased := checkpoint.duplicate()
		rebased.erase("history")
		rebased = rebased.duplicate(true)
		rebased["history"] = SaveHistory.records(checkpoint).duplicate()
		if Continuations.rebase_state(rebased, next, positions): checkpoints.append(rebased)
		else: checkpoints.clear()
	runner.checkpoints = checkpoints
	runner.future.clear()
	if runner.running:
		var old_token: String = player.interaction_token(runner.waiting)
		if attributes_changed and not dialogue_changed: runner.reading_state = player.reading_snapshot()
		var new_seen_key := runner.seen_key(wait)
		if new_seen_key != old_seen_key: wait["seen_before"] = runner.seen.has(new_seen_key)
		runner.seen[new_seen_key] = true
		runner.waiting = wait
		runner.current_statement = wait
		if player.story_wait_host.tracks(old_token):
			player.story_wait_host.token = player.interaction_token(wait)
		runner.stack = stack
		runner.ip = wait.next
		runner.transitions = []
		runner.history_journal_dirty = true
		for entry in runner.history:
			entry.id = ids.get(entry.id, entry.id)
		for entry in runner.nvl:
			entry.id = ids.get(entry.id, entry.id)
		if runner.caption.get("id") == old_id:
			runner.caption = wait.duplicate()
		elif runner.caption.has("id"):
			runner.caption.id = ids.get(runner.caption.id, runner.caption.id)
		if dialogue_changed:
			runner.reading_state = {}
			if not runner.history.is_empty() and runner.history.back().id == wait.id: runner.pop_history()
			runner.record_dialogue_history(wait)
			if not runner.nvl.is_empty() and runner.nvl.back().id == wait.id:
				runner.nvl.back().merge({"text": wait.text, "identifier": wait.identifier, "substitutions": wait.substitutions}, true)
			runner.interaction_state.erase("story_view")
			player.elapsed = 0
		elif runner.reading_state.get("key", "").begins_with(old_id + ":"):
			runner.reading_state.key = wait.id + runner.reading_state.key.substr(old_id.length())
		runner.checkpoints.append(runner.snapshot(true))
		if stage_changed: player.draw_stage(runner.stage)
		if dialogue_changed or attributes_changed:
			player.clear_story_wait()
			player.show_wait(wait)
		player.invalidate_ui()
		player.refresh_screens()
		player.prepare_upcoming_images()
	var result := {"sources": updated_sources}
	var missing := PackedStringArray()
	for node: Control in player.stage_view.actors.values():
		if node.has_meta("rendot_missing_visual"): missing.append(str(node.get_meta("image")))
	if not missing.is_empty():
		result["warning"] = "Saved and applied. Using placeholders for missing images: " + ", ".join(missing)
	return result

static func menu_payload(op: Dictionary) -> Dictionary:
	var shape := payload(op, ["choice_story_ids"])
	shape.choices = op.choices.map(func(choice):
		var result: Dictionary = choice.duplicate()
		result.erase("target")
		return result)
	return shape

static func literal_image(op: Dictionary) -> String:
	if op.op in ["show", "scene"]:
		if op.image_expression == null: return op.image
		var expression: Dictionary = op.image_expression
		if expression.get("type") == "Constant" and expression.get("value") is String: return expression.value
	if op.op == "invoke":
		var call: Dictionary = op.call
		if Runner.Expressions.new().call_name(call.func) != "stage.show": return ""
		var argument: Dictionary = call.args[0] if not call.args.is_empty() else {}
		for keyword in call.get("keywords", []):
			if keyword.arg == "name": argument = keyword.value
		if argument.get("type") == "Constant" and argument.get("value") is String: return argument.value
	return ""
