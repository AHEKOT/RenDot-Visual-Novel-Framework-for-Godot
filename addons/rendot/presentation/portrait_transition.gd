extends Control
## Presentation-only animation. Save and rollback restore the selected image directly.
const Motion = preload("res://addons/rendot/presentation/native_ui/motion.gd")
const Placement = preload("res://addons/rendot/presentation/stage_placement.gd")
const Composition = preload("res://addons/rendot/presentation/alpha_composition.gd")
var player
var specification
var revision := -1
var elapsed := 0.0
var duration := 0.0
var previous: Control
var current: Control
var blend: AnimationPlayer
var tracks := {}

static func available(owner_player) -> bool:
	return owner_player != null and owner_player.get("game_config") != null and owner_player.game_config.portrait_transitions != null

func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	set_process(false)

func can_animate() -> bool:
	return player.prefs.transitions and not player.skipping and not player.holding_skip() and not player.vm.wait_restored

func select_portrait(value, owner_player) -> void:
	player = owner_player
	var restored: bool = revision >= 0 and revision != player.vm.restore_revision
	revision = player.vm.restore_revision
	if not restored and typeof(value) == typeof(specification) and value == specification:
		if is_processing() and not can_animate(): show_final()
		if is_instance_valid(current) and current.has_meta("rendot_flow_portrait"): player.refresh_flow_portrait(current, value)
		player.refresh_dynamic_displayables(self)
		return
	var old = specification
	specification = value
	var library: AnimationLibrary = player.game_config.portrait_transitions
	if restored or not can_animate():
		show_final()
		return
	var same: bool = old is String and value is String and old.get_slice_count(" ") >= 2 and value.get_slice_count(" ") >= 2 and old.get_slice(" ", 1) == value.get_slice(" ", 1)
	var kind := "same" if same else "change"
	clear()
	if library.has_animation(kind):
		var clip := library.get_animation(kind)
		var composition := Composition.new()
		add_child(composition)
		var mask := {"constructor": "Solid", "args": ["#ffffff"], "kwargs": {}}
		if not composition.compose("AlphaBlend", [mask, old, value, true], player, 0, &""):
			clear()
			return
		size = composition.size
		blend = AnimationPlayer.new()
		blend.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		composition.mask_control.add_child(blend)
		attach_clip(blend, kind, clip)
		blend.play(kind)
		duration = clip.length
	else:
		if old != null and (library.has_animation(kind + "_old") or value != null and library.has_animation(kind + "_new")):
			previous = picture(old, kind + "_old", library)
		if value != null: current = picture(value, kind + "_new", library)
	if duration > 0:
		sample(0)
		set_process(true)

# The blend mask and pose players expose different track targets.
static func attach_clip(animator: AnimationPlayer, key: String, clip: Animation) -> void:
	var group := AnimationLibrary.new()
	group.add_animation(key, clip)
	animator.add_animation_library("", group)

func picture(value, clip: String, library: AnimationLibrary) -> Control:
	var child: Control = player.displayable(value)
	if child == null: return null
	child.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(child)
	Placement.place(child, {}, player.design_size, true, true)
	size = size.max(child.size)
	if library != null and library.has_animation(clip):
		var animator := Motion.new()
		child.add_child(animator)
		attach_clip(animator, clip, library.get_animation(clip))
		animator.selected = clip
		animator.seed_clip(library.get_animation(clip))
		tracks[child] = animator
		duration = maxf(duration, library.get_animation(clip).length)
	return child

func clear() -> void:
	set_process(false)
	tracks.clear()
	blend = null
	previous = null
	current = null
	elapsed = 0.0
	duration = 0.0
	size = Vector2.ZERO
	for child in get_children():
		remove_child(child)
		child.queue_free()

func show_final() -> void:
	clear()
	if specification != null: current = picture(specification, "", null)

func _process(delta: float) -> void:
	if not can_animate():
		show_final()
		return
	sample(elapsed + delta)

func sample(seconds: float) -> void:
	elapsed = minf(seconds, duration)
	if blend != null:
		if elapsed >= duration: show_final()
		else: blend.seek(elapsed, true, true)
		return
	for child: Control in tracks:
		var animator: Motion = tracks[child]
		Motion.sample_clip(animator, animator.selected, elapsed)
		child.position = Vector2.ZERO
		Placement.place(child, animator.pose(), size)
	if elapsed >= duration:
		set_process(false)
		if previous != null:
			remove_child(previous)
			previous.queue_free()
			previous = null
		if current != null and tracks.has(current): tracks[current].queue_free()
		tracks.clear()
		size = current.size if current != null else Vector2.ZERO
