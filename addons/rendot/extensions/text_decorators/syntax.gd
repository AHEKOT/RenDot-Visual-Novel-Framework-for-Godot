@tool
extends RefCounted

const Expr = preload("res://addons/rendot/language/expression_parser.gd")
const VisualStyle = preload("res://addons/rendot/extensions/text_decorators/visual_style.gd")
const KINETIC_DEFAULTS := {
	"shake": {"range": 5.0},
	"bounce": {"amplitude": 20.0, "period": 4.0, "speed": 1.0},
	"fade_in": {"offset": 0, "duration": 5.0, "distance": 100.0},
	"rotate": {"degrees_per_second": 400.0},
	"chaos": {},
	"swap": {"alternate": "", "interval": 0.5},
	"repel_cursor": {"radius": 150.0, "strength": 3.0},
}
static var DEFAULTS := KINETIC_DEFAULTS.merged(VisualStyle.DEFAULTS)
const LEGACY := {"sc": "shake", "bt": "bounce", "fi": "fade_in", "rotat": "rotate", "chaos": "chaos", "swap": "swap", "move": "repel_cursor", "omega": "combine", "para": "paragraph"}
# A quoted alternate string may include a closing brace.
static var tags := RegEx.create_from_string("\\{((?:\"[^\"\\\\]*(?:\\\\.[^\"\\\\]*)*\"|'[^'\\\\]*(?:\\\\.[^'\\\\]*)*'|[^}])+)\\}")
static var tag_header := RegEx.create_from_string("^(/?[A-Za-z_][A-Za-z_0-9]*)(?:([= \\t])([\\s\\S]*))?$")

static func descriptor(kind: String, values := {}) -> Dictionary:
	if not DEFAULTS.has(kind): return {"error": "Unknown text decorator: " + kind}
	var options: Dictionary = DEFAULTS[kind].duplicate()
	for key in values:
		if not options.has(key): return {"error": "Unknown %s parameter: %s" % [kind, key]}
		var value = values[key]
		var default_value = options[key]
		if default_value is String and not value is String:
			return {"error": "%s.%s requires text." % [kind, key]}
		if default_value is bool and not value is bool:
			return {"error": "%s.%s requires True or False." % [kind, key]}
		if (default_value is float or default_value is int) and (not (value is float or value is int) or not is_finite(value) or (default_value is int and value != int(value))):
			return {"error": "%s.%s requires a finite %s." % [kind, key, "integer" if default_value is int else "number"]}
		if key in ["duration", "interval", "radius"] and value <= 0:
			return {"error": "%s.%s must be greater than zero." % [kind, key]}
		if key in ["range", "strength", "offset"] and value < 0:
			return {"error": "%s.%s must be nonnegative." % [kind, key]}
		if kind in VisualStyle.DEFAULTS:
			var problem := VisualStyle.parameter_error(kind, key, value)
			if not problem.is_empty(): return {"error": problem}
		options[key] = value
	if kind == "swap" and options.alternate.is_empty(): return {"error": "swap requires alternate text."}
	options["kind"] = kind
	return options

static func arguments(tokens: Array, commas: bool) -> Dictionary:
	var values := {}
	var index := 0
	while index < tokens.size():
		if index + 2 >= tokens.size() or tokens[index].kind != "name" or tokens[index + 1].text != "=":
			return {"error": "Expected a named text decorator argument such as range=10."}
		var key: String = tokens[index].text
		if values.has(key): return {"error": "Duplicate text decorator parameter: " + key}
		index += 2
		var negate: bool = tokens[index].text == "-" or tokens[index].text == "+"
		var sign := -1 if tokens[index].text == "-" else 1
		if negate: index += 1
		if index >= tokens.size(): return {"error": "Missing decorator parameter value: " + key}
		var token: Dictionary = tokens[index]
		if not negate and token.text in ["True", "False"]:
			values[key] = token.text == "True"
		elif token.kind == "literal" and (not negate or not token.value is String):
			values[key] = token.value * sign if negate else token.value
		else: return {"error": "Text decorator parameters require literal numbers, strings or booleans."}
		index += 1
		if commas and index < tokens.size():
			if tokens[index].text != ",": return {"error": "Separate decorator arguments with commas."}
			index += 1
	return {"value": values}

static func invocation(source: String, settings) -> Dictionary:
	var parser := Expr.new()
	var tokens := parser.lex(source)
	if not parser.error.is_empty(): return {"error": parser.error}
	if tokens.is_empty() or tokens[0].kind != "name": return {"error": "Expected a decorator name or preset after decorate."}
	var name: String = tokens[0].text
	if tokens.size() == 1 and settings.presets.has(name): return settings.resolve(name)
	if tokens.size() > 1 and (tokens[1].text != "(" or tokens.back().text != ")" or tokens.size() < 3):
		return {"error": "Use decorate %s or decorate %s(parameter=value)." % [name, name]}
	var parsed := arguments(tokens.slice(2, -1) if tokens.size() > 1 else [], true)
	if parsed.has("error"): return parsed
	var effect := descriptor(name, parsed.value)
	return effect if effect.has("error") else {"effects": [effect]}

static func tag(raw: String, settings) -> Dictionary:
	var header := tag_header.search(raw.strip_edges())
	if header == null: return {}
	var name := header.get_string(1)
	var key := name.trim_prefix("/")
	if key not in DEFAULTS and key not in LEGACY and key not in ["paragraph", "decorate"]: return {}
	var argument := header.get_string(3).strip_edges()
	if name.begins_with("/"):
		if key in ["paragraph", "para"] or not argument.is_empty(): return {"error": "Invalid decorator closing tag: " + raw}
		return {"close": key}
	if key in ["paragraph", "para"]:
		return {"paragraph": true} if argument.is_empty() else {"error": "paragraph takes no parameters."}
	if key == "decorate":
		var preset: Dictionary = decode_effects(argument) if header.get_string(2) == "=" else settings.resolve(argument)
		if preset.has("error"): return preset
		return {"open": key, "effects": preset.effects}
	if key in LEGACY and (key != LEGACY[key] or header.get_string(2) == "=" or key == "swap" and argument.is_empty()):
		var legacy := legacy_effects(key, argument)
		if legacy.has("error"): return legacy
		return {"open": key, "effects": legacy.effects}
	var parser := Expr.new()
	var tokens := parser.lex(argument)
	if not parser.error.is_empty(): return {"error": parser.error}
	var parsed := arguments(tokens, false)
	if parsed.has("error"): return parsed
	var effect := descriptor(key, parsed.value)
	return effect if effect.has("error") else {"open": key, "effects": [effect]}

static func legacy_effects(key: String, argument: String) -> Dictionary:
	var values := {}
	match key:
		"omega":
			var effects := []
			var order := ["CH", "BT", "SC", "FI", "ROT"]
			var aliases := {"CH": "chaos", "BT": "bt", "SC": "sc", "FI": "fi", "ROT": "rotat"}
			var components := {}
			for part in argument.split("@", false):
				var name: String = part.get_slice("=", 0)
				if not aliases.has(name): return {"error": "Unknown omega component: " + name}
				components[name] = part.substr(name.length() + 1)
			for name in order:
				if not components.has(name): continue
				var value: String = components[name]
				if name == "BT" and value.is_empty(): value = "10"
				var resolved := legacy_effects(aliases[name], value)
				if resolved.has("error"): return resolved
				effects.append_array(resolved.effects)
			return {"effects": effects}
		"sc", "rotat":
			if not argument.is_empty():
				if not argument.is_valid_float(): return {"error": "Invalid %s value: %s" % [key, argument]}
				values["range" if key == "sc" else "degrees_per_second"] = argument.to_float()
		"bt":
			if argument.is_valid_float(): values.amplitude = argument.to_float()
			else:
				var keys := {"a": "amplitude", "h": "amplitude", "p": "period", "s": "speed"}
				for part in argument.split("-", false):
					if not keys.has(part.left(1)) or not part.substr(1).is_valid_float(): return {"error": "Invalid bt argument: " + part}
					values[keys[part.left(1)]] = part.substr(1).to_float()
		"fi":
			var parts := argument.split("-", false)
			var keys := ["offset", "duration", "distance"]
			if parts.size() > keys.size(): return {"error": "Too many fi arguments."}
			for index in parts.size():
				if not parts[index].is_valid_float(): return {"error": "Invalid fi argument: " + parts[index]}
				values[keys[index]] = parts[index].to_float()
		"swap":
			if argument.is_empty(): return {"effects": []}
			var parts := argument.split("@")
			if parts.size() != 3 or parts[0].length() != parts[1].length() or not parts[2].is_valid_float():
				return {"error": "Use legacy swap=first@alternate@interval with equal-length strings."}
			values = {"alternate": parts[1], "interval": parts[2].to_float()}
			var swap := descriptor("swap", values)
			if swap.has("error"): return swap
			swap["first"] = parts[0]
			return {"effects": [swap]}
		"move", "chaos":
			if not argument.is_empty(): return {"error": "%s takes no legacy arguments." % key}
	var effect := descriptor(LEGACY[key], values)
	return effect if effect.has("error") else {"effects": [effect]}

static func wrap(text: String, effects: Array) -> String:
	if effects.is_empty(): return text
	if effects.size() > 1: return "{decorate=%s}%s{/decorate}" % [encode_effects(effects), text]
	var effect: Dictionary = effects[0]
	var name: String = effect.kind
	# Preserve Fake Remake's compiled dialogue IDs and save identity.
	if name == "shake": return "{sc=%s}%s{/sc}" % [shake_range(effect.range), text]
	var options := ""
	for key in DEFAULTS[name]:
		var value = effect[key]
		if value == DEFAULTS[name][key]: continue
		var literal := ("True" if value else "False") if value is bool else JSON.stringify(value)
		options += " " + key + "=" + literal
	return "{%s%s}%s{/%s}" % [name, options, text, name]

static func encode_effects(effects: Array) -> String:
	return "x" + JSON.stringify(effects).to_utf8_buffer().hex_encode()

static func decode_effects(value: String) -> Dictionary:
	if not value.begins_with("x"): return {"error": "Invalid compiled text decoration."}
	var decoded = JSON.parse_string(value.substr(1).hex_decode().get_string_from_utf8())
	if not decoded is Array: return {"error": "Invalid compiled text decoration."}
	var effects := []
	for entry in decoded:
		if not entry is Dictionary or not entry.get("kind") is String: return {"error": "Invalid compiled text decoration."}
		var options: Dictionary = entry.duplicate()
		options.erase("kind")
		var effect := descriptor(entry.kind, options)
		if effect.has("error"): return effect
		effects.append(effect)
	return {"effects": effects}

static func shake_range(pixels: float) -> String:
	return str(int(pixels)) if pixels == floorf(pixels) and pixels < 1.0e15 else str(pixels)

static func translate_span(source: String, localized: String, settings) -> String:
	var first := tags.search(source)
	if first == null or first.get_start() != 0: return localized
	var parsed := tag(first.get_string(1), settings)
	if not parsed.has("open"): return localized
	var closing := "{/%s}" % parsed.open
	if not source.ends_with(closing) or closing in source.substr(first.get_end(), source.length() - first.get_end() - closing.length()):
		return localized
	for token in tags.search_all(localized.replace("{{", "\u0004")):
		if tag(token.get_string(1), settings).has("open"): return localized
	return first.get_string() + localized + closing

static func normalize(text: String, settings) -> Dictionary:
	var stack: Array = []
	var output := ""
	var cursor := 0
	# Keep escaped braces literal, including decorator-shaped text.
	for token in tags.search_all(text.replace("{{", "\u0004\u0004")):
		var source_token := text.substr(token.get_start(), token.get_end() - token.get_start())
		var raw := source_token.substr(1, source_token.length() - 2)
		var parsed := tag(raw, settings)
		if parsed.is_empty(): continue
		if parsed.has("error"): return parsed
		if parsed.has("paragraph") and raw == "paragraph": source_token = "{para}"
		if parsed.has("close"):
			if stack.is_empty() or stack.back().key != parsed.close: return {"error": "Unmatched text decorator: " + raw}
			var entry: Dictionary = stack.pop_back()
			if entry.replacement_length > 0:
				var fragment := text.substr(entry.start, token.get_start() - int(entry.start))
				fragment = tags.sub(fragment, "", true)
				if not fragment.contains("[") and fragment.length() < int(entry.replacement_length):
					return {"error": "The swap replacement is longer than its text fragment."}
			if entry.canonical: source_token = "{/sc}"
		if parsed.has("open"):
			var canonical: bool = parsed.open == "shake"
			var length := 0
			for effect in parsed.effects:
				if effect.kind == "swap": length = maxi(length, effect.alternate.length())
			stack.append({"key": parsed.open, "canonical": canonical, "start": token.get_end(), "replacement_length": length})
			if canonical: source_token = "{sc=%s}" % shake_range(parsed.effects[0].range)
		output += text.substr(cursor, token.get_start() - cursor) + source_token
		cursor = token.get_end()
	if not stack.is_empty(): return {"error": "Unclosed text decorator: " + stack.back().key}
	return {"text": output + text.substr(cursor)}
