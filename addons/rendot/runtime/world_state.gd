extends RefCounted
## Only serializable story data. Scene instances and streaming belong to the player.
const API = preload("res://addons/rendot/language/native_api.gd")
const Contracts = preload("res://addons/rendot/language/call_contracts.gd")

const PARALLAX := {"enabled": false, "yaw": 6.0, "pitch": 3.0, "edge": 0.2, "speed": 45.0}

static func look_error(settings: Dictionary) -> String:
	return Contracts.value_error("world3d.parallax", [settings.get("yaw"), settings.get("pitch")],
		{"edge": settings.get("edge"), "speed": settings.get("speed")})

static func valid_parallax(settings: Variant) -> bool:
	return settings is Dictionary and settings.get("enabled") is bool and look_error(settings).is_empty()

# Persistent story overrides live outside the mounted world. Only the effective
# camera settings travel with a shot, including transition snapshots.
static func apply_look(stage: Dictionary, defaults: Dictionary, local := {}) -> void:
	if not stage.has("world3d"): return
	var profile: Dictionary = stage.get("parallax", defaults)
	if local.is_empty() and not stage.has("parallax") and not defaults.enabled:
		stage.world3d.look = {} # Use the rig's authored settings.
		return
	var settings := profile.merged(local, true)
	stage.world3d.look = {"yaw": settings.yaw if settings.enabled else 0.0,
		"pitch": settings.pitch if settings.enabled else 0.0, "edge": settings.edge, "speed": settings.speed}

static func change_parallax(stage: Dictionary, defaults: Dictionary, options: Dictionary) -> void:
	if options.is_empty():
		stage.erase("parallax")
	else:
		var previous: Dictionary = stage.get("parallax", defaults)
		stage["parallax"] = previous.merged(options, true)
	apply_look(stage, defaults)

static func select(current: Dictionary, world: String, view: String) -> Dictionary:
	if current.get("world") != world:
		current = {"world": world, "serial": 0, "cues": {}, "look": {}}
	current["view"] = view
	current["revision"] = current.get("revision", 0) + 1
	return current

static func command(current: Dictionary, name: String, args: Array, options: Dictionary) -> void:
	if name == "world3d.play":
		current.serial += 1
		current.cues[options.get("player", "AnimationPlayer")] = {
			"clip": args[0], "speed": options.get("speed", 1.0), "serial": current.serial}
	else:
		current.look = {"yaw": args[0], "pitch": args[1], "edge": options.get("edge", 0.2), "speed": options.get("speed", 45.0)}

static func valid(record, registry: Dictionary) -> bool:
	if not record is Dictionary: return false
	if record.is_empty(): return true
	if not registry.get(record.get("world"), []).has(record.get("view")): return false
	if not record.get("cues") is Dictionary or not record.get("look") is Dictionary: return false
	if record.has("state") and not API.actor_state_valid(record.state): return false
	for number in [record.get("serial"), record.get("revision")]:
		if not (number is int or number is float) or number < 0 or number != int(number): return false
	var look: Dictionary = record.look
	if not look.is_empty() and not look_error(look).is_empty(): return false
	for channel in record.cues:
		var cue = record.cues[channel]
		if not cue is Dictionary or not (cue.get("serial") is int or cue.get("serial") is float): return false
		if not Contracts.value_error("world3d.play", [cue.get("clip")], {"player": channel, "speed": cue.get("speed")}).is_empty(): return false
	return true
