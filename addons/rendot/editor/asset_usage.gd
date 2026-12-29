@tool
extends RefCounted
## Classifies literal resource references from parsed syntax without running game code.
const Catalog = preload("res://addons/rendot/runtime/asset_catalog.gd")
const Expressions = preload("res://addons/rendot/language/expressions.gd")
var program := {}
var uses := {}
var local_values := {}
var automatic_parts: Array = []
var shown_images := {}

func analyze(compiled: Dictionary) -> void:
	program = compiled
	uses = {}
	automatic_parts = []
	shown_images = {}
	var families := {}
	var family_roles := {}
	var character_tags := []
	for definition in program.get("definitions", {}).values():
		if definition.get("type") != "Call" or Expressions.new().call_name(definition.func) != "Character": continue
		for keyword in definition.get("keywords", []):
			if keyword.arg == "image" and literal(keyword.value) is String: character_tags.append(literal(keyword.value))
	for name in program.get("images", {}):
		var tag: String = str(name).get_slice(" ", 0)
		families.get_or_add(tag, []).append(name)
		if tag.to_lower() in ["bg", "background", "cg"]: record_expression({"type": "Constant", "value": name}, "cg" if tag.to_lower() == "cg" else "backgrounds")
		elif tag in character_tags or tag == "side" and str(name).get_slice(" ", 1) in character_tags: record_expression({"type": "Constant", "value": name}, "sprites")
		for part in program.images[name].get("parts", []):
			for branch in part.get("conditions", [part]): record_expression(branch.image, "backgrounds" if tag.to_lower() in ["bg", "background"] else "sprites")
		for pattern in program.images[name].get("auto_patterns", []): automatic_parts.append({"pattern": pattern, "category": "backgrounds" if tag.to_lower() in ["bg", "background"] else "sprites"})
	for op in program.get("instructions", []):
		if op.get("op") in ["show", "scene"] and op.get("image") is String:
			var category := "backgrounds" if op.op == "scene" else "sprites"
			record_expression({"type": "Constant", "value": op.image}, category)
			if op.op == "show" and not op.image.is_empty():
				var name: String = op.image.replace("\t", " ")
				shown_images[name] = true
				var boundary := name.find(" ")
				while boundary >= 0:
					shown_images[name.left(boundary)] = true
					boundary = name.find(" ", boundary + 1)
			var tag: String = str(op.image).get_slice(" ", 0)
			var visited: Dictionary = family_roles.get_or_add(category, {})
			if not visited.has(tag):
				visited[tag] = true
				for name in families.get(tag, []): record_expression({"type": "Constant", "value": name}, category)
		if op.get("audio") is Dictionary:
			var channel = literal(op.audio.get("channel", {}))
			if channel is String: record_expression(op.audio.get("file", {}), "music" if channel == "music" else "sounds")
	for definitions in program.get("screens", {}).values():
		local_values = {}
		collect_locals(definitions)
		walk(definitions)
	local_values = {}
	for style in program.get("styles", {}).values():
		for key in style.get("properties", {}):
			if key == "background" or key.ends_with("_background"): record_expression(style.properties[key], "gui")
			if key in ["hover_sound", "activate_sound"]: record_expression(style.properties[key], "sounds")
	walk(program.get("native_initialization", []))
	walk(program.get("instructions", []))

func collect_locals(value, depth := 0) -> void:
	if depth > 64: return
	if value is Array:
		for item in value: collect_locals(item, depth + 1)
	elif value is Dictionary:
		if value.get("type") == "Assign":
			for target in value.get("targets", []):
				if target.get("type") == "Name": local_values.get_or_add(target.id, []).append(value.value)
		elif value.get("type") == "SLDefault": local_values.get_or_add(value.variable, []).append(value.value)
		for item in value.values(): collect_locals(item, depth + 1)

func walk(value, depth := 0) -> void:
	if depth > 64: return
	if value is Array:
		for item in value: walk(item, depth + 1)
	elif value is Dictionary:
		if value.get("type") == "SLDisplayable":
			if value.get("widget") == "add":
				for arg in value.get("args", []): record_expression(arg, "gui")
			for key in value.get("properties", {}):
				if key in ["idle", "hover", "selected_idle", "selected_hover", "insensitive", "background"]: record_expression(value.properties[key], "gui")
				if key in ["hover_sound", "activate_sound"]: record_expression(value.properties[key], "sounds")
		if value.get("type") == "Call":
			var name := Expressions.new().call_name(value.func)
			var arguments: Array = value.get("args", [])
			var voice_call: bool = preload("res://addons/rendot/language/native_api.gd").canonical_name(name) == "audio.voice"
			var voice_reference: bool = name == "Function" and not arguments.is_empty() and preload("res://addons/rendot/language/native_api.gd").canonical_name(Expressions.new().call_name(arguments[0])) == "audio.voice"
			if voice_call or voice_reference or name == "PlayCharacterVoice":
				var index := 1 if voice_reference or name == "PlayCharacterVoice" else 0
				var filename: Dictionary = arguments[index] if arguments.size() > index else {}
				for keyword in value.get("keywords", []):
					if keyword.arg == ("sample" if name == "PlayCharacterVoice" else "filename"): filename = keyword.value
				record_expression(filename, "sounds")
			elif name in ["renpy.play", "audio.play_effect"]:
				if not arguments.is_empty(): record_expression(arguments[0], "sounds")
				for keyword in value.get("keywords", []):
					if keyword.arg == "filename": record_expression(keyword.value, "sounds")
			elif name in ["Play", "Queue"] and arguments.size() >= 2:
				var channel = literal(arguments[0])
				if channel is String: record_expression(arguments[1], "music" if channel == "music" else "sounds")
			elif name in ["renpy.music.play", "music.play", "renpy.sound.play", "sound.play", "renpy.music.queue", "music.queue", "renpy.sound.queue", "sound.queue"] and not arguments.is_empty():
				var channel := "music" if "music" in name else "sound"
				for keyword in value.get("keywords", []):
					if keyword.arg == "channel" and literal(keyword.value) is String: channel = literal(keyword.value)
				record_expression(arguments[0], "music" if channel == "music" else "sounds")
		for item in value.values(): walk(item, depth + 1)

func literal(node):
	if not node is Dictionary: return null
	if node.get("type") == "Constant": return node.get("value")
	if node.get("type") not in ["Name", "Attribute"]: return null
	var name := Expressions.new().call_name(node)
	var definition: Dictionary = program.get("definitions", {}).get(name, {})
	return definition.get("value") if definition.get("type") == "Constant" else null

func record_expression(expression, category: String, depth := 0) -> void:
	if depth > 16: return
	if expression is Dictionary and expression.get("type") == "Name" and local_values.has(expression.id):
		for candidate in local_values[expression.id]: record_expression(candidate, category, depth + 1)
		return
	var text = literal(expression)
	if text is String:
		if category in ["music", "sounds"] and text.begins_with("<"):
			text = preload("res://addons/rendot/runtime/audio_clip.gd").parse(text).get("file", "")
		if program.get("images", {}).has(text):
			record_expression(program.images[text].get("expression", {}), category, depth + 1)
			var animation: Dictionary = program.images[text].get("frame_animation", {})
			for clip in [animation] + animation.get("parallel_clips", []):
				for frame in clip.get("frames", []): record_expression({"type": "Constant", "value": frame}, category, depth + 1)
		elif text.get_extension().to_lower() in ["png", "jpg", "jpeg", "webp", "svg", "bmp", "ogg", "wav", "mp3", "flac", "opus", "m4a", "aac", "aiff", "aif", "wma"]:
			var categories: Array = uses.get_or_add(text.to_lower(), [])
			if category not in categories: categories.append(category)
		return
	if expression is Dictionary:
		for item in expression.values(): record_expression(item, category, depth + 1)
	elif expression is Array:
		for item in expression: record_expression(item, category, depth + 1)

func roles(path: String) -> Array:
	var result := []
	var directories: Array = program.get("image_directories", ["images"])
	if directories.any(func(directory): return path.begins_with(directory + "/")):
		var name := path.get_file().get_basename().to_lower().get_slice("@", 0)
		for part in automatic_parts:
			if name.begins_with(part.pattern) and name.trim_prefix(part.pattern).is_valid_identifier() and part.category not in result: result.append(part.category)
	for alias in Catalog.aliases(path, directories):
		for category in uses.get(str(alias).to_lower(), []):
			if category not in result: result.append(category)
	return result

static func relative_target(category: String, source: String) -> String:
	var parts := source.split("/")
	var roots: Array = {"backgrounds": ["images", "bg", "backgrounds", "background"], "sprites": ["images", "sprites", "characters"], "cg": ["images", "cg"], "gui": ["images", "gui"], "images": ["images"], "music": ["audio", "music", "bgm"], "sounds": ["audio", "sounds", "sound"], "audio": ["audio"], "fonts": ["fonts", "font"], "video": ["video", "videos", "movies"]}.get(category, [])
	while parts.size() > 1 and parts[0].to_lower() in roots: parts.remove_at(0)
	return "/".join(parts)
