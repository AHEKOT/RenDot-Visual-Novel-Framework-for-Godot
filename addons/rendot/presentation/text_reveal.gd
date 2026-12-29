@tool
extends RefCounted
## Reading phases separate inline waits from story checkpoints and automatic reading.
const KEYS := ["slow_cps", "slow_cps_multiplier", "slow_abortable"]
var phases: Array = []
var source_phases: Array = []
var binding := false
var defaults := {}
var preference := 0.0
var abortable := true
var applied_rate := -1.0
var instant := false
var index := 0
var visible := 0.0
var hold := 0.0
var complete := false
var no_wait := false

static func problem(options: Dictionary) -> String:
	for key in KEYS:
		var value = options.get(key)
		if value == null: continue
		if key == "slow_abortable":
			if not value is bool: return "slow_abortable requires a Boolean."
		elif key == "slow_cps" and value is bool: continue
		elif not (value is float or value is int) or not is_finite(float(value)) or value < 0:
			return key + " requires a non-negative finite number."
	return ""

static func speed(options: Dictionary, preferred: float) -> float:
	var value = options.get("slow_cps")
	var base := preferred
	if value is bool:
		if not value: base = 0.0
	elif value != null: base = float(value)
	var factor = options.get("slow_cps_multiplier")
	return base if factor == null else base * float(factor)

static func character_options(properties: Dictionary) -> Dictionary:
	var options := {}
	if properties.has("slow_abortable"): options.slow_abortable = properties.slow_abortable
	for key in KEYS:
		if properties.has("what_" + key): options[key] = properties["what_" + key]
	return options

# Custom Godot views can supply their own fully timed plan.
func configure(plan: Array, automatic_end: bool) -> void:
	source_phases = []
	phases = plan
	binding = false
	abortable = true
	no_wait = automatic_end
	restart()

func restart() -> void:
	index = 0
	visible = 0
	hold = 0
	complete = phases.is_empty()
	tick(0)

func configure_dialogue(plan: Array, automatic_end: bool, options: Dictionary, preferred: float) -> void:
	source_phases = plan
	phases = plan.duplicate(true)
	no_wait = automatic_end
	defaults = options
	preference = preferred
	applied_rate = -1.0
	binding = true
	apply_style({})

func apply_style(overrides: Dictionary) -> void:
	if source_phases.is_empty(): return
	var options := defaults.duplicate()
	for key in KEYS:
		if overrides.get(key) != null: options[key] = overrides[key]
	abortable = options.get("slow_abortable") != false
	var rate := speed(options, preference)
	var disabled: bool = options.get("slow_cps") is bool and not options.slow_cps
	if applied_rate == rate and instant == disabled: return
	applied_rate = rate
	instant = disabled
	for i in phases.size():
		var source: Dictionary = source_phases[i]
		var cps: float = source.cps if source.get("factor") == null else rate * source.factor
		phases[i].cps = 0.0 if disabled else cps
	# A screen can replace an instant default before the first frame.
	# A restored or already visible line keeps its cursor.
	if binding: restart()

func tick(delta: float) -> void:
	var remaining := delta
	while not complete:
		var phase: Dictionary = phases[index]
		if visible < phase.end:
			if phase.cps <= 0: visible = float(phase.end)
			else:
				var duration: float = (phase.end - visible) / phase.cps
				var spent := minf(remaining, duration)
				visible += spent * phase.cps
				remaining -= spent
				if visible + 0.00001 < phase.end: return
				visible = float(phase.end)
		if phase.wait < 0: return
		var spent := minf(remaining, maxf(phase.wait - hold, 0))
		hold += spent
		remaining -= spent
		if hold < phase.wait: return
		next_phase()

func awaiting_input() -> bool:
	return not complete and phases[index].wait < 0 and visible >= phases[index].end

func auto_length() -> int:
	# A single interaction starts at 1 and adds at least one character per text.
	var last := mini(index, phases.size() - 1)
	if last < 0: return 1
	var start := 0
	for previous in range(last - 1, -1, -1):
		if phases[previous].get("boundary", false):
			start = phases[previous].end
			break
	return 1 + maxi(1, int(phases[last].end) - start)

func next_phase() -> void:
	index += 1
	hold = 0
	complete = index >= phases.size()

func advance(force := false) -> bool:
	if complete: return false
	if visible < phases[index].end:
		if not abortable and not force: return true
		visible = float(phases[index].end)
		return true
	next_phase()
	tick(0)
	return true

func snapshot(key: String) -> Dictionary:
	return {"key": key, "index": index, "visible": visible, "hold": hold, "complete": complete}

func restore(data: Dictionary, key: String) -> bool:
	if data.get("key") != key: return false
	if not data.get("index") is int or data.index < 0 or data.index > phases.size(): return false
	if not (data.get("visible") is int or data.get("visible") is float) or not (data.get("hold") is int or data.get("hold") is float): return false
	if not data.get("complete") is bool or data.hold < 0 or data.visible < 0: return false
	if data.index == phases.size() and not data.complete: return false
	if not phases.is_empty() and data.visible > phases.back().end: return false
	binding = false
	index = data.index
	visible = data.visible
	hold = data.hold
	complete = data.complete
	return true
