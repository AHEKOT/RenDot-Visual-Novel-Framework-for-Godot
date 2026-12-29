extends RefCounted
## The browser supplies the caption surface. Godot controls the reveal and waits.
const Reveal = preload("res://addons/rendot/presentation/text_reveal.gd")
const Alternatives = preload("res://addons/rendot/language/text_alternatives.gd")
static var tags := RegEx.create_from_string("\\{(/?cps|w|p|nw|fast)(?:=([^}]+))?\\}")
var reveal := Reveal.new()
var ticket: float
var active := false
var text := ""
var reserve := ""
var cue := {}
var last := []

func _init(stamp: float, source: String, properties: Dictionary, preference: float) -> void:
	ticket = stamp
	cue = properties
	var options := Reveal.character_options(properties)
	var parts := str(Alternatives.split(source, true).visible).split("{done}", true, 1)
	if parts.size() > 1: reserve = parts[1]
	var plan := []
	var auto_end := false
	var rates := [Reveal.speed(options, preference)]
	var pos := 0
	for token in tags.search_all(parts[0]):
		text += parts[0].substr(pos, token.get_start() - pos)
		pos = token.get_end()
		var argument := token.get_string(2)
		var command := token.get_string(1)
		var phase := {"end":text.length(), "cps":rates.back(), "wait":0.0}
		match command:
			"w", "p":
				phase.wait = -1.0 if argument.is_empty() else argument.to_float()
				if command == "p": text += "\n\n"
			"fast":
				auto_end = false
				plan.clear()
				phase.cps = 0.0
			"nw":
				auto_end = true
				phase.wait = maxf(0.0, argument.to_float())
			"cps":
				rates.append(rates.back() * argument.substr(1).to_float() if argument.begins_with("*") else argument.to_float())
			"/cps":
				if rates.size() > 1: rates.pop_back()
		plan.append(phase)
	text += parts[0].substr(pos)
	plan.append({"end":text.length(), "cps":rates.back(), "wait":0.0})
	reveal.configure_dialogue(plan, auto_end, options, preference)

func progress() -> Array:
	var prompt := ""
	if reveal.complete:
		if not reveal.no_wait: prompt = cue.get("ctc", "")
	else:
		var phase: Dictionary = reveal.phases[reveal.index]
		if reveal.visible >= phase.end and phase.wait != 0:
			prompt = cue.get("ctc_pause", "…")
			if phase.wait > 0: prompt = cue.get("ctc_timedpause", prompt)
	return [int(reveal.visible), prompt, reveal.complete, reveal.complete and reveal.no_wait]

