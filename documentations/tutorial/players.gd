extends RefCounted
## Publish the small PackedScenes used by the chapter in a private GameConfig.
const Config = preload("res://addons/rendot/runtime/game_config.gd")
const Catalogs = preload("res://addons/rendot/editor/native_catalogs.gd")
const Actor = preload("res://addons/rendot/presentation/layered_actor.gd")
const Ribbon = preload("res://ribbon.svg")
const Guests = {"pip":preload("res://pip.png"), "lou":preload("res://lou.png")}
const EDGE := 608

static func courier(spec: Dictionary, portraits: Dictionary) -> Control:
	var actor := preload("res://courier.gd").new()
	actor.name = "Courier"
	actor.size = Vector2.ONE * EDGE
	actor.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	actor.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	for image in spec.poses:
		actor.poses[image] = portraits[spec.poses[image]]
	return actor

static func layered(spec: Dictionary, portraits: Dictionary) -> Control:
	var actor := Actor.new()
	actor.name = "Guide"
	actor.size = Vector2.ONE * EDGE
	var rules := Actor.Profile.new()
	rules.attributes = PackedStringArray(spec.profile.attributes)
	rules.default_attributes = PackedStringArray(spec.profile.get("defaults", []))
	for group in spec.profile.get("groups", {}):
		rules.exclusive_groups[group] = PackedStringArray(spec.profile.groups[group])
	actor.appearance = rules
	for entry in spec.parts:
		var part := Actor.Part.new()
		part.name = entry.name
		part.attribute = entry.get("attribute", "")
		part.when_expression = entry.get("when", "")
		actor.add_child(part)
		part.owner = actor
		var icon := TextureRect.new()
		icon.name = "Art"
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		if entry.has("ribbon"):
			icon.texture = Ribbon
			icon.modulate = Color(entry.ribbon)
			icon.size = Vector2(155, 117)
			icon.pivot_offset = icon.size * 0.5
			icon.rotation_degrees = entry.get("angle", -24)
		elif entry.has("guest"):
			icon.texture = Guests[entry.guest]
			icon.flip_h = entry.guest == "lou"
			icon.size = Vector2.ONE * float(entry.edge)
		else:
			icon.texture = portraits[entry.pose]
			icon.size = actor.size
		part.position = Vector2(entry.get("x",0), entry.get("y",0))
		part.add_child(icon)
		icon.owner = actor
	return actor

static func register(spec: Dictionary, portraits: Dictionary, build: Dictionary) -> Resource:
	var config := Config.new()
	var actor := layered(spec, portraits) if spec.has("profile") else courier(spec, portraits)
	var scene := PackedScene.new()
	if scene.pack(actor) != OK:
		build.issues.append({"severity":"error","message":"Could not save the actor scene."})
	actor.free()
	if spec.has("profile"):
		config.stage_scenes[spec.tag] = scene
	else:
		for image in spec.poses: config.stage_scenes[image] = scene
	Catalogs.bind_appearances(config, build)
	return config
