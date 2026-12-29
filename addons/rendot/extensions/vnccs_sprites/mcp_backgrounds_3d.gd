@tool
extends RefCounted
## RenDot staging and review for the Blender reconstruction skill.
const Art = preload("mcp_art.gd")
const Store = preload("background_library.gd")
const Preview = preload("background_world.gd")
const Transfer = preload("background_transfer.gd")
const Blockout = preload("background_blockout.gd")
const TOOL := "rendot_backgrounds_3d"
const WORK := "res://.godot/rendot-backgrounds-3d"
const INSTRUCTIONS := """For 2D to 3D background reconstruction use rendot_backgrounds_3d and the bundled rendot-backgrounds-3d skill. List and inspect source pixels, prepare a workspace and use blockout with measured contours and a fitted camera, or model in Blender using the manifest. Inspect the exported candidate and preview its named cameras in Godot. Import only when requested, with the reviewed draft_id and review_id. This creates a new world without editing the story or replacing 2D art."""
var panel: Control

func setup(connector: Control) -> void:
	panel = connector

static func tool() -> Dictionary:
	var definition := Art.Batch.Agent.tool(TOOL,
		"Reconstruct 2D backgrounds as 3D worlds. Prepare Blender references, inspect a staged GLB, preview cameras and import the reviewed scene into Backgrounds → 3D.", {
		"action":{"type":"string","enum":["list","source","prepare","blockout","inspect","preview","import"]},
		"plan":Blockout.PLAN,
		"offset":Art.INDEX, "query":{"type":"string"},
		"id":Art.STRING.merged({"description":"Exact 2D image ID, including any variant tag, for source or prepare."}),
		"source":{"type":"string","enum":["game","result"],"description":"Primary image origin. Defaults to game."},
		"references":Art.IDS.merged({"maxItems":8,"description":"Additional in-game 2D IDs in reference order for prepare."}, true),
		"world":Art.STRING.merged({"description":"New scene3d identifier for prepare."}),
		"draft_id":Art.STRING.merged({"description":"Workspace from prepare, required for blockout, inspect, preview and import."}),
		"camera":Art.STRING.merged({"description":"Exact view name from inspect, required for preview."}),
		"review_id":Art.STRING.merged({"description":"Candidate revision from preview, required for import. Supply with preview to check for changes."}),
	}, ["action"], false)
	return definition

func dispatch(config: Resource, args: Dictionary) -> Dictionary:
	if not is_instance_valid(panel) or config == null or config != panel.library.game or config.resource_path.is_empty():
		return {"error":"Open the registered game in VNCCS Connector."}
	var action := str(args.get("action",""))
	if action in ["list","source","prepare"]:
		var store := Store.new()
		store.scan(config, true)
		var page: Control = panel.backgrounds
		if page.store.game == config: store.pending = page.store.pending.duplicate()
		if action == "list":
			var offset := Art.Batch.index_argument(args.get("offset",0))
			if offset < 0: return {"error":"Use a nonnegative offset."}
			var query := str(args.get("query","")).strip_edges()
			var items := []
			var ids := store.files.merged(store.pending).keys()
			ids.sort()
			for key: String in ids:
				if key.findn(query) >= 0 or query.is_empty():
					items.append({"id":key,"game":store.files.has(key),"result":store.pending.has(key)})
			return Art.page(items, offset)
		var id := str(args.get("id",""))
		var source := str(args.get("source","game"))
		var path := ""
		if source == "game": path = store.files.get(id,"")
		elif source == "result" and store.pending.has(id): path = store.preview_path(id)
		if path.is_empty(): return {"error":"Choose an exact listed 2D ID and available source."}
		if action == "source": return Art.preview(id, path, source)
		return prepare(store, id, path, source, args)
	if action not in ["blockout","inspect","preview","import"]: return {"error":"Unknown 3D background action."}
	var draft := str(args.get("draft_id",""))
	var folder := WORK.path_join(draft)
	var manifest := folder.path_join("manifest.json")
	if draft.length() != 64 or not draft.is_valid_hex_number() or not Transfer.Files.safe_directory(manifest) or not FileAccess.file_exists(manifest):
		return {"error":"Unknown or changed draft. Use the draft_id from prepare."}
	var payload := FileAccess.get_file_as_string(manifest)
	if payload.sha256_text() != draft: return {"error":"The manifest changed. Prepare a new draft."}
	var data = JSON.parse_string(payload)
	if not data is Dictionary or data.get("game") != config.resource_path or data.get("design") != [config.design_size.x,config.design_size.y]:
		return {"error":"The game or its frame changed. Prepare a new draft."}
	if action == "blockout":
		var build := await Blockout.build(panel.get_tree(), manifest, data, args.get("plan"))
		if build.has("error"): return build
	var expected := str(args.get("review_id",""))
	if action == "import" and expected.is_empty(): return {"error":"Specify the reviewed candidate's review_id."}
	var candidate := Transfer.read(folder.path_join("candidate.glb"), draft, expected)
	if candidate.has("error"): return candidate
	var result := {"draft_id":draft, "world":data.world, "images":data.images, "design":data.design,
		"meshes":candidate.meshes, "cameras":candidate.views.keys(), "review_id":candidate.review_id}
	if action in ["inspect","blockout"]:
		var master := folder.path_join("blockout.blend")
		if FileAccess.file_exists(master): result.blend = ProjectSettings.globalize_path(master)
		return result
	if action == "preview":
		var camera := str(args.get("camera",""))
		if not candidate.views.has(camera): return {"error":"Choose a camera from inspect."}
		return await render_view(candidate, camera, config.design_size, result)
	if panel.busy(): return {"error":"Wait for the Connector to finish before importing."}
	var published := Transfer.publish(config, data.world, candidate.scene)
	if published.has("error"): return published
	var world_page: Control = panel.backgrounds.world_page
	if world_page and world_page.is_visible_in_tree(): world_page.refresh()
	return result.merged(published)

static func prepare(store: Store, id: String, path: String, source: String, args: Dictionary) -> Dictionary:
	var config := store.game
	var world := str(args.get("world",""))
	var destination := Transfer.target(config, world)
	if destination.has("error"): return destination
	var references = args.get("references", [])
	if not references is Array or references.size() > 8 or id in references \
			or (not references.is_empty() and not Art.valid_ids(references, store.files.keys())):
		return {"error":"Use up to eight distinct additional in-game IDs from list."}
	var data := {"world":world, "game":config.resource_path, "design":[config.design_size.x,config.design_size.y],
		"images":[], "nonce":Crypto.new().generate_random_bytes(16).hex_encode()}
	var images := []
	for key: String in [id] + references:
		var image := Art.Batch.read_source_image(path if key == id else store.files[key])
		if not image or image.is_empty(): return {"error":"Cannot read " + key}
		var name := "source_%d.png" % images.size()
		data.images.append({"id":key, "source":source if key == id else "game", "file":name,
			"width":image.get_width(), "height":image.get_height()})
		images.append(image)
	var payload := JSON.stringify(data, "\t") + "\n"
	var draft := payload.sha256_text()
	var folder := WORK.path_join(draft)
	var manifest := folder.path_join("manifest.json")
	if not Transfer.Files.safe_directory(manifest) or DirAccess.dir_exists_absolute(folder) \
			or DirAccess.make_dir_recursive_absolute(folder) != OK:
		return {"error":"Cannot create the reconstruction workspace."}
	for index in images.size():
		if images[index].save_png(folder.path_join(data.images[index].file)) != OK:
			return {"error":"Cannot stage the reference image."}
	var output := FileAccess.open(manifest, FileAccess.WRITE)
	if not output or not output.store_string(payload): return {"error":"Cannot save the reconstruction manifest."}
	output.close()
	return {"draft_id":draft, "world":world, "images":data.images,"design":data.design,
		"manifest":ProjectSettings.globalize_path(manifest), "candidate":ProjectSettings.globalize_path(folder.path_join("candidate.glb")),
		"target":destination.path}

func render_view(candidate: Dictionary, camera: String, design: Vector2, result: Dictionary) -> Dictionary:
	if DisplayServer.get_name() == "headless": return {"error":"Camera previews require a graphical Godot editor."}
	var view := Preview.new()
	view.hide()
	panel.add_child(view)
	var issue := view.open(candidate.scene, candidate.views, camera, design)
	if not issue.is_empty():
		view.queue_free()
		return {"error":issue}
	view.viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	await RenderingServer.frame_post_draw
	if not is_instance_valid(view): return {"error":"The editor closed the preview."}
	var image := view.viewport.get_texture().get_image()
	view.queue_free()
	if not image or image.is_empty(): return {"error":"Cannot render this camera."}
	return result.merged({"camera":camera,"width":image.get_width(),"height":image.get_height(),"image_png":image.save_png_to_buffer()})
