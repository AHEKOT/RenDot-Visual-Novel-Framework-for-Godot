@tool
extends VideoStreamPlayer
## Native decoder whose clock belongs to a serialized stage or screen state.
const Placement = preload("res://addons/rendot/presentation/stage_placement.gd")
const Frames = preload("res://addons/rendot/presentation/movie_frames.gd")
const Options = preload("res://addons/rendot/runtime/movie_options.gd")
const MASK = preload("res://addons/rendot/presentation/movie_mask.gdshader")
var clock: Dictionary = {}
@export var source_asset := ""
@export var channel := "movie"
@export var start_texture: Texture2D:
	set(value):
		start_texture = value
		if is_inside_tree(): update_surface()
@export var end_texture: Texture2D:
	set(value):
		end_texture = value
		if is_inside_tree(): update_surface()
@export var auto_extent := false
@export var side_mask := false
@export_range(1.0, 16.0, 0.1, "or_greater") var oversample := 1.0
@export var keep_last_frame := false
@export var playback_group := ""
@export var queued_streams: Array[VideoStream] = []
## -1 stops after the final clip. Index 0 denotes the initial Stream.
@export var repeat_from := -1
var frames: Frames
var gain: Callable
var menu_pause: Callable
var preview := false
var pending_position := 0.0
var bound := false
var poster: TextureRect
var frozen_texture: Texture2D
var playback_size := Vector2.ZERO
var layout_properties := {}
var layout_area := Vector2.ONE
var layout_bound := false
var resolved_properties := {}
var decoded := false
var video_alpha := 1.0
var authored_volume := 1.0
var initial_stream: VideoStream
var mask_material: ShaderMaterial

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	expand = true
	finished.connect(completed)

func retains_frame() -> bool:
	return keep_last_frame or not playback_group.is_empty()

func movie_size() -> Vector2:
	var area := Placement.texture_size(get_video_texture())
	if side_mask:
		if int(area.x) % 2: return Vector2.ZERO
		area.x *= 0.5
	return area / maxf(1.0, oversample)

func completed() -> void:
	if preview or not bound or loop: return
	var next := int(clock.get("clip", 0)) + 1
	if next > queued_streams.size(): next = repeat_from
	if next >= 0 and next <= queued_streams.size():
		frozen_texture = video_frame()
		clock.clip = next
		clock.position = 0.0
		pending_position = 0.0
		start_clip()
		return
	clock["completed"] = true
	clock["position"] = get_stream_length()
	if retains_frame(): frozen_texture = video_frame()
	update_surface()

func prepare_poster() -> void:
	if is_instance_valid(poster): return
	poster = get_node_or_null("Poster") as TextureRect
	if poster: return
	poster = TextureRect.new()
	poster.name = "Poster"
	poster.mouse_filter = Control.MOUSE_FILTER_IGNORE
	poster.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	poster.texture = start_texture if stream else end_texture
	poster.size = size
	add_child(poster, false, Node.INTERNAL_MODE_FRONT)

func native_image_properties() -> Dictionary:
	return {}

func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and is_instance_valid(poster): poster.size = size

func bind_native_layout(properties: Dictionary, area: Vector2) -> void:
	layout_properties = properties.duplicate(true)
	layout_area = area
	layout_bound = true

func update_surface() -> void:
	prepare_poster()
	var ended: bool = bound and clock.get("completed", false) or stream == null
	var show_video: bool = not Engine.is_editor_hint() and not preview and bound and not ended and decoded
	var texture := frozen_texture if frozen_texture else end_texture if ended else start_texture
	var masked := side_mask if show_video else texture != null and bool(texture.get_meta("rendot_side_mask", false))
	if masked and mask_material == null:
		mask_material = ShaderMaterial.new()
		mask_material.shader = MASK
	poster.texture = get_video_texture() if show_video and masked else texture
	poster.material = mask_material if masked else null
	poster.texture_filter = Placement.texture_filter(poster.texture, texture_filter in [CanvasItem.TEXTURE_FILTER_NEAREST, CanvasItem.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS])
	poster.visible = (not show_video or masked) and poster.texture != null
	if not Engine.is_editor_hint():
		self_modulate.a = video_alpha if show_video and not masked else 0.0
		poster.self_modulate.a = video_alpha if masked else 1.0
	if auto_extent and not Engine.is_editor_hint():
		var extent := playback_size if show_video or (not ended and texture == null) else Placement.texture_size(texture)
		if size != extent:
			size = extent
			if layout_bound: Placement.place(self, layout_properties, layout_area, false, get_meta("rendot_render_only", false))
	poster.size = size

func setup(descriptor: Dictionary) -> void:
	source_asset = descriptor.play
	channel = descriptor.channel
	loop = descriptor.loop
	repeat_from = descriptor.get("restart", -1) if not descriptor.get("queue", []).is_empty() else -1
	playback_group = descriptor.get("group", "")
	oversample = descriptor.get("oversample", 1.0)
	side_mask = descriptor.get("side_mask", false)
	keep_last_frame = descriptor.get("keep_last_frame", false)
	expand = true

func configure(path: String, asset: String, properties: Dictionary, resolve := Callable()) -> bool:
	var resource = load(path) if not path.is_empty() else null
	if not path.is_empty() and not resource is VideoStream: return false
	if resource == null and end_texture == null: return false
	var descriptor := Options.normalize(properties.merged({"play":asset}))
	if descriptor.has("error"): return false
	setup(descriptor)
	stream = resource
	queued_streams.clear()
	for file in descriptor.queue:
		if not resolve.is_valid(): return false
		var location: String = resolve.call(file)
		if location.is_empty() or not ResourceLoader.exists(location): return false
		var clip = load(location)
		if not clip is VideoStream: return false
		queued_streams.append(clip)
	size = movie_size() if stream else Placement.texture_size(end_texture)
	if size.x <= 0 or size.y <= 0: return false
	if properties.get("size") is Array: size = Vector2(properties.size[0], properties.size[1])
	auto_extent = properties.get("size") == null
	playback_size = size
	if properties.has("nearest"): texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST if properties.nearest else CanvasItem.TEXTURE_FILTER_LINEAR
	return true

func _ready() -> void:
	playback_size = movie_size() if stream and auto_extent else size
	video_alpha = self_modulate.a
	authored_volume = volume
	prepare_poster()
	if Engine.is_editor_hint():
		stop()
		update_surface()
		return
	volume = 0.0 if preview or not bound else authored_volume * float(gain.call(channel)) if gain.is_valid() else authored_volume
	if preview or not bound or not stream:
		stop()
		update_surface()
	else: start_clip()

func start_clip() -> void:
	decoded = false
	if initial_stream == null: initial_stream = stream
	var index := int(clock.get("clip", 0))
	var next := queued_streams[index - 1] if index > 0 and index <= queued_streams.size() else initial_stream
	if stream != next: stream = next
	if auto_extent: playback_size = movie_size()
	if clock.get("completed", false):
		stop()
		if retains_frame() and get_stream_length() > 0.0:
			stream_position = maxf(get_stream_length() - 0.0001, 0.0)
			frozen_texture = video_frame()
	else:
		play()
		if pending_position > 0:
			stream_position = pending_position
			decoded = true
			frozen_texture = null
	update_surface()

func bind_clock(state: Dictionary, restore := false) -> void:
	var identity := source_asset if not source_asset.is_empty() else stream.resource_path if stream else "poster"
	var changed: bool = state.get("asset") != identity or state.get("clip_count", 1) != queued_streams.size() + 1
	if changed:
		decoded = false
		state.clear()
		state.merge({"asset": identity, "position": 0.0, "completed": stream == null})
		if not queued_streams.is_empty():
			state.clip = 0
			state.clip_count = queued_streams.size() + 1
	clock = state
	if not bound or restore or changed:
		bound = true
		pending_position = float(clock.get("position", 0.0))
		frozen_texture = frames.receive(playback_group) if frames != null and not restore and not clock.completed else null
		if is_inside_tree() and stream: start_clip()
		elif is_inside_tree(): update_surface()

func make_preview(position_in_stream: float, texture: Texture2D = null) -> void:
	preview = true
	clock = {}
	pending_position = position_in_stream
	volume = 0
	frozen_texture = texture
	if is_inside_tree():
		stop()
		update_surface()

func video_frame() -> Texture2D:
	var texture := get_video_texture()
	var pixels := texture.get_image() if texture else null
	if pixels == null or pixels.is_empty(): return null
	var frame := ImageTexture.create_from_image(pixels)
	frame.set_meta("rendot_logical_size", playback_size)
	if side_mask: frame.set_meta("rendot_side_mask", true)
	return frame

func capture_texture() -> Texture2D:
	if frozen_texture != null: return frozen_texture
	if bound and clock.get("completed", false): return end_texture
	if is_instance_valid(poster) and poster.visible and not decoded: return poster.texture
	return video_frame() if stream else end_texture

func sync_clock() -> void:
	if bound and not preview and not clock.get("completed", false): clock["position"] = stream_position

func _exit_tree() -> void:
	if frames != null and bound and not preview: frames.leaving(playback_group, self)

func _process(_delta: float) -> void:
	if Engine.is_editor_hint(): return
	if preview or not bound:
		volume = 0
		return
	volume = authored_volume * float(gain.call(channel)) if gain.is_valid() else authored_volume
	paused = not is_visible_in_tree() or bool(menu_pause.call()) if menu_pause.is_valid() else not is_visible_in_tree()
	sync_clock()
	if not decoded and is_playing() and stream_position > 0.0:
		decoded = true
		frozen_texture = null
		update_surface()
	if frames != null and (decoded or frozen_texture != null) and is_visible_in_tree():
		frames.remember(playback_group, self)
