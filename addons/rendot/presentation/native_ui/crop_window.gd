@tool
extends Container
## Clip the full-sized child. The parent places the visible rectangle normally.
const Layout = preload("res://addons/rendot/presentation/native_ui/layout.gd")
const Geometry = preload("res://addons/rendot/presentation/stage_placement.gd")
var frames := {}
var placement := {}
var content: Control
var region := Rect2()

func _init() -> void:
	clip_contents = true
	mouse_filter = MOUSE_FILTER_IGNORE

func configure(properties: Dictionary, crops: Dictionary, host) -> void:
	var issue := Geometry.properties_error(properties, true)
	if not issue.is_empty(): host.binding_failure(issue); return
	for rect in crops.values():
		issue = Geometry.properties_error({"crop": rect})
		if rect == null or not issue.is_empty(): host.binding_failure("Expected four crop coordinates."); return
	content = get_child(0)
	frames = crops
	placement = Geometry.normalize_properties(properties)
	var player := get_node("Motion")
	var clock: Dictionary = host.clock_state("native_animations", player, {})
	var replaced: bool = player.configured and not is_same(player.snapshot, clock)
	if replaced: player.configured = false
	var clip: String = clock.get("name", "replace" if replaced and player.has_animation("replace") else "show")
	player.configure(clip, host)
	get_node("Layout").invalidate()

func native_placement() -> Dictionary:
	if not is_instance_valid(content): return {}
	var child := Layout.values(content)
	var inherited := Layout.placement_channels(child, false)
	for field in ["xoffset", "yoffset"]:
		if child.has(field): inherited[field] = child[field]
	inherited.merge(placement, true)
	return inherited

func pixels(frame: Array) -> Rect2:
	var extent := content.size
	return Rect2(Layout.coordinate(frame[0], extent.x), Layout.coordinate(frame[1], extent.y),
		Layout.coordinate(frame[2], extent.x), Layout.coordinate(frame[3], extent.y))

static func interpolate(start: Rect2, end: Rect2, ratio: float) -> Rect2:
	return Rect2(start.position.lerp(end.position, ratio), start.size.lerp(end.size, ratio))

func prepare_native_render(area: Vector2) -> void:
	if not is_instance_valid(content): return
	Layout.place(content, Rect2(Vector2.ZERO, area), false)
	var pose: Dictionary = get_node("Layout").motion
	var rect := pixels(frames.start)
	if pose.get("replacement", 0.0) > 0.0: rect = pixels(frames.replace)
	elif frames.has("end"): rect = interpolate(rect, pixels(frames.end), pose.get("reveal", 0.0))
	if frames.has("hide"): rect = interpolate(rect, pixels(frames.hide), pose.get("conceal", 0.0))
	rect.size = rect.size.max(Vector2.ZERO)
	content.position -= rect.position
	if region != rect:
		region = rect
		update_minimum_size()

func _get_minimum_size() -> Vector2:
	return region.size
