extends ColorRect
## Runs the authored built-in fade and swaps story content while it is covered.

@export var timeline: AnimationPlayer
var pending_swap: Callable

func play_fade(swap: Callable) -> bool:
	if timeline == null or not timeline.has_animation(&"fade"): return false
	if timeline.get_animation(&"fade").loop_mode != Animation.LOOP_NONE: return false
	pending_swap = swap
	timeline.play(&"fade")
	timeline.seek(0, true, true)
	return true

func swap_content() -> void:
	var swap := pending_swap
	pending_swap = Callable()
	if swap.is_valid(): swap.call()

func cancel_fade() -> void:
	pending_swap = Callable()
	if timeline != null: timeline.stop(true)
