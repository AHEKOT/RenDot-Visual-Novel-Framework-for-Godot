@tool
extends RefCounted
## Offstage dialogue expressions use the Sides tab's index, references and review queue.
const Art = preload("mcp_art.gd")
const Batch = Art.Batch
const Library = preload("sprite_library.gd")
const TOOL := "rendot_sprites_sides"
const INSTRUCTIONS := """Use rendot_sprites_sides for SideImage dialogue portraits, including unnumbered tags. List and read each occurrence. Preview the portrait reference or costume fallback. Choose an exact Emotion Studio preset or a custom facial expression. Prepare saves expression drafts in Sides. Submit starts generation only when requested. Never send side IDs to stage setup, posing, submission or retagging. Preview each result before acceptance. Import only explicitly approved IDs."""

var panel: Control
var library: Library
var batch: Batch
var version := ""

func setup(connector: Control) -> void:
	panel = connector
	library = panel.library
	batch = panel.batch

static func tool() -> Dictionary:
	var definition := Batch.Agent.tool(TOOL, "VNCCS Sides. List dialogue portraits, read context and emotions, prepare or submit simple expressions, track and review results. No pose, mannequin or tag changes.", {
		"action": {"type": "string", "enum": ["list", "context", "emotions", "prepare", "submit", "status", "preview", "accept", "discard", "import"]},
		"character": Art.STRING, "costume": Art.STRING, "offset": Art.INDEX, "occurrence": Art.INDEX,
		"version": Art.STRING.merged({"description": "Story version from list for context, prepare and submit."}),
		"id": Art.STRING, "ids": Art.IDS, "batch_id": Art.STRING,
		"source": {"type":"string", "enum":["reference","game","result"]},
		"review_id": Art.STRING.merged({"description":"From preview of this result. Required for accept or discard."}),
		"items": {"type":"array", "minItems":1, "description":"One entry per side ID for prepare or submit. Choose preset or custom emotion. Omit both on submit to reuse the current draft.",
			"items":{"type":"object", "additionalProperties":false, "required":["id"], "properties":{
				"id":Art.STRING, "preset":Art.STRING, "emotion":Art.STRING.merged({"description":"English facial acting followed by a blank line and Emotion Tags: with matching cues."})}}},
	}, ["action"], false)
	definition.annotations.destructiveHint = true
	return definition

func revision() -> String:
	return JSON.stringify([library.game.resource_path, Library.Retag.cast_key(library.game),
		library.game.side_image_only_not_showing, library.compiled.program.source_hashes]).sha256_text()

func current() -> bool:
	if not library.scanned or version.is_empty() or version != revision(): return false
	var items := library.side_entries if not library.side_entries.is_empty() else library.entries
	return items.is_empty() or items.values()[0].story.is_current()

func side_reference(item: Dictionary) -> Dictionary:
	return library.side_reference(item.story.tag, item.entry.costume, batch.default_model_name, panel.resolution.value)

func summary(id: String) -> Dictionary:
	var item: Dictionary = library.side_entries[id]
	var row := batch.result_for(id)
	var info := {"id": id, "character": item.story.actor.alias, "tag": item.story.tag,
		"costume": item.entry.costume, "emotion": item.entry.emotion, "modifiers": item.entry.expression_modifiers,
		"occurrences": item.entry.uses.size(), "in_game": not item.file.is_empty(),
		"status": row.get("status", "idle"), "accepted": Batch.can_save(row) and row.get("accepted", false)}
	if not str(row.get("error", "")).is_empty(): info.error = row.error
	return info

func dispatch(config: Resource, args: Dictionary) -> Dictionary:
	if not is_instance_valid(panel) or config == null or config != library.game:
		return {"error":"Open the registered game in VNCCS Connector."}
	var action: String = str(args.get("action", ""))
	var offset := Batch.index_argument(args.get("offset", 0))
	if offset < 0: return {"error":"Use a nonnegative offset."}
	if action == "emotions":
		var page := Art.page(library.emotions.keys(), offset, 15)
		page.items = page.items.map(func(key): return {"preset":key, "description":library.emotions[key]})
		return page
	if action == "list":
		if not current() or offset == 0:
			if batch.importing or not library.pose_progress.is_empty(): return {"error":"Wait for the current operation."}
			var issue := library.scan()
			if not issue.is_empty(): return {"error":issue}
			panel.sprites.sync_library()
			version = revision()
		var items := []
		for id: String in library.side_entries:
			var info := summary(id)
			if args.has("character") and args.character not in [info.tag, info.character]: continue
			if args.has("costume") and info.costume != args.costume: continue
			items.append(info)
		return Art.page(items, offset).merged({"version":version, "model":batch.default_model_name, "megapixels":panel.resolution.value})
	if action == "status":
		if not batch.is_side_batch() or batch.story.config != config: return {"state":"idle"}
		if args.get("batch_id", batch.batch_id) != batch.batch_id: return {"error":"This side batch is no longer active."}
		var items := []
		for id: String in batch.rows:
			var row: Dictionary = batch.rows[id]
			items.append({"id":id, "status":row.status, "accepted":Batch.can_save(row) and row.get("accepted", false), "error":row.error})
		return Art.page(items, offset).merged({"batch_id":batch.batch_id, "state":batch.phase, "issue":batch.issue})
	if not current() or (action in ["context","prepare","submit"] and args.get("version") != version):
		return {"error":"List Sides again and use the current story version."}
	if action in ["prepare", "submit", "accept", "discard", "import"] and panel.busy():
		return {"error":"Wait for the current Connector operation."}
	if action in ["prepare", "submit"]: return expressions(args, action == "submit")
	if action == "import":
		var accepted := library.side_entries.keys().filter(func(id):
			var row := batch.result_for(id)
			return Batch.can_save(row) and row.get("accepted", false) and row.story.config == config)
		if not Art.valid_ids(args.get("ids"), accepted): return {"error":"Choose distinct accepted side IDs."}
		panel.open_sprites(panel.Tab.SIDES)
		await panel.import_sprites(args.ids, panel.sides)
		var failed: Array = args.ids.filter(func(id): return batch.result_for(id).status != "saved")
		if not failed.is_empty(): return {"error":batch.result_for(failed[0]).error, "failed":failed}
		return {"imported":args.ids}
	var id: String = str(args.get("id", ""))
	if not library.side_entries.has(id): return {"error":"Choose a dialogue portrait from list."}
	var item: Dictionary = library.side_entries[id]
	var row := batch.result_for(id)
	if not row.is_empty() and row.story.config != config: return {"error":"The result belongs to a different game."}
	if action == "context":
		var index := Batch.index_argument(args.get("occurrence", 0))
		if index < 0 or index >= item.entry.uses.size(): return {"error":"Unknown dialogue occurrence."}
		var ref := side_reference(item)
		var kind := "missing" if ref.is_empty() else ("costume_base" if ref.has("portrait_source") else "portrait")
		return summary(id).merged({"version":version, "occurrence":index, "context":item.story.context(item.entry,index),
			"reference":kind, "expression":library.describe(id, false, row)})
	if action == "preview":
		match args.get("source", "result"):
			"reference": return Art.preview(id, Library.References.resolve(side_reference(item).get("path","")), "reference")
			"game": return Art.preview(id, item.file, "game")
			"result": return Art.preview(id, row.get("output","") if row.get("status") == "ready" else "", "result")
	if action in ["accept", "discard"]:
		if not Batch.can_save(row) or not args.get("review_id") or args.review_id != Art.review_id(id, row.output):
			return {"error":"Preview the current installable side result first."}
		if action == "accept": panel.sides.accept([id])
		else: batch.discard_result(id)
		if not row.error.is_empty(): return {"error":row.error}
		return summary(id)
	return {"error":"Unknown Sides action or preview source."}

func expressions(args: Dictionary, submit: bool) -> Dictionary:
	if not args.get("items") is Array or args.items.is_empty(): return {"error":"Choose one or more side expressions."}
	var drafts := {}
	for input in args.items:
		if not input is Dictionary or not input.get("id") is String or not library.side_entries.has(input.id) or drafts.has(input.id):
			return {"error":"Choose distinct side IDs from list."}
		if not input.keys().all(func(k): return k in ["id","preset","emotion"]) or (input.has("preset") and input.has("emotion")):
			return {"error":"Sides accepts only an ID and one expression. No poses or renaming."}
		var id: String = input.id
		var draft := {"pose":"", "preset":""}
		if input.has("preset"):
			if not input.preset is String or not library.emotions.has(input.preset): return {"error":"Choose a preset from emotions."}
			draft.preset = input.preset
			draft.emotion = library.emotions[input.preset]
		elif input.has("emotion") and input.emotion is String:
			draft.emotion = input.emotion.strip_edges()
			draft.custom = draft.emotion
		elif submit and not input.has("emotion"):
			var saved := library.prompt(id, false, batch.result_for(id))
			draft.preset = saved.get("preset","")
			draft.emotion = library.expression(saved)
		else: return {"error":"Provide a preset or a custom emotion."}
		if draft.emotion.is_empty() or draft.emotion.to_utf8_buffer().size() > Batch.MAX_PROMPT_BYTES:
			return {"error":"Check the expression for " + id}
		drafts[id] = draft
	var ids := drafts.keys()
	if submit:
		var issue := library.generate(batch, ids, false, panel.resolution.value, panel.client.address, drafts)
		if not issue.is_empty(): return {"error":issue}
		panel.open_batch()
		return {"batch_id":batch.batch_id, "state":batch.phase, "ids":ids}
	for id in drafts: library.remember_prompt(id, false, drafts[id])
	if Engine.is_editor_hint(): library.save_settings()
	panel.open_sprites(panel.Tab.SIDES)
	panel.sides.search.clear()
	panel.sides.outfit.select(0)
	panel.sides.state.select(0)
	panel.sides.reset_filter()
	panel.sides.focus_id(ids[0])
	panel.sides.refresh()
	return {"state":"prepared", "ids":ids, "version":version}
