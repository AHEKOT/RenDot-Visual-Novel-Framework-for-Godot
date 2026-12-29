@tool
extends Timer
## Native timer with screen-owned, serializable elapsed/fired state.
var host
var action
var duration := 1.0
var repeating := false
var snapshot: Dictionary = {}
var configured := false
var was_visible := false

func _ready() -> void:
	timeout.connect(dispatch)

func configure(seconds, repeat_action, descriptor, owner_screen) -> void:
	if not (seconds is int or seconds is float) or not is_finite(float(seconds)) or seconds <= 0:
		owner_screen.binding_failure("Screen timer duration must be a positive finite number."); return
	host = owner_screen
	action = descriptor
	var saved: Dictionary = host.clock_state("native_timers", self, {"elapsed": 0.0, "fired": false})
	if not is_same(snapshot, saved):
		stop()
		snapshot = saved
		was_visible = false
	elif duration != float(seconds) or repeating != bool(repeat_action):
		stop()
		snapshot.elapsed = 0.0
		snapshot.fired = false
	duration = float(seconds)
	repeating = bool(repeat_action)
	one_shot = not repeating
	configured = true
	if not Engine.is_editor_hint() and host.player != null and not host.preview and is_stopped() and not snapshot.fired:
		start(maxf(0.001, duration - float(snapshot.elapsed)))

func _process(_delta: float) -> void:
	if not configured or not is_instance_valid(host) or host.player == null or host.preview or Engine.is_editor_hint(): return
	var visible_now: bool = get_parent() is Control and get_parent().is_visible_in_tree()
	if not visible_now and was_visible:
		stop()
		snapshot.elapsed = 0.0
		snapshot.fired = false
	was_visible = visible_now
	paused = not visible_now or not host.player.vm.error.is_empty() or not host.player.menu_name.is_empty()
	if not is_stopped(): snapshot.elapsed = maxf(0, duration - time_left)

func dispatch() -> void:
	if not is_instance_valid(host) or host.player == null or host.preview or not host.is_visible_in_tree(): return
	snapshot.fired = true
	snapshot.elapsed = duration
	if repeating: snapshot.fired = false; snapshot.elapsed = 0.0; start(duration)
	host.player.call_deferred("screen_action", action, host.screen_name)
