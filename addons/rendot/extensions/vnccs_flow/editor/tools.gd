@tool
extends RefCounted
const Actor = preload("res://addons/rendot/extensions/vnccs_flow/actor.gd")
const Builder = preload("res://addons/rendot/extensions/vnccs_flow/editor/builder.gd")
const State = preload("res://addons/rendot/extensions/vnccs_flow/state.gd")
const Properties = preload("res://addons/rendot/presentation/image_proxy.gd")
const PREFIX := "rendot_flow_"
const INSTRUCTIONS := "Use rendot_flow_inspect for VNCCS Flow actors and parameter ranges. Create from a drawing or layers. Use costume_poses and costume_emotions for sets of limbs, facial sprites and parameters. Writes save native assets and register the actor. Use the returned revision for edits. Preview with rendot_flow_preview or RenDot → VNCCS Flow."

static func definitions() -> Array[Dictionary]:
	var id := {"type": "string", "pattern": "^[A-Za-z_][A-Za-z0-9_]*$"}
	var local := {"type": "object", "description": "Named presets for this costume only. Hybrid poses can set bones {joint:[x,y,z]} in degrees. Each accepts parameters {id:value}, layers {layer:bool} and sprites {layer:sprite_id}. Use null to remove a preset."}
	var fields := {"tag": id, "costume": id,
		"side_image": {"type": "string", "description": "Dialogue portrait name, e.g. side guide. Empty disables the binding."},
		"portrait_size": {"type": "array", "description": "Portrait [width, height] in design pixels before the SideImage layout."},
		"portrait_crop": {"type": "array", "description": "Costume head and shoulders [x, y, width, height] as fractions of the model canvas."},
		"aliases": {"type": "object", "description": "Map existing story words to actor attributes for both stage and portrait."},
		"nonexclusive": {"type": "array", "items": id, "description": "Expressions that can be combined with the main emotion."},
		"parameter_groups": {"type": "object", "description": "Groups of named presets, e.g. {gaze:{look_left:{ParamEyeBallX:-1}}}."},
		"side_emotions": {"type": "object", "description": "Mapping from existing dialogue expressions to model emotions for this portrait."},
		"source": {"type": "string", "description": "Absolute path to a drawing, editable .mochi directory or Kirie hybrid run containing model/*.mochi plus its body and garment export. Supplying source replaces the rig."},
		"rig": {"type": "object", "description": "Build or patch a rig in Godot. Use canvas [width,height], landmarks in pixels, controls {id:[min,default,max]} and layers {id:{source,role,at,size,pivot,order,masks,bindings,visible}}. Start alternate limbs with visible=false. On imported rigs add layers with {source,attach,at,size,order,visible}, where attach is an original mesh ID or a texture ID with one parent. Omit unchanged fields, use null to remove added layers. Roles: " + ", ".join(Builder.Deformers.ROLES)},
		"textures": {"type": "object", "description": "Replace embedded textures by ID with equal-sized local images, preserving the rig."},
		"sprites": {"type": "object", "description": "Additional sprite IDs mapped to absolute image paths. Use null to remove a sprite."},
		"costume_poses": local, "costume_emotions": local,
		"motions": {"type": "object", "description": "Named clips {name:{duration,loop,tracks:{parameter:[[seconds,value],...]}}}. Use null to remove a clip."},
		"parameters": {"type": "object", "description": "Costume parameter overrides by ID. Use null to unpin."},
		"poses": {"type": "object", "description": "Actor-wide named poses, each a dictionary of parameter values."},
		"emotions": {"type": "object", "description": "Actor-wide named expressions, each a dictionary of parameter values."}}
	var revision := {"revision": {"type": "string", "description": "Current actor revision returned by inspect."}}
	return [
		_tool("inspect", "List registered Flow actors or inspect one tag and its costumes, controls, motions and presets.", {"tag": id}, []),
		_tool("preview", "Render a selected model and parameter values to PNG or inspect an embedded texture.", {"tag": id, "costume": id,
			"texture": {"type": "string"}, "emotion": id, "pose": id, "parameters": {"type": "object"},
			"motion": {"type": "string"}, "time": {"type": "number", "minimum": 0}}, ["tag", "costume"]),
		_tool("create", "Build a new animated actor from source or rig.layers. Choose the first costume.", fields, ["tag", "costume"]),
		_tool("modify", "Update an existing costume, replace its rig or edit shared presets.", fields.merged(revision), ["tag", "costume", "revision"]),
		_tool("variation", "Derive an independent costume from base, optionally changing layers, controls, clips or the whole rig.", fields.merged(revision).merged({"base": id}), ["tag", "costume", "base", "revision"])]

static func _tool(action: String, description: String, fields: Dictionary, required: Array) -> Dictionary:
	return {"name": PREFIX + action, "description": description,
		"inputSchema": {"type": "object", "additionalProperties": false, "properties": fields, "required": required},
		"annotations": {"readOnlyHint": action in ["inspect", "preview"], "destructiveHint": action == "modify"}}

static func actors(config: Resource) -> Dictionary:
	var result := {}
	if config:
		for tag in config.stage_scenes:
			var scene: PackedScene = config.stage_scenes[tag]
			if scene and Properties.root_properties(scene.get_state()).get("script") == Actor: result[tag] = scene
	return result

static func _read_scene(scene: PackedScene) -> PackedScene:
	if not scene or not FileAccess.file_exists(scene.resource_path): return null
	var fresh := ResourceLoader.load(scene.resource_path, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE_DEEP) as PackedScene
	if not fresh: return null
	var props := Properties.root_properties(fresh.get_state())
	if props.get("script") != Actor or not props.get("variants") is Dictionary: return null
	for item in props.variants.values():
		if not item is Dictionary or not item.get("model") is Actor.Model: return null
	return fresh

static func _revision(scene: PackedScene) -> String:
	var revision := FileAccess.get_sha256(scene.resource_path)
	if revision.is_empty(): return ""
	var variants: Dictionary = Properties.root_properties(scene.get_state()).variants
	var ids := variants.keys()
	ids.sort()
	for id in ids:
		var digest := FileAccess.get_sha256(variants[id].model.resource_path)
		if digest.is_empty(): return ""
		revision += digest
	return revision.sha256_text()

static func inspect(scene: PackedScene) -> Dictionary:
	var fresh := _read_scene(scene)
	if not fresh: return {"error": "Cannot read the current Flow actor and its costumes."}
	return _describe(fresh)

static func _describe(scene: PackedScene) -> Dictionary:
	var props := Properties.root_properties(scene.get_state())
	var data := State.catalog(props.variants, scene.resource_path.get_file().get_basename())
	for id in data:
		var item: Dictionary = props.variants[id]
		data[id].path = item.model.resource_path
		data[id].expressions = item.model.expressions.keys()
		data[id].overrides = item.parameters.duplicate()
		data[id].canvas = [item.model.canvas.x, item.model.canvas.y]
		data[id].textures = item.model.images.keys()
		var body: Dictionary = item.model.body
		if not body.is_empty():
			data[id].body = {"bones": body.ids.keys(), "parts": body.parts.map(func(part): return part.name),
				"textures": body.textures.keys(), "frames": body.idle.size(), "fps": 30}
			data[id].textures.append_array(body.textures.keys())
		if item.model.recipe.is_empty() or item.model.recipe.get("imported", false):
			var meshes := {}
			for shape in item.model.shapes:
				if shape.kind == "artMesh" and not item.model.recipe.get("layers", {}).has(shape.id):
					meshes[shape.id] = {"texture": shape.layer, "parent": shape.parent}
			data[id].meshes = meshes
		data[id].sprites = item.model.sprites.keys()
		data[id].poses = item.get("poses", {}).duplicate(true)
		data[id].emotions = item.get("emotions", {}).duplicate(true)
		var crop: Rect2 = item.get("portrait_crop", Actor.DEFAULT_CROP)
		data[id].portrait_crop = [crop.position.x, crop.position.y, crop.size.x, crop.size.y]
		if not item.model.recipe.is_empty():
			var rig: Dictionary = item.model.recipe.duplicate(true)
			rig.erase("custom_idle")
			for layer in rig.layers.values():
				layer.erase("crop")
				layer.erase("pixels")
			data[id].rig = rig
	var size: Vector2 = props.get("portrait_size", Actor.DEFAULT_PORTRAIT_SIZE)
	return {"scene": scene.resource_path, "costumes": data, "revision": _revision(scene),
		"side_image": props.get("side_image", ""), "portrait_size": [size.x, size.y], "side_emotions": props.get("side_emotions", {}).duplicate(),
		"aliases": props.get("aliases", {}), "nonexclusive": Array(props.get("nonexclusive", [])), "parameter_groups": props.get("parameter_groups", {}),
		"poses": props.get("poses", {}), "emotions": props.get("emotions", {})}

static func _validate(config: Resource, name: String, args: Dictionary) -> Dictionary:
	if not config or not config.asset_root.begins_with("res://"): return {"error": "Select a registered RenDot project with a local asset root."}
	var schemas := definitions()
	var i := schemas.find_custom(func(tool): return tool.name == name)
	if i < 0: return {"error": "Unknown Flow operation."}
	var schema: Dictionary = schemas[i].inputSchema
	if not args.has_all(schema.required): return {"error": "Required fields: " + ", ".join(schema.required)}
	for key in args:
		var rule: Dictionary = schema.properties.get(key, {})
		if rule.is_empty() or (rule.type == "object" and not args[key] is Dictionary) or (rule.type == "string" and not args[key] is String):
			return {"error": "Invalid Flow argument " + str(key)}
		if rule.has("pattern") and not args[key].is_valid_identifier(): return {"error": "Expected identifier for " + key}
		if rule.type == "array" and not args[key] is Array: return {"error": "Expected an array for " + key}
		if rule.type == "number" and (not Builder._number(args[key]) or args[key] < rule.minimum): return {"error": "Invalid time."}
	return {}

static func preview(tree: SceneTree, config: Resource, args: Dictionary) -> Dictionary:
	var invalid := _validate(config, PREFIX + "preview", args)
	if invalid: return invalid
	var scene: PackedScene = actors(config).get(args.tag)
	if not scene: return {"error": "Unknown Flow tag."}
	scene = _read_scene(scene)
	if not scene: return {"error": "Cannot read the current Flow actor and its costumes."}
	var props := Properties.root_properties(scene.get_state())
	if not props.variants.has(args.costume): return {"error": "Unknown costume."}
	var variant: Dictionary = props.variants[args.costume]
	var model: Actor.Model = variant.model
	if args.has("texture"):
		if model.body.get("textures", {}).has(args.texture):
			var bytes: PackedByteArray = model.body.textures[args.texture]
			var chart := Image.new()
			if chart.load_png_from_buffer(bytes) != OK: return {"error": "Invalid body texture."}
			return {"image_png": bytes, "width": chart.get_width(), "height": chart.get_height()}
		if not model.images.has(args.texture) and not model.sprites.has(args.texture): return {"error": "Unknown texture."}
		var image := Image.new()
		if image.load_png_from_buffer(model.images.get(args.texture, model.sprites.get(args.texture))) != OK: return {"error": "Invalid embedded image."}
		var rect := Rect2i(Vector2i.ZERO, image.get_size()).grow(-Builder.BORDER)
		return {"image_png": image.get_region(rect).save_png_to_buffer(), "width": rect.size.x, "height": rect.size.y}
	var pose: String = args.get("pose", "")
	var emotion: String = args.get("emotion", "")
	var poses: Dictionary = props.get("poses", {})
	var emotions: Dictionary = props.get("emotions", {})
	if pose != "" and not poses.has(pose) and not variant.get("poses", {}).has(pose): return {"error": "Unknown pose."}
	if emotion != "" and not model.expressions.has(emotion) and not emotions.has(emotion) and not variant.get("emotions", {}).has(emotion):
		return {"error": "Unknown emotion."}
	var selection := Actor.resolve(variant, poses, emotions, pose, emotion)
	var pins: Dictionary = selection.parameters
	pins.merge(args.get("parameters", {}), true)
	var error := State.parameter_error(model.parameters, pins)
	if error != "": return {"error": error}
	var clip: String = args.get("motion", "")
	if clip != "" and not model.motions.has(clip): return {"error": "Unknown animation."}
	if DisplayServer.get_name() == "headless": return {"error": "Preview requires a graphical editor."}
	var view := SubViewport.new()
	view.transparent_bg = true
	view.disable_3d = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var scale := minf(1, 1536.0 / maxf(model.canvas.x, model.canvas.y))
	view.size = Vector2i((model.canvas * scale).ceil()).maxi(2)
	var renderer := Actor.make_renderer(model)
	view.add_child(renderer)
	tree.root.add_child(view)
	renderer.scale = Vector2.ONE * scale
	if not model.body.is_empty(): renderer.position = (Vector2(view.size)-model.canvas*scale)*.5
	renderer.build(model)
	renderer.select_parts(model, selection.layers, selection.sprites)
	if renderer is Actor.Hybrid: renderer.skeleton.rotations = selection.bones
	var motion := Actor.Motion.new()
	var values := motion.sample(model, clip, args.get("time", 0), emotion, pins, 0)
	renderer.update_frame(model, values, motion.body_time, 0.0)
	if renderer is Actor.Hybrid: renderer.fit_preview(view.size)
	# An idle editor may skip drawing while the MCP request is pending.
	# Let queued canvas updates run, then render the viewport on this thread.
	await tree.process_frame
	RenderingServer.force_draw(false)
	# Resolve the nested 3D viewport before reading its 2D composite.
	if not model.body.is_empty(): RenderingServer.force_draw(false)
	var frame := view.get_texture().get_image()
	view.queue_free()
	if not frame or not frame.get_used_rect().has_area(): return {"error": "No visible model pixels in the selected frame."}
	return {"image_png": frame.save_png_to_buffer(), "width": frame.get_width(), "height": frame.get_height(), "values": values}

static func dispatch(config: Resource, name: String, args: Dictionary) -> Dictionary:
	var invalid := _validate(config, name, args)
	if invalid: return invalid
	var action := name.trim_prefix(PREFIX)
	var registered := actors(config)
	if not args.has("tag"): return {"actors": registered.keys()}
	var tag: String = args.tag
	var scene: PackedScene = registered.get(tag)
	var registration := {}
	if action == "create":
		if config.resource_path.is_empty(): return {"error": "Save the game registration first."}
		if Engine.is_editor_hint() and EditorInterface.is_object_edited(config):
			return {"error": "Resolve the registration's Inspector edits first."}
		var revision := FileAccess.get_sha256(config.resource_path)
		var latest := ResourceLoader.load(config.resource_path, "", ResourceLoader.CACHE_MODE_IGNORE)
		if revision.is_empty() or latest == null or latest.get_script() != config.get_script():
			return {"error": "Cannot read the saved game registration."}
		if latest.stage_scenes.has(tag) or config.stage_scenes.has(tag): return {"error": "That stage tag is already registered."}
		registration = {"target": config, "revision": revision}
		config = latest
	elif not scene: return {"error": "Unknown Flow tag " + tag}
	elif action == "inspect": return inspect(scene)
	elif action == "preview": return {"error": "Preview requires a graphical editor."}
	else:
		scene = _read_scene(scene)
		if not scene or args.revision.is_empty() or _revision(scene) != args.revision:
			return {"error": "Flow actor changed. Inspect its revision again."}
	var basename := scene.resource_path.get_file().get_basename() if scene else tag
	if basename.to_lower() != tag.to_lower(): return {"error": "Actor path must match the registered tag."}
	var folder: String = config.asset_root.path_join("flow").path_join(basename)
	var path := folder.path_join(basename + ".tscn")
	var model_path := folder.path_join(args.costume + ".res")
	if scene and scene.resource_path != path: return {"error": "Only actors under their own assets/flow folder can be edited."}
	if not scene and FileAccess.file_exists(path): return {"error": "A file already exists at " + path}
	var actor: Actor = scene.instantiate() if scene else Actor.new()
	# Never mutate the packed scene's dictionaries before validation succeeds.
	actor.variants = actor.variants.duplicate(true)
	actor.poses = actor.poses.duplicate(true)
	actor.emotions = actor.emotions.duplicate(true)
	var result := _edit(actor, config, action, args, path, model_path, scene, registration)
	actor.free()
	return result

static func _edit(actor: Actor, config: Resource, action: String, args: Dictionary, path: String, model_path: String, source: PackedScene, registration: Dictionary) -> Dictionary:
	var id: String = args.costume
	var base: String = args.get("base", id)
	if action != "create" and not actor.variants.has(base): return {"error": "Unknown costume " + base}
	if action != "modify" and (actor.variants.has(id) or FileAccess.file_exists(model_path)): return {"error": "Costume already exists."}
	var template: Dictionary = actor.variants.get(base, {})
	var model: Actor.Model = template.get("model")
	if action == "modify" and model.resource_path != model_path: return {"error": "Unexpected costume resource path."}
	var write_model := action != "modify" or args.has("source") or args.has("rig") or args.has("textures") or args.has("sprites") or args.has("motions")
	if write_model:
		var builder := Builder.new()
		model = builder.build(model, args)
		if model == null: return {"error": builder.error}
	var pins: Dictionary = template.get("parameters", {}).duplicate()
	for key in args.get("parameters", {}):
		if args.parameters[key] == null: pins.erase(key)
		else: pins[key] = args.parameters[key]
	actor.variants[id] = {"model": model, "parameters": pins}
	if args.has("side_image"): actor.side_image = args.side_image
	if args.has("aliases"): actor.aliases = args.aliases.duplicate()
	if args.has("parameter_groups"): actor.parameter_groups = args.parameter_groups.duplicate(true)
	if args.has("nonexclusive"):
		if args.nonexclusive.any(func(word): return not word is String): return {"error": "Expected expression names."}
		actor.nonexclusive = PackedStringArray(args.nonexclusive)
	if args.has("side_emotions"): actor.side_emotions = args.side_emotions.duplicate()
	if args.has("portrait_size"):
		if not Builder._pair(args.portrait_size, true): return {"error": "Use a positive portrait size [width, height]."}
		actor.portrait_size = Vector2(args.portrait_size[0], args.portrait_size[1])
	if args.has("portrait_crop"):
		var rect: Array = args.portrait_crop
		if rect.size() != 4 or not rect.all(Builder._number): return {"error": "Expected a portrait crop [x, y, width, height]."}
		actor.variants[id].portrait_crop = Rect2(rect[0], rect[1], rect[2], rect[3])
	elif template.has("portrait_crop"): actor.variants[id].portrait_crop = template.portrait_crop
	if not actor.side_image.is_empty():
		if config.stage_scenes.has(actor.side_image): return {"error": "A stage scene already uses " + actor.side_image}
		var registered := actors(config)
		for other in registered:
			if other != args.tag and Properties.root_properties(registered[other].get_state()).get("side_image") == actor.side_image:
				return {"error": "Another actor already uses " + actor.side_image}
	for field in ["poses", "emotions"]:
		var presets: Dictionary = template.get(field, {}).duplicate(true)
		var changes: Dictionary = args.get("costume_" + field, {})
		for key in changes:
			if changes[key] == null: presets.erase(key)
			else: presets[key] = changes[key]
		if not presets.is_empty(): actor.variants[id][field] = presets
	actor.poses.merge(args.get("poses", {}), true)
	actor.emotions.merge(args.get("emotions", {}), true)
	if action == "create":
		actor.name = args.tag
		actor.size = model.canvas * (config.design_size.y / model.canvas.y)
	var error := prepare(actor)
	if not error.is_empty(): return {"error": error}
	if DirAccess.make_dir_recursive_absolute(path.get_base_dir()) != OK: return {"error": "Cannot create the Flow folder."}
	var previous: Dictionary = {}
	if write_model: previous[model_path] = template.get("model") if action == "modify" else null
	previous[path] = config.stage_scenes.get(args.tag)
	var originals := {}
	for file in previous:
		if FileAccess.file_exists(file):
			var bytes := FileAccess.get_file_as_bytes(file)
			if bytes.is_empty(): return {"error": "Cannot read " + file}
			originals[file] = bytes
	if source and _revision(source) != args.revision:
		return {"error": "Flow actor changed. Inspect its revision again."}
	if (not source and originals.has(path)) or (action != "modify" and originals.has(model_path)):
		return {"error": "A Flow file appeared during editing. Inspect the actor again."}
	var result := _save(actor, config, args.tag, path, model_path, model if write_model else null, registration)
	if result.has("error"):
		for file in previous:
			var status := OK
			if originals.has(file):
				status = preload("res://addons/rendot/runtime/file_output.gd").publish(file, originals[file])
			elif FileAccess.file_exists(file):
				status = DirAccess.remove_absolute(file)
			if previous[file]: previous[file].take_over_path(file)
			if status != OK: result.error += " Cannot restore " + file
	return result

static func _save(actor: Actor, config: Resource, tag: String, path: String, model_path: String, model: Actor.Model, registration: Dictionary) -> Dictionary:
	if model:
		var status := ResourceSaver.save(model, model_path, ResourceSaver.FLAG_COMPRESS)
		if status != OK: return {"error": "Cannot save Flow model. " + error_string(status)}
		model.take_over_path(model_path)
	var packed := PackedScene.new()
	var status := packed.pack(actor)
	if status == OK: status = ResourceSaver.save(packed, path)
	if status != OK: return {"error": "Cannot save Flow actor. " + error_string(status)}
	packed.take_over_path(path)
	config.stage_scenes[tag] = packed
	if not registration.is_empty():
		var target: Resource = registration.target
		if Engine.is_editor_hint() and EditorInterface.is_object_edited(target):
			return {"error": "Resolve the registration's Inspector edits first."}
		# Only the new actor files need rollback if publication loses a race.
		status = preload("res://addons/rendot/editor/localization_catalog.gd").save_resource(config, target.resource_path, registration.revision)
		if status != OK: return {"error": "Flow registration failed. " + error_string(status)}
		ResourceLoader.load(target.resource_path, "", ResourceLoader.CACHE_MODE_REPLACE)
		config = target
	config.emit_changed()
	return _describe(packed)

static func prepare(actor: Actor) -> String:
	var profile := Actor.Profile.new()
	var expressions := {}
	var poses := actor.poses.duplicate()
	for variant in actor.variants.values():
		var error := State.parameter_error(variant.model.parameters, variant.parameters)
		if not error.is_empty(): return error
		error = State.preset_error(variant)
		if not error.is_empty(): return error
		poses.merge(variant.get("poses", {}))
		expressions.merge(variant.get("emotions", {}))
		for id in variant.model.expressions: expressions[id] = true
		for presets in [actor.poses, actor.emotions] + actor.parameter_groups.values():
			if not presets is Dictionary: return "Expected named parameter presets."
			for id in presets:
				if not presets[id] is Dictionary: return "Expected a parameter dictionary for " + str(id)
				error = State.parameter_error(variant.model.parameters, presets[id])
				if not error.is_empty(): return str(id) + " / " + error
	for id in actor.emotions: expressions[id] = true
	var costumes := actor.variants.keys()
	if actor.appearance and not actor.appearance.default_attributes.is_empty():
		var original: String = actor.appearance.default_attributes[0]
		costumes.erase(original)
		costumes.push_front(original)
	for id in actor.nonexclusive:
		if not expressions.erase(id): return "Expected a known nonexclusive emotion " + id
	var groups := {"costume": costumes, "emotion": expressions.keys(), "pose": poses.keys()}
	for group in actor.parameter_groups:
		if groups.has(group) or actor.parameter_groups[group].is_empty(): return "Use a distinct, nonempty parameter group."
		groups[group] = actor.parameter_groups[group].keys()
	for group in groups:
		if groups[group].is_empty(): continue
		var names := PackedStringArray(groups[group])
		profile.exclusive_groups[group] = names
		profile.attributes.append_array(names)
	profile.attributes.append_array(actor.nonexclusive)
	# Godot sorts dictionary keys on disk. Keep the original default when
	# a variation sorts before its base after reopening the editor.
	profile.default_attributes = PackedStringArray([costumes[0]])
	actor.appearance = profile
	var data := profile.data()
	var error := Actor.Profile.data_error(data)
	if not error.is_empty(): return error
	error = State.configure(data, actor.variants, actor.aliases, actor.name)
	if not error.is_empty(): return error
	return State.portrait_error(actor.side_image, actor.portrait_size, actor.side_emotions, data)
