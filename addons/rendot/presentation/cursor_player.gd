extends RefCounted
## Keep one animation clock across cursor changes. Only submit changed frames.
const Cursors = preload("res://addons/rendot/runtime/mouse_cursors.gd")
var cursors: Cursors
var elapsed := 0.0
var apply: Callable
var last_texture: Texture2D
var last_hotspot := Vector2.ZERO
var durations := {}

func _init(resource: Cursors, setter: Callable = Input.set_custom_mouse_cursor) -> void:
	cursors = resource
	apply = setter
	for track in cursors.frames.get_animation_names():
		var duration := 0.0
		for i in cursors.frames.get_frame_count(track): duration += cursors.frames.get_frame_duration(track, i)
		durations[track] = duration

func release() -> void:
	if last_texture == null: return
	last_texture = null
	apply.call(null, Input.CURSOR_ARROW, Vector2.ZERO)

func update(player, delta: float) -> void:
	if not player.is_visible_in_tree():
		release()
		return
	var hover: Control = player.get_viewport().gui_get_hovered_control()
	while hover != null and not hover is BaseButton: hover = hover.get_parent_control()
	var kind: String = player.vm.waiting.get("op", "")
	if player.game_menu.visible: kind = "gamemenu"
	elif player.main_menu: kind = "mainmenu"
	elif kind == "input": kind = "prompt"
	elif kind in ["choice", "menu"]: kind = "menu"
	elif kind == "transition": kind = "with"
	var fallback = player.vm.variables.get("default_mouse", "default")
	advance(delta, "button" if hover != null and not hover.disabled else "", kind, fallback if fallback is String else "default", Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT))

func advance(delta: float, focus: String, state: String, fallback: String, pressed: bool) -> void:
	elapsed += delta
	var frames := cursors.frames
	var track := "default"
	for key in [focus, state, fallback, "default"]:
		if key == "": continue
		if pressed and frames.has_animation("pressed_" + key):
			track = "pressed_" + key
			break
		if frames.has_animation(key):
			track = key
			break
	var count := frames.get_frame_count(track)
	if not count: return
	var index := 0
	if count > 1:
		var position := elapsed * frames.get_animation_speed(track)
		# Repeated frame intervals can fall a fraction below an exact tick.
		if absf(position - roundf(position)) < 1e-8: position = roundf(position)
		if frames.get_animation_loop(track): position = fmod(position, durations[track])
		while index < count-1 and position >= frames.get_frame_duration(track, index):
			position -= frames.get_frame_duration(track, index)
			index += 1
	var texture := frames.get_frame_texture(track, index)
	var point := cursors.hotspot(track, index)
	if texture == null or OS.has_feature("web") and maxi(texture.get_width(), texture.get_height()) > 128:
		release()
		return
	if texture == last_texture and point == last_hotspot: return
	apply.call(texture, Input.CURSOR_ARROW, point)
	last_texture = texture
	last_hotspot = point
