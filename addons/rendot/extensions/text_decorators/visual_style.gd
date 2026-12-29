@tool
extends RefCounted

const DEFAULTS := {
	"gradient": {"color": "#54c9ff", "end_color": "#ef65cb", "width": 12.0},
	"glow": {"color": "#56bfff", "end_color": "#00000000", "width": 12.0, "blur": 4, "opacity": 0.8, "hollow": false},
	"sweep": {"color": "#ffe27a", "width": 3.0, "spacing": 18.0, "rate": 8.0},
	"pulse": {"color": "#ff364e", "rate": 1.5, "opacity": 0.85},
	"mirror": {},
	"flip": {},
	"runes": {"alphabet": "\u0394\u03A9\u03A8\u03A6\u039B\u039E\u03A3\u0416", "rate": 0.0, "jitter": 0.0, "split": 0.0},
	"fire": {"color": "#ffe693", "end_color": "#ff4128", "height": 10.0, "rate": 2.0, "rainbow": false},
	"ghost": {"color": "#adc7ff", "shift": 7.0, "rate": 1.2, "opacity": 0.55},
	"shadow": {"color": "#000000", "x": 3.0, "y": 4.0, "opacity": 0.65},
	"extrude": {"color": "#563982", "x": 5.0, "y": 6.0, "depth": 6},
	"static_noise": {"rate": 20.0, "jitter": 1.5, "opacity": 0.7},
	"redact": {"color": "#191820", "jitter": 0.0, "rate": 12.0},
	"highlight": {"color": "#e6bb59", "text_color": "#00000000"},
}
const COLOR_FIELDS := ["color", "end_color", "text_color"]
const BOUNDS := {
	"width": Vector2(0.1, 4096), "spacing": Vector2(0.1, 4096),
	"blur": Vector2(1, 16), "depth": Vector2(1, 16), "opacity": Vector2(0, 1),
	"rate": Vector2(0, 60), "jitter": Vector2(0, 128), "split": Vector2(0, 128),
	"height": Vector2(0, 128), "shift": Vector2(0, 128),
	"x": Vector2(-128, 128), "y": Vector2(-128, 128),
}

static func parameter_error(kind: String, key: String, value) -> String:
	if key in COLOR_FIELDS and not Color.html_is_valid(value):
		return "%s.%s requires a hexadecimal color such as \"#ff8844\"." % [kind, key]
	if BOUNDS.has(key) and (value < BOUNDS[key].x or value > BOUNDS[key].y):
		return "%s.%s must be between %s and %s." % [kind, key, BOUNDS[key].x, BOUNDS[key].y]
	if key == "alphabet" and value.strip_edges().is_empty(): return "runes.alphabet requires at least one glyph."
	return ""

static func background(effects: Array) -> String:
	var color := ""
	var redacted := false
	for effect in effects:
		if effect.kind == "redact":
			redacted = true
			color = "#" + Color.html(effect.color).to_html() if effect.jitter == 0 else ""
		elif effect.kind == "highlight" and not redacted:
			color = "#" + Color.html(effect.color).to_html()
	return color
