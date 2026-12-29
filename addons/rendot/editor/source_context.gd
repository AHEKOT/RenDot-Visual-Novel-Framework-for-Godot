@tool
extends RefCounted
## Maps editable statement fields back to the exact source spelling.

const Compiler = preload("res://addons/rendot/language/native_compiler.gd")
const Document = preload("res://addons/rendot/language/source_document.gd")
const Ranges = preload("res://addons/rendot/editor/source_ranges.gd")
const Decorators = preload("res://addons/rendot/extensions/text_decorators/syntax.gd")
const Substitution = preload("res://addons/rendot/language/text_substitution.gd")
const QUOTES := ["\"", "'", "\"\"\"", "'''"]
const WIDGET_ARGS := {"text": 1, "label": 1, "textbutton": 1, "add": 1, "grid": 2, "side": 1,
	"hotspot": 1, "hotbar": 1, "timer": 1, "key": 1, "on": 1}
const WIDGETS := ["vbox", "hbox", "grid", "vpgrid", "fixed", "side", "frame", "window", "text", "label",
	"textbutton", "button", "imagebutton", "hotspot", "bar", "vbar", "hotbar", "viewport", "null", "add", "input", "imagemap", "timer", "key", "on"]
const AUDIO_FIELDS := {"fadein": ["Fade in", "expression"], "fadeout": ["Fade out", "expression"], "volume": ["Volume", "expression"], "loop": ["Loop", "loop"], "noloop": ["Loop", "loop"]}
const STAGE_FIELDS := {"as": ["Tag", "name"], "at": ["Transforms", "transform"], "onlayer": ["Layer", "layer"], "zorder": ["Draw order", "expression"], "behind": ["Behind tags", "tags"], "with": ["Transition", "transition"]}
const LAYER_FIELDS := {"when": ["Condition", "expression"], "at": ["Transforms", "transform"], "prefix": ["Prefix", "expression"], "variant": ["Variant", "expression"], "default": ["Default", "default_token"], "auto": ["Discover assets", "auto_token"], "multiple": ["Multiple", "multiple_token"]}
const SERVICES := {
	"stage.show_layer_at": ["transform", "layer_arg", "boolean", "boolean"], "stage.show": ["image_arg", "transform", "layer_arg"], "stage.hide": ["tag", "layer_arg"],
	"stage.clear": ["layer_arg", "image_tag"], "stage.showing": ["image_arg", "layer_arg"], "stage.at_list": ["image_arg", "layer_arg"], "stage.attributes": ["tag", "layer_arg"],
	"stage.image_bounds": ["tag", "expression", "expression", "layer_arg"], "stage.placement": ["expression"], "media.image_size": ["image_file"],
	"stage.clear_attributes": ["tag", "layer_arg"], "stage.check_attributes": ["tag"], "stage.ordered_attributes": ["tag"],
	"stage.set_tag_attributes": ["image_arg", "layer_arg"], "stage.side_image": ["tag", "tag", "expression", "layer_arg"],
	"stage.set_zorder": ["layer_arg", "tag", "expression"], "stage.can_show": ["image_arg", "layer_arg", "tag"],
	"stage.has_image": ["image_arg"], "stage.registered_image": ["image_arg"], "stage.environment": ["environment", "boolean"], "world3d.layout": ["text"], "world3d.play": ["text"], "world3d.parallax": ["number", "number"],
	"flow.play": ["tag", "text"], "flow.set": ["tag", "expression"], "flow.reset": ["tag"],
	"stage.with_transition": ["transition", "boolean"],
	"stage.queue_transition": ["transition", "layer_arg", "boolean", "boolean", "expression"],
	"stage.queued_transition": ["layer_arg"], "stage.ongoing_transition": ["layer_arg"],
	"stage.transition": ["targeted_transition", "transition_target"], "story.input": ["text"],
	"stage.start_predict": ["image_arg"], "stage.stop_predict": ["image_arg"], "story.pause": ["expression"],
	"stage.flush_cache_file": ["image_arg"],
	"ui.start_predict_screen": ["quoted_screen"], "ui.stop_predict_screen": ["quoted_screen"],
	"story.menu": ["data_items"], "story.interact": ["interaction", "expression"], "story.choice": ["expression"],
	"story.call_replay": ["quoted_label", "expression"], "Replay": ["quoted_label", "expression"],
	"story.call_in_new_context": ["quoted_label"], "story.jump_out_of_context": ["quoted_label"],
	"story.has_label": ["quoted_label"], "story.seen_label": ["quoted_label"],
	"media.cutscene": ["video"], "audio.voice": ["voice", "voice_tag"],
	"sound.play": ["audio"], "music.play": ["audio"],
	"filters.enable": ["expression", "filter_effect", "filter_scope", "expression", "expression"],
	"filters.disable_block": ["filter_block"], "filters.enable_block": ["filter_block"],
	"gallery.unlock": ["cg"], "gallery.show": ["cg"], "ending.unlock": ["quoted_ending"], "ending.lock": ["quoted_ending"],
	"achievement.grant": ["achievement_id"], "achievement.clear": ["achievement_id"], "achievement.has": ["achievement_id"],
	"achievement.progress": ["achievement_id", "expression"], "achievement.get_progress": ["achievement_id"],
	"Image": ["image_file"], "Movie": ["video"], "Animation": ["image_file"], "LayeredImageProxy": ["image_arg"],
	"Swing": ["expression", "expression", "expression", "image_arg", "expression"],
	"Dissolve": ["expression"], "ImageDissolve": ["image_file", "expression"], "AlphaDissolve": ["image_arg", "expression"],
}
const KEYWORDS := {"screen": "quoted_screen", "channel": "quoted_channel", "tag": "quoted_tag", "layer": "layer_arg",
	"zorder": "expression", "at_list": "transform", "behind": "tags", "loop": "boolean",
	"interactive": "boolean", "nvl": "boolean", "target": "transition_target", "image": "image_tag", "image_layer": "quoted_layer",
	"voice_tag": "voice_tag", "kind": "character_kind", "font": "font", "who_font": "font", "what_font": "font", "play": "video",
	"color": "color", "who_color": "color", "what_color": "color", "effect": "filter_effect", "scope": "filter_scope"}

var source := ""
var position := 0
var relative := 0
var tokens: Array = []
var top: Array[int] = []
var levels: Array[int] = []
var result := {}
var mode := ""
var command := ""
var end := 0

static func analyze(editor: CodeEdit, rows: Array, selection: Vector4i) -> Dictionary:
	var query := new()
	return query.read(editor, rows, selection)

func read(editor: CodeEdit, rows: Array, selection: Vector4i) -> Dictionary:
	var line := selection.x if selection != Ranges.NONE else editor.get_caret_line()
	var column := selection.y if selection != Ranges.NONE else editor.get_caret_column()
	var selected := selection != Ranges.NONE
	var row_index := find_row(rows, line + 1)
	var physical := editor.get_line(line)
	var stripped := physical.strip_edges()
	var mark := editor.is_in_comment(line, column)
	if selected and ((row_index >= 0 and selection.z >= rows[row_index].end) or (row_index < 0 and selection.z > selection.x)):
		return {"kind": "range", "range": selection, "fields": [], "title": "Selected lines", "row": row_index}
	if row_index < 0 or mark >= 0:
		var target := Vector4i(line, physical.length() - physical.strip_edges(true, false).length(), line, physical.length())
		var kind := "blank" if stripped.is_empty() else "comment" if stripped.begins_with("#") or mark >= 0 else "unknown"
		if mark >= 0:
			var start := editor.get_delimiter_start_position(line, column)
			if start.y == line and start.x >= 0: target.y = start.x
		var type := "Comment" if kind == "comment" else "Source"
		var field := {"label": type, "type": "literal", "range": target, "raw": Ranges.value(editor, target)}
		return {"kind": kind, "range": target, "fields": [field], "primary": field, "title": type, "row": row_index}
	var row: Dictionary = rows[row_index]
	var first_line: int = row.line - 1
	source = Ranges.value(editor, Vector4i(first_line, 0, row.end - 1, editor.get_line(row.end - 1).length()))
	position = first_line
	relative = Ranges.offset(source, line - first_line, column)
	var parser := Compiler.Expr.new()
	tokens = parser.lex(source).filter(func(token): return token.text != "\\")
	if tokens.is_empty():
		var range_ := Vector4i(line, 0, line, physical.length())
		var raw := {"label": "Source", "type": "literal", "range": range_, "raw": physical}
		return {"kind": "unknown", "range": range_, "fields": [raw], "primary": raw,
			"title": "Source", "row": row_index, "incomplete": true, "error": parser.error}
	var depth := 0
	for i in tokens.size():
		var word: String = tokens[i].text
		if word in [")", "]", "}"]: depth = maxi(0, depth - 1)
		if depth == 0: top.append(i)
		levels.append(depth)
		if word in ["(", "[", "{"]: depth += 1
	mode = scope(rows, row_index)
	command = tokens[0].text
	end = tokens.size() - (1 if tokens[-1].text == ":" else 0)
	result = {"kind": "statement", "range": target(tokens[0].start, tokens[-1].end), "fields": [], "primary": {},
		"title": command.capitalize(), "command": command, "scope": mode, "row": row_index,
		"incomplete": row.get("incomplete", false) or not parser.error.is_empty(), "error": parser.error}
	classify()
	if result.fields.is_empty() and result.get("kind") != "text":
		if command not in ["pass", "else", "animation", "block", "parallel"]:
			add_span("Source", "literal", tokens[0].start, tokens[-1].end)
	var finish := Ranges.offset(source, selection.z - first_line, selection.w) if selected else relative
	result.primary = primary(result.fields, relative, finish, selected)
	return result

static func find_row(rows: Array, line: int) -> int:
	var low := 0
	var high := rows.size()
	while low < high:
		var mid := (low + high) >> 1
		if rows[mid].line <= line: low = mid + 1
		else: high = mid
	if low > 0 and rows[low - 1].end >= line: return low - 1
	return -1

static func scope(rows: Array, index: int) -> String:
	var indent: int = rows[index].indent
	var candidates: Array[String] = []
	for i in range(index - 1, -1, -1):
		var row: Dictionary = rows[i]
		if row.indent >= indent: continue
		indent = row.indent
		if not row.text.ends_with(":"): break
		var name: String = row.text.get_slice(" ", 0).trim_suffix(":")
		if candidates.size() == 0 and name == "menu": return "menu"
		candidates.append(name)
		match name:
			"style": return "style"
			"screen": return "screen"
			"layeredimage": return "layered"
			"show", "scene", "image", "transform", "parallel", "block", "on": return "atl"
			"initialize", "init": return "init"
			"label": return "story"
	return "top"

func target(start: int, finish: int) -> Vector4i:
	var span := Ranges.span(source, start, finish)
	return Vector4i(span.x + position, span.y, span.z + position, span.w)

func add_span(label: String, type: String, start: int, finish: int, before := "", after := "") -> Dictionary:
	var value := source.substr(start, finish - start)
	var field := {"label": label, "type": type, "range": target(start, finish), "raw": value, "start": start,
		"end": finish, "before": before, "after": after}
	result.fields.append(field)
	return field

func field(label: String, type: String, first: int, limit: int) -> Dictionary:
	if first < limit and first >= 0 and limit <= tokens.size():
		return add_span(label, type, tokens[first].start, tokens[limit - 1].end)
	return {}

func field_or_insert(label: String, type: String, first: int, limit: int, prefix: String, suffix := "") -> void:
	if not field(label, type, first, limit).is_empty(): return
	var at: int = tokens[mini(first, tokens.size()) - 1].end
	add_span(label, type, at, at, prefix, suffix)

func find(words: Array, first := 0, limit := -1) -> int:
	if limit < 0: limit = end
	for index in top:
		if index >= first and index < limit and tokens[index].text in words and (tokens[index].text == "." or index == 0 or tokens[index - 1].text != "."): return index
	return limit

func split_fields(first: int, limit: int, specs: Dictionary, boundary := -1) -> int:
	var cursor := find(specs.keys(), first, limit)
	var initial := cursor
	while cursor < limit:
		var word: String = tokens[cursor].text
		var next_clause := find(specs.keys(), cursor + 1, limit)
		var next := mini(next_clause, boundary) if boundary > cursor else next_clause
		var spec: Array = specs[word]
		if next == cursor + 1 and spec[1] in ["loop", "default_token", "auto_token", "multiple_token", "nointeract"]:
			field(spec[0], spec[1], cursor, next)
		elif next == cursor + 1:
			field_or_insert(spec[0], spec[1], cursor + 1, next, " ")
		else:
			var value := field(spec[0], spec[1], cursor + 1, next)
			value["remove"] = target(tokens[cursor].start, tokens[next - 1].end)
			var marker := {"label": value.label, "type": value.type, "range": value.range, "raw": value.raw,
				"start": tokens[cursor].start, "end": tokens[cursor].end, "alias": true, "remove": value.remove}
			result.fields.append(marker)
			if spec[1] in ["expression", "transition", "screen_transition", "window_transition", "transform"]:
				expression(cursor + 1, next, false, spec[1] != "expression")
		cursor = next_clause
	return initial

static func primary(fields: Array, start: int, finish: int, selection: bool) -> Dictionary:
	var result_: Dictionary = {}
	var best := 2147483647
	var tie := false
	for item in fields:
		if not item.has("start") or item.end == item.start: continue
		if start < item.start or finish > item.end: continue
		if selection and item.get("alias", false): continue
		var size: int = item.end - item.start
		if size < best:
			result_ = item
			best = size
			tie = false
		elif size == best and not result_.is_empty() and result_.range != item.range:
			tie = true
	return {} if tie else result_

func classify() -> void:
	if mode in ["atl", "layered", "style", "screen"]:
		nested()
		return
	if command.begins_with("ending") and tokens.size() >= 3 and tokens[1].text == ".":
		var dot := find(["."], 2)
		field("Ending", "ending", 2, dot)
		field("Action", "ending_action", dot + 1, end)
		result.title = "Ending"
		return
	match command:
		"label", "transform", "screen", "menu":
			var paren := find(["("], 1)
			field("Name", "identifier" if command in ["transform", "screen"] else "label_name", 1, paren)
			if paren < end: arguments(paren, closing(paren), command, command != "menu")
			elif command in ["label", "transform", "menu"]:
				var kind := "label_parameters" if command == "label" else "parameters" if command == "transform" else "label_args"
				field_or_insert("Parameters" if command != "menu" else "Arguments", kind, end, end, "(", ")")
			return
		"if", "elif", "while", "return":
			field_or_insert("Condition" if command != "return" else "Return value", "expression", 1, end, " ")
			if command == "return" and end > 1: result.fields.back()["remove"] = result.fields.back().range
			expression(1, end, false)
			return
		"else", "pass": return
		"initialize", "checkpoint":
			if command == "checkpoint": field("Checkpoint ID", "identifier", 1, mini(2, end))
			field_or_insert("Version" if command == "checkpoint" else "Priority", "integer", 2 if command == "checkpoint" else 1, end, " ")
			return
		"jump", "call":
			if end > 1 and tokens[1].text == "screen": screen_call()
			else: story_call()
			return
		"set", "define", "default":
			var assignment := find(["="] + Compiler.AUGMENT_OPERATORS.keys(), 1)
			var first := 1
			if command in ["define", "default"] and end > 2 and (tokens[1].get("value") is int or tokens[1].text == "-"):
				first = 3 if tokens[1].text == "-" else 2
				field("Priority", "integer", 1, first)
			if mode == "menu" and command == "set":
				result.title = "Menu set"
				field("Visited captions list", "variable", first, end)
			else:
				field("Name" if command != "set" else "Target", "state_target" if command == "set" else "path_name", first, assignment)
				if command == "set": field("Operator", "assignment", assignment, mini(assignment + 1, end))
				var kind := "audio" if command == "define" and first + 1 < assignment and tokens[first].text == "audio" else "expression"
				field("Value", kind, assignment + 1, end)
				if kind == "expression": expression(assignment + 1, end, false)
			return
		"invoke":
			var arrow := find(["->"], 1)
			expression(1, arrow, true)
			if arrow < end:
				field_or_insert("Result target", "state_target", arrow + 1, end, " ")
				if arrow + 1 < end: result.fields.back()["remove"] = target(tokens[arrow].start, tokens[end - 1].end)
			elif invocable_result(): field_or_insert("Result target", "state_target", end, end, " -> ")
			return
		"scene", "show", "hide":
			if end > 1 and tokens[1].text == "screen" and command != "scene": screen_call()
			else: stage()
			return
		"play", "queue", "stop", "voice":
			audio()
			return
		"with", "pause", "window", "nvl":
			if command in ["window", "nvl"]:
				field("Mode", command, 1, mini(2, end))
				if end < 2 or tokens[1].text not in ["auto", "clear"]:
					field_or_insert("Transition", "window_transition", 2, end, " ")
					if end > 2: result.fields.back()["remove"] = result.fields.back().range
			else:
				field_or_insert("Transition" if command == "with" else "Seconds", "transition" if command == "with" else "number", 1, end, " ")
				if command == "pause" and end > 1: result.fields.back()["remove"] = result.fields.back().range
				elif command == "with": expression(1, end, false, true)
			return
		"image", "layeredimage":
			var equals := find(["="], 1)
			field("Image name", "image_name", 1, equals)
			if equals < end:
				field("Displayable", "displayable", equals + 1, end)
				expression(equals + 1, end, false, true)
			return
		"init", "python", "$", "translate", "testcase", "testsuite":
			result.kind = "adaptation"
			result.title = "Source compatibility"
			return
		"style":
			var parent := find(["is"], 1)
			field("Style", "style_name", 1, parent)
			field_or_insert("Parent", "style_name", parent + 1 if parent < end else end, end, " is ")
			return
	dialogue()

func story_call() -> void:
	var dynamic: bool = end > 1 and tokens[1].text == "expression"
	var first := 2 if dynamic else 1
	var from_ := find(["from"], first)
	var args := find(["pass"] if dynamic else ["(", "pass"], first, from_)
	field_or_insert("Target", "expression" if dynamic else "label", first, args, " ")
	if dynamic: expression(first, args, false)
	if command == "call":
		var open := args
		if args < from_ and tokens[args].text == "pass": open += 1
		if open < from_ and tokens[open].text == "(":
			arguments(open, closing(open), "label")
		elif args == from_: field_or_insert("Arguments", "label_args", args, args, " pass (" if dynamic else "(", ")")
		if from_ < end:
			field_or_insert("Return label", "label_name", from_ + 1, end, " ")
			if from_ + 1 < end: result.fields.back()["remove"] = target(tokens[from_].start, tokens[end - 1].end)
		else: field_or_insert("Return label", "label_name", end, end, " from ")

func screen_call() -> void:
	result.title = command.capitalize() + " screen"
	var first := 2
	var with_ := split_fields(first, end, {"with": ["Transition", "screen_transition"]})
	var open := find(["("], first, with_)
	field_or_insert("Screen", "screen", first, open, " ")
	if open < with_: arguments(open, closing(open), "screen")
	elif command != "hide": field_or_insert("Arguments", "screen_args", open, open, "(", ")")
	if with_ == end: field_or_insert("Transition", "screen_transition", end, end, " with ")

func stage() -> void:
	var specs := STAGE_FIELDS.duplicate() if command != "hide" else {"onlayer": STAGE_FIELDS.onlayer, "with": STAGE_FIELDS.with}
	var last := split_fields(1, end, specs)
	var kind := "background" if command == "scene" else "tag" if command == "hide" else "image"
	if last > 2 and tokens[1].text == "text" and tokens[2].get("value") is String:
		text_field(2, "Card text")
		result.title = command.capitalize() + " text"
	elif last > 1 and tokens[1].text == "expression":
		field_or_insert("Image expression", "expression", 2, last, " ")
		expression(2, last, false)
	else:
		var image := field("Background" if command == "scene" else "Image or tag", kind, 1, last)
		if image.is_empty(): field_or_insert("Background" if command == "scene" else "Image or tag", kind, 1, last, " ")
		elif command == "scene": image["remove"] = image.range
	for clause: String in specs:
		if find([clause], 1) == end and (last > 1 or clause in ["onlayer", "with"]):
			var at := find(["with"], 1) if clause != "with" else end
			field_or_insert(specs[clause][0], specs[clause][1], at, at, " " + clause + " ")

func audio() -> void:
	if command == "voice":
		if end > 1 and tokens[1].text == "sustain":
			field("Voice", "voice_mode", 1, end)
			return
		var stop := split_fields(1, end, AUDIO_FIELDS)
		field_or_insert("Voice file", "voice", 1, stop, " ")
		return
	field_or_insert("Channel", "channel", 1, mini(2, end), " ")
	var limit := split_fields(2, end, AUDIO_FIELDS)
	if command != "stop" and end >= 2: field_or_insert("Audio", "audio", 2, limit, " ")
	for name in (["fadeout"] if command == "stop" else ["fadein", "fadeout", "volume"]):
		if find([name], 2) == end: field_or_insert(AUDIO_FIELDS[name][0], "expression", end, end, " " + name + " ")
	if command != "stop" and find(["loop", "noloop"], 2) == end:
		field_or_insert("Loop", "loop", end, end, " ")

func nested() -> void:
	if mode == "layered":
		if command in ["if", "elif"]:
			field("Condition", "expression", 1, end)
			expression(1, end, false)
			return
		if command in ["else", "pass"]: return
		var specs := LAYER_FIELDS.duplicate()
		for property in Compiler.ATL_PROPERTIES: specs[property] = [property.capitalize(), "expression"]
		if command in ["attribute", "group"]: field("Name", "identifier", 1, mini(end, 2))
		if specs.has(command):
			field_or_insert(specs[command][0], specs[command][1], 1, end, " ")
			return
		var first := 2 if command in ["attribute", "group"] else 1 if command in ["always", "image_format"] else 0
		var limit := split_fields(first, end, specs)
		if command != "group": field("Displayable" if command != "image_format" else "Image format", "layered_asset" if command != "image_format" else "expression", first, limit)
		return
	if mode == "atl":
		if command in ["pass", "parallel", "block", "animation"]: return
		if command in ["repeat", "time", "on"]:
			field_or_insert("Event" if command == "on" else "Count" if command == "repeat" else "Time", "atl_event" if command == "on" else "expression", 1, end, " ")
			return
		var specs := {}
		for property in Compiler.ATL_PROPERTIES: specs[property] = [property.capitalize(), "expression"]
		var first := split_fields(0, end, specs)
		for index in top:
			if index < end and tokens[index].text in specs: field("Property", "atl_property", index, index + 1)
		if command in Compiler.ATL_WARPERS:
			field("Curve", "atl_curve", 0, 1)
			field_or_insert("Duration", "expression", 1, first, " ")
		elif first > 0:
			var paren := find(["("], 0, first)
			field("Frame or transform", "atl_resource", 0, paren)
			if paren < first: arguments(paren, closing(paren), "transform")
		return
	if mode == "screen":
		screen_row()
	elif command in ["is", "variant"]:
		field("Parent" if command == "is" else "Variant", "style_name" if command == "is" else "expression", 1, end)
	elif command != "pass":
		property_fields(0)

func screen_row() -> void:
	match command:
		"if", "elif", "showif":
			field("Condition", "expression", 1, end)
			expression(1, end, false)
		"for":
			var separator := find(["in"], 1)
			field("Iterator", "identifier", 1, separator)
			field("Iterable", "expression", separator + 1, end)
			expression(separator + 1, end, false)
		"use":
			var open := find(["("], 1)
			field("Screen", "screen", 1, open)
			if open < end: arguments(open, closing(open), "screen")
		"default":
			var equals := find(["="], 1)
			field("Local variable", "identifier", 1, equals)
			field("Default value", "expression", equals + 1, end)
			expression(equals + 1, end, false)
		"$", "python":
			result.kind = "adaptation"
		"pass", "else", "transclude":
			pass
		_:
			var widget := 1 if command == "has" else 0
			if widget < end and tokens[widget].text in WIDGETS:
				field("Widget", "screen_element", widget, widget + 1)
				var name: String = tokens[widget].text
				var start := widget + 1
				var parser := Compiler.Expr.new()
				parser.tokens = tokens.slice(0, end)
				parser.cursor = start
				for argument in range(WIDGET_ARGS.get(name, 0)):
					if parser.cursor >= end: break
					var first := parser.cursor
					parser.expression(0)
					var last := parser.cursor
					if last == first: break
					if last == first + 1 and tokens[first].get("value") is String and name in ["text", "label"]:
						text_field(first, "Text")
					else:
						field("Argument %d" % (argument + 1), "displayable" if name == "add" else "expression", first, last)
						expression(first, last, false)
					start = last
				property_fields(start)
			else:
				property_fields(0)

func property_fields(first: int) -> void:
	var parser := Compiler.Expr.new()
	parser.tokens = tokens.slice(0, end)
	parser.cursor = first
	while parser.cursor < end and parser.error.is_empty():
		var at := parser.cursor
		var key := parser.take()
		field("Property", "style_property", at, at + 1)
		if parser.cursor == end:
			field_or_insert(key.capitalize(), KEYWORDS.get(key, "expression"), end, end, " ")
			break
		parser.expression(0)
		var type: String = KEYWORDS.get(key, "style_name" if key == "style" else "expression")
		field(key.capitalize(), type, at + 1, parser.cursor)
		if type == "expression": expression(at + 1, parser.cursor, false)

func dialogue() -> void:
	if mode not in ["story", "menu"]: return
	var body := 0
	while body < end and (tokens[body].kind == "name" or tokens[body].text in ["-", "@"]): body += 1
	if body == 0 and end > 1 and tokens[0].get("value") is String:
		var candidate := 1
		while candidate < end and (tokens[candidate].kind == "name" or tokens[candidate].text in ["-", "@"]):
			if tokens[candidate].text in ["id", "decorate", "with", "nointeract", "if"]: break
			candidate += 1
		if candidate < end and tokens[candidate].get("value") is String: body = candidate
	if body >= end or not tokens[body].get("value") is String: return
	if body == 0 and mode == "menu" and tokens[-1].text == ":":
		result.title = "Menu choice"
		text_field(body, "Choice label")
		var guard_ := find(["if"], 1)
		if end > 1 and tokens[1].text == "(": arguments(1, closing(1), "choice")
		else: field_or_insert("Choice arguments", "label_args", 1, 1, "(", ")")
		if guard_ < end:
			var condition := field("Condition", "expression", guard_ + 1, end)
			if not condition.is_empty(): condition["remove"] = target(tokens[guard_].start, tokens[end - 1].end)
			expression(guard_ + 1, end, false)
		else: field_or_insert("Condition", "expression", end, end, " if ")
		return
	result.title = "Menu caption" if mode == "menu" else "Narration" if body == 0 else "Extend dialogue" if command == "extend" else "Dialogue"
	if body > 0 and command != "extend":
		field("Character", "character", 0, 1)
		var at := find(["@"], 1, body)
		field_or_insert("Appearance", "dialogue_attributes", 1, at, " ")
		if at > 1: result.fields.back()["remove"] = result.fields.back().range
		field_or_insert("This Line", "dialogue_attributes", at + 1 if at < body else body, body, " @ ")
		if at + 1 < body: result.fields.back()["remove"] = target(tokens[at].start, tokens[body - 1].end)
	elif body == 0:
		var insertion := add_span("Character", "character", tokens[0].start, tokens[0].start, "", " ")
		insertion["at_start"] = true
	text_field(body, "Text")
	var specs := {"id": ["Dialogue ID", "identifier"], "decorate": ["Line effect", "decorator"]}
	if mode != "menu": specs["nointeract"] = ["Reading", "nointeract"]
	specs["with"] = ["Transition", "transition"]
	var group_at := -1
	var group := {}
	for i in top:
		if i <= body or tokens[i].text != "(": continue
		if i != body + 1 and tokens[i - 1].text != "nointeract" and (i < 2 or tokens[i - 2].text != "id"): continue
		var found := Document.say_multiple(tokens, i)
		if found.has("count"):
			group_at = i
			group = found
			break
	split_fields(body + 1, end, specs, group_at)
	for word: String in specs:
		if find([word], body + 1) == end:
			var at := find(["with"], body + 1) if word != "with" else end
			field_or_insert(specs[word][0], specs[word][1], at, at, " " if word == "nointeract" else " " + word + " ")
	var nointeract := find(["nointeract"], body + 1)
	if mode != "menu" and command != "extend" and nointeract == end:
		if group_at >= 0:
			var count_field := field("Multiple dialogue", "multiple_dialogue", group_at + 3, group_at + 4)
			count_field["remove"] = target(tokens[group_at].start, tokens[group.end - 1].end)
		else:
			field_or_insert("Multiple dialogue", "multiple_dialogue", body + 1, body + 1, " (multiple=", ")")

func text_field(index: int, label: String) -> void:
	var token: Dictionary = tokens[index]
	var start: int = token.start
	if source[start].to_lower() in ["r", "u"]: start += 1
	var quote: String = source[start]
	if source.substr(start, 3) in QUOTES: quote = source.substr(start, 3)
	var value := add_span(label, "text", start + quote.length(), maxi(start + quote.length(), token.end - quote.length()))
	value["quote"] = quote
	value["raw_string"] = source[token.start].to_lower() == "r"
	var inner: String = value.raw
	var decoded := decode_text(inner, value.raw_string)
	var escaped: String = decoded.text.replace("{{", "  ")
	var open: Array[Dictionary] = []
	for matched in Decorators.tags.search_all(escaped):
		var field_ := add_span("Text tag", "text_tag", value.start + decoded.positions[matched.get_start()], value.start + decoded.positions[matched.get_end()])
		field_["raw_string"] = value.raw_string
		field_["quote"] = quote
		var header := Decorators.tag_header.search(matched.get_string(1))
		if header == null: continue
		var tag := header.get_string(1)
		if tag.begins_with("/"):
			for i in range(open.size() - 1, -1, -1):
				if open[i].tag != tag.substr(1): continue
				field_["mate"] = open[i].range
				open[i]["mate"] = field_.range
				open.remove_at(i)
				break
		else:
			field_["tag"] = tag
			open.append(field_)
	var substitutions := interpolation_ranges(inner, value.raw_string)
	for substitution: Dictionary in substitutions.fields:
		var interpolation := add_span("Interpolation", "interpolation", value.start + substitution.start, value.start + substitution.end)
		interpolation["raw_string"] = value.raw_string
		interpolation["quote"] = quote

static func decode_text(source_: String, raw: bool) -> Dictionary:
	var parser := Compiler.Expr.new()
	var text := ""
	var positions := PackedInt32Array([0])
	var i := 0
	while i < source_.length():
		if not raw and source_[i] == "\\" and i + 1 < source_.length():
			var escape := parser.string_escape(source_, i, false)
			text += escape.text
			i = escape.end
			if escape.text.is_empty(): positions[-1] = i
			else:
				for character in escape.text.length(): positions.append(i)
		else:
			text += source_[i]
			i += 1
			positions.append(i)
	return {"text": text, "positions": positions}

static func interpolation_ranges(source_: String, raw: bool) -> Dictionary:
	var decoded := decode_text(source_, raw)
	var parser := Substitution.new()
	var ranges := parser.fields(decoded.text)
	for item: Dictionary in ranges:
		item.start = decoded.positions[item.start]
		item.end = decoded.positions[item.end]
	return {"fields": ranges, "error": parser.error}

func closing(open: int) -> int:
	for i in range(open + 1, end):
		if levels[i] == levels[open] and tokens[i].text == ")": return i
	return end

func arguments(open: int, close: int, subject: String, declaration := false) -> void:
	var first := open + 1
	var ordinal := 0
	var depth: int = levels[open] + 1
	for i in range(first, close + 1):
		if i < close and (tokens[i].text != "," or levels[i] != depth): continue
		if first < i:
			var key := ""
			var value := first
			if first + 1 < i and tokens[first + 1].text == "=":
				key = tokens[first].text
				field("Parameter" if declaration else "Argument name", "identifier", first, first + 1)
				value = first + 2
			elif declaration:
				if tokens[first].text in ["*", "**"] and first + 1 < i:
					field("Parameter", "identifier", first + 1, i)
				elif tokens[first].text in ["/", "*"]:
					field("Parameter separator", "parameter_separator", first, i)
				else:
					field("Parameter", "identifier", first, i)
				first = i + 1
				ordinal += 1
				continue
			var signature: Array = SERVICES.get(subject, [])
			var kind: String = signature[ordinal] if key.is_empty() and ordinal < signature.size() else "expression"
			if not declaration and (subject == "Character" or SERVICES.has(subject) or subject == "menu"):
				kind = KEYWORDS.get(key, kind)
			field(key.capitalize() if not key.is_empty() else "Argument %d" % (ordinal + 1), kind, value, i)
			if kind == "expression": expression(value, i, false)
		first = i + 1
		ordinal += 1
	var at: int = tokens[close].start if close < tokens.size() else tokens[-1].end
	var prefix := ", " if close > open + 1 and tokens[close - 1].text != "," else ""
	var entry := add_span("Add argument" if not declaration else "Add parameter", "argument", at, at, prefix)
	entry["subject"] = subject
	entry["sequence"] = ("label_parameters" if subject == "label" else "parameters") if declaration else ("label_args" if subject in ["label", "menu", "choice"] else "service_args")

func expression(first: int, limit: int, invoke: bool, calls_only := false) -> void:
	var i := first
	while i < limit:
		var token: Dictionary = tokens[i]
		if token.kind == "name":
			var stop := i + 1
			while stop + 1 < limit and tokens[stop].text == "." and tokens[stop + 1].kind == "name": stop += 2
			var name := source.substr(token.start, int(tokens[stop - 1].end) - int(token.start))
			if stop < limit and tokens[stop].text == "(":
				field("Service" if invoke and i == first else "Function", "service", i, stop)
				var close := mini(closing(stop), limit)
				arguments(stop, close, name)
				i = close + 1
				continue
			if calls_only:
				i = stop
				continue
			if name not in ["if", "else", "in", "not", "and", "or", "is"]:
				field("Reference", "variable", i, stop)
			else: field("Operator", "expression", i, stop)
			i = stop
			continue
		if calls_only:
			i += 1
			continue
		if token.kind == "literal": field("Value", "expression", i, i + 1)
		elif token.text not in ["(", ")", "[", "]", "{", "}", ",", ":"]: field("Operator", "expression", i, i + 1)
		i += 1

func invocable_result() -> bool:
	var open := find(["("], 1)
	if open <= 1 or open >= end: return false
	var name: String = source.substr(tokens[1].start, int(tokens[open - 1].end) - int(tokens[1].start))
	return name not in preload("res://addons/rendot/extensions/vnccs_flow/state.gd").NAMES + ["story.exit", "story.jump_out_of_context", "story.reset_all_contexts", "stage.environment", "stage.transition", "world3d.play", "world3d.parallax", "world3d.layout"] and not name.begins_with("filters.") and not name.begins_with("gallery.")
