@tool
extends Node
## Progressive reveal for native screen text outside the story's dialogue reader.
var host
var snapshot: Dictionary = {}
var rate := 0.0
var configured := false
var abortable := true

func configure(value, owner_screen, multiplier = 1.0, interruptible = true) -> void:
	host = owner_screen
	const Reveal = preload("res://addons/rendot/presentation/text_reveal.gd")
	var options := {"slow_cps":value, "slow_cps_multiplier":multiplier, "slow_abortable":interruptible}
	var issue := Reveal.problem(options)
	if not issue.is_empty(): host.binding_failure(issue); return
	abortable = interruptible != false
	rate = Reveal.speed(options, host.player.prefs.text_speed if host.player != null else 0.0) if value != null else 0.0
	var label := get_parent() as RichTextLabel
	if not configured:
		label.visible_characters_behavior = TextServer.VC_CHARS_AFTER_SHAPING
		configured = true
		snapshot = host.clock_state("native_text", self, {"text": label.text, "elapsed": 0.0, "complete": false})
	if snapshot.get("text") != label.text:
		snapshot.text = label.text; snapshot.elapsed = 0.0; snapshot.complete = false
	# A live rate change keeps the cursor in place, including after load.
	var prior := float(snapshot.get("rate", rate))
	if prior != rate and rate > 0: snapshot.elapsed *= prior / rate
	snapshot.rate = rate
	sample(float(snapshot.get("elapsed", 0.0)))

func sample(elapsed: float) -> void:
	var label := get_parent() as RichTextLabel
	if rate <= 0 or snapshot.get("complete", false): label.visible_characters = -1
	else:
		label.visible_characters = mini(label.get_total_character_count(), floori(rate * elapsed))
		if label.visible_characters >= label.get_total_character_count(): snapshot.complete = true

func finish_reveal(force := false) -> bool:
	if not abortable and not force: return false
	if not configured or snapshot.get("complete", false) or rate <= 0 or not get_parent().is_visible_in_tree(): return false
	snapshot.complete = true
	sample(0)
	return true

func _process(delta: float) -> void:
	if not configured or Engine.is_editor_hint() or not is_instance_valid(host) or host.player == null or host.preview: return
	if not get_parent().is_visible_in_tree(): snapshot.elapsed = 0.0; snapshot.complete = false; return
	if not host.player.vm.error.is_empty() or not host.player.menu_name.is_empty(): return
	if host.player.skipping or host.player.holding_skip(): finish_reveal(true); return
	snapshot.elapsed = float(snapshot.get("elapsed", 0.0)) + delta
	sample(snapshot.elapsed)
