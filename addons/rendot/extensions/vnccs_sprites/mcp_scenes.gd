@tool
extends RefCounted
## MCP operates the visible Scenes editor and its private world instance.
const Connector = preload("panel.gd")
const Page = Connector.Scenes
const Worlds = Page.Worlds
const Art = preload("mcp_art.gd")
const Feedback = preload("scene_feedback.gd")
const Pose = Feedback.Pose
const V = Pose.V
const PREFIX := "rendot_scenes_"
const INSTRUCTIONS := """Use the rendot-scenes skill for 3D CG staging. Discover worlds, rooms and cameras with rendot_scenes_stage list. Ask the author about framing and required subjects if unspecified. Open their view, inspect a preview, use rendot_scenes_objects for furniture and rendot_scenes_cast for color-coded character references. Use rendot_scenes_pose for seating, skin contact and IK in metres.
Before adding references, read the story beat and compare neighboring shots, variants and the original art. Identify what the viewer must recognize, what stays fixed and what changes on purpose. Prioritize distinctive story details that the room, cast and pose do not already establish. For example, keep the same healed scar pattern before and after treatment, with a dressing covering only the new injury. Keep a meal's serving and utensils consistent while a fork moves between table and hand. Describe incidental props such as a plain towel in text. Leave References empty if no extra visual information is needed.
Make each generated prop a single selectable object. Use objects group with name and all part ids for a multipart prop, then check that it moves and rotates as a unit. For complex geometry you may create a reference image in the original environment's art style and generate the 3D object from that image. A modeling guide need not be sent to CG generation.
Reuse approved artwork first. If needed and image generation is available, make one isolated reference in the original environment's style for the missing detail. Inspect it, then reuse the same image with rendot_scenes_references across the relevant shots. Do not attach a room image.
Read stage status after choosing the final cast and references. Write one complete English prompt in stage describe.description. It is sent verbatim. Use image1 for the staged room and props. Start each character assignment with "Draw the character from image2 in the pose and position of the Blue mannequin in image1." Substitute actual numbers and colors. Cast images start at image2 followed by References in display order. Keep the framing from image1. Use color, position and visible traits. Omit names, relationship labels and backstory. Describe each action, gaze, expression and hand contact. Give each active prop a concise redraw instruction, e.g. "Replace both plates and their contents in image1 with the plate of food from image4." Recheck numbering after changes.
Pass the latest revision for edits. Review the actual PNG and composition after changes. Use rendot_scenes_layout to save or branch only on request. A story explicitly switches objects with world3d.layout. Use rendot_scenes_generate only on explicit request, separately from acceptance and import."""
const XYZ := {"type":"array","items":{"type":"number"},"minItems":3,"maxItems":3}
const TEXT := {"type":"string"}
const NUMBER := {"type":"number"}
var panel: Connector
var page: Page
var running := false
var reviewed := ""

func setup(connector: Connector) -> void:
	panel = connector

static func definition(key: String, description: String, actions: Array, props: Dictionary) -> Dictionary:
	props.action = {"type":"string","enum":actions}
	props.revision = Art.STRING.merged({"description":"Current draft revision. Required for edits after opening."})
	return Art.Batch.Agent.tool(PREFIX+key,description,props,["action"],false)

static func tools() -> Array:
	var page_args := {"query":TEXT,"offset":Art.INDEX}
	var cast_color := {"type":"string","enum":Page.Shot.COLORS.keys()}
	var original: Dictionary = preload("mcp_pose.gd").tool().inputSchema.properties.items.items.properties.edit.duplicate(true)
	original.erase("required")
	original.properties.erase("revision")
	original.description = "Pose Studio patch in model coordinates. Use the enclosing scene revision."
	var point: Dictionary = original.properties.goals.items.properties.point
	var goal := {"type":"object","required":["point","joints","to"],"additionalProperties":false,
		"properties":{"point":point,"joints":original.properties.goals.items.properties.joints,"to":XYZ,"pole":XYZ}}
	return [
		definition("stage","Find registered locations and cameras. Open the Scenes editor. Set a world-space camera, inspect composition, pick a normalized image point or preview actual pixels. Use describe to prepare CG fields without generating.",
			["list","open","status","describe","camera","reset_camera","pick","composition","preview"],page_args.merged({
			"cg":Art.STRING.merged({"description":"Unused CG identifier for describe. Omit to keep the current name."}),
			"description":TEXT.merged({"description":"Complete visible CG prompt, including camera, image numbers, characters and references. No text is appended. Omit to keep it."}),
			"world":Art.STRING,"camera":Art.STRING,"position":XYZ,"target":XYZ,"rotation_deg":XYZ,
			"output_size":{"type":"array","minItems":2,"maxItems":2,"items":{"type":"integer","minimum":1,"maximum":8192},
				"description":"Optional camera output [width, height] in pixels for this layout. Defaults to the game design size."},
			"fov":{"type":"number","minimum":1,"maximum":179},"clean":{"type":"boolean"},
			"uv":{"type":"array","minItems":2,"maxItems":2,"items":{"type":"number","minimum":0,"maximum":1}}})),
		definition("objects","Inspect loaded meshes and probe their top at world X/Z. Group parts into a single prop using name and ids. Move any member to transform the whole group around its shared center. Hide, restore, duplicate, add primitive props or remove draft objects. Positions and extents in metres.",
			["list","inspect","move","group","hide","show","add","duplicate","remove","reset","reset_all"],page_args.merged({
			"ids":{"type":"array","items":Art.STRING,"minItems":2,"description":"Distinct loaded object ids for group."},
			"id":Art.STRING,"center":XYZ,"delta":XYZ,"yaw_delta":NUMBER,"at":XYZ,"name":Art.STRING,
			"shape":{"type":"string","enum":["box","cylinder","sphere"]},"size":XYZ,"tint":TEXT})),
		definition("cast","List game characters and sprite references. Add by tag, edit by color, position feet or remove a mannequin. Height defaults to native age and sex.",
			["list","references","add","update","remove"],page_args.merged({
			"tag":Art.STRING,"costume":Art.STRING,"sprite":TEXT,"color":cast_color,"new_color":cast_color,
			"sex":{"type":"string","enum":["male","female"],"description":"Optional body preset for add. Defaults to the character and costume settings."},
			"position":XYZ,"yaw":NUMBER,"height":NUMBER})),
		definition("references","Compare related shots first. Reuse a project image or upload PNG bytes for a distinctive detail that must stay recognizable. Skip incidental props. Use the returned image number in the complete stage description.",
			["list","add","preview","remove"],{
			"index":Art.INDEX.merged({"description":"Zero-based reference index for preview or remove."}),
			"path":Art.STRING.merged({"description":"Project image under res:// (PNG, JPEG or WebP up to 16 MiB)."}),
			"png_base64":Art.STRING.merged({"description":"PNG bytes as plain base64 instead of path. Use path for larger files.","maxLength":960000})}),
		definition("pose","Inspect joints, edit the staged skeleton, measure skin-to-object distance or seat by chair id. Set table for dining and pull=true to allow chair movement. World goals use metres.",
			["inspect","edit","measure","seat","reset"],{"color":cast_color,"chair":Art.STRING,"table":Art.STRING,
			"at":XYZ,"floor_y":NUMBER,"yaw":NUMBER,"pull":{"type":"boolean"},"point":point,"object":Art.STRING,
			"edit":original,"world_goals":{"type":"array","maxItems":12,"items":goal}}),
		definition("layout","Save the current named scene or save_as a separate variant. Load restores camera, cast and props. Scope chooses the returned story invocation. Saving never activates a layout in the game.",
			["list","save","save_as","load","command"],{"name":TEXT,"scope":{"type":"string","enum":["scene","story"]}}),
		definition("generate","Generate from the reviewed staged frame, using Connector settings. Review the result, then explicitly accept, discard or import this CG by review_id.",
			["submit","result","accept","discard","import"],{"id":Art.STRING,"review_id":Art.STRING})
	]

func dispatch(config: Resource, name: String, args: Dictionary) -> Dictionary:
	if not is_instance_valid(panel) or config == null or config != panel.library.game or not is_instance_valid(panel.scenes):
		return {"error":"Open the registered game in VNCCS Connector."}
	if running or panel.busy(): return {"error":"Wait for the Connector to finish."}
	if Art.Batch.index_argument(args.get("offset",0)) < 0: return {"error":"Use a nonnegative offset."}
	for key in ["at","center","delta","position","rotation_deg","target"]:
		if args.has(key) and (not V.vector(args[key]) or V.xyz(args[key]).length() > 20000): return {"error":"Invalid XYZ vector: "+key}
	for key in ["height","yaw","floor_y","fov"]:
		if args.has(key) and (not V.number(args[key]) or absf(args[key]) > 10000): return {"error":"Invalid number: "+key}
	if not args.get("action") is String: return {"error":"Specify an action."}
	for field in ["tag","costume","sprite","color","new_color","cg","description","scope","name","path","png_base64"]:
		if args.has(field) and not args[field] is String: return {"error":"Expected text for "+field}
	if not args.get("clean",false) is bool: return {"error":"clean must be boolean."}
	var key := name.trim_prefix(PREFIX)
	if key == "stage" and args.action == "list": return locations(config,args)
	page = panel.scenes
	running = true
	var reply := await route(config,key,args)
	running = false
	if not reply.has("error") and is_instance_valid(page) and page.shot.draft:
		reply.revision = revision()
	return reply

static func locations(config: Resource, args: Dictionary) -> Dictionary:
	var rows := []
	var issues := []
	var worlds := Worlds.index(config,issues)
	var query := str(args.get("query",""))
	for id: String in worlds:
		if args.has("world") and args.world != id: continue
		var views: Dictionary = worlds[id].get("views",{})
		var aliases := {}
		for key in views:
			var path: String = views[key].camera
			if path != key and views.get(path) == views[key]: aliases[path] = key
		for key in (views.keys() if not views.is_empty() else [""]):
			if aliases.has(key): continue
			var room: String = views.get(key,{}).get("region","")
			if query.is_empty() or (id+" "+room+" "+key).findn(query) >= 0:
				rows.append({"world":id,"region":room,"camera":key})
	return Art.page(rows,int(args.get("offset",0)),30).merged({"issues":issues})

func revision() -> String:
	var shot := page.shot
	return var_to_bytes([page.current,page.selected,shot.draft.global_transform,shot.field_of_view(),
		shot.draft.frustum_offset,page.layout_camera,page.output_size,shot.cast,shot.props.changes,page.active_layouts.get(page.current,""),
		page.scene_id(),page.description.text,page.scene_refs.items,panel.batch.default_model_name,panel.resolution.value]).hex_encode().sha256_text()

func ready(config: Resource) -> bool:
	var deadline := Time.get_ticks_msec() + 30000
	while page.loading and Time.get_ticks_msec() < deadline and page.is_visible_in_tree():
		await panel.get_tree().process_frame
	return not page.loading and config == panel.library.game and page.game == config and page.shot.draft != null

func route(config: Resource, key: String, args: Dictionary) -> Dictionary:
	var action: String = args.action
	var window := panel.get_window()
	var modal := window.get_last_exclusive_window()
	if modal and modal != window: return {"error":"Finish editing the current dialog first."}
	var opening := key == "stage" and action == "open"
	if opening:
		if page.result.visible: return {"error":"Finish the current CG review first."}
		if Engine.is_editor_hint() and not panel.is_visible_in_tree(): EditorInterface.set_main_screen_editor("RenDot")
		if not page.is_visible_in_tree() or page.game != config: panel.open_sprites(Connector.Tab.SCENES)
		if not page.is_visible_in_tree(): return {"error":"Open VNCCS Connector → Scenes in the editor."}
		var world := str(args.get("world",""))
		if not page.worlds.has(world): return {"error":"Choose an exact listed world."}
		var index := page.worlds.keys().find(world)
		page.world_menu.select(index)
		page.choose_world(index)
		if not await ready(config): return {"error":"Could not open the world. " + page.status.text}
		if args.has("camera"):
			var found := false
			for i in page.camera_menu.item_count:
				if page.camera_menu.get_item_metadata(i) != args.camera: continue
				found = true
				page.camera_menu.select(i)
				page.choose_camera(i)
				break
			if not found: return {"error":"Choose a camera from list."}
	elif not page.is_visible_in_tree() or page.game != config:
		return {"error":"Use rendot_scenes_stage open first."}
	if not await ready(config): return {"error":"No active draft camera."}
	var shot := page.shot
	if shot.capturing or shot.moving or shot.dragging or not shot.keys.is_empty(): return {"error":"Finish moving or capturing the frame."}
	if page.result.visible and key != "generate" and not (key == "stage" and action == "status"): return {"error":"Finish the current CG review first."}
	if opening: return status()
	var reading := action in ["list","references","inspect","status","composition","preview","pick","measure","command","result"]
	if (not reading or args.has("revision")) and args.get("revision","") != revision():
		return {"error":"Missing or stale revision. Read stage status and inspect the current frame."}
	match key:
		"stage":
			match action:
				"status": return status()
				"describe":
					if not args.has("cg") and not args.has("description"): return {"error":"Specify cg or description."}
					if args.has("cg"):
						var id: String = args.cg.strip_edges().to_lower()
						if not id.is_valid_ascii_identifier() or page.store.plan(id,[""],false).has("error"):
							return {"error":"Choose an unused CG identifier."}
						page.title_field.text = id
					if args.has("description"): page.description.text = args.description
					page.update_actions()
					return status()
				"camera": return camera(args)
				"reset_camera":
					page.reset_camera()
					page.set_camera()
					return status()
				"pick":
					var uv = args.get("uv")
					if not uv is Array or uv.size() != 2 or not uv.all(func(n): return V.number(n) and n >= 0 and n <= 1):
						return {"error":"Use normalized [u,v] from the top left."}
					return Feedback.pick(shot,Vector2(uv[0],uv[1]))
				"composition": return Feedback.composition(shot)
				"preview":
					page.preview_camera()
					var before := revision()
					var frames := await shot.capture()
					if frames.has("error"): return frames
					if not shot.draft or before != revision(): return {"error":"The frame changed. Preview it again."}
					var clean: bool = args.get("clean",false) == true
					if not clean: reviewed = before
					var image: Image = frames.clean if clean else frames.staged
					return Feedback.composition(shot).merged({"image_png":image.save_png_to_buffer(),"clean":clean})
		"objects":
			if reading: return shot.props.route(shot,args)
			var previous := shot.props.changes.duplicate(true)
			var reply := shot.props.route(shot,args)
			if not reply.has("error"):
				shot.handles.clear_object()
				page.remember_objects(previous)
			return reply
		"cast": return cast_action(args)
		"references": return page.scene_refs.route(args)
		"pose": return pose_action(args)
		"layout": return layout(args)
		"generate": return await generate(args)
	return {"error":"Unknown Scenes action."}

func status() -> Dictionary:
	var shot := page.shot
	var cast := []
	for i in shot.cast.size(): cast.append(actor_record(shot.cast[i],i))
	return {"world":page.current,"camera":page.selected,"region":shot.rig.views[shot.DRAFT].get("region",""),
		"loaded_regions":shot.rig.loaded.keys(),"position":V.triplet(shot.draft.global_position),
		"rotation_deg":V.triplet(shot.draft.global_rotation_degrees),"fov":shot.field_of_view(),
		"projection":shot.draft.projection,"size":[shot.viewport.size.x,shot.viewport.size.y],"cast":cast,
		"output_size":[page.output_size.x,page.output_size.y],
		"references":page.scene_refs.records(),
		"layout":page.active_layouts.get(page.current,""),"objects_changed":shot.props.changes.keys(),
		"cg":page.scene_id(),"reviewing":page.result.visible,"description":page.description.text,"model":panel.batch.default_model_name}

func camera(args: Dictionary) -> Dictionary:
	var shot := page.shot
	var lens := shot.draft
	if args.has("fov") and (args.fov < 1 or args.fov > 179 or lens.projection == Camera3D.PROJECTION_ORTHOGONAL):
		return {"error":"Use a perspective or frustum FOV of 1–179 degrees."}
	var position := V.xyz(args.position) if args.has("position") else lens.global_position
	var rotation := lens.global_basis
	if args.has("target"):
		var direction := position.direction_to(V.xyz(args.target))
		if args.has("rotation_deg") or direction.cross(Vector3.UP).is_zero_approx(): return {"error":"Choose an unambiguous aim target or rotation."}
		rotation = Basis.looking_at(direction)
	elif args.has("rotation_deg"): rotation = Basis.from_euler(V.xyz(args.rotation_deg) * (PI / 180.0))
	if args.has("output_size"):
		var pixels = args.output_size
		if not pixels is Array or pixels.size() != 2 or not pixels.all(func(n): return Art.Batch.index_argument(n) > 0 and n <= 8192):
			return {"error":"Use [width, height] in whole pixels from 1 to 8192."}
		page.set_output_size(Vector2i(pixels[0],pixels[1]))
	lens.global_transform = Transform3D(rotation,position)
	if args.has("position"): shot.sync_position_region()
	if args.has("fov"): shot.set_field_of_view(args.fov)
	shot.rig.sync_regions(true)
	shot.props.sync(shot.rig,true)
	page.sync_lens()
	page.set_camera()
	return status()

static func actor_record(item: Dictionary, index: int) -> Dictionary:
	return {"color":item.color,"tag":item.tag,"costume":item.costume,"sprite":item.sprite,
		"age":item.age,"sex":item.sex,"height":item.height,"position":V.triplet(item.position),
		"yaw":item.yaw,"image":"image%d" % (index + 2)}

func actor_index(args: Dictionary) -> int:
	for i in page.shot.cast.size():
		if page.shot.cast[i].color == args.get("color"): return i
	return -1

func references(tag: String, costume: String) -> Array:
	var library := panel.library
	var items := []
	if not library.costume_reference(tag,costume).is_empty(): items.append("")
	for id in library.entries:
		var candidate: Dictionary = library.entries[id]
		if candidate.story.tag == tag and candidate.entry.costume.to_lower() == costume.to_lower() and not candidate.file.is_empty(): items.append(id)
	return items

func cast_action(args: Dictionary) -> Dictionary:
	var library := panel.library
	var shot := page.shot
	var action: String = args.action
	if args.has("sex") and (action != "add" or args.sex not in ["male","female"]):
		return {"error":"Choose male or female when adding a mannequin."}
	if action == "list":
		var items := []
		var query := str(args.get("query",""))
		for tag: String in library.actors:
			if query.is_empty() or tag.findn(query) >= 0:
				for outfit in library.costumes.get(tag,[]): items.append(page.actor_data(tag,outfit))
		return Art.page(items,int(args.get("offset",0))).merged({"colors":shot.COLORS.keys()})
	var index := actor_index(args)
	var existing: Dictionary = shot.cast[index] if action == "update" and index >= 0 else {}
	if action in ["remove","update"] and index < 0: return {"error":"Choose the current mannequin color."}
	if action == "remove":
		page.select_actor(index)
		page.remove_character()
		return status()
	var tag := str(args.get("tag",existing.get("tag","")))
	var costumes: Array = library.costumes.get(tag,[])
	if costumes.is_empty(): return {"error":"Choose a listed tag."}
	var costume := str(args.get("costume",existing.costume if existing.get("tag") == tag else costumes[0]))
	if costume not in costumes: return {"error":"Choose a listed costume."}
	var ids := references(tag,costume)
	if action == "references": return Art.page(ids,int(args.get("offset",0)))
	if action not in ["add","update"]: return {"error":"Unknown cast action."}
	if args.has("sprite") and not args.sprite in ids: return {"error":"Choose a sprite from references."}
	if args.has("height") and (args.height < 0.1 or args.height > 5): return {"error":"Use height in metres, 0.1 to 5."}
	var color := str(args.get("color",shot.first_color())) if action == "add" else str(args.get("new_color",existing.color))
	if not shot.COLORS.has(color) or shot.cast.any(func(other): return other.color == color and not is_same(other,existing)):
		return {"error":"Choose an unused mannequin color."}
	var identity := page.actor_data(tag,costume)
	var previous := page.cast_state()
	if action == "add":
		if shot.cast.size() + page.scene_refs.items.size() >= page.scene_refs.MAX_SUBJECTS: return {"error":"Use up to 14 characters and extra references combined."}
		if args.has("sex"): identity.sex = args.sex
		if not shot.add_figure(identity): return {"error":"Unable to build this mannequin."}
		index = shot.selected
	else:
		page.select_actor(index)
		if existing.tag != tag or existing.costume != costume: page.assign(identity)
	var item: Dictionary = shot.cast[index]
	item.color = color
	for field in ["height","yaw","sprite"]:
		if args.has(field): item[field] = args[field]
	if args.has("position"): item.position = V.xyz(args.position)
	shot.update_figure()
	page.select_actor(index)
	page.remember_cast(previous)
	return actor_record(item,index)

func pose_action(args: Dictionary) -> Dictionary:
	var index := actor_index(args)
	if index < 0: return {"error":"Choose a color from the staged cast."}
	var shot := page.shot
	var pose := Pose.new(shot,index)
	var result := {}
	# Seating can also move the chair. Undo both as one edit.
	var previous := page.cast_state(args.action == "seat") if args.action in ["seat","edit","reset"] else {}
	match args.action:
		"inspect": return pose.describe()
		"measure": return Feedback.measure(pose,args)
		"seat": result = pose.seat(args)
		"edit": result = pose.edit(args)
		"reset":
			shot.selected = index
			shot.cast[index].pose = {}
			shot.rebuild()
		_: return {"error":"Unknown scene pose action."}
	if not result.has("error"):
		page.select_actor(index)
		page.remember_cast(previous)
		result.actor = actor_record(shot.cast[index],index)
	return result

func layout(args: Dictionary) -> Dictionary:
	var id := str(args.get("name",page.active_layouts.get(page.current,"")))
	var scope := str(args.get("scope","scene"))
	if scope not in ["scene","story"]: return {"error":"Use scene or story scope."}
	var layouts: Dictionary = page.worlds[page.current].get("layouts",{})
	var issue := ""
	match args.action:
		"list": return {"names":layouts.keys(),"active":page.active_layouts.get(page.current,"")}
		"load": issue = page.load_layout(id)
		"save","save_as": issue = page.save_layout(id,args.action == "save")
		"command":
			if not id.is_empty() and not layouts.has(id): return {"error":"Unknown layout."}
		_: return {"error":"Unknown layout action."}
	if not issue.is_empty(): return {"error":issue}
	return status().merged({"invoke":'invoke world3d.layout("%s", scope="%s")' % [id,scope]})

func generate(args: Dictionary) -> Dictionary:
	var id := page.scene_id()
	if args.action == "submit":
		if page.result.visible or reviewed != revision(): return {"error":"Preview this exact staged frame first."}
		id = str(args.get("id","")).strip_edges().to_lower()
		if not id.is_valid_ascii_identifier() or page.shot.cast.is_empty(): return {"error":"Supply a new CG id and add a character."}
		page.title_field.text = id
		page.update_actions()
		await page.generate()
		if not page.result.visible: return {"error":page.status.text}
	if not page.result.visible or not page.store.pending.has(id): return {"error":"No CG awaiting review."}
	var reply := Art.preview(id,page.store.preview_path(id),"result")
	if reply.has("error"): return reply
	if args.action in ["submit","result"]:
		reply.accepted = page.store.pending[id].accepted
		return reply
	if args.get("review_id") != reply.review_id: return {"error":"Supply review_id from the current result."}
	match args.action:
		"accept":
			if not page.store.pending[id].accepted: page.toggle_accept()
			return {"accepted":id}
		"discard":
			page.discard_result()
			return {"discarded":id}
		"import":
			if page.store.accepted_ids() != [id]: return {"error":"Accept only this CG before importing."}
			await page.import_accepted()
			if page.result.visible: return {"error":page.status.text}
			return {"imported":id,"folder":"assets/cg"}
	return {"error":"Unknown CG action."}
