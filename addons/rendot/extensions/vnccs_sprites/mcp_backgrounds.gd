@tool
extends RefCounted
## Drive the 2D page. The visible form and the editor's staged assets are authoritative.
const Art = preload("mcp_art.gd")
const Page = preload("background_page.gd")
const Store = Page.Backgrounds
const TOOL := "rendot_backgrounds_2d"
const STYLES := "rendot_backgrounds_styles"
const INSTRUCTIONS := """For 2D scenery use rendot_backgrounds_styles to list and preview real style IDs and prompts. Use rendot_backgrounds_2d to list or inspect assets, then prepare the 2D form with a preset or complete custom_style. A base submission generates the entire variant set. A selected variant edits the current base alone. Check the prepared targets before submitting its version. Poll status and preview the result for every ID. Acceptance only stages a choice. Import only the requested accepted IDs. Never generate or publish for a preview-only request."""
const FIELDS := ["description","front","back","left","right","negative"]
var panel: Control
var page: Page
var job := {}
var job_game: Resource
var prepared := ""

func setup(connector: Control) -> void:
	panel = connector
	page = panel.backgrounds

static func tools() -> Array[Dictionary]:
	var styles := Art.Batch.Agent.tool(STYLES, "Search 2D background styles by label or prompt. Preview returns a preset's actual PNG and complete prompt for comparison or adaptation.", {
		"action":{"type":"string","enum":["list","preview"]}, "query":{"type":"string"}, "offset":Art.INDEX, "style_id":Art.STRING,
	}, ["action"], true)
	var card := {"type":"object", "required":["tag"], "additionalProperties":false, "properties":{
		"tag":Art.STRING, "time":{"type":"string","enum":Page.TIMES}, "weather":{"type":"string","maxLength":80}, "details":{"type":"string"}}}
	var properties := {
		"action":{"type":"string","enum":["list","inspect","prepare","submit","status","preview","accept","discard","import"]},
		"offset":Art.INDEX, "query":{"type":"string"}, "base":Art.STRING.merged({"description":"Base ID for inspect or prepare. Use a new ASCII identifier or an exact existing ID."}),
		"location":{"type":"string","enum":["Exterior","Interior"]},
		"style_id":Art.STRING, "custom_style":Art.STRING.merged({"description":"Full style prompt replacing the preset. Send only one style field."}),
		"variants":{"type":"array","items":card,"description":"Add or update cards for a base run. Existing cards remain in the set."},
		"variant":card.merged({"description":"Instead of a base run, edit just this variant from the current base. Omit all scene and style fields."}),
		"version":Art.STRING.merged({"description":"Submit the unchanged 2D form using the version returned by prepare."}),
		"job_id":Art.STRING, "id":Art.STRING.merged({"description":"Exact image ID including any variant tag for preview, accept or discard."}),
		"source":{"type":"string","enum":["game","result"]}, "review_id":Art.STRING.merged({"description":"Required for accept or discard. Use the result preview."}),
		"ids":Art.IDS,
	}
	for key in FIELDS: properties[key] = {"type":"string"}
	var backgrounds := Art.Batch.Agent.tool(TOOL, "VNCCS Backgrounds → 2D. Prepare a base with its variants or select one variant. Submit separately, poll, preview, accept or discard, then import approved IDs into the game.", properties, ["action"], false)
	backgrounds.annotations.destructiveHint = true
	return [styles, backgrounds]

func styles(args: Dictionary, offset: int) -> Dictionary:
	page.styles.load_catalog()
	var catalog := page.styles.styles
	if args.get("action") == "preview":
		var id: String = str(args.get("style_id", ""))
		if not catalog.has(id): return {"error":"Choose a style_id from list."}
		var path := Page.Styles.PREVIEWS.path_join(id + ".webp")
		return Art.preview(id, path, "style").merged(style_info(catalog[id]))
	if args.get("action") != "list": return {"error":"Choose list or preview."}
	var query := str(args.get("query","")).strip_edges()
	var matches := []
	for style: Dictionary in catalog.values():
		if query.is_empty() or (style.label + " " + style.prompt).findn(query) >= 0: matches.append(style_info(style))
	return Art.page(matches, offset, 16)

static func style_info(style: Dictionary) -> Dictionary:
	return {"style_id":style.id, "label":style.label, "prompt":style.prompt}

func image_info(id: String) -> Dictionary:
	var store := page.store
	return {"id":id, "in_game":store.files.has(id), "ready":store.pending.has(id),
		"accepted":store.pending.get(id,{}).get("accepted",false)}

func dispatch(config: Resource, name: String, args: Dictionary) -> Dictionary:
	if not is_instance_valid(panel) or config == null or config != panel.library.game:
		return {"error":"Open the registered game in VNCCS Connector."}
	var offset := Art.Batch.index_argument(args.get("offset",0))
	if offset < 0: return {"error":"Use a nonnegative offset."}
	if name == STYLES: return styles(args, offset)
	if name != TOOL: return {"error":"Unknown background tool."}
	var action: String = str(args.get("action",""))
	if action == "status":
		if job_game != config or job.is_empty(): return {"state":"idle"}
		if args.get("job_id",job.job_id) != job.job_id: return {"error":"Unknown background job."}
		var result := job.duplicate(true)
		if result.state == "running": result.progress = page.feedback.text
		return result
	if page.working: return {"error":"Wait for Backgrounds to finish. Use status for an MCP job."}
	var store := page.store
	if store.game != config:
		page.initialized = false
		page.drafts.clear()
		page.preview_cache.clear()
		prepared = ""
	if store.game != config or action in ["list","inspect","prepare"]: store.scan(config, true)
	var groups := store.groups()
	var base: String = str(args.get("base",""))
	if action == "list":
		var items := []
		var query := str(args.get("query","")).strip_edges()
		for key: String in groups:
			if query.is_empty() or key.findn(query) >= 0:
				items.append(image_info(key).merged({"variants":groups[key]}))
		return Art.page(items, offset).merged({"model":panel.batch.default_model_name, "megapixels":panel.resolution.value,
			"width":config.design_size.x, "height":config.design_size.y})
	if action == "inspect":
		var visible_draft := page.initialized and not base.is_empty() and page.base_name() == base
		if not groups.has(base) and not visible_draft: return {"error":"Choose a listed or currently prepared base."}
		var images := [image_info(base)]
		for tag in groups.get(base, []): images.append(image_info(Store.full_name(base,tag)))
		var result := {"base":base, "images":images}
		if visible_draft:
			result.scene = page.scene_fields()
			result.style_id = "" if page.styles.custom.button_pressed else page.styles.selected
			result.variants = page.variants.duplicate(true)
			result.selected = page.current_id()
		return result
	var id: String = str(args.get("id",""))
	if action == "preview":
		match args.get("source","result"):
			"game": return Art.preview(id, store.files.get(id,""), "game")
			"result": return Art.preview(id, store.preview_path(id) if store.pending.has(id) else "", "result")
		return {"error":"Choose game or result."}
	if panel.busy(): return {"error":"Wait for the current Connector operation."}
	if action == "prepare": return prepare(base, args, groups)
	if action == "submit":
		if prepared.is_empty() or args.get("version") != prepared or page.in_3d():
			return {"error":"Prepare the 2D form before submitting."}
		var request := page.generation_request()
		if request.has("error"): return request
		if fingerprint(request) != prepared: return {"error":"The 2D request changed. Prepare it again."}
		prepared = ""
		job_game = config
		job = {"job_id":Crypto.new().generate_random_bytes(16).hex_encode(), "state":"running", "base":request.base}
		run(request)
		return job.duplicate(true)
	if action == "import":
		if not Art.valid_ids(args.get("ids"),store.accepted_ids()): return {"error":"Choose distinct accepted background IDs."}
		open_page()
		var result := await page.import_accepted(args.ids)
		if result.has("error"): return result
		return {"imported":args.ids}
	if action in ["accept","discard"]:
		if not store.pending.has(id) or not args.get("review_id") or args.review_id != Art.review_id(id,store.preview_path(id)):
			return {"error":"Preview the current background result first."}
		open_page()
		base = store.pending[id].base
		if page.chosen != base: page.switch_background(base)
		page.preview("" if base == id else id.trim_prefix(base + " "))
		if page.current_id() != id: return {"error":"Choose a current background ID."}
		if action == "discard": page.discard_result()
		elif not store.pending[id].accepted: page.toggle_accept()
		return image_info(id)
	return {"error":"Unknown 2D background action."}

func open_page() -> void:
	if page.in_3d(): page.mode.current_tab = 0
	panel.open_sprites(panel.Tab.BACKGROUNDS)
	if not page.initialized: page.refresh()

func prepare(base: String, args: Dictionary, groups: Dictionary) -> Dictionary:
	var single := args.has("variant")
	var existing := groups.has(base)
	if base.is_empty() or (not existing and (base.length() > 80 or not base.is_valid_ascii_identifier() or base != base.to_lower())):
		return {"error":"Use an existing base or a new lowercase ASCII identifier."}
	if single:
		if not existing or page.store.preview_path(base).is_empty(): return {"error":"A single variant needs a base image."}
		for field in FIELDS + ["style_id","custom_style","location","variants"]:
			if args.has(field): return {"error":"Use variant alone for a single edit."}
	else:
		for key in FIELDS:
			if not args.get(key,"") is String: return {"error":"Use text for " + key}
		if str(args.get("description","")).strip_edges().is_empty(): return {"error":"Describe the base scene."}
		if args.get("location","Exterior") not in ["Exterior","Interior"]: return {"error":"Choose Exterior or Interior."}
		page.styles.load_catalog()
		if args.has("style_id") and (args.has("custom_style") or not page.styles.styles.has(args.style_id)):
			return {"error":"Use one catalog style_id or a complete custom_style."}
		if args.has("custom_style") and (not args.custom_style is String or args.custom_style.strip_edges().is_empty()):
			return {"error":"Provide a nonempty custom style."}
	var cards: Variant = [args.variant] if single else args.get("variants", [])
	if not cards is Array: return {"error":"Provide an array of variant cards."}
	var changes := {}
	for input in cards:
		if not input is Dictionary or not input.get("tag") is String or not input.keys().all(func(k): return k in ["tag","time","weather","details"]):
			return {"error":"Provide a variant tag, time, weather and details as needed."}
		var tag: String = input.tag
		if changes.has(tag) or (tag not in groups.get(base,[]) and (not tag.is_valid_ascii_identifier() or tag != tag.to_lower() or tag.length() > 40)):
			return {"error":"Use unique lowercase variant tags."}
		if input.get("time","Unchanged") not in Page.TIMES or not input.get("weather","") is String or not input.get("details","") is String or input.get("weather","").length() > 80:
			return {"error":"Check the time, weather and details for " + tag}
		changes[tag] = input
	var tags := changes.keys()
	if not single: tags.push_front("")
	var plan := page.store.plan(base, tags, existing)
	if plan.has("error"): return plan
	open_page()
	if existing:
		if page.chosen != base: page.switch_background(base)
		else: page.sync_variants()
	else:
		page.switch_background("")
		page.name_field.text = base
	if not single:
		page.location.select(1 if args.get("location") == "Interior" else 0)
		page.description.text = args.description.strip_edges()
		for key in page.composition: page.composition[key].text = args.get(key,"").strip_edges()
		page.styles.search.clear()
		page.styles.filter("")
		if args.has("custom_style"):
			page.styles.prompt.text = args.custom_style.strip_edges()
			page.styles.select_style("")
		elif args.has("style_id"): page.styles.select_style(args.style_id)
	for tag: String in changes:
		var input: Dictionary = changes[tag]
		var value: Dictionary = page.variants.get(tag, {"time":"", "weather":"", "details":""})
		if input.size() == 1 and not page.variants.has(tag): value = Page.default_variant(tag)
		if input.has("time"): value.time = "" if input.time == "Unchanged" else input.time
		for key in ["weather","details"]:
			if input.has(key): value[key] = input[key].strip_edges()
		page.variants[tag] = value
	page.rebuild_tiles()
	page.preview(tags[0] if single else "")
	var request := page.generation_request()
	if request.has("error"): return request
	prepared = fingerprint(request)
	var result := {"state":"prepared", "base":base, "version":prepared, "model":request.model, "megapixels":request.megapixels,
		"ids":request.entries.keys().map(func(tag): return Store.full_name(base,tag)), "variants":request.variants}
	if not single:
		result.scene = request.scene
		result.style_id = "" if page.styles.custom.button_pressed else page.styles.selected
		result.prompt = Page.Generator.scene_prompt(request.scene)
	return result

func fingerprint(request: Dictionary) -> String:
	var digest := FileAccess.get_sha256(request.source) if not request.source.is_empty() else ""
	var targets := {}
	for tag in request.entries:
		var id := Store.full_name(request.base, tag)
		targets[id] = page.store.pending.get(id, {})
	return JSON.stringify([page.store.game.resource_path,request,digest,targets]).sha256_text()

func run(request: Dictionary) -> void:
	var result := await page.generate_request(request)
	job.merge(result,true)
	job.state = "failed" if result.has("error") else "ready"
