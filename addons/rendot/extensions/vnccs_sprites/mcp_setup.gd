@tool
extends Node
## Prepare stage sprite batches from the MCP client without an editor interaction.
signal prepared

const Client = preload("res://addons/rendot/extensions/vnccs_sprites/comfy_client.gd")
const Batch = preload("res://addons/rendot/extensions/vnccs_sprites/batch.gd")
const Story = preload("res://addons/rendot/extensions/vnccs_sprites/story_index.gd")
const Agent = preload("res://addons/rendot/extensions/localization_mcp/agent.gd")
const TOOL := "rendot_sprites_setup"
const INSTRUCTIONS := """When the user asks you to generate stage sprites, use rendot_sprites_setup with action project. Use the saved ComfyUI address unless the user supplies another. Discover matching characters with action references. For each costume, inspect the full-body reference images with action preview. Read the contact sheet left to right and top to bottom. Follow next_offset to compare the available poses, including poses with other emotion labels when suitable. Prefer balanced weight, relaxed limbs, a straightforward silhouette and little or no gesture. Judge posture from the image. The neutral emotion label does not imply a neutral pose. If no standing neutral pose exists, use the closest full-body pose for the same character and costume. Respect any explicit reference choice from the user. Skip a costume if every candidate is missing or unusable. Start one batch with action start and the selected reference IDs. When the user requests specific sprites, supply their exact sprite_ids. The user can ask you to show previews in chat, and routine choices can be made without an editor interaction. Use rendot_sprites_batch and rendot_sprites_context to prepare separate pose and emotion fields. The costume tag is used only to select the reference. When generation is requested, submit the complete list once. Godot handles generation and progress after the submit response."""
const PREVIEW_PAGE := 6
const TILE := Vector2i(220, 300)
const COLUMNS := 3

var batch: Batch
var address_source: Client
var default_resolution: Callable
var costume_reference: Callable
var reviews := {}

static func tool() -> Dictionary:
	var string := {"type": "string"}
	return Agent.tool(TOOL, "Discover stage sprite characters and references, preview candidate poses, or start a batch with chosen references directly from chat.", {
		"action": {"type": "string", "enum": ["project", "references", "preview", "start"]},
		"address": string, "character": string, "vnccs_character": string, "costume": string, "review_id": string,
		"offset": {"type": "integer", "minimum": 0}, "megapixels": {"type": "number", "minimum": 1, "maximum": 4,
			"description": "Use the saved VNCCS Connector Default Resolution setting by default. Supply this field only for an explicit batch override."},
		"characters": {"type": "array", "items": {"type": "object", "properties": {
			"review_id": string, "references": {"type": "object", "additionalProperties": string},
			"sprite_ids": {"type": "array", "minItems": 1, "uniqueItems": true, "items": string,
				"description": "Optional exact list of missing sprite IDs to include for this character."}},
			"required": ["review_id", "references"], "additionalProperties": false}},
	}, ["action"], false)

func dispatch(config: Resource, args: Dictionary) -> Dictionary:
	if config == null or config.characters == null: return {"error": "Register a RenDot game with a character in Godot."}
	match args.get("action"):
		"start": return start(config, args)
		"preview": return await preview(config, args)
		"project", "references":
			var value: Variant = args.get("address", address_source.address)
			if not value is String: return {"error": "Provide a ComfyUI HTTP or HTTPS address."}
			var address: String = value.strip_edges().trim_suffix("/")
			if not Client.valid_address(address): return {"error": "Provide a ComfyUI HTTP or HTTPS address."}
			var transport := connection(address)
			var library := await transport.characters()
			var result := library if library.has("error") else (
				project(config, library.characters, address) if args.action == "project" else await references(config, args, transport, library.characters))
			transport.queue_free()
			return result
	return {"error": "Choose project, references, preview or start."}

func connection(address: String) -> Client:
	var transport := Client.new()
	transport.address = address
	add_child(transport)
	return transport

static func project(config: Resource, library: Array, address: String) -> Dictionary:
	var characters := []
	for character: Resource in config.characters.characters:
		if character == null or character.alias.is_empty() or Story.is_side_asset(character.custom_sprite_folder): continue
		characters.append({"alias": character.alias, "name": character.display_name, "stage_tag": character.stage_tag(),
			"vnccs_character": match_character(character, library)})
	return {"address": address, "characters": characters, "vnccs_characters": library}

static func match_character(actor: Resource, library: Array) -> String:
	for candidate: String in [actor.stage_tag(), actor.alias, actor.display_name]:
		if candidate.is_empty(): continue
		if candidate in library: return candidate
		var matches := library.filter(func(name): return candidate.nocasecmp_to(name) == 0)
		if matches.size() == 1: return matches[0]
	return ""

func references(config: Resource, args: Dictionary, transport: Client, library: Array) -> Dictionary:
	var alias: Variant = args.get("character")
	if not alias is String: return {"error": "Specify the RenDot character alias from action project."}
	var actor: Resource = config.characters.by_alias(alias)
	if actor == null or Story.is_side_asset(actor.custom_sprite_folder): return {"error": "Unknown full-body stage character: " + alias}
	var remote: Variant = args.get("vnccs_character", match_character(actor, library))
	if not remote is String: return {"error": "Specify a VNCCS character from action project."}
	var catalog := {"costumes": {}}
	if not remote.is_empty():
		if remote not in library: return {"error": "Unknown VNCCS character: " + remote}
		catalog = await transport.costume_catalog(remote)
		if catalog.has("error"): return catalog
	var index := Story.new()
	var error := index.load_story(config, alias, catalog.costumes.keys())
	if not error.is_empty(): return {"error": error}
	var review_id := Crypto.new().generate_random_bytes(16).hex_encode()
	var counts := {}
	for entry: Dictionary in index.entries.values(): counts[entry.costume] = counts.get(entry.costume, 0) + 1
	var outfits := {}
	var metadata := []
	for costume: String in counts:
		var options := Client.references_for(costume, catalog.costumes).duplicate()
		if costume_reference.is_valid():
			var local: Dictionary = costume_reference.call(index.tag, costume)
			if not local.is_empty(): options.push_front(local)
		outfits[costume] = options
		var sprite_ids := index.entries.keys().filter(func(name): return index.entries[name].costume == costume)
		metadata.append({"costume": costume, "missing": counts[costume], "sprite_ids": sprite_ids, "references": options.map(reference_info)})
	for id: String in reviews.keys():
		var previous: Story = reviews[id].index
		if previous.config.resource_path != config.resource_path or previous.actor.alias == alias: reviews.erase(id)
	reviews[review_id] = {"index": index, "address": transport.address, "options": outfits}
	return {"review_id": review_id, "character": alias, "vnccs_character": remote, "costumes": metadata}

func preview(config: Resource, args: Dictionary) -> Dictionary:
	var review := get_review(config, args.get("review_id"))
	if review.is_empty(): return {"error": "Refresh this character with action references before asking for a preview."}
	var costume: Variant = args.get("costume")
	if not costume is String or not review.options.has(costume): return {"error": "Choose a costume from the reference list."}
	var offset := Batch.index_argument(args.get("offset", 0))
	var options: Array = review.options[costume]
	if offset < 0 or offset >= options.size(): return {"error": "No reference candidates at that offset."}
	var page := options.slice(offset, offset + PREVIEW_PAGE)
	var columns := mini(COLUMNS, page.size())
	var gallery := Image.create_empty(TILE.x * columns, TILE.y * ceili(page.size() / float(columns)), false, Image.FORMAT_RGBA8)
	gallery.fill(Color("#b4b4b4"))
	var transport := connection(review.address)
	var results := []
	for position in page.size():
		var item: Dictionary = page[position]
		var downloaded := await transport.reference_image(item.path)
		var details := reference_info(item)
		if downloaded.has("error"):
			details["error"] = downloaded.error
		else:
			var image: Image = downloaded.image
			var scale := minf(float(TILE.x - 16) / image.get_width(), float(TILE.y - 16) / image.get_height())
			image.convert(Image.FORMAT_RGBA8)
			image.resize(maxi(1, roundi(image.get_width() * scale)), maxi(1, roundi(image.get_height() * scale)), Image.INTERPOLATE_LANCZOS)
			var tile := Vector2i(position % columns, floori(position / float(columns))) * TILE
			gallery.blend_rect(image, Rect2i(Vector2i.ZERO, image.get_size()), tile + (TILE - image.get_size()) / 2)
		results.append(details)
	transport.queue_free()
	return {"costume": costume, "columns": columns, "references": results,
		"next_offset": offset + PREVIEW_PAGE if offset + PREVIEW_PAGE < options.size() else null,
		"image_png": gallery.save_png_to_buffer()}

func start(config: Resource, args: Dictionary) -> Dictionary:
	var selected: Variant = args.get("characters")
	if not selected is Array or selected.is_empty(): return {"error": "Submit character review IDs and the chosen reference ID for each costume."}
	var size: Variant = args.get("megapixels", default_resolution.call() if default_resolution.is_valid() else 1.0)
	if (not size is float and not size is int) or not is_finite(float(size)) or size < 1.0 or size > 4.0:
		return {"error": "Resolution must be between 1 and 4 megapixels."}
	var plans := []
	var address := ""
	var tags := {}
	var reference_choices := []
	for request in selected:
		if not request is Dictionary or not request.get("references") is Dictionary:
			return {"error": "Use one costume-to-reference mapping per character review."}
		var review := get_review(config, request.get("review_id"))
		if review.is_empty(): return {"error": "Character review is unavailable. Refresh it with action references."}
		var index: Story = review.index
		if not address.is_empty() and address != review.address: return {"error": "Use the same ComfyUI server for the entire batch."}
		if tags.has(index.tag): return {"error": "Choose a single review per stage character: " + index.tag}
		address = review.address
		tags[index.tag] = true
		var references_by_costume := {}
		for costume in request.references:
			if not costume is String or not review.options.has(costume) or not request.references[costume] is String:
				return {"error": "Use costume names and reference IDs from this character's review."}
			var options: Array = review.options[costume]
			var reference_id: String = request.references[costume]
			var position := options.find_custom(func(option): return option.id == reference_id)
			if position < 0: return {"error": "Unknown reference for " + index.actor.alias + " / " + costume}
			references_by_costume[costume.to_lower()] = options[position]
			reference_choices.append({"character": index.actor.alias, "costume": costume, "reference": options[position].label})
		var plan := {"index": index, "references": references_by_costume, "direct": true}
		if request.has("sprite_ids"):
			var ids = request.sprite_ids
			if not ids is Array or ids.is_empty(): return {"error": "Supply at least one missing sprite ID."}
			var unique := {}
			for id in ids:
				if not id is String or not index.entries.has(id) or unique.has(id):
					return {"error": "Choose distinct missing sprite IDs from this character's review."}
				if not references_by_costume.has(str(index.entries[id].costume).to_lower()):
					return {"error": "Choose a full-body reference for the costume used by " + id}
				unique[id] = true
			plan["sprite_ids"] = ids
		plans.append(plan)
	var error := batch.start_many(plans, float(size), address)
	if not error.is_empty(): return {"error": error}
	prepared.emit()
	return {"batch_id": batch.batch_id, "state": batch.phase, "megapixels": batch.resolution, "references": reference_choices,
		"ready_for_prompts": batch.rows.values().filter(func(row): return row.status == "preparing").size(),
		"blocked": batch.rows.values().filter(func(row): return row.status == "blocked").size()}

func get_review(config: Resource, id: Variant) -> Dictionary:
	if not id is String or not reviews.has(id): return {}
	var review: Dictionary = reviews[id]
	return review if review.index.config.resource_path == config.resource_path else {}

static func reference_info(reference: Dictionary) -> Dictionary:
	return {"id": reference.id, "label": reference.label, "emotion": reference.emotion}
