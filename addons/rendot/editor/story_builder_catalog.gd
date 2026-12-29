@tool
extends RefCounted

const Compiler = preload("res://addons/rendot/language/native_compiler.gd")
const Document = preload("res://addons/rendot/language/source_document.gd")

static func field(key: String, label: String, kind := "expression", value := "") -> Dictionary:
	return {"key": key, "label": label, "kind": kind, "value": value, "optional": false, "before": "", "after": ""}

static func optional(key: String, label: String, kind: String, before := " ", after := "") -> Dictionary:
	var result := field(key, label, kind)
	result.merge({"optional": true, "before": before, "after": after}, true)
	return result

static func entry(title: String, scope: String, template: String, fields: Array = [], body := "") -> Dictionary:
	if not body.is_empty():
		fields = fields + [field("body", "Body", "block", body)]
		template += "\n{body}"
	return {"title": title, "scope": scope, "template": template, "fields": fields}

static func sections() -> Dictionary:
	var transition := optional("transition", "Transition", "transition", " with ")
	var layer := optional("layer", "Layer", "layer", " onlayer ")
	var stage := [
		optional("tag", "Tag", "name", " as "),
		optional("transforms", "Transforms", "transform", " at "),
		layer,
		optional("priority", "Draw order", "expression", " zorder "),
		optional("behind", "Behind tags", "tags", " behind "),
		transition,
		optional("atl", "Inline ATL", "block", ":\n"),
	]
	var appearance := optional("appearance", "Appearance attributes", "image_attributes")
	var dialogue_attributes := [optional("attrs", "Attributes", "dialogue_attributes"),
		optional("temporary", "Temporary attributes", "dialogue_attributes", " @ ")]
	var say := [
		field("text", "Text", "dialogue"),
		optional("id", "Dialogue ID", "name", " id "),
		optional("wait", "Reading", "nointeract"),
		optional("effects", "Text decorators", "decorator", " decorate "),
		transition,
	]
	var stage_tail := "{tag}{transforms}{layer}{priority}{behind}{transition}{atl}"
	var audio := [
		field("channel", "Channel", "channel"),
		field("audio", "Audio", "audio"),
		optional("fadein", "Fade in", "expression", " fadein "),
		optional("fadeout", "Fade out", "expression", " fadeout "),
		optional("volume", "Volume", "expression", " volume "),
		optional("loop", "Loop", "loop"),
	]
	var args := optional("args", "Arguments", "expression", "(", ")")
	var screen_args := optional("args", "Arguments", "screen_args", "(", ")")
	var screen_transition := optional("transition", "Transition", "screen_transition", " with ")
	var screen := field("screen", "Screen", "screen")
	var at := optional("at", "Transforms", "transform", " at ")
	var when := optional("when", "Attribute condition", "expression", " when ")
	return {
		"Story": [
			entry("Label", "top", "label {name}{params}:", [field("name", "Name", "label_name"), optional("params", "Parameters", "expression", "(", ")")], "pass"),
			entry("Narration", "story", "{text}{id}{wait}{effects}{transition}", say),
			entry("Dialogue", "story", "{speaker}{attrs}{temporary} {text}{id}{wait}{effects}{transition}", [
				field("speaker", "Character or quoted name", "character"),
			] + dialogue_attributes + say),
			entry("Extend dialogue", "story", "extend {text}{id}{wait}{effects}{transition}", say),
			entry("Menu", "story", "menu{name}{args}:", [
				optional("name", "Menu label", "label_name"), optional("args", "Menu arguments", "menu_args", " (", ")"),
			], "\"Choice\":\n    pass"),
			entry("Menu caption", "menu", "{speaker}{attrs}{temporary}{separator}{text}{id}{effects}{transition}", [optional("speaker", "Character or quoted name", "character", "")] + dialogue_attributes + say.filter(func(item): return item.key != "wait")),
			entry("Menu choice", "menu", "{text}{args}{condition}:", [
				field("text", "Caption", "dialogue"), args, optional("condition", "Condition", "expression", " if "),
			], "pass"),
			entry("Menu set", "menu", "set {target}", [field("target", "Visited captions list", "variable")]),
			entry("If", "shared", "if {condition}:", [field("condition", "Condition")], "pass"),
			entry("Else if", "branch", "elif {condition}:", [field("condition", "Condition")], "pass"),
			entry("Else", "branch", "else:", [], "pass"),
			entry("Jump", "story", "jump {target}", [field("target", "Label or expression", "label")]),
			entry("Call", "story", "call {target}{args}{from}", [
				field("target", "Label or expression", "label"), optional("args", "Arguments", "label_args", "(", ")"), optional("from", "Return label", "name", " from "),
			]),
			entry("Return", "story", "return{value}", [optional("value", "Return value", "expression")]),
			entry("Pause", "story", "pause{seconds}", [optional("seconds", "Seconds", "number")]),
			entry("Checkpoint", "story", "checkpoint {name} {version}:", [
				field("name", "Unique ID", "name"), field("version", "Version", "positive", "1"),
			], "pause"),
			entry("Pass", "shared", "pass"),
			entry("Comment", "any", "# {text}", [field("text", "Comment", "literal")]),
		],
		"Stage": [
			entry("Scene", "story", "scene{image}{appearance}" + stage_tail, [optional("image", "Background", "background"), transition, appearance] + stage.filter(func(spec): return spec.key != "transition")),
			entry("Show", "story", "show {image}{appearance}" + stage_tail, [field("image", "Image or actor", "image"), appearance] + stage),
			entry("Show text", "story", "show text {text}" + stage_tail, [field("text", "Text", "dialogue")] + stage),
			entry("Hide", "story", "hide {tag}{layer}{transition}", [field("tag", "Tag", "tag"), layer, transition]),
			entry("Transition", "story", "with {transition}", [field("transition", "Transition", "transition", "dissolve")]),
			entry("Environment", "story", "invoke stage.environment({scene}{interactive})", [
				field("scene", "Environment or None", "environment"), optional("interactive", "Interactive", "boolean", ", interactive="),
			]),
			entry("Targeted transition", "story", "invoke stage.transition({transition}{target})", [
				field("transition", "Transition", "targeted_transition", "dissolve"), optional("target", "Target", "transition_target", ", target="),
			]),
		],
		"Audio and video": [
			entry("Play", "story", "play {channel} {audio}{fadein}{fadeout}{volume}{loop}", audio),
			entry("Queue", "story", "queue {channel} {audio}{fadein}{fadeout}{volume}{loop}", audio),
			entry("Stop", "story", "stop {channel}{fadeout}", [field("channel", "Channel", "channel"), optional("fadeout", "Fade out", "expression", " fadeout ")]),
			entry("Voice", "story", "voice {audio}", [field("audio", "Voice file or expression", "voice")]),
			entry("Voice sustain", "story", "voice sustain"),
			entry("Voice with tag", "story", "invoke audio.voice({audio}{tag})", [
				field("audio", "Voice file", "voice"), optional("tag", "Voice tag", "voice_tag", ", tag="),
			]),
			entry("Cutscene", "story", "invoke media.cutscene({video})", [field("video", "Video", "video")]),
		],
		"Screens and windows": [
			entry("Show screen", "story", "show screen {screen}{args}{transition}", [screen, screen_args, screen_transition]),
			entry("Hide screen", "story", "hide screen {screen}{transition}", [screen, screen_transition]),
			entry("Call screen", "story", "call screen {screen}{args}{transition}", [screen, screen_args, screen_transition]),
			entry("Dialogue window", "story", "window {action}{transition}", [
				field("action", "Action", "window", "show"), optional("transition", "Transition", "window_transition"),
			]),
			entry("NVL page", "story", "nvl {action}{transition}", [
				field("action", "Action", "nvl", "clear"), optional("transition", "Transition", "window_transition"),
			]),
		],
		"Declarations": [
			entry("Define", "declaration", "define{priority} {name} = {value}", [
				optional("priority", "Priority", "integer"), field("name", "Name", "path_name"), field("value", "Value"),
			]),
			entry("Character", "declaration", "define{priority} {name} = Character({display}{model}{tag}{voice}{style})", [
				optional("priority", "Priority", "integer"), field("name", "Alias", "name"), field("display", "Display name or None", "string_or_none"),
				optional("model", "Inherit / dialogue mode", "character_kind", ", kind="),
				optional("tag", "Image tag", "image_tag", ", image="), optional("voice", "Voice tag", "quoted", ", voice_tag="),
				optional("style", "Additional Character arguments", "character_args", ", "),
			]),
			entry("Audio alias", "declaration", "define audio.{name} = {audio}", [field("name", "Alias", "name"), field("audio", "Audio", "audio")]),
			entry("Named transition", "declaration", "define {name} = {transition}", [field("name", "Name", "name"), field("transition", "Transition", "transition", "Dissolve(0.5)")]),
			entry("Default", "declaration", "default{priority} {name} = {value}", [
				optional("priority", "Priority", "integer"), field("name", "Variable or persistent path", "path_name"), field("value", "Initial value"),
			]),
			entry("Initialize", "top", "initialize {priority}:", [field("priority", "Priority", "integer", "0")], "pass"),
			entry("Image", "declaration", "image {name} = {value}", [field("name", "Image name", "image_name"), field("value", "Image file or displayable", "displayable")]),
			entry("Animated image", "declaration", "image {name}:", [field("name", "Image name", "image_name")], "alpha 1.0"),
			entry("Layered image", "declaration", "layeredimage {name}:", [field("name", "Image name", "image_name")], "pass"),
			entry("Transform", "declaration", "transform {name}{params}:", [
				field("name", "Name", "name"), optional("params", "Parameters", "expression", "(", ")"),
			], "alpha 1.0"),
			entry("Style", "declaration", "style {name}{parent}:", [
				field("name", "Name", "name"), optional("parent", "Parent", "name", " is "),
			], "color \"#ffffff\""),
			entry("Style property", "style", "{property} {value}", [field("property", "Property", "style_property"), field("value", "Value")]),
			entry("Style variant", "style", "variant {value}", [field("value", "Variant", "quoted")]),
		],
		"Layered image parts": [
			entry("Always", "layered_root", "always {asset}{when}{at}{properties}", [
				field("asset", "Image", "layered_asset"), when, at, optional("properties", "Static properties", "expression"),
			]),
			entry("Attribute", "layered", "attribute {name}{default}{variant}{asset}{when}{at}{properties}", [
				field("name", "Attribute", "name"), optional("default", "Default", "default_token"),
				optional("variant", "Variant", "name", " variant "), optional("asset", "Image or null", "layered_asset"),
				when, at, optional("properties", "Static properties", "expression"),
			]),
			entry("Group", "layered_root", "group {name}{multiple}{auto}{prefix}{variant}{when}{at}{properties}:", [
				field("name", "Group", "name"), optional("multiple", "Multiple attributes", "multiple_token"), optional("auto", "Automatic attributes", "auto_token"),
				optional("prefix", "Prefix", "name", " prefix "), optional("variant", "Variant", "name", " variant "),
				when, at, optional("properties", "Static properties", "expression"),
			], "pass"),
			entry("Image format", "layered_root", "image_format {format}", [field("format", "Image format", "quoted")]),
			entry("Conditional image", "layered_root", "if {condition}:\n    {image}{when}{at}{properties}", [
				field("condition", "Condition"), field("image", "Image or null", "layered_asset"), when, at,
				optional("properties", "Static properties", "expression"),
			]),
			entry("Conditional image branch", "layered_branch", "elif {condition}:\n    {image}{when}{at}{properties}", [
				field("condition", "Condition"), field("image", "Image or null", "layered_asset"), when, at,
				optional("properties", "Static properties", "expression"),
			]),
			entry("Fallback image", "layered_branch", "else:\n    {image}{when}{at}{properties}", [
				field("image", "Image or null", "layered_asset"), when, at, optional("properties", "Static properties", "expression"),
			]),
		],
		"Animation (ATL)": [
			entry("Property", "atl", "{property} {value}", [field("property", "Property", "atl_property", "alpha"), field("value", "Value", "expression", "1.0")]),
			entry("Interpolate", "atl", "{curve} {seconds} {property} {value}{properties}", [
				field("curve", "Curve", "curve", "linear"), field("seconds", "Duration"), field("property", "Property", "atl_property", "alpha"),
				field("value", "Value"), optional("properties", "More property/value pairs", "expression"),
			]),
			entry("ATL pause", "atl", "pause {seconds}", [field("seconds", "Duration")]),
			entry("ATL time", "atl", "time {seconds}", [field("seconds", "Time")]),
			entry("Repeat", "atl", "repeat{count}", [optional("count", "Count (blank repeats indefinitely)", "expression")]),
			entry("Block", "atl", "block:", [], "pause 0.5"),
			entry("Parallel block", "atl", "parallel:", [], "pause 0.5"),
			entry("On show", "atl", "on show:", [], "alpha 1.0"),
			entry("Frame", "atl", "{image}", [field("image", "Frame image", "image_file")]),
			entry("Include transform", "atl", "{transform}{args}", [field("transform", "Transform", "transform"), optional("args", "Arguments", "transform_args", "(", ")")]),
			entry("Animation timebase", "atl_start", "animation"),
			entry("Separate ATL groups", "atl", "pass"),
		],
		"State and services": [
			entry("Set", "shared", "set {target} {operator} {value}", [
				field("target", "State path", "variable"), field("operator", "Operator", "assignment", "="), field("value", "Value"),
			]),
			entry("Invoke", "shared", "invoke {service}({args}){result}", [
				field("service", "Service", "service"), optional("args", "Arguments", "service_args", ""), optional("result", "Result target", "variable", " -> "),
			]),
			entry("Text input", "story", "invoke story.input({prompt}{default}{allow}{exclude}{length}{width}{screen}{mask}{copy}{args}){result}", [
				field("prompt", "Prompt", "dialogue"), optional("default", "Initial text", "quoted", ", default="),
				optional("allow", "Allowed characters", "quoted", ", allow="), optional("exclude", "Excluded characters", "quoted", ", exclude="),
				optional("length", "Maximum length", "integer", ", length="), optional("width", "Pixel width", "integer", ", pixel_width="),
				optional("screen", "Input screen", "quoted_screen", ", screen="), optional("mask", "Mask", "quoted", ", mask="),
				optional("copy", "Copy/paste", "boolean", ", copypaste="), optional("args", "Additional show_* arguments", "input_args", ", "),
				optional("result", "Result target", "variable", " -> "),
			]),
			entry("Menu from data", "story", "invoke story.menu({items}{screen}{type}{args}{kwargs}){result}", [
				field("items", "Options or expression", "data_items", '[("Choice", "choice")]'),
				optional("screen", "Choice screen", "quoted_screen", ", screen="), optional("type", "Mode", "menu_type", ", type="),
				optional("args", "Screen positional arguments", "expression", ", args="), optional("kwargs", "Screen named arguments", "expression", ", kwargs="),
				optional("result", "Result target", "variable", " -> "),
			]),
			entry("Native interaction", "story", "invoke story.interact({name}, {payload}){result}", [
				field("name", "Interaction", "interaction"), field("payload", "Payload", "expression", "{}"),
				optional("result", "Result target", "variable", " -> "),
			]),
			entry("Exit story", "story", "invoke story.exit({value})", [optional("value", "Return value", "expression", "")]),
		],
	}

static func extension_sections(config: Resource) -> Array:
	var entries: Array = []
	if config == null: return entries
	if not config.ending_ids.is_empty():
		entries.append(entry("Ending", "story", "ending.{id}.{action}", [
			field("id", "Ending", "ending"), field("action", "Action", "ending_action", "unlock"),
		]))
	if config.achievements != null:
		entries.append(entry("Achievement", "story", "invoke achievement.{action}({args})", [
			field("action", "Command", "achievement_action", "grant"), optional("args", "Achievement and arguments", "achievement_arguments", ""),
		]))
	if config.cg_gallery != null:
		entries.append(entry("CG gallery", "story", "invoke gallery.{action}({id})", [
			field("action", "Command", "gallery_action", "open"), optional("id", "CG entry", "cg", ""),
		]))
	return entries

static var placeholder := RegEx.create_from_string("\\{([a-z_]+)\\}")

static func render(item: Dictionary, values: Dictionary) -> Dictionary:
	var formatted := {}
	var error := ""
	for spec in item.fields:
		var value: String = values.get(spec.key, spec.value)
		if spec.kind not in ["dialogue", "quoted", "literal"]: value = value.strip_edges()
		if spec.kind == "label" and spec.key == "target" and item.title == "Call" and value.begins_with("expression ") and not str(values.get("args", "")).strip_edges().is_empty():
			value += " pass "
		var problem := field_error(spec, value)
		if error.is_empty() and not problem.is_empty(): error = problem
		formatted[spec.key] = format_field(spec, value)
	if item.title in ["Dialogue window", "NVL page"] and values.get("action", "") in ["auto", "clear"]:
		formatted.transition = ""
	if item.title == "Menu caption": formatted.separator = " " if not formatted.speaker.is_empty() else ""
	if item.title == "Scene" and formatted.image.is_empty() and ["tag", "transforms", "priority", "behind", "atl"].any(func(key): return not formatted[key].is_empty()):
		error = "Choose a background to use image placement or animation."
	if item.title == "CG gallery" and values.get("action", "") == "open": formatted.id = ""
	if item.title == "CG gallery" and values.get("action", "") in ["unlock", "show"] and formatted.id.is_empty():
		error = "Choose a CG entry."
	if item.title == "Achievement" and values.get("action", "") in ["show", "sync"]: formatted.args = ""
	if item.title == "Achievement" and values.get("action", "") not in ["show", "sync"] and formatted.args.is_empty():
		error = "Enter an achievement and any required arguments."
	var text: String = item.template
	var code := ""
	var start := 0
	for match_field in placeholder.search_all(text):
		code += text.substr(start, match_field.get_start() - start) + formatted[match_field.get_string(1)]
		start = match_field.get_end()
	return {"code": code + text.substr(start), "error": error}

static func field_error(spec: Dictionary, value: String) -> String:
	if value.is_empty(): return "" if spec.optional else "Enter %s." % spec.label.to_lower()
	var valid := true
	match spec.kind:
		"name", "tag", "style_property": valid = value.is_valid_identifier()
		"path_name": valid = Array(value.split(".")).all(func(part): return part.is_valid_identifier())
		"label_name": valid = Document.label_header.search("label " + value + ":") != null and not value.contains("(")
		"image_name": valid = not value.is_empty() and Array(value.split(" ", false)).all(func(part): return part.is_valid_identifier() or part.is_valid_int())
		"integer": valid = value.is_valid_int()
		"positive": valid = value.is_valid_int() and value == str(value.to_int()) and value.to_int() > 0 and value.length() <= 9
		"number": valid = value.is_valid_float() and is_finite(value.to_float()) and value.to_float() >= 0
		"dialogue_attributes", "image_attributes":
			for token in value.replace("\t", " ").split(" ", false):
				var name := token.trim_prefix("-")
				if not name.is_valid_identifier() and not (spec.kind == "image_attributes" and name.is_valid_int()):
					return "Enter space-separated appearance attributes."
		"screen_args", "transform_args", "service_args", "input_args", "character_args", "menu_args", "achievement_arguments":
			var parser := Compiler.Expr.new()
			parser.parse("arguments(" + value + ")")
			if not parser.error.is_empty(): return "Complete the arguments before inserting."
		"label_args":
			if Compiler.split_expressions(value).any(func(part): return part.ends_with("=")): return "Complete the arguments before inserting."
	return "" if valid else "Check %s." % spec.label.to_lower()

static func format_field(spec: Dictionary, value: String) -> String:
	if value.is_empty(): return ""
	match spec.kind:
		"dialogue", "quoted": value = JSON.stringify(value)
		"string_or_none": value = "None" if value == "None" else JSON.stringify(value)
		"block": value = "    " + value.replace("\n", "\n    ")
		"literal": value = value.replace("\n", "\n# ")
	return spec.before + value + spec.after
