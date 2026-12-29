@tool
extends RefCounted
## Contextual, prefix-based candidates with explicit replacement spans.
const API = preload("res://addons/rendot/language/native_api.gd")
const Compiler = preload("res://addons/rendot/language/native_compiler.gd")
const Contracts = preload("res://addons/rendot/language/call_contracts.gd")
const Expressions = preload("res://addons/rendot/language/expressions.gd")
const Endings = preload("res://addons/rendot/extensions/endings/ending_progress.gd")
const Achievements = preload("res://addons/rendot/extensions/achievements/achievements.gd")
const CGGallery = preload("res://addons/rendot/extensions/gallery/gallery.gd")
const Decorators = preload("res://addons/rendot/extensions/text_decorators/syntax.gd")
const SCENE_IMAGES := ["backgrounds"]
const STAGE_IMAGES := ["sprites", "images", "cg"]
const COMMANDS := ["label", "menu", "jump", "call", "return", "if", "elif", "else", "pass", "define", "default", "image", "scene", "scene3d", "camera3d", "parallax", "show", "hide", "with", "play", "queue", "stop", "voice", "pause", "transform", "style", "nvl", "window", "set", "invoke", "initialize", "checkpoint"]
const SOURCE_COMMANDS := ["init", "python", "screen", "translate"]
const ATL := ["perspective", "gl_depth", "zpos", "zzoom", "alpha", "blur", "xalign", "yalign", "align", "xpos", "ypos", "pos", "xanchor", "yanchor", "anchor", "xoffset", "yoffset", "offset", "zoom", "xzoom", "yzoom", "rotate", "linear", "ease", "easein", "easeout", "pause", "repeat", "parallel", "block", "on"]
const TEXT_TAGS := ["b}", "i}", "u}", "s}", "color=", "size=", "font=", "alpha=", "cps=", "w}", "w=", "p}", "nw}", "fast}", "a=", "/b}", "/i}", "/u}", "/s}", "/color}", "/size}", "/font}", "/alpha}", "/cps}", "/a}"]
static var ending_member := RegEx.create_from_string("(?<![\\w.])ending\\.([A-Za-z_0-9]*)$")
static var ending_action := RegEx.create_from_string("^ending\\.([A-Za-z_][A-Za-z_0-9]*)\\.([A-Za-z_0-9]*)$")
const Worlds = preload("res://addons/rendot/runtime/world_catalog.gd")
var active_world := ""
var index: RefCounted
var native_profile := true

var patterns := {}

func pattern(source: String) -> RegEx:
	if not patterns.has(source): patterns[source] = RegEx.create_from_string(source)
	return patterns[source]

func complete(line: String, column: int, string_start := -1, block := "", parameters: Array = []) -> Dictionary:
	var before := line.left(column)
	var stripped := before.lstrip(" \t")
	var indent := before.length() - stripped.length()
	if string_start >= 0: return in_string(line, column, string_start, parameters)
	if native_profile and index.config != null and index.config.text_decorators != null:
		var decoration := pattern("(?<=\\s)decorate\\s+(.*)$").search(before)
		if decoration:
			var tail := decoration.get_string(1)
			var call := pattern("(?:^|,)\\s*([A-Za-z_][A-Za-z_0-9]*)\\(([^()]*)$").search(tail)
			if call and Decorators.DEFAULTS.has(call.get_string(1)):
				var matching := pattern("(?:^|,)\\s*([A-Za-z_0-9]*)$").search(call.get_string(2))
				if matching:
					return decorator_parameters(line, column, decoration.get_start(1) + call.get_start(2) + matching.get_start(1), call.get_string(1))
			var name := pattern("(?:^|,)\\s*([A-Za-z_0-9]*)$").search(tail)
			if name:
				var start := decoration.get_start(1) + name.get_start(1)
				var result := choices(line, column, start, Decorators.DEFAULTS.keys(), CodeEdit.KIND_FUNCTION, false, true)
				var presets: Array = index.config.text_decorators.presets.keys()
				result.options.append_array(choices(line, column, start, presets, CodeEdit.KIND_MEMBER).options)
				return result
	if native_profile and index.config != null and not index.config.ending_ids.is_empty():
		var ids: Array = Array(index.config.ending_ids)
		var action := ending_action.search(stripped)
		if action and (action.get_string(1) in ids or action.get_string(1) == Endings.ALL):
			return choices(line, column, indent + action.get_start(2), Endings.ACTIONS.keys(), CodeEdit.KIND_MEMBER)
		var member := ending_member.search(before)
		if member:
			if member.get_start() == indent: ids.append(Endings.ALL)
			var result := choices(line, column, member.get_start(1), ids, CodeEdit.KIND_MEMBER)
			var dot := line.find(".", column)
			if dot >= 0: result.end = mini(result.end, dot)
			return result
	var match_context := pattern("^(?:call|show|hide)\\s+screen\\s+(.*)$").search(stripped)
	if match_context and not match_context.get_string(1).contains("("):
		return choices(line, column, indent + match_context.get_start(1), index.names("screen"), CodeEdit.KIND_CLASS)
	match_context = pattern("^(?:jump|call)\\s+(.*)$").search(stripped)
	if match_context and not match_context.get_string(1).contains("(") and not match_context.get_string(1).begins_with("expression "):
		var targets: Array = index.names("label") + ["expression"]
		if stripped.begins_with("call "): targets.append("screen")
		return choices(line, column, indent + match_context.get_start(1), targets, CodeEdit.KIND_FUNCTION)
	match_context = pattern("\\bat\\s+([^,]*)$").search(before)
	if match_context:
		return choices(line, column, match_context.get_start(1), index.names("transform"), CodeEdit.KIND_FUNCTION)
	if stripped.begins_with("with ") or before.contains(" with "):
		return token_choices(line, column, index.names("transition") + ["None", "Swing", "Dissolve", "Fade", "ImageDissolve", "AlphaDissolve", "MoveTransition", "Pixellate", "PushMove", "CropMove", "MultipleTransition", "ComposeTransition"] + index.names("variable"), CodeEdit.KIND_FUNCTION)
	var local_look := stripped.begins_with("scene3d ") and " parallax " in stripped
	if stripped.begins_with("parallax ") or local_look:
		var tail := stripped.substr(stripped.rfind("parallax ") + 9)
		if not " " in tail:
			return token_choices(line, column, ["on", "off"] if local_look else ["on", "off", "default"], CodeEdit.KIND_PLAIN_TEXT)
		var candidates := []
		if tail.begins_with("on "):
			for key in ["yaw", "pitch", "edge", "speed"]:
				if not pattern("\\b" + key + "\\s*=").search(tail): candidates.append(key + "=")
		if local_look: candidates.append("with")
		if "=" in tail.get_slice(" ", tail.get_slice_count(" ") - 1): return {"start": column, "end": column, "options": []}
		return token_choices(line, column, candidates, CodeEdit.KIND_MEMBER)
	if index.config and (stripped.begins_with("scene3d ") or stripped.begins_with("camera3d ")):
		var words := stripped.split(" ")
		var worlds := Worlds.registrations(index.config, [])
		if " alias " in stripped: return {"start": column, "end": column, "options": []}
		if words[0] == "scene3d" and words.size() == 2:
			return choices(line, column, indent + 8, worlds.keys(), CodeEdit.KIND_CLASS)
		var selected := words[1] if words[0] == "scene3d" else active_world
		var start := indent + (9 + words[1].length() if words[0] == "scene3d" else 9)
		var names := {}
		for id in worlds:
			if selected.is_empty() or selected == id:
				names.merge(index.camera_names(id, worlds[id]))
		var view := before.substr(start)
		var last_space := view.rfind(" ")
		if words[0] == "scene3d" and last_space > 0 and names.has(view.left(last_space)):
			names[view.left(last_space) + " parallax"] = true
		return choices(line, column, start, names.keys(), CodeEdit.KIND_MEMBER, true)
	match_context = pattern("^(show|scene|hide)\\s+(.*)$").search(stripped)
	if match_context and not match_context.get_string(2).begins_with("expression ") and not stripped.begins_with("show screen ") and not stripped.begins_with("hide screen "):
		var is_scene := match_context.get_string(1) == "scene"
		if native_profile and is_scene and " alias " in stripped and Compiler.split_clause(match_context.get_string(2), "alias").size() == 2:
			return {"start": column, "end": column, "options": []}
		var categories := SCENE_IMAGES if is_scene else STAGE_IMAGES
		var names: Array = index.names("image", categories) + ["black", "expression"]
		if not is_scene: names.append("screen")
		var start: int = indent + match_context.get_start(2)
		# The target is a multiword image name; retain clauses after the caret.
		var result := choices(line, column, start, names, CodeEdit.KIND_CLASS, true)
		if native_profile and is_scene:
			var paths := choices(line, column, start, index.paths("image", before.substr(start), true, categories), CodeEdit.KIND_FILE_PATH, true)
			for option in paths.options:
				option.insert_text = JSON.stringify(option.insert_text)
			if result.options.is_empty() and not paths.options.is_empty(): return paths
			result.options.append_array(paths.options)
			result.end = maxi(result.end, paths.end)
		if result.options.is_empty():
			var clauses := ["at", "as", "behind", "onlayer", "with"]
			if native_profile and is_scene: clauses.append("alias")
			return token_choices(line, column, clauses, CodeEdit.KIND_PLAIN_TEXT)
		return result
	match_context = pattern("^(play|queue|stop)\\s+(\\w*)(.*)$").search(stripped)
	if match_context:
		if match_context.get_string(3).is_empty(): return choices(line, column, indent + match_context.get_start(2), index.channels, CodeEdit.KIND_MEMBER)
		if match_context.get_string(1) == "stop": return token_choices(line, column, ["fadeout"], CodeEdit.KIND_PLAIN_TEXT)
		var values: Array = index.names("audio", index.audio_categories(match_context.get_string(2)))
		for name in values.duplicate(): values.append(str(name).trim_prefix("audio."))
		if not match_context.get_string(3).strip_edges().is_empty(): values.append_array(["fadein", "fadeout", "loop", "noloop", "volume"])
		return token_choices(line, column, values, CodeEdit.KIND_MEMBER)
	if stripped.begins_with("window "): return token_choices(line, column, ["show", "hide", "auto"], CodeEdit.KIND_PLAIN_TEXT)
	if stripped.begins_with("nvl "): return token_choices(line, column, ["show", "hide", "clear"], CodeEdit.KIND_PLAIN_TEXT)
	if stripped.begins_with("voice "): return token_choices(line, column, ["sustain"], CodeEdit.KIND_PLAIN_TEXT)
	match_context = pattern("^invoke\\s+([\\w.]*)$").search(stripped)
	if match_context:
		return token_choices(line, column, callable_names(block != "initialize"), CodeEdit.KIND_FUNCTION, true)
	if pattern("Character\\s*\\([^)]*$").search(before):
		if before.rstrip(" \t").ends_with("="):
			return token_choices(line, column, ["True", "False", "None", "nvl", "adv"] + index.names("variable"), CodeEdit.KIND_MEMBER)
		if pattern("[(,]\\s*\\w*$").search(before):
			return token_choices(line, column, ["color=", "image=", "kind=", "who_color=", "who_size=", "who_font=", "what_color=", "what_size=", "what_font=", "what_prefix=", "what_suffix=", "who_prefix=", "who_suffix=", "window_background=", "screen="], CodeEdit.KIND_MEMBER)
	if pattern("^\\w*$").search(stripped):
		var words: Array = COMMANDS.duplicate()
		if not native_profile: words.append_array(SOURCE_COMMANDS)
		if block in ["transform", "image"]: words = ATL.duplicate()
		elif block in ["screen", "style"] and not native_profile:
			words = Array(preload("res://addons/rendot/language/native_compiler.gd").SCREEN_PROPERTIES) + ["text", "textbutton", "imagebutton", "add", "frame", "vbox", "hbox", "fixed", "grid", "viewport", "use", "if", "elif", "else", "for", "timer", "key", "input", "bar", "vbar", "default"]
		else: words.append_array(index.names("character"))
		return token_choices(line, column, words, CodeEdit.KIND_PLAIN_TEXT)
	if stripped.begins_with("set ") and not stripped.contains("="):
		return token_choices(line, column, index.names("variable").filter(func(key): return not str(key).begins_with("_")) + parameters, CodeEdit.KIND_MEMBER)
	var values: Array = index.names("variable") + index.names("character") + index.names("audio") + index.names("transform") + index.names("transition") + parameters + ["True", "False", "None", "and", "or", "not", "in"]
	var result := token_choices(line, column, values, CodeEdit.KIND_MEMBER)
	var calls := token_choices(line, column, callable_names(false), CodeEdit.KIND_FUNCTION, true)
	for option in calls.options:
		if option.display_text not in values: result.options.append(option)
	result.options.sort_custom(func(a, b): return a.display_text.naturalnocasecmp_to(b.display_text) < 0)
	return result

func callable_names(allow_suspending: bool) -> Array:
	var names: Array = Expressions.BUILTIN_ARITIES.keys() + ["_", "__", "_p", "SideImage", "GamepadExists"]
	for constructor in Expressions.CONSTRUCTORS:
		if not native_profile or constructor not in Contracts.UNSUPPORTED: names.append(constructor)
	names.append_array(index.service_names(allow_suspending))
	if not native_profile: names.append_array(API.SOURCE_NAMES.keys())
	return names

func in_string(line: String, column: int, start: int, parameters: Array = []) -> Dictionary:
	var prefix := line.left(start - 1)
	var contents := line.substr(start, column - start)
	# Text substitutions and tags are useful inside dialogue, but ordinary prose
	# must not trigger a command or asset popup.
	var substitution := pattern("(?<!\\[)\\[([\\w.]*)$").search(contents)
	if substitution: return choices(line, column, start + substitution.get_start(1), index.names("variable") + parameters, CodeEdit.KIND_MEMBER)
	var tag := pattern("(?<!\\{)\\{([/\\w]*)$").search(contents)
	if tag:
		var tags := TEXT_TAGS.duplicate()
		if native_profile and index.config != null and index.config.text_decorators != null:
			for name in Decorators.DEFAULTS:
				tags.append(name + ("}" if Decorators.DEFAULTS[name].is_empty() else " "))
				tags.append("/" + name + "}")
			tags.append_array(["decorate ", "/decorate}", "paragraph}"])
		return choices(line, column, start + tag.get_start(1), tags, CodeEdit.KIND_PLAIN_TEXT)
	if native_profile and index.config != null and index.config.text_decorators != null:
		var decorator := pattern("(?<!\\{)\\{([A-Za-z_][A-Za-z_0-9]*)\\s+([^{}]*)$").search(contents)
		if decorator:
			var key := decorator.get_string(1)
			var matching := pattern("(?:^|\\s)([A-Za-z_0-9]*)$").search(decorator.get_string(2))
			if matching:
				var at := start + decorator.get_start(2) + matching.get_start(1)
				if key in Decorators.DEFAULTS: return decorator_parameters(line, column, at, key)
				if key == "decorate":
					var presets: Array = index.config.text_decorators.presets.keys().map(func(name): return name + "}")
					return choices(line, column, at, presets, CodeEdit.KIND_MEMBER)
	var names := []
	var kind := CodeEdit.KIND_FILE_PATH
	var audio := pattern("(?:^\\s*(?:play|queue)\\s+(\\w+)\\s+|(?:music|sound)\\.play\\(\\s*)$").search(prefix)
	if audio:
		var channel := audio.get_string(1)
		if channel.is_empty(): channel = audio.get_string().get_slice(".", 0)
		names = index.paths("audio", contents, false, index.audio_categories(channel))
	elif pattern("^\\s*voice\\s+$").search(prefix): names = index.paths("audio", contents, false, ["voice"])
	elif native_profile and pattern("^\\s*scene\\s+(?:expression\\s+)?$").search(prefix): names = index.paths("image", contents, true, SCENE_IMAGES)
	elif pattern("^\\s*show\\s+expression\\s+$").search(prefix): names = index.paths("image", contents, true, STAGE_IMAGES)
	elif pattern("^\\s*image\\s+bg(?:\\s+.*?)?\\s*=\\s*$").search(prefix): names = index.paths("image", contents, false, ["backgrounds"])
	elif pattern("^\\s*image\\s+cg(?:\\s+.*?)?\\s*=\\s*$").search(prefix): names = index.paths("image", contents, false, ["cg"])
	elif pattern("\\b(?:idle|hover|background|foreground|window_background)(?:\\s*=\\s*|\\s+)$").search(prefix): names = index.paths("image", contents, false, ["gui"])
	elif pattern("(?:^\\s*image\\s+.*=\\s*|(?:Image|Frame)\\(\\s*)$").search(prefix): names = index.paths("image", contents)
	elif pattern("(?:font\\s*=\\s*|font\\s+)$").search(prefix): names = index.paths("font", contents)
	elif pattern("(?:media\\.cutscene\\(\\s*|Movie\\(.*play\\s*=\\s*)$").search(prefix): names = index.paths("video", contents)
	elif pattern("image\\s*=\\s*$").search(prefix):
		var categories := ["sprites", "images"] if pattern("Character\\s*\\([^)]*\\bimage\\s*=\\s*$").search(prefix) else []
		for key in index.names("image", categories):
			var image_tag := str(key).get_slice(" ", 0)
			if image_tag not in names: names.append(image_tag)
		kind = CodeEdit.KIND_CLASS
	elif pattern("(?:Jump|Call|Start)\\(\\s*$").search(prefix): names = index.names("label"); kind = CodeEdit.KIND_FUNCTION
	elif pattern("(?:Show|Hide|ShowMenu)\\(\\s*$").search(prefix): names = index.names("screen"); kind = CodeEdit.KIND_CLASS
	elif native_profile and pattern("(?<![\\w.])gallery\\.(?:is_unlocked|unlock|show)\\(\\s*$").search(prefix):
		names = index.names("cg")
		kind = CodeEdit.KIND_MEMBER
	var result := choices(line, column, start, names, kind)
	# Replace through the closing quote, retaining the delimiter itself. Escaped
	# quotes are part of the path; filenames may contain spaces and punctuation.
	var end := column
	var quote := line.substr(start - 1, 1)
	while end < line.length():
		if line[end] == "\\": end += 2; continue
		if line[end] == quote: break
		end += 1
	result.end = mini(end, line.length())
	for option in result.options:
		option.insert_text = str(option.insert_text).replace("\\", "\\\\").replace(quote, "\\" + quote)
	return result

func decorator_parameters(line: String, column: int, start: int, effect: String) -> Dictionary:
	var names: Array = Decorators.DEFAULTS[effect].keys().map(func(key): return key + "=")
	return choices(line, column, start, names, CodeEdit.KIND_MEMBER)

func token_choices(line: String, column: int, names: Array, kind: int, callable := false) -> Dictionary:
	var token := pattern("[\\w.]*$").search(line.left(column))
	return choices(line, column, token.get_start(), names, kind, false, callable)

func choices(line: String, column: int, start: int, names: Array, kind: int, multiword := false, callable := false) -> Dictionary:
	var prefix := line.substr(start, column - start)
	var end := column
	while end < line.length() and (line[end] == "." or line[end] == "_" or line[end].is_valid_unicode_identifier() or line[end].is_valid_int()): end += 1
	if multiword:
		for name in names:
			if line.substr(start).begins_with(str(name)) and start + str(name).length() > end: end = start + str(name).length()
	var options: Array[Dictionary] = []
	var seen := {}
	var query := prefix.to_lower()
	for name in names:
		var key := str(name)
		var filename_match := kind == CodeEdit.KIND_FILE_PATH and key.get_file().to_lower().begins_with(query)
		if seen.has(key) or not filename_match and not key.to_lower().begins_with(query): continue
		seen[key] = true
		options.append({"display_text": key, "insert_text": key, "kind": kind, "callable": callable})
	options.sort_custom(func(a, b): return a.display_text.naturalnocasecmp_to(b.display_text) < 0)
	return {"start": start, "end": end, "options": options}
