extends AudioStreamPlayer
## Playback and envelope for one live story channel.

var command_serial := -1
var stream_source := ""
var clip := {}
var start_delay := 0.0
var paused_seek := -1.0
var fade_elapsed := 0.0
var fade_start := 1.0
var gain := 1.0
var envelope_volume := 0.0
var character_gain := 1.0
const FilterRoute = preload("res://addons/rendot/presentation/audio_filter_route.gd")
var filter_route: FilterRoute
var tail_elapsed := 0.0

# A queued clip using the same send inherits its history. Once the queue
# runs dry, let delayed frames play out for a bounded interval.
func draining(delta: float) -> bool:
	if filter_route == null: return false
	for item in filter_route.filters:
		if item.effect in ["audio_filter.delay", "audio_filter.reverb", "audio_filter.wet_dry"] or item.effect in FilterRoute.Feedback.CUSTOM:
			tail_elapsed += delta
			return tail_elapsed < 2.0
	return false

func set_filters(chain: Array, duration := 0.0, reset := false) -> bool:
	if filter_route == null:
		if chain.is_empty(): return true
		filter_route = FilterRoute.new()
	return filter_route.update(self, chain, duration, reset)

func set_pan(value: float) -> bool:
	if filter_route == null:
		if value == 0.0: return true
		filter_route = FilterRoute.new()
	return filter_route.set_pan(self, value)

func _exit_tree() -> void:
	if filter_route != null:
		stop()
		filter_route.release()

func step(delta: float, spec: Dictionary, output_gain: float) -> void:
	if (spec.get("paused", false) or stream_paused) and not spec.get("stopped", false): return
	if start_delay > 0.0:
		start_delay -= delta
		if start_delay > 0.0:
			envelope_volume = 0.0
			volume_linear = 0.0
			return
		if not spec.get("stopped", false) and not clip.has("silence"): play(float(spec.get("position", 0)))
		delta = -start_delay
	fade_elapsed += delta
	gain = 1.0
	if spec.get("stopped", false):
		var duration := float(spec.fadeout) if spec.get("fadeout") != null else 0.0
		gain = fade_start * (1.0 - clampf(fade_elapsed / duration, 0, 1)) if duration > 0.0 else 0.0
		if gain <= 0.0: stop()
	else:
		var duration := float(spec.fadein) if spec.get("fadein") != null else 0.0
		if duration > 0.0: gain = clampf(fade_elapsed / duration, 0, 1)
		if spec.get("completed", false): stop()
	var level := float(spec.volume) if not spec.get("stopped", false) and spec.get("volume") != null else 1.0
	if clip.has("silence") and not spec.get("stopped", false) and not spec.get("completed", false):
		spec.position += delta
	envelope_volume = gain * level * (1.0 if spec.get("stopped", false) else float(clip.get("volume", 1.0)))
	volume_linear = envelope_volume * output_gain
