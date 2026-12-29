@tool
extends RefCounted
## Native compiler for Ren'Py-style source. Unknown syntax is retained as a
## diagnostic with provenance, never accepted as an executable no-op.
const Flow = preload("res://addons/rendot/extensions/vnccs_flow/state.gd")
const Expr = preload("res://addons/rendot/language/expression_parser.gd")
const Document = preload("res://addons/rendot/language/source_document.gd")
const Expressions = preload("res://addons/rendot/language/expressions.gd")
const ScreenServices = preload("res://addons/rendot/presentation/screen_services.gd")
const PresentationCalls = preload("res://addons/rendot/presentation/file_actions.gd")
const ExitActions = preload("res://addons/rendot/runtime/exit_actions.gd")
const TextReveal = preload("res://addons/rendot/presentation/text_reveal.gd")
const ReadingSettings = preload("res://addons/rendot/runtime/reading_settings.gd")
const Initialization = preload("res://addons/rendot/language/initialization.gd")
const WorldState = preload("res://addons/rendot/runtime/world_state.gd")
const CallContracts = preload("res://addons/rendot/language/call_contracts.gd")
const NativeAPI = preload("res://addons/rendot/language/native_api.gd")
const StoryMethod = preload("res://addons/rendot/runtime/story_method.gd")
const LabelAddresses = preload("res://addons/rendot/language/label_addresses.gd")
const Endings = preload("res://addons/rendot/extensions/endings/ending_progress.gd")
const Achievements = preload("res://addons/rendot/extensions/achievements/achievements.gd")
const CGGallery = preload("res://addons/rendot/extensions/gallery/gallery.gd")
const DecoratorSyntax = preload("res://addons/rendot/extensions/text_decorators/syntax.gd")
var authoring_profile := "renpy-source-v1"
const MENU_TRANSITIONS := ["enter_transition", "exit_transition", "intra_transition", "after_load_transition", "end_game_transition", "game_main_transition", "end_splash_transition", "enter_replay_transition", "exit_replay_transition"]
const LABEL_KEYWORDS := ["False", "None", "True", "and", "as", "assert", "async", "await", "break", "class", "continue", "def", "del", "elif", "else", "except", "finally", "for", "from", "global", "if", "import", "in", "is", "lambda", "nonlocal", "not", "or", "pass", "raise", "return", "try", "while", "with", "yield"]
const AUGMENT_OPERATORS := {"+=": "Add", "-=": "Sub", "*=": "Mult", "/=": "Div", "//=": "FloorDiv", "%=": "Mod", "**=": "Pow"}
const ATL_WARPERS := preload("res://addons/rendot/presentation/atl.gd").CURVES
const ATL_PROPERTIES := ["perspective", "gl_depth", "zzoom", "zpos", "alpha", "blur", "zoom", "xzoom", "yzoom", "rotate", "pos", "xpos", "ypos", "anchor", "xanchor", "yanchor", "align", "xalign", "yalign", "offset", "xoffset", "yoffset", "size", "xsize", "ysize", "xysize", "crop", "xcenter", "ycenter", "xycenter", "around", "alignaround", "angle", "radius", "rotate_pad", "subpixel", "nearest", "xtile", "ytile", "xpan", "ypan", "fit", "additive"]
const SCREEN_PROPERTIES := ["id", "style", "style_prefix", "area", "first_spacing", "first_indent", "rest_indent", "newline_indent", "justify", "underline", "strikethrough", "vertical", "antialias", "focus_mask", "focus_rect", "action", "hovered", "unhovered", "sensitive", "changed", "value", "default", "repeat", "at", "background", "foreground", "idle", "hover", "auto", "ground", "hover_sound", "activate_sound", "size", "xsize", "ysize", "xysize", "width", "height", "min_width", "min_height", "minimum", "maximum", "xminimum", "yminimum", "xmaximum", "ymaximum", "xfill", "yfill", "align", "xalign", "yalign", "pos", "xpos", "ypos", "anchor", "xanchor", "yanchor", "xcenter", "ycenter", "xycenter", "offset", "xoffset", "yoffset", "padding", "left_padding", "right_padding", "top_padding", "bottom_padding", "margin", "left_margin", "right_margin", "top_margin", "bottom_margin", "spacing", "xspacing", "yspacing", "cols", "rows", "transpose", "child_size", "scrollbars", "side_spacing", "draggable", "mousewheel", "arrowkeys", "edgescroll", "xinitial", "yinitial", "color", "font", "bold", "italic", "outlines", "line_spacing", "line_leading", "text_align", "layout", "slow_cps", "slow_cps_multiplier", "slow_abortable", "alpha", "zoom", "xzoom", "yzoom", "rotate", "crop", "subpixel", "box_reverse", "alternate", "keysym", "alternate_keysym", "capture", "default_focus", "textalign", "xpadding", "ypadding", "tooltip", "xmargin", "ymargin", "hover_underline", "substitute", "xfit", "yfit", "language", "adjust_spacing", "predict", "unscrollable", "left_bar", "right_bar", "top_bar", "bottom_bar", "base_bar", "thumb", "pagekeys", "key_events", "adjustment", "xadjustment", "yadjustment", "range", "bar_vertical", "bar_invert", "bar_resizing", "fore_bar", "aft_bar", "fore_gutter", "aft_gutter", "left_gutter", "right_gutter", "top_gutter", "bottom_gutter", "thumb_align", "thumb_offset", "thumb_shadow"]
var program: Dictionary
var issues: Array = []
var rows: Array = []
var cursor := 0
var file := ""
var line := 1
var pending_calls: Array = []
var pending_links: Array = []
var interface_effects := []
var current_label := ""
var checkpoint_ids := {}
var dialogue_ids := {}
var extract_translations := false
var translation_messages: Array[PackedStringArray] = []
var choice_lines := {}
var branch_headers := {}
var init_offset := 0
var init_priority := 0
var in_init := false
var init_guards: Array = []
var init_origin := {}
var source_origins := {}
var property_conflicts: Array = []
var story_methods := {}
var button_actions := {}
var record_schemas := {}
var function_signatures := {}
var math_calls := {}
var math_modules := {}
var ending_ids: PackedStringArray
var achievement_catalog: Achievements.Catalog
var cg_catalog
var text_decorators: Resource
static var ending_command := RegEx.create_from_string("^ending\\.([A-Za-z_][A-Za-z_0-9]*)\\.([A-Za-z_][A-Za-z_0-9]*)$")
static var ending_condition := RegEx.create_from_string("^(\\s*(?:not\\s+)?)ending\\.([A-Za-z_][A-Za-z_0-9]*)(\\s*)$")

func compile(sources: Dictionary, native_calls: PackedStringArray = [], origins: Dictionary = {}, profile := "renpy-source-v1", automatic_images: PackedStringArray = [], methods: Dictionary = {}, catalog_records: Array = [], catalog_endings: PackedStringArray = [], decorator_settings: Resource = null, achievements: Achievements.Catalog = null, cg_gallery = null, parsed_sources: Dictionary = {}) -> Dictionary:
	return compile_sources(sources, {
		"native_calls": native_calls, "origins": origins, "profile": profile, "automatic_images": automatic_images,
		"methods": methods, "catalog_records": catalog_records, "catalog_endings": catalog_endings,
		"decorator_settings": decorator_settings, "achievements": achievements,
		"cg_gallery": cg_gallery, "parsed_sources": parsed_sources,
	})

func compile_sources(sources: Dictionary, options: Dictionary) -> Dictionary:
	var profile: String = options.get("profile", "renpy-source-v1")
	var native_calls: PackedStringArray = options.get("native_calls", PackedStringArray())
	var origins: Dictionary = options.get("origins", {})
	var automatic_images: PackedStringArray = options.get("automatic_images", PackedStringArray())
	var methods: Dictionary = options.get("methods", {})
	var catalog_records: Array = options.get("catalog_records", [])
	var catalog_endings: PackedStringArray = options.get("catalog_endings", PackedStringArray())
	var decorator_settings: Resource = options.get("decorator_settings")
	var achievements: Achievements.Catalog = options.get("achievements")
	var cg_gallery = options.get("cg_gallery")
	var parsed_sources: Dictionary = options.get("parsed_sources", {})
	authoring_profile = profile
	story_methods = methods
	button_actions = options.get("button_actions", {}) if profile == "renpy-source-v1" else {}
	record_schemas = options.get("record_schemas", {})
	function_signatures = options.get("function_signatures", {})
	math_calls = options.get("math_calls", {})
	math_modules = {}
	for name in math_calls:
		if name.contains("."): math_modules[name.get_slice(".", 0)] = true
	ending_ids = catalog_endings if profile == "rendot-v1" else PackedStringArray()
	achievement_catalog = achievements if profile == "rendot-v1" else null
	cg_catalog = cg_gallery if profile == "rendot-v1" else null
	text_decorators = decorator_settings if profile == "rendot-v1" else null
	issues = []
	property_conflicts = []
	source_origins = origins
	pending_calls = []
	pending_links = []
	interface_effects = []
	dialogue_ids = {}
	# Per-run collections may still be referenced by a previous build result.
	translation_messages = []
	choice_lines = {}
	branch_headers = {}
	current_label = ""
	checkpoint_ids = {}
	rows = []
	cursor = 0
	file = ""
	line = 1
	init_priority = 0
	init_offset = 0
	in_init = false
	init_origin = {}
	init_guards = []
	program = {"version": 2, "authoring_profile": profile, "path": "scripts", "source_root": "scripts", "source_hashes": {}, "instructions": [], "labels": {}, "label_lines": {}, "characters": {}, "defaults": {}, "definitions": {}, "default_expressions": {}, "screens": {}, "literal_names": {}, "transforms": {}, "images": {}, "styles": {}, "expressions": {}, "errors": [], "initialization_adapters": [], "native_initialization": [], "native_defaults": [], "lessons": [], "examples": {}}
	program["label_overrides"] = {}
	if cg_catalog is Dictionary and cg_catalog.has("entries"): program["cg_gallery"] = cg_catalog
	program["stage_order_version"] = 1
	if not automatic_images.is_empty(): program["automatic_images"] = Array(automatic_images)
	if not story_methods.is_empty(): program["story_method_contract"] = StoryMethod.fingerprint(story_methods)
	for record in catalog_records:
		file = record.file
		line = record.line
		if record.name == "persistent": issue(NativeAPI.PERSISTENT_ROOT_ERROR, "persistent-root")
		audit_expression(record.value)
		var defaults: bool = record.kind == "default"
		program["native_defaults" if defaults else "native_initialization"].append(record)
		program["default_expressions" if defaults else "definitions"][record.name] = record.value
	for path in sources:
		file = path
		current_label = ""
		init_offset = 0
		in_init = false
		init_guards = []
		var source: String = sources[path]
		program.source_hashes[path] = source.sha256_text()
		if authoring_profile != "rendot-v1": rows = Document.story_rows(preload("res://addons/rendot/language/import_initializers.gd").variants(source))
		elif parsed_sources.has(path): rows = parsed_sources[path]
		else: rows = Document.story_rows(source)
		cursor = 0
		block(0, true)
		emit("return", {"value": Expr.constant(null)})
	program.native_initialization.sort_custom(Initialization.earlier)
	program.native_defaults.sort_custom(Initialization.earlier)
	program.styles = {}
	program.screens = {}
	# Rebuild in initialization order. A copy must never see a later declaration.
	if program.native_initialization.any(func(record): return record.kind in ["image_copy", "copy_images"]):
		program.images.clear()
	for record in program.native_initialization:
		match record.kind:
			"define": program.definitions[record.name] = record.value
			"image": program.images[record.name] = record.value
			"copy_images": copy_images(record, automatic_images)
			"image_copy":
				if program.images.has(record.source): program.images[record.name] = program.images[record.source]
				else: issue("ImageCopy needs an earlier image declaration: " + record.source, "image-copy", "error", record.file, record.line)
			"transform": program.transforms[record.name] = record.value
			"screen": program.screens.get_or_add(record.name, []).append(record.value)
			"style":
				var current: Dictionary = program.styles.get_or_add(record.name, {"parent": null, "properties": {}})
				if record.value.get("variant") != null: continue
				if record.value.parent != null: current.parent = record.value.parent
				current.properties.merge(record.value.properties, true)
	resolve_text_images(automatic_images)
	resolve_layered_images(automatic_images)
	preload("res://addons/rendot/editor/image_import_pass.gd").new().resolve(program, issue)
	for record in program.native_initialization + program.native_defaults:
		var setting := str(record.name) if record.kind in ["define", "default"] else Expressions.new().call_name(record.target) if record.kind == "set" else ""
		if setting in ExitActions.SETTINGS or ReadingSettings.handles(setting) or setting in ["config.speaking_attribute", "config.afm_voice_delay", "config.menu_include_disabled", "preferences.wait_voice", "preferences.voice_sustain"]:
			var node: Dictionary = record.value
			if node.get("type") == "Constant" or node.get("type") == "UnaryOp" and node.get("operand", {}).get("type") == "Constant":
				var evaluator := Expressions.new(); var value = evaluator.eval_node(node, {})
				if setting in ExitActions.SETTINGS:
					var problem := ExitActions.setting_error(setting, value)
					if not problem.is_empty(): issue(problem, "configuration", "error", record.file, record.line)
				elif ReadingSettings.handles(setting):
					var problem := ReadingSettings.error(setting, value)
					if not problem.is_empty(): issue(problem, "configuration", "error", record.file, record.line)
				elif setting == "config.speaking_attribute":
					if not evaluator.error.is_empty() or value != null and (not value is String or not value.is_valid_identifier()): issue("config.speaking_attribute requires a single attribute or None.", "configuration", "error", record.file, record.line)
				elif setting == "config.afm_voice_delay":
					if not evaluator.error.is_empty() or not (value is int or value is float) or not is_finite(float(value)) or value < 0: issue("Auto-forward voice delay must be a finite nonnegative number.", "configuration", "error", record.file, record.line)
				elif not evaluator.error.is_empty() or not value is bool: issue("Setting requires a Boolean value: " + setting, "configuration", "error", record.file, record.line)
		if record.kind == "default": continue
		var gallery_target := Expressions.new().call_name(record.target) if record.kind == "invoke" and not record.target.is_empty() else setting
		if gallery_target.count(".") == 1:
			var album: Dictionary = program.definitions.get(gallery_target.get_slice(".", 0), {})
			if album.get("type") == "Call" and Expressions.new().call_name(album.func) == "Gallery":
				var field := gallery_target.get_slice(".", 1)
				var expression: Dictionary = record.call if record.kind == "invoke" else record.value
				if field in Expressions.Gallery.TRANSITIONS:
					interface_effects.append({"value": expression, "code": "gallery-transition", "file": record.file, "line": record.line})
				elif field not in Expressions.Gallery.PROPERTIES:
					issue("Gallery property requires a native adapter: " + gallery_target, "gallery-property", "error", record.file, record.line)
				elif expression.get("type") in ["Constant", "UnaryOp"]:
					var literal := Expressions.new()
					var value = literal.eval_node(expression, {})
					if literal.error.is_empty():
						var problem := Expressions.Gallery.property_error(field, value)
						if not problem.is_empty(): issue(problem, "gallery-property", "error", record.file, record.line)
		if setting == "config.label_overrides":
			var mapping := LabelAddresses.literal(record.value)
			var mapping_error: String = mapping.get("error", "")
			if mapping_error.is_empty(): mapping_error = LabelAddresses.map_error(mapping.value, program.labels)
			if record.has("guards"): mapping_error = "Label overrides require an unconditional literal declaration."
			if not mapping_error.is_empty(): issue(mapping_error, "label-overrides", "error", record.file, record.line)
			else: program.label_overrides = mapping.value.duplicate()
		if record.kind != "define": continue
		if record.name == "config.hyperlink_protocol" and (record.value.get("type") != "Constant" or record.value.get("value") not in ["jump", "call", "call_in_new_context", "show", "showmenu"] or record.has("guards")):
			issue("Hyperlink defaults require an unconditional supported literal protocol.", "hyperlink-protocol", "error", record.file, record.line)
		if str(record.name).trim_prefix("config.") in MENU_TRANSITIONS:
			interface_effects.append({"value": record.value, "code": "menu-transition", "file": record.file, "line": record.line})
	for effect in interface_effects:
		var expression: Dictionary = effect.value
		var visited := {}
		while expression.get("type") == "Name" and program.definitions.has(expression.id) and not visited.has(expression.id):
			visited[expression.id] = true
			expression = program.definitions[expression.id]
		if expression.get("type") == "Constant" and expression.value == null: continue
		if expression.get("type") == "Name" and expression.id in ["dissolve", "fade", "swing"] + CallContracts.Geometry.CROP + CallContracts.Geometry.PUSH: continue
		if expression.get("type") == "Call" and Expressions.new().call_name(expression.func) in ["Dissolve", "Fade", "Swing", "CropMove", "PushMove"]: continue
		issue("Screen and menu transitions support None, Dissolve, Fade, Swing, CropMove and PushMove.", effect.code, "error", effect.file, effect.line)
	for link in pending_links:
		if not str(link.target).contains(":") and not preload("res://addons/rendot/language/text_substitution.gd").new().fields(str(link.target)).is_empty(): continue
		var protocol: String = str(link.target).get_slice(":", 0) if str(link.target).contains(":") else str(program.definitions.get("config.hyperlink_protocol", {}).get("value", "call_in_new_context"))
		if protocol == "call_in_new_context":
			var destination: String = str(link.target).trim_prefix("call_in_new_context:")
			if LabelAddresses.address(program.labels, program.label_overrides, destination) < 0:
				issue("Unknown context link label: " + destination, "hyperlink-context", "error", link.file, link.line)
	if program.definitions.get("config.check_conflicting_properties", {}).get("value", false):
		for conflict in property_conflicts: issue(conflict.message, "property-conflict", "error", conflict.file, conflict.line)
	for call in pending_calls:
		if math_calls.has(call.name):
			var problem := preload("res://addons/rendot/runtime/math_functions.gd").argument_error(math_calls[call.name], call.count, call.keywords)
			if not problem.is_empty(): issue(problem, "math-arguments", "error", call.file, call.line)
			continue
		if not ending_ids.is_empty() and call.name in Endings.CALLS: continue
		if achievement_catalog != null and (call.name in Achievements.COMMANDS or call.name in Achievements.QUERIES): continue
		if cg_catalog != null and (call.name in CGGallery.COMMANDS or call.name == CGGallery.QUERY): continue
		var definition: Dictionary = program.definitions.get(call.name, {})
		if not definition.is_empty() and definition.get("type") in ["Attribute", "Name"]:
			var service := NativeAPI.canonical_name(Expressions.new().call_name(definition))
			if service in NativeAPI.SUSPENDING or cg_catalog != null and service == CGGallery.SHOW:
				issue("Indirect suspending calls require a direct scenario invocation: " + service, "indirect-suspension", "error", call.file, call.line)
				continue
		var owner := str(call.name).get_slice(".", 0)
		if str(call.name).count(".") == 1 and str(call.name).get_slice(".", 1) in Expressions.MusicRoom.METHODS and program.definitions.get(owner, {}).get("type") == "Call" and Expressions.new().call_name(program.definitions[owner].func) == "MusicRoom":
			var problem := Expressions.MusicRoom.shape_error(str(call.name).get_slice(".", 1), call.count, call.keywords)
			if not problem.is_empty(): issue(problem, "music-room", "error", call.file, call.line)
			continue
		if str(call.name).count(".") == 1 and str(call.name).get_slice(".", 1) in Expressions.Gallery.NAVIGATION and (call.get("gallery_parameter", false) or program.definitions.get(owner, {}).get("type") == "Call" and Expressions.new().call_name(program.definitions[owner].func) == "Gallery"):
			var problem := Expressions.Gallery.action_error(str(call.name).get_slice(".", 1), call.count, call.keywords)
			if not problem.is_empty(): issue(problem, "gallery-action", "error", call.file, call.line)
			continue
		if str(call.name).get_slice(".", 1) in Expressions.Gallery.METHODS and program.definitions.get(owner, {}).get("type") == "Call" and Expressions.new().call_name(program.definitions[owner].func) == "Gallery": continue
		if call.name not in native_calls and not program.transforms.has(call.name) and not program.screens.has(call.name) and not program.definitions.has(call.name):
			issue("Function requires a native adapter: " + call.name, "python-call", "error", call.file, call.line)
	var check_instruction_contract := not issues.any(func(item): return item.severity == "error")
	var instruction_count: int = program.instructions.size()
	# Captions may exchange positions with the menu, so index final addresses.
	program.dialogue_ids = {}
	for index in instruction_count:
		var op: Dictionary = program.instructions[index]
		if op.op == "say" and op.get("identifier") is String:
			program.dialogue_ids[op.identifier] = {"address": index, "explicit": dialogue_ids.get(op.identifier, false)}
		if check_instruction_contract:
			var contract_error := preload("res://addons/rendot/runtime/story_instruction.gd").contract_error(op, instruction_count)
			if not contract_error.is_empty(): issue(contract_error, "instruction-contract", "error", op.file, op.line)
		if op.op in ["jump", "call"] and op.target.type == "Constant":
			var target = op.target.value
			if target is String and target.begins_with("."): target = op.get("global_label", "") + target
			if LabelAddresses.address(program.labels, program.get("label_overrides", {}), target) < 0: issue("Unknown label: " + str(target), "label", "error", op.file, op.line)
	if LabelAddresses.address(program.labels, program.get("label_overrides", {}), "start") < 0: issue("Missing label start.", "entry", "error", "", 1)
	# Continuations and initialized label maps also determine save identity.
	if not record_schemas.is_empty(): program["record_factory_hash"] = JSON.stringify(record_schemas, "", true, true).sha256_text()
	program.hash = fingerprint(program)
	for item in issues:
		if item.severity == "error": program.errors.append("%s:%d: %s" % [item.file, item.line, item.message])
	return {"program": program, "issues": issues}

static func fingerprint(compiled: Dictionary) -> String:
	return preload("res://addons/rendot/runtime/story_program.gd").fingerprint(compiled)

func issue(message: String, code := "syntax", severity := "error", source_file := "", source_line := -1) -> void:
	issues.append({"file": file if source_file.is_empty() else source_file, "line": line if source_line < 0 else source_line, "code": code, "severity": severity, "message": message})

func expr(source: String, allow_exit := false, allow_proxy := false, branch_condition := false) -> Dictionary:
	if branch_condition and source.strip_edges().is_empty():
		issue("Expected a condition before ':'.", "expression")
		return Expr.constant(null)
	var parser := Expr.new()
	var result := parser.parse(source)
	if not parser.error.is_empty(): issue(parser.error + " Expression: " + source, "expression")
	else:
		audit_expression(result, allow_exit, allow_proxy)
		if branch_condition and has_suspending_call(result):
			issue("Branch conditions cannot suspend. Invoke the service before the condition.", "native-suspension")
		# Branches use the AST directly. Keep their old cache keys for existing story slots.
		if branch_condition and not ending_ids.is_empty():
			var ending := ending_condition.search(source)
			if ending: source = ending.get_string(1) + Endings.QUERY + "(" + JSON.stringify(ending.get_string(2)) + ")" + ending.get_string(3)
		program.expressions[source] = result
	return result

func character_expression(source: String) -> void:
	var expression := expr(source)
	if has_suspending_call(expression):
		issue("Character expressions cannot suspend dialogue.", "character-option")

func audit_story_method(name: String, node: Dictionary, direct_invoke: bool) -> void:
	var signature: Dictionary = story_methods[name]
	if signature.command and not direct_invoke:
		issue(name + " requires a live scenario invoke statement.", "story-method")
	var keywords := {}
	for keyword in node.keywords:
		if keywords.has(keyword.arg): issue(name + ": Argument supplied twice: " + keyword.arg, "call-arguments")
		keywords[keyword.arg] = keyword.value
	var bound := StoryMethod.arguments(signature, node.args, keywords, false)
	if bound.has("error"): issue(name + ": " + bound.error, "call-arguments")
	else:
		for i in signature.args.size():
			var parameter: Dictionary = signature.args[i]
			var argument: Dictionary = node.args[i] if i < node.args.size() else keywords.get(parameter.name, {})
			if argument.get("type") == "Constant" and not StoryMethod.accepts(parameter.type, argument.value):
				issue("%s: %s requires %s." % [name, parameter.name, type_string(parameter.type)], "call-arguments")
	for argument in node.args: audit_expression(argument)
	for keyword in node.keywords: audit_expression(keyword.value)

func audit_binding(node, story_target := false) -> void:
	if node is Dictionary:
		if program.has("math_names") and node.get("type") == "Name" and program.math_names.has(node.id) and not program.math_imports.get(file, {}).has(line):
			issue("Rebinding an imported math name requires native adaptation: " + node.id, "math-namespace")
		if story_target and node.get("type") == "Name" and node.get("id") == "persistent":
			issue(NativeAPI.PERSISTENT_ROOT_ERROR, "persistent-root")
		if not ending_ids.is_empty() and node.get("type") == "Name" and node.get("id") == "ending":
			issue("Use ending.<id>.lock or ending.<id>.unlock to change ending progress.", "ending")
		if authoring_profile != "rendot-v1" and node.get("type") == "Name" and node.get("id") == "set": issue("Rebinding the source set constructor requires explicit native adaptation.", "collection-namespace")
		if authoring_profile != "rendot-v1" and node.get("type") == "Name" and node.get("id") in preload("res://addons/rendot/runtime/dialogue_voice.gd").SOURCE_FUNCTIONS:
			issue("Rebinding a standard voice function requires explicit native adaptation: " + str(node.id), "voice-namespace")
		if node.get("type") in ["Tuple", "List"]:
			for child in node.elts: audit_binding(child, story_target)
		elif node.get("type") in ["Attribute", "Subscript"]: audit_binding(node.value)

func audit_literal_call(node: Dictionary, name: String, code: String, scope := {}) -> void:
	var constants := Expressions.new()
	var values: Array = node.args.map(func(argument): return constants.eval_node(argument, scope))
	var named := {}
	for keyword in node.keywords: named[keyword.arg] = constants.eval_node(keyword.value, scope)
	if not constants.error.is_empty(): return
	var problem := CallContracts.value_error(name, values, named)
	if not problem.is_empty(): issue(problem, code)

func audit_expression(node, allow_exit := false, allow_proxy := false) -> void:
	if node is Array:
		for child in node: audit_expression(child)
	elif node is Dictionary:
		if node.get("type") == "Attribute":
			var path := Expressions.new().call_name(node)
			if not math_modules.is_empty() and path.count(".") == 1 and math_modules.has(path.get_slice(".", 0)):
				if not math_calls.has(path) and node.attr not in preload("res://addons/rendot/runtime/math_functions.gd").CONSTANTS:
					issue("Unsupported math member: " + path, "math-namespace")
			if path == "story.exit": issue("Use invoke story.exit([value]) as a scenario statement.", "story-exit")
			if not ending_ids.is_empty() and path.begins_with("ending."):
				var id := path.trim_prefix("ending.")
				if id.contains("."):
					issue("Ending actions require a standalone scenario statement.", "ending")
					return
				if id not in ending_ids:
					issue("Unknown ending ID: " + id, "ending")
					return
				node.assign(Expr.new().parse(Endings.QUERY + "(" + JSON.stringify(id) + ")"))
		if authoring_profile == "rendot-v1" and node.get("type") == "Name" and node.get("id") == "renpy": issue("Ren'Py API references require import conversion.", "source-api")
		if node.get("type") == "Call":
			var name := Expressions.new().call_name(node.func)
			if record_schemas.has(name) or function_signatures.has(name):
				var schema: Dictionary = record_schemas.get(name, function_signatures.get(name))
				var problem := preload("res://addons/rendot/runtime/record_factory.gd").argument_error(name, schema, node.args.size(), node.keywords.map(func(keyword): return keyword.arg))
				if not problem.is_empty(): issue(problem, "record-arguments" if record_schemas.has(name) else "function-arguments")
			if name == "NVLCharacter":
				node.func.id = "Character"
				if not node.keywords.any(func(option): return option.arg == "kind"):
					node.keywords.append({"arg": "kind", "value": {"type": "Name", "id": "nvl"}})
				name = "Character"
			if name == "DynamicCharacter":
				node.func.id = "Character"
				node.keywords.append({"arg": "dynamic", "value": Expr.constant(true)})
				name = "Character"
			if cg_catalog != null and (name in CGGallery.COMMANDS or name == CGGallery.QUERY):
				if name in CGGallery.COMMANDS and (not allow_exit or in_init):
					issue(name + " requires a live scenario invoke statement.", "cg-gallery")
				if node.args.size() != (0 if name == CGGallery.OPEN else 1) or not node.keywords.is_empty():
					issue("Invalid arguments for " + name + ".", "cg-gallery")
				elif name != CGGallery.OPEN and node.args[0].get("type") == "Constant" and cg_catalog.has("entries"):
					var id = node.args[0].get("value")
					if not id is String or not cg_catalog.entries.has(id): issue("Unknown CG ID: " + str(id), "cg-gallery")
			if achievement_catalog != null and (name in Achievements.COMMANDS or name in Achievements.QUERIES):
				var arity: Array = Achievements.COMMANDS[name] if name in Achievements.COMMANDS else Achievements.QUERIES[name]
				if name in Achievements.COMMANDS and (not allow_exit or in_init):
					issue(name + " requires a live scenario invoke statement.", "achievement")
				if node.args.size() < arity[0] or node.args.size() > arity[1] or not node.keywords.is_empty():
					issue("Invalid arguments for " + name + ".", "achievement")
				elif arity[0] > 0 and node.args[0].get("type") == "Constant":
					var id = node.args[0].get("value")
					if not id is String or not achievement_catalog.entries.any(func(entry): return entry != null and entry.id == id):
						issue("Unknown achievement ID: " + str(id), "achievement")
			if not ending_ids.is_empty() and name in [Endings.LOCK, Endings.UNLOCK] and (not allow_exit or in_init):
				issue("Ending actions require a standalone scenario statement.", "ending")
			if story_methods.has(name):
				audit_story_method(name, node, allow_exit)
				return
			if NativeAPI.canonical_name(name) in preload("res://addons/rendot/runtime/dialogue_voice.gd").SERVICES or name in preload("res://addons/rendot/runtime/dialogue_voice.gd").ACTIONS or name == "Character" and node.keywords.any(func(keyword): return keyword.arg == "voice_tag"): program["voice_state_required"] = true
			if name in ["ParameterizedText", "renpy.ParameterizedText"]:
				if not allow_proxy: issue("ParameterizedText requires an image declaration.", "text-image")
				if node.args.size() > 1 or not node.args.is_empty() and node.keywords.any(func(kw): return kw.arg == "style"):
					issue("ParameterizedText accepts one style.", "text-image")
				for value in node.args: audit_expression(value)
				for keyword in node.keywords:
					if not preload("res://addons/rendot/presentation/stage_text.gd").supports(keyword.arg):
						issue("Unsupported ParameterizedText property: " + str(keyword.arg), "text-image")
					audit_expression(keyword.value)
				return
			if allow_proxy and name in preload("res://addons/rendot/editor/native_composition_import.gd").CANDIDATES:
				return # The image reader validates the complete composition.
			if name == "im.Data":
				if not allow_proxy: issue("Use im.Data in an image declaration.", "native-image-data")
				return # The import-only reader validates the complete byte expression.
			if name in ["LayeredImageProxy", "Animation"]:
				if not allow_proxy: issue("Use " + name + " in an image declaration.", "native-proxy" if name == "LayeredImageProxy" else "native-frame-animation")
				for value in node.args: audit_expression(value)
				for keyword in node.keywords: audit_expression(keyword.value)
				return
			if (name in NativeAPI.SLOT_COMMANDS or name == "story.checkpoint") and (not allow_exit or in_init):
				issue(name + " requires a live scenario invoke statement.", "storage")
			if name == "story.exit" and (not allow_exit or in_init): issue("Story exit is only valid as a live scenario invoke statement.", "story-exit")
			if name in Flow.NAMES + ["world3d.play", "world3d.parallax", "world3d.layout", "stage.environment", "stage.transition", "stage.with_transition"] and (not allow_exit or in_init): issue(name + " is only valid as a live scenario invoke statement.", "native-stage")
			if name in NativeAPI.FILTER_COMMANDS:
				if not allow_exit or in_init: issue(name + " is only valid as a live scenario invoke statement.", "visual-filters")
				if CallContracts.count_error(name, node.args.size(), node.keywords.map(func(keyword): return keyword.arg)).is_empty():
					var constants := Expressions.new()
					var values: Array = node.args.map(func(argument): return constants.eval_node(argument, {}))
					var named := {}
					for keyword in node.keywords: named[keyword.arg] = constants.eval_node(keyword.value, {})
					if constants.error.is_empty():
						var parsed := preload("res://addons/rendot/runtime/visual_filter_calls.gd").parse(name, values, named)
						if parsed.has("error"): issue(parsed.error, "visual-filters")
			if name in ["renpy.input", "story.input"]:
				var shape_error := preload("res://addons/rendot/runtime/input_request.gd").shape_error(node)
				if not shape_error.is_empty(): issue(shape_error, "call-arguments")
				var supplied := {}
				for index in mini(node.args.size(), 11): supplied[preload("res://addons/rendot/runtime/input_request.gd").PARAMETERS[index]] = node.args[index]
				for keyword in node.keywords: supplied[keyword.arg] = keyword.value
				if supplied.get("with_none", {}).get("value") == true: issue("Input with_none=True requires native adaptation.", "call-arguments")
				if supplied.get("multiline", {}).get("value") == true:
					if supplied.get("mask", {}).get("value") != null or supplied.get("screen", {}).get("value", "input") != "input" or supplied.keys().any(func(key): return key.begins_with("show_")):
						issue("Multiline input requires the built-in unmasked editor without screen arguments.", "call-arguments")
			if NativeAPI.canonical_name(name) == "story.menu":
				var menu_contract = preload("res://addons/rendot/runtime/menu_request.gd")
				for keyword in node.keywords:
					if keyword.value.get("type") == "Constant" and (keyword.arg == "interact" and not keyword.value.value is bool or keyword.arg == "_layer" and keyword.value.value not in [null, "screens"]): issue("Menu " + keyword.arg + " requires native adaptation.", "call-arguments")
				if menu_contract.literal(node.args) and node.keywords.all(func(keyword): return menu_contract.literal(keyword.value)):
					var parsed: Dictionary = menu_contract.evaluate(node, Expressions.new(), {})
					if parsed.has("error"): issue(parsed.error, "call-arguments")
			var stage_name := NativeAPI.canonical_name(name)
			var stage_calls = preload("res://addons/rendot/runtime/stage_calls.gd")
			var before_options := issues.size()
			if stage_name in stage_calls.PARAMETERS:
				program["stage_service_contract"] = 1
				if in_init and stage_name not in stage_calls.INITIAL: issue(stage_name + " belongs to live story execution.", "native-stage")
				var options := {}
				for index in mini(node.args.size(), stage_calls.PARAMETERS[stage_name].size()): options[stage_calls.PARAMETERS[stage_name][index]] = node.args[index]
				for keyword in node.keywords: options[keyword.arg] = keyword.value
				var call_origin: Dictionary = source_origins.get(file, {}).get(line, {})
				if options.get("layer", {}).get("type") == "Constant" and options.layer.get("value") is String:
					program.get_or_add("stage_call_layers", []).append({"file": call_origin.get("file", file), "line": call_origin.get("line", line), "layer": options.layer.value})
				if stage_name == "stage.show":
					var visual: Dictionary = options.get("what", {})
					if visual.is_empty() or visual.type == "Constant" and visual.value == null: visual = options.get("name", {})
					var literal_image: String = stage_calls.literal_name(visual)
					if not literal_image.is_empty():
						program.get_or_add("stage_call_images", []).append({"file": call_origin.get("file", file), "line": call_origin.get("line", line), "name": literal_image})
					if options.get("transient", {}).get("type") == "Constant" and not options.transient.value is bool:
						issue("stage.show transient requires a Boolean.", "native-stage")
					if options.has("munge_name") and options.munge_name.get("value") != true:
						issue("stage.show munge_name requires native adaptation.", "native-stage")
			if authoring_profile == "rendot-v1" and name.begins_with("renpy."):
				issue("Import this source call or replace it with a registered native service: " + name, "source-api")
			if NativeAPI.canonical_name(name) in NativeAPI.names() or name in ["gui.text_properties", "gui.button_text_properties", "gui.button_properties"]:
				if name == "ui.adjustment":
					program.ui_adjustments_required = true
					var options := {}
					for index in mini(node.args.size(), 9): options[preload("res://addons/rendot/runtime/ui_adjustments.gd").PARAMETERS[index]] = node.args[index]
					for keyword in node.keywords: options[keyword.arg] = keyword.value
					for key in ["changed", "ranged", "raw_changed"]:
						if options.has(key) and not (options[key].get("type") == "Constant" and options[key].get("value") == null): issue("Adjustment callback requires a native signal binding: " + key, "adjustment-callback")
					if options.has("force_step") and options.force_step.get("type") == "Constant" and not options.force_step.get("value") is bool: issue("Adjustment release snapping requires a native controller.", "adjustment-option")
				if NativeAPI.canonical_name(name).begins_with("random."): program.story_random_required = true
				if NativeAPI.canonical_name(name) in ["story.dynamic", "story.context_dynamic"]: program.dynamic_scopes_required = true
				if name in ["ui.capture_style", "ui.capture_style_block"] and not in_init: issue(name + " is only valid inside initialize.", "native-initialization")
				var arity_error := CallContracts.count_error(NativeAPI.canonical_name(name), node.args.size(), node.keywords.map(func(keyword): return keyword.arg))
				if not arity_error.is_empty(): issue(arity_error, "call-arguments")
				elif issues.size() == before_options and (name == "ui.adjustment" or stage_name in stage_calls.PARAMETERS):
					audit_literal_call(node, name, "adjustment-option" if name == "ui.adjustment" else "call-arguments")
				elif NativeAPI.canonical_name(name) in CallContracts.AudioFilters.PARAMETERS:
					var constants := Expressions.new()
					var values: Array = node.args.map(func(argument): return constants.eval_node(argument, {}))
					var named := {}
					for keyword in node.keywords: named[keyword.arg] = constants.eval_node(keyword.value, {})
					if constants.error.is_empty():
						var parsed := CallContracts.AudioFilters.options(NativeAPI.canonical_name(name), values, named)
						if parsed.has("error"): issue(parsed.error, "audio-filter")
				if NativeAPI.canonical_name(name) == "storage.clear_persistent" and in_init: issue("Clear persistent data from a running story, outside initialization.", "native-initialization")
				if NativeAPI.canonical_name(name) == "story.set_return_stack" and in_init: issue("Return stacks belong to live story execution, not initialization.", "call-arguments")
				if name == "story.interact" and (node.args.size() != 2 or not node.keywords.is_empty()): issue(name + " requires an interaction ID and a payload dictionary.", "call-arguments")
				if name == "media.cutscene" and (node.args.size() != 1 or not node.keywords.is_empty()): issue(name + " requires one positional argument.", "call-arguments")
				for argument in node.args: audit_expression(argument)
				for keyword in node.keywords: audit_expression(keyword.value)
				return
			if name in CallContracts.UNSUPPORTED: issue("Constructor requires native adaptation: " + name, "unsupported-constructor")
			var arguments_error := CallContracts.count_error(name, node.args.size(), node.keywords.map(func(keyword): return keyword.arg))
			if not arguments_error.is_empty(): issue(arguments_error, "call-arguments")
			if (name in ["ShowingSwitch", "Pause"] or name in CallContracts.Geometry.FIELDS or name in CallContracts.Compound.PARAMETERS) and arguments_error.is_empty():
				var scope := {}
				if name in CallContracts.Compound.PARAMETERS:
					for effect in CallContracts.Compound.SIMPLE + CallContracts.Compound.MOTION:
						scope[effect] = {"constructor": "BuiltinTransition", "args": [effect], "kwargs": {}}
				audit_literal_call(node, name, "call-arguments", scope)
			if name in ["Dissolve", "ImageDissolve", "MoveTransition"]:
				for keyword in node.keywords:
					if keyword.arg in ["mipmap", "time_warp", "enter_time_warp", "leave_time_warp"]:
						var option = keyword.value.get("value") if keyword.value.get("type") == "Constant" else true
						if authoring_profile != "rendot-v1" and keyword.value.type == "Attribute" and keyword.value.value.get("id") == "_warper":
							option = keyword.value.attr
						var problem := CallContracts.transition_options_error({keyword.arg: option})
						if not problem.is_empty(): issue(problem, "call-arguments")
			if name == "renpy.movie_cutscene" and not node.keywords.is_empty(): issue(name + " currently supports one positional argument; additional behavior needs a native adapter.", "call-arguments")
			for keyword in node.keywords:
				if name == "ShowingSwitch" and keyword.arg == "layer" and keyword.value.get("type") == "Constant" and keyword.value.get("value") is String:
					program.get_or_add("stage_call_layers", []).append({"file": file, "line": line, "layer": keyword.value.value})
				if name in ["Character", "NVLCharacter"] and keyword.arg in ["what_slow_cps", "what_slow_cps_multiplier", "what_slow_abortable", "slow_abortable"] and keyword.value.get("type") == "Constant":
					var problem := TextReveal.problem({keyword.arg.trim_prefix("what_"): keyword.value.value})
					if not problem.is_empty(): issue(problem, "character-option")
				if name == "Character" and keyword.arg in ["condition", "dynamic"]:
					var literal = keyword.value.get("value")
					if keyword.value.get("type") != "Constant":
						issue("Character " + keyword.arg + " requires a literal option.", "character-option")
					elif keyword.arg == "condition":
						if literal is String: character_expression(literal)
						elif literal != null: issue("Character condition requires a literal expression string or None.", "character-option")
					elif not literal is bool:
						issue("Character dynamic requires True or False.", "character-option")
					elif literal:
						if node.args.size() != 1 or node.args[0].get("type") != "Constant" or not node.args[0].value is String:
							issue("A dynamic character requires a literal name expression.", "character-option")
						else: character_expression(node.args[0].value)
				if name == "Character" and keyword.arg == "voice_tag" and keyword.value.get("type") == "Constant" and not preload("res://addons/rendot/runtime/dialogue_voice.gd").tag_valid(keyword.value.get("value")): issue("Character voice_tag requires a string or None.", "character-option")
				if name == "Character" and keyword.arg in ["ctc", "ctc_pause", "ctc_timedpause", "ctc_position", "page_ctc", "page_ctc_position", "callback", "screen"]:
					var option = keyword.value.get("value")
					var supported: bool = keyword.value.get("type") == "Constant" and option in [null, false]
					if keyword.arg in ["ctc_position", "page_ctc_position"]: supported = option in ["nestled", "nestled-close", "fixed", null] and keyword.value.get("type") == "Constant"
					elif keyword.arg.begins_with("ctc") or keyword.arg == "page_ctc":
						supported = keyword.value.get("type") == "Constant" and (option == null or option is String) or keyword.value.get("type") == "Call" and Expressions.new().call_name(keyword.value.func) in ["Image", "Solid", "Text", "Null", "Transform"]
					if not supported: issue("Character option requires native adaptation: " + keyword.arg, "character-option")
				if name == "Movie" and keyword.arg in preload("res://addons/rendot/runtime/movie_options.gd").ADAPT and not (keyword.value.get("type") == "Constant" and keyword.value.get("value") in [null, false]):
					issue(preload("res://addons/rendot/runtime/movie_options.gd").ADAPT[keyword.arg], "movie-option")
			program.get_or_add("calls", {})[name] = true
			if name == "ConditionSwitch":
				if node.args.is_empty() or node.args.size() % 2 != 0: issue("ConditionSwitch requires condition/displayable pairs.", "displayable")
				for index in range(0, node.args.size(), 2):
					var condition: Dictionary = node.args[index]
					if condition.get("type") == "Constant" and condition.get("value") is String: expr(condition.value)
					elif condition.get("type") != "Constant": issue("Dynamic ConditionSwitch expressions require a native adapter; use literal condition strings.", "displayable")
			if name == "Text" and not node.args.is_empty():
				audit_text(node.args[0], not node.keywords.any(func(kw): return kw.arg == "substitute" and kw.value.get("value") == false))
			if name in ["UploadSync", "DownloadSync"]:
				program.get_or_add("service_calls", []).append({"name": name, "file": file, "line": line})
				if not node.args.is_empty() or not node.keywords.is_empty(): issue("Synchronization action arguments require an explicit native provider contract.", "native-service-arguments")
			if name == "GamepadCalibrate" and (not node.args.is_empty() or not node.keywords.is_empty()): issue("GamepadCalibrate takes no arguments.", "action-arguments")
			if name == "Character" and node.keywords.any(func(kw): return kw.arg == "kind" and kw.value.get("type") == "Name" and kw.value.get("id") == "bubble"):
				if not node.keywords.any(func(kw): return kw.arg == "image"):
					issue("A speech bubble requires a character image tag.", "bubble-dialogue")
				else: program["bubble_dialogue"] = true
			var methods := Expressions.Operations.VALUE_METHODS + ["Toggle", "Enable", "Disable", "change"]
			if name in ["sum", "all", "any", "dict", "list", "tuple", "sorted"]:
				var shape := Expressions.Operations.builtin_shape(name, node.args.size(), node.keywords.map(func(kw): return kw.arg))
				if not shape.is_empty(): issue(shape, "collection-call")
			var pure := Expressions.BUILTIN_ARITIES.keys() + ["_", "__", "_p", "renpy.variant", "renpy.filter_text_tags", "SideImage", "GamepadExists", "renpy.showing", "renpy.choice_for_skipping", "renpy.pop_call", "renpy.run", "renpy.input", "renpy.movie_cutscene", "gui.text_properties", "gui.button_properties", "gui.preference", "renpy.sound.play", "renpy.music.play", "renpy.sound.stop", "renpy.music.stop", "renpy.notify", "renpy.block_rollback", "renpy.save_persistent", "renpy.restart_interaction"]
			if name not in Expressions.CONSTRUCTORS and name not in PresentationCalls.CALLS and name not in ScreenServices.CALLS and name not in pure and not (node.func.type == "Attribute" and node.func.attr in methods) and not program.transforms.has(name):
				pending_calls.append({"name": name, "file": file, "line": line, "count": node.args.size(), "keywords": node.keywords.map(func(keyword): return keyword.arg)})
		for value in node.values(): audit_expression(value)

func audit_text(node, substitute := true) -> void:
	if node is Array:
		for child in node: audit_text(child, substitute)
	elif node is Dictionary:
		if node.get("type") == "Constant" and node.get("value") is String:
			var alternative := preload("res://addons/rendot/language/text_alternatives.gd").split(node.value)
			if alternative.has("error"): issue(alternative.error, "text-tags")
			for link in RegEx.create_from_string("\\{a=([^}]+)\\}").search_all(str(node.value).replace("{{", "\u0004")):
				pending_links.append({"target": link.get_string(1), "file": file, "line": line})
			if not substitute: return
			var scanner := preload("res://addons/rendot/language/text_substitution.gd").new()
			for field in scanner.fields(node.value): expr(field.expression)
			if not scanner.error.is_empty(): issue(scanner.error, "text-substitution")
		else:
			for child in node.values(): audit_text(child, substitute)

func emit(kind: String, values := {}) -> int:
	var index: int = program.instructions.size()
	var op := {"op": kind, "id": "%s:%d" % [file, index], "file": file, "line": line, "next": index + 1}
	op.merge(values, true)
	program.instructions.append(op)
	if extract_translations and kind == "say":
		var speaker: String = program.literal_names.get(values.who, values.who)
		var comment := "Narration" if speaker.is_empty() else "Speaker: " + speaker
		record_translation(values.text, "dialogue/" + values.identifier, comment)
	return index

func record_translation(text: String, context: String, comment: String) -> void:
	translation_messages.append(PackedStringArray([text, context, "", comment, str(line)]))

func child_block(indent: int, top := false) -> void:
	if cursor >= rows.size() or rows[cursor].indent <= indent:
		issue("Expected an indented block.")
		return
	block(rows[cursor].indent, top)

func skip_children(indent: int) -> void:
	while cursor < rows.size() and rows[cursor].indent > indent: cursor += 1

func block(indent: int, top := false) -> void:
	var group_members: Array[int] = []
	var group_size := 0
	var group_line := 0
	while cursor < rows.size() and rows[cursor].indent >= indent:
		var row: Dictionary = rows[cursor]
		cursor += 1
		line = row.line
		if row.indent != indent:
			issue("Unexpected indentation.")
			continue
		if row.get("incomplete", false): issue("Unterminated string or bracketed expression.")
		if top:
			if not in_init: init_origin = source_origins.get(file, {}).get(line, {"file": file, "line": line, "offset": init_offset})
			declaration(row.text, indent, row.get("declaration", {}))
		else:
			var before: int = program.instructions.size()
			statement(row.text, indent)
			var op: Dictionary = program.instructions[before] if before < program.instructions.size() else {}
			var count: int = op.get("multiple", 0) if op.get("op") == "say" and op.line == row.line else 0
			if group_size > 0 and op.get("op") == "statement" and op.get("data", {}).get("dialogue_voice", false): continue
			if group_size > 0 and count != group_size:
				issue("Expected %d consecutive dialogue statements with the same multiple value." % group_size, "say-multiple", "error", file, group_line)
				group_size = 0
			if count == 0: continue
			if group_size == 0:
				group_size = count
				group_members.clear()
				group_line = row.line
			op["multiple_index"] = group_members.size() + 1
			if op.multiple_index == group_size:
				op["multiple_offsets"] = group_members.map(func(address): return address - before)
				group_size = 0
			group_members.append(before)
	if group_size > 0: issue("Expected %d consecutive dialogue statements with the same multiple value." % group_size, "say-multiple", "error", file, group_line)

func declaration(text: String, indent: int, header: Dictionary) -> void:
	if authoring_profile != "rendot-v1" and (text.begins_with("testcase ") or text.begins_with("testsuite ")):
		issue("Ren'Py test automation is development source, not game runtime code.", "development-source", "warning")
		skip_children(indent)
		return
	if preload("res://addons/rendot/language/import_initializers.gd").console_setting(text.trim_prefix("define ")):
		issue("Use the Godot debugger and RenDot debug launch tools; the Ren'Py console setting is not applied.", "development-source", "warning")
		return
	if in_init and text.begins_with("for ") and text.ends_with(":"):
		initialization_loop(text, indent)
		return
	if in_init and text.begins_with("if ") and text.ends_with(":"):
		initialization_branch(text, indent)
		return
	if not init_guards.is_empty() and (text.begins_with("screen ") or text.begins_with("style ") or text.begins_with("image ") or text.begins_with("transform ") or text.begins_with("label ") or text.begins_with("initialize ")):
		issue("Conditional registration requires a native resource binding: " + text, "native-initialization")
		skip_children(indent)
		return
	if text.begins_with("initialize ") and text.ends_with(":"):
		var order := text.trim_prefix("initialize ").trim_suffix(":").strip_edges()
		if not order.is_valid_int(): issue("Initializer order must be an integer.", "native-initialization"); skip_children(indent); return
		var previous := in_init
		var previous_priority := init_priority
		in_init = true
		init_priority = int(order)
		child_block(indent, true)
		in_init = previous
		init_priority = previous_priority
		return
	if in_init and (text.begins_with("set ") or text.begins_with("invoke ")):
		native_statement(text)
		return
	if text == "pass" and in_init: return
	if authoring_profile == "rendot-v1" and (text.begins_with("init ") or text == "init:" or text == "python:" or text.begins_with("$ ") or text.begins_with("screen ")):
		issue("Ren'Py declarations require import before native Build.", "source-declaration")
		skip_children(indent)
		return
	var offset_match := RegEx.create_from_string("^init offset\\s*=\\s*(-?\\d+)\\s*$").search(text)
	if offset_match:
		init_offset = int(offset_match.get_string(1))
		return
	var kind: String = header.get("kind", "")
	if kind in ["define", "default", "define_update"]:
		var key: String = header.name
		audit_binding({"type": "Name", "id": key.get_slice(".", 0)}, not key.contains("."))
		var target := "definitions" if kind == "define" else "default_expressions"
		if kind == "default" and program[target].has(key): issue("Duplicate default declaration: " + key, "duplicate")
		if key.ends_with("._constant") and header.get("expression") != "False":
			issue("Constant stores require an immutable native resource.", "namespace")
		if key.contains(".") and not preload("res://addons/rendot/runtime/director_settings.gd").handles(key) and not program.definitions.has(key.get_slice(".", 0)) and key.get_slice(".", 0) not in ["persistent", "gui", "config", "audio", "preferences", "build", "bubble"]:
			issue("Store namespace requires a native adapter: " + key, "namespace")
		if key == "config.layers":
			var layers = Expressions.new().eval_node(expr(header.get("expression", "None")), {})
			if kind != "define" or not init_guards.is_empty() or preload("res://addons/rendot/runtime/stage_state.gd").stage_list(layers).is_empty():
				issue("Use a literal layer list with master and stage layers before transient, screens and overlay.", "stage-layers")
		elif key.begins_with("config.") and preload("res://addons/rendot/runtime/stage_state.gd").TAG_DEFAULTS.has(key.substr(7)):
			if kind == "default": issue(key + " requires a define.", "configuration")
		elif key == "config.perspective":
			var lens := Expressions.new()
			var planes = lens.eval_node(expr(header.expression), {})
			if kind != "define" or lens.error.is_empty() and not preload("res://addons/rendot/presentation/stage_placement.gd").valid_planes(planes):
				issue("Perspective requires a (near, focal, far) distance triple.", "configuration")
		elif key in ["config.nvl_layer", "config.nvl_page_ctc_position"]:
			var option := Expr.new().parse(header.expression)
			var allowed := ["screens"] if key == "config.nvl_layer" else ["nestled", "nestled-close", "fixed"]
			if option.get("type") != "Constant" or option.value not in allowed:
				issue(key + " requires one of " + str(allowed) + ".", "configuration")
		elif key in ["config.quadratic_volumes", "config.preserve_volume_when_muted", "config.nvl_paged_rollback"]:
			if kind != "define" or header.expression not in ["True", "False"]: issue(key + " requires a literal Boolean define.", "configuration")
		elif key in ["config.side_image_tag", "config.side_image_prefix_tag"]:
			var tag := Expr.new().parse(header.expression)
			if tag.type == "Constant" and not (key == "config.side_image_tag" and tag.value == null) and (not tag.value is String or not tag.value.is_valid_identifier()):
				issue(key + " requires a single image tag.", "configuration")
		elif key in ["config.side_image_only_not_showing", "config.side_image_requires_attributes", "config.say_attributes_use_side_image", "config.conditionswitch_predict_all", "config.has_autosave", "config.has_quicksave", "config.autosave_on_choice", "config.autosave_on_input", "config.autosave_on_quit"]:
			if kind != "define" or header.expression not in ["True", "False"]: issue(key + " requires a literal Boolean define.", "configuration")
		elif key == "config.autosave_frequency":
			if kind != "define" or header.expression != "None" and (not header.expression.is_valid_int() or int(header.expression) < 0):
				issue("Autosave frequency requires a nonnegative integer or None.", "configuration")
		elif key == "config.volume_db_range":
			if kind != "define" or not header.expression.is_valid_float() or not preload("res://addons/rendot/runtime/mixer_actions.gd").positive(float(header.expression)):
				issue("Volume range requires a positive finite number.", "configuration")
		elif key == "config.blur_virtual_pixels":
			if kind != "define" or header.expression not in ["True", "False"]:
				issue("Blur units require a literal Boolean define.", "configuration")
		elif key == "config.defer_tl_scripts":
			if kind != "define" or header.expression not in ["True", "False"] or not init_guards.is_empty():
				issue("Deferred translation loading requires a literal Boolean define.", "configuration")
		elif key == "config.lint_ignore_redefine":
			issue("The lint exclusion list is available to the story. RenDot still checks duplicate declarations.", "development-source", "warning")
		elif key.begins_with("config.") and not ReadingSettings.handles(key) and key.substr(7) not in MENU_TRANSITIONS and key.substr(7) not in ["side_image_null", "speaking_attribute", "image_directories", "rollback_enabled", "auto_screenreader_voicing", "overlay_screens", "character_id_prefixes", "window", "window_functions_set_auto", "window_auto_show", "window_auto_hide", "window_show_transition", "window_hide_transition", "adv_nvl_transition", "nvl_adv_transition", "auto_voice", "afm_voice_delay", "menu_include_disabled", "default_language", "default_music_volume", "default_sfx_volume", "default_voice_volume", "autosave_callback", "quit_action", "keymap", "autosave_slots", "quicksave_slots", "nvl_list_length", "nvl_page_ctc", "history_length", "thumbnail_width", "thumbnail_height", "allow_underfull_grids", "has_sound", "has_music", "has_voice", "sample_sound", "sample_voice", "play_channel", "check_conflicting_properties", "gui_text_position_properties", "disable_input", "hyperlink_protocol", "context_clear_layers", "label_overrides", "replay_scope", "no_replay_seen"]:
			var presentation := key.substr(7) in ["name", "version", "save_directory", "has_sound", "has_music", "has_voice", "window_icon", "main_menu_music"]
			issue("Review this setting in the native game configuration and GUI; it is not applied automatically: " + key, "configuration", "warning" if presentation else "error")
		if key == "config.image_directories" and kind != "define":
			issue("Use a single literal define for image directories.", "configuration")
		if kind == "define_update":
			var parser := Expr.new()
			parser.tokens = parser.lex(header.assignment)
			var location := parser.expression(0)
			var assignment := parser.take()
			var update := parser.expression(0)
			if not parser.error.is_empty() or parser.cursor != parser.tokens.size() or assignment not in ["=", "+=", "|="] or not NativeAPI.target_valid(location):
				issue("Expected define <name>[<index>] = <value> or a += or |= definition.", "expression")
				return
			var base: Dictionary = location.value if location.type == "Subscript" else location
			if Expressions.new().call_name(base) != key:
				issue("A definition can update one index of a named value.", "expression")
				return
			audit_expression(location)
			audit_expression(update)
			if has_suspending_call(location) or has_suspending_call(update):
				issue("A definition cannot suspend.", "native-suspension")
				return
			var record := {"target": location, "value": update}
			if assignment == "=": record_initialization("set", record, header.priority)
			else:
				record["operator"] = "Add" if assignment == "+=" else "BitOr"
				record["rebind"] = true
				record_initialization("augment", record, header.priority)
			return
		program[target][key] = expr(header.expression)
		record_initialization(kind, {"name": key, "value": program[target][key]}, header.priority)
		return
	if kind == "label":
		var name := qualify_label(header.name)
		var signature := label_parameters(header.parameters)
		if name == "after_warp":
			for index in range(cursor, rows.size()):
				if rows[index].indent <= indent or rows[index].text == "return": break
				if rows[index].text == "pass": continue
				issue("Automatic lifecycle label requires a native adapter: " + name, "lifecycle-hook")
				break
		if program.labels.has(name): issue("Duplicate label: " + name, "duplicate")
		current_label = name
		program.labels[name] = emit("label", {"name": name, "parameters": signature})
		if not signature.is_empty(): program.get_or_add("label_parameters", {})[name] = signature
		program.label_lines[name] = line
		child_block(indent)
		return
	if kind == "image":
		var image_name: String = header.name
		var before := issues.size()
		if authoring_profile == "rendot-v1" and not header.block and header.expression.begins_with("ImageCopy"):
			var parser := Expr.new()
			var call := parser.parse(header.expression)
			if parser.error.is_empty() and call.type == "Call" and call.func.get("id") == "ImageCopy":
				var source := preload("res://addons/rendot/runtime/stage_calls.gd").literal_name(call.args[0]) if call.args.size() == 1 else ""
				if source.is_empty() or not call.keywords.is_empty(): issue("ImageCopy requires one literal image name.", "image-copy")
				else: record_initialization("image_copy", {"source":source, "name":image_name}, 500)
				return
		if authoring_profile != "rendot-v1" and not header.block and (header.has("node") or header.expression.begins_with("LayeredImage")):
			var parser := Expr.new()
			var call: Dictionary = header.node if header.has("node") else parser.parse(header.expression)
			if parser.error.is_empty() and call.get("type") == "Call" and call.func.get("id") == "LayeredImage":
				var reader := preload("res://addons/rendot/editor/native_layered_import.gd").new()
				reader.read(image_name, call)
				for problem in reader.errors: issue(problem, "layeredimage-constructor")
				if reader.errors.is_empty(): register_layered_image(image_name, 0, reader.lines, 0 if header.has("node") else 500)
				return
		var value = header.get("node")
		if value != null: audit_expression(value, false, true)
		elif not header.block: value = expr(header.expression, false, true)
		if authoring_profile != "rendot-v1" and value is Dictionary and value.get("type") == "Call" and Expressions.new().call_name(value.func) == "renpy.get_registered_image":
			var registration := preload("res://addons/rendot/language/import_initializers.gd").registered_copy(value, image_name)
			if registration.has("error"): issue(registration.error, "image-registration")
			else: record_initialization("copy_images", registration, 0 if header.has("node") else 500)
			return
		program.images[image_name] = {"expression": value, "atl": atl_block(indent, 0) if header.block else null, "file": file, "line": line}
		if value is Dictionary and value.get("type") == "Call" and Expressions.new().call_name(value.func) in ["ParameterizedText", "renpy.ParameterizedText"]:
			var properties: Array = value.keywords.duplicate(true)
			if not value.args.is_empty(): properties.append({"type":"keyword", "arg":"style", "value":value.args[0]})
			for keyword in properties:
				if keyword.arg == "style" and not keyword.value.get("value") is String:
					issue("ParameterizedText requires a literal style name.", "text-image")
			program.images[image_name].expression = null
			program.images[image_name]["text_template"] = properties
		if value is Dictionary and value.get("type") == "Call" and Expressions.new().call_name(value.func) in preload("res://addons/rendot/editor/native_composition_import.gd").CANDIDATES:
			program.images[image_name]["source_composition"] = value
			program.images[image_name]["source_origin"] = source_origins.get(file, {}).get(line, {"file": file, "line": line}).duplicate()
			program.images[image_name]["expression"] = null
			program.images[image_name]["native_ready"] = before == issues.size()
		if value is Dictionary and value.get("type") == "Call" and Expressions.new().call_name(value.func) == "im.Data":
			program.images[image_name]["source_data"] = value
			program.images[image_name]["expression"] = null
			program.images[image_name]["native_ready"] = before == issues.size()
		if value is Dictionary and value.get("type") == "Call" and value.func.get("id") == "LayeredImageProxy":
			program.images[image_name]["source_proxy"] = value
			program.images[image_name]["expression"] = null
			program.images[image_name]["native_ready"] = before == issues.size()
		if value is Dictionary and value.get("type") == "Call" and value.func.get("id") == "Animation":
			program.images[image_name]["source_frames"] = value
			program.images[image_name]["expression"] = null
			program.images[image_name]["native_ready"] = before == issues.size()
		if authoring_profile != "rendot-v1" and value is Dictionary and value.get("type") == "Call" and value.func.get("id") == "Movie":
			program.images[image_name]["source_movie"] = value
			program.images[image_name]["expression"] = null
			program.images[image_name]["native_ready"] = before == issues.size()
		if program.images[image_name].atl != null and (preload("res://addons/rendot/editor/native_atl_frame_import.gd").candidate(program.images[image_name].atl) or preload("res://addons/rendot/editor/native_atl_motion_import.gd").motion_candidate(program.images[image_name].atl)):
			program.images[image_name]["source_atl_frames"] = program.images[image_name].atl
			program.images[image_name]["atl"] = null
			program.images[image_name]["native_ready"] = before == issues.size()
		elif program.images[image_name].atl != null and program.images[image_name].atl.fields.get("animation", false):
			issue("ATL animation timebase requires a convertible frame image; property animations need native scene adaptation.", "atl-timebase")
		var record := {"name": image_name, "value": program.images[image_name]}
		if header.has("node"): record["registered_image"] = header.node
		record_initialization("image", record, 0 if header.has("node") else 500)
		return
	var found := Document.layered_image_header.search(text)
	if found:
		register_layered_image(found.get_string(1), indent)
		return
	if kind == "transform":
		var name: String = header.name
		program.transforms[name] = {"parameters": parameters(header.parameters), "atl": atl_block(indent, -1, true)}
		record_initialization("transform", {"name": name, "value": program.transforms[name]})
		return
	if kind == "screen":
		var name: String = header.name
		var node := {"type": "SLScreen", "name": name, "parameters": parameters(header.parameters), "tag": null, "variant": Expr.constant(null), "modal": Expr.constant(false), "zorder": Expr.constant(0), "properties": {}, "children": [], "location": [file, line]}
		var start := pending_calls.size()
		screen_children(node, indent)
		if node.parameters.any(func(parameter): return parameter.name == "gallery"):
			for call in pending_calls.slice(start):
				if call.name.begins_with("gallery."): call.gallery_parameter = true
		if not program.screens.has(name): program.screens[name] = []
		program.screens[name].append(node)
		record_initialization("screen", {"name": name, "value": node})
		if name in ["say", "choice", "input", "main_menu", "game_menu", "navigation", "save", "load", "preferences", "history", "help", "confirm", "quick_menu", "nvl"]:
			issue("Check GameConfig.gui_screen_routes for system screen: " + name, "system-screen", "warning")
		return
	if text.begins_with("style "):
		style(text, indent)
		return
	if text.begins_with('"""') or text.begins_with("'''"):
		return # A module docstring contains no executable behavior.
	if RegEx.create_from_string("^init(?:\\s+-?\\d+)?\\s+python\\s*:$").search(text) or text == "python:":
		var previous := in_init
		var previous_priority := init_priority
		var number := RegEx.create_from_string("^init\\s+(-?\\d+)").search(text)
		init_priority = int(init_origin.get("offset", init_offset)) + (int(number.get_string(1)) if number else 0)
		in_init = true
		initialization_block(indent)
		in_init = previous
		init_priority = previous_priority
		return
	if text.begins_with("$ "):
		initialization_statement(text.substr(2))
		return
	if RegEx.create_from_string("^init(?:\\s+-?\\d+)?\\s*:$").search(text):
		var previous := in_init
		var previous_priority := init_priority
		var number := RegEx.create_from_string("^init\\s+(-?\\d+)").search(text)
		init_priority = int(init_origin.get("offset", init_offset)) + (int(number.get_string(1)) if number else 0)
		in_init = true
		child_block(indent, true)
		in_init = previous
		init_priority = previous_priority
		return
	if text.begins_with("init offset"):
		issue("Initialization offsets are preserved; priority-dependent behavior requires adaptation.", "init-priority")
	else: issue("Unsupported declaration: " + str(header.get("normalized", text)).get_slice("\n", 0), "declaration")
	skip_children(indent)

func register_layered_image(name: String, indent: int, declaration_lines: Array = [], priority := 0) -> void:
	var source_line := line
	var profile := {"attributes": [], "groups": {}, "defaults": []}
	var layers := []
	var properties := {}
	var before := issues.size()
	if not init_guards.is_empty(): issue("Conditional layeredimage declarations require explicit native scene registration adaptation.", "layeredimage")
	if declaration_lines.is_empty():
		layered_parts(name, indent, layers, {}, properties)
	else:
		# Parse the same editable clauses that will be published for Build.
		var saved_rows := rows
		var saved_cursor := cursor
		rows = Document.story_rows("\n".join(declaration_lines))
		for row in rows: row.line = source_line
		cursor = 1
		layered_parts(name, 0, layers, {}, properties)
		rows = saved_rows
		cursor = saved_cursor
	program.images[name] = {"expression": null, "atl": null, "appearance": profile, "parts": [], "source_parts": layers, "properties": properties, "file": file, "line": source_line, "native_ready": issues.size() == before}
	line = source_line
	var record := {"name": name, "value": program.images[name]}
	if not declaration_lines.is_empty(): record["layered_declaration"] = declaration_lines
	record_initialization("image", record, priority)

func layered_parts(name: String, indent: int, layers: Array, group: Dictionary = {}, properties: Dictionary = {}) -> void:
	while cursor < rows.size() and rows[cursor].indent > indent:
		var row: Dictionary = rows[cursor]
		cursor += 1
		line = row.line
		var text: String = row.text
		if text == "pass": continue
		if text.begins_with("if ") and text.ends_with(":") and group.is_empty():
			layers.append({"conditions": layered_conditions(row), "file": file, "line": row.line})
			continue
		var group_header := RegEx.create_from_string("^group\\s+([A-Za-z_][A-Za-z_0-9]*)(?:\\s+(.*))?\\s*:?$").search(text)
		if group_header and group.is_empty():
			var group_name := group_header.get_string(1)
			var settings := {"name": "" if group_name == "multiple" else group_name, "multiple": group_name == "multiple", "file": file, "line": row.line}
			layered_clause(group_header.get_string(2).trim_suffix(":"), settings, ["auto", "multiple", "prefix", "variant", "when", "at"] + preload("res://addons/rendot/editor/native_proxy_import.gd").PROPERTIES, false)
			var children := []
			if text.ends_with(":"):
				if cursor >= rows.size() or rows[cursor].indent <= row.indent: issue("Expected an indented group block.", "layeredimage")
				else: layered_parts(name, row.indent, children, settings, properties)
			elif cursor < rows.size() and rows[cursor].indent > row.indent:
				issue("Group children require a colon.", "layeredimage"); skip_children(row.indent)
			layers.append({"group": settings, "children": children})
			continue
		if not group.is_empty() and text.get_slice(" ", 0) in ["auto", "when", "at"] + preload("res://addons/rendot/editor/native_proxy_import.gd").PROPERTIES:
			layered_clause(text, group, ["auto", "when", "at"] + preload("res://addons/rendot/editor/native_proxy_import.gd").PROPERTIES, false)
			continue
		if group.is_empty() and text.get_slice(" ", 0) in ["at"] + preload("res://addons/rendot/editor/native_proxy_import.gd").PROPERTIES:
			layered_clause(text, properties, ["at"] + preload("res://addons/rendot/editor/native_proxy_import.gd").PROPERTIES, false)
			continue
		if group.is_empty() and text.begins_with("image_format "):
			if properties.has("image_format"): issue("Duplicate layeredimage image_format property.", "layeredimage")
			var value := expr(text.trim_prefix("image_format "))
			if value.get("type") != "Constant" or not value.get("value") is String: issue("Layeredimage image_format currently requires a literal string.", "layeredimage")
			else: properties["image_format"] = value.value
			continue
		var attribute_header := RegEx.create_from_string("^attribute\\s+([A-Za-z_][A-Za-z_0-9]*)(?:\\s+(.*))?$").search(text.trim_suffix(":"))
		var attribute := attribute_header.get_string(1) if attribute_header else ""
		if not attribute_header and text != "always:" and not text.begins_with("always "):
			issue("Layeredimage clause requires native adaptation: " + text, "layeredimage")
			skip_children(row.indent)
			continue
		if attribute.is_empty() and not group.is_empty(): issue("Always layers belong outside attribute groups.", "layeredimage")
		var tail := attribute_header.get_string(2) if attribute_header else text.trim_prefix("always").strip_edges().trim_suffix(":")
		var clauses := [{"text": tail, "line": row.line}]
		if text.ends_with(":"):
			while cursor < rows.size() and rows[cursor].indent > row.indent:
				clauses.append(rows[cursor]); cursor += 1
		var settings := {"attribute": attribute, "file": file, "line": row.line}
		for clause in clauses:
			line = clause.line
			layered_clause(clause.text, settings, (["default", "variant", "when"] if attribute_header else ["when"]) + ["at"] + preload("res://addons/rendot/editor/native_proxy_import.gd").PROPERTIES, true)
		if attribute.is_empty() and not settings.has("image"): issue("Always layers require a displayable.", "layeredimage")
		layers.append(settings)

func layered_conditions(first: Dictionary, depth := 0) -> Array:
	if depth > 24:
		issue("Layered image conditions are nested too deeply.", "layeredimage-condition")
		skip_children(first.indent)
		return []
	var branches := []
	var row := first
	while true:
		line = row.line
		var header: String = row.text
		var predicate := Expr.constant(true) if header == "else:" else expr(header.trim_suffix(":").substr(5 if header.begins_with("elif ") else 3))
		var writer := preload("res://addons/rendot/editor/actor_condition_writer.gd").new()
		writer.expression(predicate)
		for problem in writer.errors: issue(problem, "layeredimage-condition")
		var branch := {"attribute": "", "condition": predicate, "file": file, "line": row.line}
		if cursor >= rows.size() or rows[cursor].indent <= row.indent: issue("Expected an indented conditional displayable.", "layeredimage-condition")
		else:
			var child_indent: int = rows[cursor].indent
			while cursor < rows.size() and rows[cursor].indent > row.indent:
				var child: Dictionary = rows[cursor]; cursor += 1; line = child.line
				if child.indent != child_indent: issue("Conditional displayable transforms require native scene adaptation.", "layeredimage-condition"); continue
				if child.text.begins_with("if ") and child.text.ends_with(":"):
					if branch.has("nested"): issue("Only one nested conditional per branch is supported.", "layeredimage-condition")
					branch["nested"] = layered_conditions(child, depth + 1)
					continue
				layered_clause(child.text, branch, ["when", "at"] + preload("res://addons/rendot/editor/native_proxy_import.gd").PROPERTIES, true)
		if branch.has("image") == branch.has("nested"): issue("Each if, elif or else branch requires one displayable or one nested condition.", "layeredimage-condition", "error", file, row.line)
		branches.append(branch)
		if header == "else:" or cursor >= rows.size() or rows[cursor].indent != row.indent: break
		var next: Dictionary = rows[cursor]
		if next.text != "else:" and not (str(next.text).begins_with("elif ") and str(next.text).ends_with(":")): break
		row = next; cursor += 1
	return branches

func layered_clause(source: String, properties: Dictionary, allowed: Array, displayable: bool) -> void:
	var parser := Expr.new(); parser.tokens = parser.lex(source)
	while parser.cursor < parser.tokens.size() and parser.error.is_empty():
		var key := parser.peek()
		if key == "pass": parser.take(); continue
		if key in allowed:
			parser.take()
			if properties.has(key) and not (key == "multiple" and properties[key] == false): issue("Duplicate layeredimage property: " + key, "layeredimage")
			if key in ["auto", "multiple", "default"]: properties[key] = true
			elif key == "at":
				var transforms := [parser.expression(0)]
				while parser.peek() == ",":
					parser.take(); transforms.append(parser.expression(0))
				properties[key] = transforms[0] if transforms.size() == 1 else {"type": "Tuple", "elts": transforms}
			elif key in preload("res://addons/rendot/editor/native_proxy_import.gd").PROPERTIES:
				properties[key] = parser.expression(0)
			elif key == "when":
				var start := parser.cursor
				parser.expression(0)
				if parser.cursor <= start: parser.fail("When requires an attribute condition."); break
				var condition: String = source.substr(parser.tokens[start].start, parser.tokens[parser.cursor - 1].end - parser.tokens[start].start)
				var problem := preload("res://addons/rendot/presentation/appearance_part.gd").condition_error(condition)
				if not problem.is_empty(): issue(problem, "layeredimage")
				properties[key] = condition
			else:
				if parser.cursor >= parser.tokens.size(): parser.fail(key + " requires an identifier."); break
				var token: Dictionary = parser.tokens[parser.cursor]
				if token.kind == "literal" and not token.get("value") is String: issue(key + " requires a literal identifier; computed formatting needs native adaptation.", "layeredimage")
				if token.kind != "literal" and token.text in LABEL_KEYWORDS: issue(key + " requires a literal identifier; computed formatting needs native adaptation.", "layeredimage")
				var value: String = str(token.get("value", token.text)) if token.kind == "literal" else token.text
				parser.take()
				if not value.is_valid_identifier(): issue(key + " requires a literal identifier; computed formatting needs native adaptation.", "layeredimage")
				properties[key] = value
		elif displayable:
			var value: Dictionary
			if key == "null": parser.take(); value = Expr.constant(null)
			else: value = parser.expression(0)
			if value.get("type") == "Call" and value.func.get("id") == "Null" and value.args.is_empty() and value.keywords.is_empty(): value = Expr.constant(null)
			if properties.has("image"): issue("Layeredimage parts accept one displayable; additional properties require native adaptation.", "layeredimage")
			properties["image"] = value
			if value.get("type") != "Constant" or not (value.get("value") == null or value.get("value") is String): issue("Layeredimage displayables currently require literal image/asset names or null. Use native scene children for other representations.", "layeredimage")
		else: issue("Layeredimage property requires native adaptation: " + key, "layeredimage"); break
	if not parser.error.is_empty(): issue(parser.error, "layeredimage")

func copy_images(record: Dictionary, automatic_images: PackedStringArray) -> void:
	record["copies"] = []
	var exact: bool = record.get("exact", false)
	if exact and not program.images.has(record.old) and (record.priority < 0 or record.old not in automatic_images):
		issue("Image registration requires an existing image: " + record.old, "image-registration", "error", record.file, record.line)
		return
	if record.old == record.new: return
	var matches := func(name): return name == record.old or not exact and name.begins_with(record.old + " ")
	var names: Array = program.images.keys().filter(matches)
	if record.priority >= 0:
		for name in automatic_images:
			if matches.call(name) and not program.images.has(name): names.append(name)
	# Keep overlapping families stable when emitting one native declaration per copy.
	# Expanding the prefix reads longest names first. Shortening it reverses the order.
	if record.new.begins_with(record.old + " "): names.sort_custom(func(a, b): return a.length() > b.length())
	elif record.old.begins_with(record.new + " "): names.sort_custom(func(a, b): return a.length() < b.length())
	for name: String in names:
		var target: String = record.new + name.substr(record.old.length())
		var automatic: bool = not program.images.has(name)
		record.copies.append({"name":target, "source":name, "automatic":automatic})
		program.images[target] = {"expression":Expr.constant(name), "atl":null, "file":record.file, "line":record.line} if automatic else program.images[name]

func resolve_layered_images(automatic_images: PackedStringArray) -> void:
	var names: Array = Array(automatic_images)
	var geometry := preload("res://addons/rendot/editor/native_proxy_import.gd").new()
	var transforms := {}
	var custom_scans := []
	for record in program.native_initialization:
		var setting := str(record.name) if record.kind == "define" else Expressions.new().call_name(record.target) if record.kind == "set" else ""
		if setting not in ["config.image_directories", "config.images_directory", "config.image_extensions", "config.late_images_scan"]: continue
		var value: Dictionary = record.value
		var ordinary: bool = value.get("type") == "Constant" and (setting == "config.images_directory" and value.get("value") == null or setting == "config.late_images_scan" and value.get("value") == false)
		if setting == "config.image_directories":
			ordinary = not record.has("guards") and value.get("type") in ["List", "Tuple"]
			var directories := []
			if ordinary:
				for item in value.elts:
					if item.get("type") != "Constant" or not item.value is String or item.value.strip_edges().is_empty() or item.value.is_absolute_path() or ".." in item.value.split("/") or "\\" in item.value:
						ordinary = false
						break
					directories.append(item.value.trim_suffix("/"))
			if ordinary: program["image_directories"] = directories
			else: issue("Image search requires a literal list of relative directories.", "configuration", "error", record.file, record.line)
		if record.has("guards") or not ordinary: custom_scans.append(record)
	for record in program.native_initialization:
		geometry.capture(record)
		if record.kind == "image_copy": names.append(record.name)
		if record.kind == "copy_images":
			for copy in record.copies: names.append(copy.name)
		if record.kind == "transform" and not record.has("guards"): transforms[record.name] = record.value
		if record.kind != "image": continue
		var name: String = record.name
		var definition: Dictionary = record.value
		if definition.has("source_composition"):
			geometry.error = ""
			var composition := preload("res://addons/rendot/editor/native_composition_import.gd").new()
			definition["composition"] = composition.read(definition.source_composition, geometry)
			var message: String = composition.error
			if record.has("guards"): message = "Conditional image composition registration requires native adaptation."
			if not message.is_empty():
				var expression: Dictionary = definition.source_composition
				var constructor := Expressions.new().call_name(expression.func)
				var origin: Dictionary = definition.get("source_origin", {})
				if authoring_profile == "rendot-v1" and not record.has("guards") and not geometry.error.is_empty() and constructor in ["Image", "Solid", "Frame", "Composite", "LiveComposite"]:
					# Keep existing RenDot displayables whose arguments are evaluated at runtime.
					definition.erase("composition")
					definition.erase("source_composition")
					definition.erase("native_ready")
					definition["expression"] = expression
					var previous_file := file
					var previous_line := line
					file = record.file
					line = record.line
					audit_expression(expression)
					file = previous_file
					line = previous_line
				else:
					definition.native_ready = false
					issue(message, "native-composition", "error", origin.get("file", record.file), origin.get("line", record.line))

		var available := names.duplicate(); available.sort()
		if not record.has("guards") and name not in names: names.append(name)
		if not definition.has("source_parts"): continue
		var before := issues.size()
		var parts := []
		var patterns := []
		if not definition.properties.is_empty():
			var root := {}
			var settings: Dictionary = definition.properties.merged({"file": definition.file, "line": definition.line})
			layered_geometry(settings, {}, geometry, transforms, root)
			if not root.is_empty(): definition["root_geometry"] = root
		for item in definition.source_parts:
			if item.has("conditions"):
				var branches := layered_branches(name, definition, item.conditions, geometry, transforms)
				parts.append({"conditions": branches, "file": item.file, "line": item.line})
				continue
			if not item.has("group"):
				parts.append(layered_part(name, definition, item, {}, geometry, transforms)); continue
			var group: Dictionary = item.group
			var explicit := []
			for child in item.children:
				explicit.append(child.attribute)
				parts.append(layered_part(name, definition, child, group, geometry, transforms))
			if not group.get("auto", false): continue
			for scan in custom_scans: issue("Automatic layered groups with custom or late image scanning require explicit native scene adaptation: " + (str(scan.name) if scan.kind == "define" else Expressions.new().call_name(scan.target)), "layeredimage-scan", "error", scan.file, scan.line)
			if str(group.name).is_empty(): issue("Anonymous multiple groups cannot use auto.", "layeredimage", "error", group.file, group.line); continue
			var pattern := layered_name(name, group.name, group.get("variant", ""), "")
			patterns.append(pattern)
			for image_name in available:
				if not str(image_name).begins_with(pattern): continue
				var attribute: String = str(image_name).trim_prefix(pattern)
				if not attribute.is_valid_identifier() or attribute in explicit: continue
				parts.append(layered_part(name, definition, {"attribute": attribute, "image": Expr.constant(image_name), "automatic": true, "file": group.file, "line": group.line}, group, geometry, transforms))
		definition["parts"] = parts
		definition["auto_patterns"] = patterns
		var problem := preload("res://addons/rendot/presentation/appearance_profile.gd").data_error(definition.appearance)
		if not problem.is_empty(): issue(problem, "layeredimage", "error", definition.file, definition.line)
		if issues.size() != before: definition.native_ready = false

func layered_branches(name: String, definition: Dictionary, items: Array, geometry, transforms: Dictionary) -> Array:
	var branches := []
	for branch in items:
		if not branch.has("image") and not branch.has("nested"): continue
		if branch.has("nested"): branch["image"] = Expr.constant(null)
		var part := layered_part(name, definition, branch, {}, geometry, transforms)
		part["condition"] = branch.condition
		if branch.has("nested"):
			for child in layered_branches(name, definition, branch.nested, geometry, transforms):
				child.condition = {"type": "BoolOp", "op": {"type": "And"}, "values": [part.condition, child.condition]}
				if not part.when.is_empty():
					child.when = part.when if child.when.is_empty() else "(" + part.when + ") and (" + child.when + ")"
				if part.has("transforms"):
					child["transforms"] = child.get("transforms", []) + part.transforms
					child.erase("integer_paths")
					var paths := []
					geometry.Numbers.collect(child, [], paths)
					child["integer_paths"] = paths
				branches.append(child)
		# A matched parent with no matching child still consumes this branch.
		branches.append(part)
	return branches

static func layered_name(name: String, group: String, variant: String, attribute: String) -> String:
	return name.replace(" ", "_") + ("_" + group if not group.is_empty() else "") + ("_" + variant if not variant.is_empty() else "") + "_" + attribute

func layered_part(name: String, definition: Dictionary, source: Dictionary, group: Dictionary, geometry, transforms: Dictionary) -> Dictionary:
	var attribute: String = source.attribute
	if not attribute.is_empty() and not str(group.get("prefix", "")).is_empty(): attribute = str(group.prefix) + "_" + attribute
	var profile: Dictionary = definition.appearance
	if not attribute.is_empty():
		if attribute not in profile.attributes: profile.attributes.append(attribute)
		if not str(group.get("name", "")).is_empty() and not group.get("multiple", false):
			var members: Array = profile.groups.get_or_add(group.name, [])
			if attribute not in members: members.append(attribute)
		if source.get("default", false):
			if attribute not in profile.defaults: profile.defaults.append(attribute)
	if source.has("variant") and group.has("variant"): issue("Attribute and group variants cannot be combined.", "layeredimage", "error", source.file, source.line)
	if source.has("variant") and source.has("image"): issue("Attribute variants require an omitted displayable.", "layeredimage", "error", source.file, source.line)
	var image: Dictionary = source.get("image", Expr.constant(layered_name(name, str(group.get("name", "")) if not group.get("multiple", false) else "", source.get("variant", group.get("variant", "")), source.attribute)))
	if not source.get("automatic", false) and image.get("type") == "Constant" and image.get("value") is String and definition.properties.has("image_format"):
		var format: String = definition.properties.image_format
		if RegEx.create_from_string("\\{(?!image\\}|name\\})").search(format): issue("Image format supports {image} and {name}; other formatting requires native adaptation.", "layeredimage", "error", source.file, source.line)
		else: image = Expr.constant(format.replace("{image}", image.value).replace("{name}", name.replace(" ", "_")))
	var condition: String = source.get("when", "")
	if group.has("when"): condition = "(" + group.when + ")" + (" and (" + condition + ")" if not condition.is_empty() else "")
	var result := {"attribute": attribute, "image": image, "when": condition, "file": source.file, "line": source.line}
	layered_geometry(source, group, geometry, transforms, result)
	return result

func layered_geometry(source: Dictionary, group: Dictionary, geometry, transforms: Dictionary, result: Dictionary) -> void:
	geometry.error = ""
	var chain: Array = geometry.transforms(source.get("at", group.get("at", Expr.constant(null))), program, transforms)
	var properties := {}
	for layer in [group, source]:
		var current := {}
		for key in layer:
			if key in geometry.PROPERTIES: current[key] = geometry.pure(layer[key])
		geometry.validate(current)
		# Group properties and local properties share one wrapper, with local setters last.
		if geometry.error.is_empty(): properties.merge(geometry.normalized(current), true)
	if not properties.is_empty(): chain.append(properties)
	if not chain.is_empty():
		result["transforms"] = chain
		var paths := []
		geometry.Numbers.collect(result, [], paths)
		result["integer_paths"] = paths
	if not geometry.error.is_empty(): issue(geometry.error, "layeredimage-transform", "error", source.file, source.line)

func record_initialization(kind: String, data: Dictionary, priority := 0) -> void:
	var record := {"kind": kind, "priority": init_priority if in_init else int(init_origin.get("offset", init_offset)) + priority, "origin": init_origin.duplicate(), "file": file, "line": line, "sequence": program.native_initialization.size() + program.native_defaults.size()}
	record.merge(data)
	if not init_guards.is_empty(): record["guards"] = init_guards.duplicate()
	program["native_defaults" if kind == "default" else "native_initialization"].append(record)

func initialization_loop(header: String, indent: int, source_python := false) -> void:
	var parts := split_clause(header.trim_prefix("for ").trim_suffix(":"), "in")
	if parts.size() != 2 or parts[0].is_empty() or parts[1].is_empty():
		issue("Expected for target in collection:", "initialization")
		skip_children(indent)
		return
	var parser := Expr.new()
	var target := parser.parse("(" + parts[0] + ")")
	if not parser.error.is_empty() or not NativeAPI.target_valid(target):
		issue("Expected a writable iteration target.", "initialization")
		skip_children(indent)
		return
	audit_binding(target, true)
	var source := expr(parts[1])
	if source_python and init_guards.is_empty() and cursor < rows.size() and rows[cursor].text.begins_with("renpy."):
		var end := cursor
		while end < rows.size() and rows[end].indent > indent: end += 1
		var table := preload("res://addons/rendot/language/import_initializers.gd").image_loop(rows.slice(cursor, end), target, source)
		if not table.is_empty():
			cursor = end
			if table.has("error"):
				issue(table.error, "image-registration")
				return
			var header_line := line
			var start: int = program.native_initialization.size()
			for command in table.commands:
				line = command.line
				register_image_call(command.node)
			line = header_line
			var registrations: Array = program.native_initialization.slice(start)
			for name in table.bindings:
				record_initialization("set", {"target":{"type":"Name", "id":name}, "value":Expr.constant(table.bindings[name])})
			program.get_or_add("image_loops", {}).get_or_add(file, {})[line] = {"registrations":registrations, "bindings":table.bindings}
			return
	var identifier: int = program.native_initialization.size() + program.native_defaults.size()
	record_initialization("for", {"iteration_id":identifier, "target":target, "value":source})
	var defaults: int = program.native_defaults.size()
	init_guards.append(identifier)
	if source_python: initialization_block(indent)
	else: child_block(indent, true)
	init_guards.pop_back()
	if program.native_defaults.size() != defaults:
		issue("Declare defaults outside initialization loops.", "initialization")

func initialization_branch(header: String, indent: int, source_python := false) -> void:
	var previous: Array = []
	while true:
		var test := Expr.constant(true) if header == "else:" else expr(header.trim_suffix(":").substr(5 if header.begins_with("elif ") else 3))
		var identifier: int = program.native_initialization.size() + program.native_defaults.size()
		record_initialization("branch", {"branch_id": identifier, "previous": previous.duplicate(), "test": test})
		previous.append(identifier)
		init_guards.append(identifier)
		if source_python: initialization_block(indent)
		else: child_block(indent, true)
		init_guards.pop_back()
		if header == "else:" or cursor >= rows.size() or rows[cursor].indent != indent: break
		var next: String = rows[cursor].text
		if not (next == "else:" or next.begins_with("elif ") and next.ends_with(":")): break
		header = next
		line = rows[cursor].line
		cursor += 1

func initialization_block(indent: int) -> void:
	if cursor >= rows.size() or rows[cursor].indent <= indent: return
	var child_indent: int = rows[cursor].indent
	while cursor < rows.size() and rows[cursor].indent > indent:
		var row: Dictionary = rows[cursor]
		cursor += 1
		line = row.line
		if row.indent != child_indent:
			issue("Unsupported initialization nesting.", "initialization")
			continue
		if row.text.begins_with("def ") or row.text.begins_with("class "):
			issue("Custom native implementation required: " + row.text.get_slice("\n", 0), "custom-python")
			skip_children(child_indent)
		elif row.text.begins_with('"""') or row.text.begins_with("'''"): pass
		elif row.text.begins_with("for ") and row.text.ends_with(":"):
			initialization_loop(row.text, child_indent, true)
		elif row.text.begins_with("if ") and row.text.ends_with(":"):
			initialization_branch(row.text, child_indent, true)
		elif row.text.ends_with(":"):
			issue("Initialization control flow requires adaptation: " + row.text, "initialization")
			skip_children(child_indent)
		else: initialization_statement(row.text)

func bind_math(imported: Dictionary) -> void:
	var names: Dictionary = program.get_or_add("math_names", {})
	for name in imported.names:
		var reserved: bool = name in Expressions.BUILTIN_ARITIES or name in Expressions.CONSTRUCTORS or name in NativeAPI.SOURCE_NAMES
		var conflict: bool = names[name] != imported.names[name] if names.has(name) else program.definitions.has(name) or program.default_expressions.has(name)
		if reserved or conflict or name in ["renpy", "config", "persistent", "store", "gui", "audio", "True", "False", "None", "_", "__", "_p"]:
			issue("Conflicting math import: " + name, "initialization")
			return
	names.merge(imported.names)
	for name in imported.names:
		if imported.names[name] == "math": math_modules[name] = true
	math_calls.merge(imported.calls)
	program["math_calls"] = math_calls
	var assignments := []
	program.get_or_add("math_imports", {}).get_or_add(file, {})[line] = assignments
	for name in imported.values:
		var assignment: String = name + " = " + JSON.stringify(imported.values[name], "", true, true)
		assignments.append(assignment)
		initialization_statement(assignment)

func register_image_call(node: Dictionary) -> void:
	var copy := Expressions.new().call_name(node.func) == "renpy.copy_images"
	var registration := preload("res://addons/rendot/language/import_initializers.gd").image_registration(node, copy)
	if registration.has("error"): issue(registration.error, "image-registration")
	elif registration.has("old"): record_initialization("copy_images", registration)
	else: declaration("image " + registration.name, -1, {"kind":"image", "name":registration.name, "node":registration.d, "block":false})

func initialization_statement(text: String) -> void:
	if text == "pass": return
	if authoring_profile != "rendot-v1" and init_guards.is_empty() and (text.begins_with("import ") or text.begins_with("from ")):
		var imported := preload("res://addons/rendot/language/import_initializers.gd").math_import(text)
		if not imported.is_empty():
			bind_math(imported)
			return
	if text == "import base64" and authoring_profile != "rendot-v1":
		if not init_guards.is_empty(): issue("Conditional decoder module import requires native adaptation.", "initialization")
		return # Only im.Data's pure byte reader consumes this source namespace.
	var augmented := Expr.new()
	augmented.tokens = augmented.lex(text)
	if not augmented.tokens.is_empty():
		var target := augmented.expression(0)
		if augmented.peek() in AUGMENT_OPERATORS or augmented.peek() == "=" and target.get("type") == "Subscript":
			var previous := in_init
			in_init = true
			native_statement("set " + text)
			in_init = previous
			return
	var assignment := RegEx.create_from_string("^([A-Za-z_][A-Za-z_0-9.]*)\\s*=\\s*([\\s\\S]+)$").search(text)
	if assignment:
		var definition := "define " + text
		declaration(definition, -1, Document.declaration_header(definition))
		return
	var parser := Expr.new()
	var node := parser.parse(text)
	if parser.error.is_empty() and node.type == "Call":
		var name := Expressions.new().call_name(node.func)
		if name in ["renpy.image", "renpy.copy_images"] and authoring_profile != "rendot-v1":
			if not init_guards.is_empty():
				issue("Conditional image registration requires native adaptation.", "image-registration")
				return
			register_image_call(node)
			return
		if name in ["define.move_transitions", "_define.move_transitions"] and authoring_profile != "rendot-v1":
			if not init_guards.is_empty():
				issue("Conditional movement families require native adaptation.", "initialization")
				return
			var family := preload("res://addons/rendot/language/import_initializers.gd").movement_family(node)
			if family.has("error"): issue(family.error, "initialization")
			else:
				for definition in family.declarations: declaration(definition, -1, Document.declaration_header(definition))
			return
		if not preload("res://addons/rendot/language/import_initializers.gd").search_directory(node).is_empty():
			issue("External SDK asset search directory is copied into the game during import.", "asset-search", "warning")
			return
		if not init_guards.is_empty() and name in ["gui.init", "renpy.add_layer", "renpy.music.register_channel", "renpy.music.set_mixer", "achievement.register", "build.classify"]:
			issue("Conditional static configuration requires native adaptation: " + name, "initialization")
			return
		if node.func.type == "Attribute" and (node.func.attr in Expressions.Gallery.METHODS or node.func.attr == "add"):
			audit_expression(node)
			record_initialization("call", {"value": node})
			return
		if preload("res://addons/rendot/language/import_initializers.gd").export_call(node):
			program.get_or_add("export_rules", []).append({"source": text, "file": file, "line": line})
			issue("Packaging rule not applied. Configure the export preset: " + text, "export-policy", "warning")
			return
		if name == "gui.init" and node.args.size() in [2, 3] and node.args.slice(0, 2).all(func(arg): return arg.type == "Constant" and (arg.value is int or arg.value is float)):
			if preload("res://addons/rendot/language/import_initializers.gd").canvas_fov(node) <= 0.0:
				issue("gui.init requires a literal field of view between 0 and 180 degrees.", "configuration")
				return
			program["design_size"] = [node.args[0].value, node.args[1].value]
			program.definitions["config.screen_width"] = node.args[0]
			program.definitions["config.screen_height"] = node.args[1]
			record_initialization("define", {"name": "config.screen_width", "value": node.args[0]})
			record_initialization("define", {"name": "config.screen_height", "value": node.args[1]})
			return
		if name in ["config.overlay_screens.append", "config.character_id_prefixes.append"] and node.args.size() == 1 and node.keywords.is_empty():
			audit_expression(node.args[0])
			record_initialization("append", {"target": node.func.value, "value": node.args[0]})
			return
		if node.func.type == "Attribute" and node.func.attr == "append" and node.args.size() == 1 and node.keywords.is_empty() and NativeAPI.target_valid(node.func.value):
			audit_expression(node.args[0])
			record_initialization("augment", {"target": node.func.value, "operator": "Add", "value": {"type": "List", "elts": node.args}})
			return
		if name == "achievement.register" and authoring_profile == "renpy-source-v1":
			var registration := preload("res://addons/rendot/language/import_initializers.gd").achievement(node)
			if registration.is_empty():
				issue("Use a literal achievement ID and optional stat_max, steam or steam_stat.", "achievement")
				return
			program.get_or_add("source_achievements", []).append(registration)
			return
		if name == "renpy.add_layer" and authoring_profile == "renpy-source-v1":
			var options := preload("res://addons/rendot/language/import_initializers.gd").stage_layer(node)
			if options.has("error"): issue(options.error, "stage-layers")
			else: record_initialization("add_layer", {"options": options})
			return
		if name == "renpy.music.set_mixer":
			var evaluator := Expressions.new()
			var args := []
			var kwargs := {}
			for item in node.args: args.append(evaluator.eval_node(item, {}))
			for keyword in node.keywords:
				if kwargs.has(keyword.arg):
					issue("Duplicate mixer parameter.", "initialization")
					return
				kwargs[keyword.arg] = evaluator.eval_node(keyword.value, {})
			var problem := preload("res://addons/rendot/runtime/audio_clip.gd").value_error("music.set_mixer", args, kwargs)
			if not evaluator.error.is_empty() or not problem.is_empty():
				issue("Use a literal channel and mixer. " + problem, "initialization")
				return
			var channel: String = args[0] if args.size() > 0 else kwargs.channel
			var mixer: String = args[1] if args.size() > 1 else kwargs.mixer
			var fallback: bool = args[2] if args.size() > 2 else kwargs.get("default", false)
			var channels: Dictionary = program.get_or_add("audio_channels", {})
			if not fallback or not channels.has(channel) and not preload("res://addons/rendot/runtime/mixer_actions.gd").DEFAULT_CHANNELS.has(channel):
				channels[channel] = mixer
			return
		if name == "renpy.music.register_channel":
			var evaluator := Expressions.new()
			var parameters := ["name", "mixer", "loop"]
			var options := {}
			if node.args.size() > parameters.size():
				issue("Additional audio channel settings require a native channel scene.", "initialization")
				return
			for index in node.args.size(): options[parameters[index]] = evaluator.eval_node(node.args[index], {})
			for keyword in node.keywords:
				if keyword.arg not in parameters or options.has(keyword.arg):
					issue("Unsupported or duplicate audio channel setting: " + str(keyword.arg), "initialization")
					return
				options[keyword.arg] = evaluator.eval_node(keyword.value, {})
			var channel = options.get("name")
			var mixer = options.get("mixer", "sound")
			if evaluator.error.is_empty() and channel is String and not channel.is_empty() and mixer is String and (options.get("loop") == null or options.loop is bool):
				program.get_or_add("audio_channels", {})[channel] = mixer
				if options.get("loop") != null: program.get_or_add("audio_channel_loops", {})[channel] = options.loop
				return
		if record_schemas.has(name) or function_signatures.has(name) or math_calls.has(name) or NativeAPI.canonical_name(name) in NativeAPI.names() and NativeAPI.canonical_name(name) not in NativeAPI.SUSPENDING:
			audit_expression(node)
			record_initialization("call", {"value": node})
			return
	issue("Initialization requires a native adapter: " + text.get_slice("\n", 0), "initialization")

func parallax_options(source: String, inline: bool) -> Dictionary:
	if source == "default" and not inline: return {}
	if source == "off": return {"enabled": false}
	var normalized := RegEx.create_from_string("\\s*=\\s*").sub(source, "=", true)
	var words := normalized.split(" ", false)
	if words.is_empty() or words[0] != "on":
		issue("Use parallax on or parallax off." if inline else "Use parallax on, parallax off or parallax default.", "parallax")
		return {}
	var options := {"enabled": true}
	for word in words.slice(1):
		var pair := word.split("=", true, 1)
		if pair.size() != 2 or pair[0] not in ["yaw", "pitch", "edge", "speed"] or not pair[1].is_valid_float():
			issue("Expected a numeric parallax option, e.g. yaw=8 pitch=4 edge=0.2 speed=45.", "parallax")
			return {}
		if options.has(pair[0]):
			issue("Duplicate parallax option: " + pair[0], "parallax")
			return {}
		options[pair[0]] = pair[1].to_float()
	var problem := WorldState.look_error(WorldState.PARALLAX.merged(options, true))
	if not problem.is_empty(): issue(problem, "parallax")
	return options

func statement(text: String, indent: int) -> void:
	if text == "pass": return
	if authoring_profile == "rendot-v1" and text.begins_with("checkpoint "):
		var checkpoint_line := line
		var header := RegEx.create_from_string("^checkpoint\\s+([A-Za-z_][A-Za-z_0-9]*)\\s+([1-9][0-9]{0,8})\\s*:$").search(text)
		var first: int = program.instructions.size()
		child_block(indent)
		if header == null:
			issue("Expected checkpoint <identifier> <version>:", "checkpoint", "error", file, checkpoint_line)
			return
		var name := header.get_string(1)
		if checkpoint_ids.has(name) or first >= program.instructions.size() or program.instructions[first].has("save_anchor"):
			issue("Checkpoint IDs must be unique and mark an executable statement.", "checkpoint", "error", file, checkpoint_line)
			return
		checkpoint_ids[name] = true
		program.instructions[first]["save_anchor"] = {"id": name, "version": header.get_string(2).to_int()}
		return
	if authoring_profile == "rendot-v1" and text.begins_with("ending."):
		var command := ending_command.search(text)
		if ending_ids.is_empty(): issue("Set Ending Ids in GameConfig to enable ending commands.", "ending")
		elif not command: issue("Expected ending.<id or all>.<lock or unlock>.", "ending")
		elif command.get_string(1) != Endings.ALL and command.get_string(1) not in ending_ids:
			issue("Unknown ending ID: " + command.get_string(1), "ending")
		elif not Endings.ACTIONS.has(command.get_string(2)):
			issue("Unknown ending action: " + command.get_string(2), "ending")
		else:
			var service: String = Endings.ACTIONS[command.get_string(2)]
			native_statement("invoke " + service + "(" + JSON.stringify(command.get_string(1)) + ")")
		return
	if text.begins_with("set ") or text.begins_with("invoke "):
		native_statement(text)
		return
	if authoring_profile == "rendot-v1" and (text == "python:" or text.begins_with("$ ")):
		issue("Use set or invoke in native scenarios.", "source-statement")
		skip_children(indent)
		return
	if text.begins_with("$ "):
		emit("python", {"body": [python_statement(text.substr(2))]})
		return
	if text == "python:":
		emit("python", {"body": python_children(indent)})
		return
	if text == "return" or text.begins_with("return "):
		var value := expr(text.substr(6).strip_edges())
		if has_suspending_call(value):
			issue("Return expressions cannot suspend. Invoke the service before returning its result.", "native-suspension")
		emit("return", {"value": value})
		return
	if text.begins_with("if ") and text.ends_with(":"):
		branch(text, indent)
		return
	if text.begins_with("while ") and text.ends_with(":"):
		var condition := text.substr(6).trim_suffix(":")
		var test := expr(condition, false, false, true)
		var header: int = program.instructions.size()
		emit("branch", {"branches": [[test, header + 1]], "loop": true})
		branch_headers[header + 1] = "While " + condition
		child_block(indent)
		emit("noop", {"next": header})
		program.instructions[header].next = program.instructions.size()
		return
	var menu_header := Document.menu_header.search(text)
	if menu_header != null:
		var menu_data := {}
		if not menu_header.get_string(1).is_empty():
			var menu_label := qualify_label(menu_header.get_string(1))
			menu_data.choice_location = "label/" + menu_label
			if program.labels.has(menu_label): issue("Duplicate label: " + menu_label, "duplicate")
			else:
				current_label = menu_label
				program.labels[menu_label] = emit("label", {"name": menu_label, "parameters": []})
				program.label_lines[menu_label] = line
		if not menu_header.get_string(2).is_empty(): menu_data.arguments = label_arguments(menu_header.get_string(2), "Menu")
		menu(indent, menu_data)
		return
	if text.begins_with("with "):
		emit("transition", {"expression": expr(text.substr(5)), "blocking": true})
		return
	if text.begins_with("call screen ") or text.begins_with("show screen ") or text.begins_with("hide screen "):
		var command := text.get_slice(" ", 0) + " screen"
		var transition := split_clause(text.substr(command.length()).strip_edges(), "with")
		var screen_transition = expr(transition[1]) if transition.size() > 1 else null
		if screen_transition != null:
			interface_effects.append({"value": screen_transition, "code": "screen-transition", "file": file, "line": line})
		var route: String = transition[0]
		var screen := {"name": ""}
		var args := []
		if route.begins_with("expression "):
			var parts := split_clause(route.substr(11), "pass")
			var target := expr(parts[0])
			if target.type == "Constant":
				if not target.value is String or not target.value.is_valid_identifier():
					issue("Screen expressions must return a screen name.", "screen-call"); return
				screen.name = target.value
			else:
				screen["expression"] = target
			if parts.size() > 1:
				if command == "hide screen":
					issue("Only show and call accept screen arguments.", "screen-call"); return
				args = label_arguments(parts[1], "Screen")
				for arg in args:
					if arg[0] in ["*", "**"]:
						issue("Unpacking screen arguments is unsupported.", "screen-call"); return
		else:
			var invocation_parser := Expr.new()
			var invocation := invocation_parser.parse(route)
			if not invocation_parser.error.is_empty(): issue(invocation_parser.error, "screen-call")
			var name: String = invocation.get("id", "")
			if invocation.type == "Call":
				name = invocation.func.get("id", "")
				for arg in invocation.args:
					args.append([null, arg])
				for keyword in invocation.keywords:
					args.append([keyword.arg, keyword.value])
				for argument in args:
					audit_expression(argument[1])
					if has_suspending_call(argument[1]): issue("Screen arguments cannot suspend; invoke the service before the call.", "call-arguments")
			screen.name = name
		emit("statement", {"command": command, "data": screen, "arguments": args, "screen_transition": screen_transition if command == "call screen" else null})
		if screen_transition != null and command != "call screen": emit("transition", {"expression": screen_transition, "kind": "screen", "blocking": true})
		return
	if text.begins_with("jump ") or text.begins_with("call "):
		var kind := text.get_slice(" ", 0)
		var target := text.substr(kind.length()).strip_edges()
		var return_label := ""
		if kind == "call":
			var annotation := split_clause(target, "from")
			target = annotation[0]
			if annotation.size() > 1:
				return_label = qualify_label(annotation[1])
				if not RegEx.create_from_string("^[A-Za-z_][A-Za-z_0-9.]*$").search(return_label):
					issue("Call return label must be an identifier.", "call-arguments"); return
		var arguments := []
		var target_node: Dictionary
		if target.begins_with("expression "):
			var parts: Array = split_clause(target.substr(11), "pass") if kind == "call" else [target.substr(11)]
			target_node = expr(parts[0])
			if parts.size() > 1: arguments = label_arguments(parts[1])
		else:
			var invocation := Document.label_target_header.search(target)
			if not invocation: issue("Label target must be an identifier or an expression.", "call-arguments"); return
			target_node = Expr.constant(qualify_label(invocation.get_string(1)))
			var tail := invocation.get_string(2).strip_edges()
			var separator := split_clause(tail, "pass")
			if kind == "call" and separator.size() > 1 and separator[0].is_empty(): tail = separator[1]
			if not tail.is_empty():
				if kind != "call": issue("Jump does not accept label arguments.", "call-arguments"); return
				arguments = label_arguments(tail)
		emit(kind, {"target": target_node, "arguments": arguments, "global_label": current_label.get_slice(".", 0)})
		if not return_label.is_empty():
			if program.labels.has(return_label): issue("Duplicate label: " + return_label, "duplicate")
			else: program.labels[return_label] = emit("label", {"name": return_label, "parameters": []})
		return
	if text.begins_with("show layer ") or text.begins_with("camera ") or text in ["camera", "camera:"]:
		var command := "camera" if text.begins_with("camera") else "show layer"
		var parts := split_clause(text.substr(command.length()).trim_suffix(":").strip_edges(), "at")
		var layer := "master" if command == "camera" and parts[0].is_empty() else parts[0]
		if not RegEx.create_from_string("^[A-Za-z_][A-Za-z_0-9]*$").search(layer): issue("Expected a stage layer name.", "stage-layers")
		program.get_or_add("stage_call_layers", []).append({"file": file, "line": line, "layer": layer})
		var data := {"layer": layer, "at": [], "atl": null}
		if parts.size() > 1:
			for transform in split_expressions(parts[1]): data.at.append(expr(transform))
			if data.at.is_empty(): issue("Expected a transform after at.", "atl")
		if text.ends_with(":"): data.atl = atl_block(indent)
		emit("statement", {"command": command, "data": data})
		return
	if text.get_slice(" ", 0) == "parallax":
		emit("statement", {"command": "parallax", "data": parallax_options(text.trim_prefix("parallax").strip_edges(), false)})
		return
	if text.get_slice(" ", 0) in ["scene3d", "camera3d"]:
		var parts := split_clause(text, "with")
		var scene_change := text.get_slice(" ", 0) == "scene3d"
		var words := parts[0].split(" ", false, 2 if scene_change else 1)
		var local_look := {}
		if scene_change and words.size() == 3:
			var marker := words[2].rfind(" parallax ")
			if marker >= 0:
				local_look = parallax_options(words[2].substr(marker + " parallax ".length()).strip_edges(), true)
				words[2] = words[2].left(marker).strip_edges()
		if words.size() != (3 if scene_change else 2) or (scene_change and not words[1].is_valid_unicode_identifier()) or not preload("res://addons/rendot/runtime/world_catalog.gd").valid_name(words[-1]):
			issue("Expected scene3d WORLD VIEW or camera3d VIEW, optionally followed by with TRANSITION.", "world3d")
			return
		var data := {"world": words[1] if scene_change else "", "view": words[-1]}
		if not local_look.is_empty(): data["parallax"] = local_look
		emit("statement", {"command": words[0], "data": data, "transition_checkpoint": parts.size() > 1})
		if parts.size() > 1: emit("transition", {"expression": expr(parts[1]), "blocking": true})
		return
	if text.begins_with("scene ") or text.begins_with("show ") or text.begins_with("hide ") or text == "scene":
		image_statement(text, indent)
		return
	if text.begins_with("play ") or text.begins_with("queue ") or text.begins_with("stop "):
		audio_statement(text)
		return
	if text.begins_with("voice "):
		program["voice_state_required"] = true
		if text.substr(6).strip_edges() == "sustain": emit("statement", {"command": "voice sustain", "data": {}}); return
		audio_statement("play voice " + text.substr(6))
		program.instructions.back().data["dialogue_voice"] = true
		program.instructions.back().data["loop"] = false
		return
	if text == "pause" or text.begins_with("pause "):
		var delay := text.substr(5).strip_edges()
		# Preserve the existing bare-pause save signature. An explicit zero uses the timed expression path.
		var data := {"delay": delay if not delay.is_empty() else "0"}
		if not delay.is_empty() and (not delay.is_valid_float() or delay.to_float() == 0.0):
			data["duration"] = expr(delay)
			if has_suspending_call(data.duration): issue("Pause duration cannot suspend.", "pause")
		emit("statement", {"command": "pause", "data": data})
		return
	if text.begins_with("window ") or text.begins_with("nvl "):
		var words := text.split(" ", false, 2)
		var window := {}
		if words.size() > 2:
			if words[0] == "window" and words[1] == "auto":
				var parts := words[2].split(" ", false, 1)
				if parts[0] in ["show", "hide"]:
					window[parts[0]] = expr(parts[1] if parts.size() > 1 else "False")
				else: window["auto"] = expr(words[2])
			else: window["transition"] = expr(words[2])
		emit("statement", {"command": words[0] + " " + words[1], "data": {}, "window": window})
		return
	var speech := dialogue(text)
	if not speech.is_empty():
		emit("say", speech)
		return
	issue("Unsupported statement: " + text.get_slice("\n", 0), "statement")
	skip_children(indent)

func native_statement(text: String) -> void:
	if text.begins_with("set "):
		var parser := Expr.new()
		parser.tokens = parser.lex(text.substr(4))
		var target := parser.expression(0)
		audit_binding(target, true)
		var assignment := parser.take()
		var expression := parser.expression(0)
		if not parser.error.is_empty():
			issue(parser.error, "expression")
			return
		if parser.cursor != parser.tokens.size() or not NativeAPI.target_valid(target) or assignment != "=" and assignment not in AUGMENT_OPERATORS or assignment != "=" and target.type not in ["Name", "Attribute", "Subscript"]:
			issue("Expected set <state path> = <expression> or a supported compound assignment.", "native-assignment")
			return
		audit_expression(target)
		audit_expression(expression)
		if has_suspending_call(expression) or has_suspending_call(target):
			issue("Use invoke <call> -> <state path> for a suspending service.", "native-suspension")
			return
		if assignment != "=":
			var record := {"target": target, "operator": AUGMENT_OPERATORS[assignment], "value": expression}
			if in_init: record_initialization("augment", record)
			else: emit("augment", record)
			return
		if in_init:
			record_initialization("set", {"target": target, "value": expression})
			var declared_name := Expressions.new().call_name(target)
			if not declared_name.is_empty(): program.definitions[declared_name] = expression
		else: emit("set", {"target": target, "value": expression})
		return
	var pieces := split_clause(text.substr(7), "->")
	var invocation := expr(pieces[0], not in_init)
	var target := expr(pieces[1]) if pieces.size() > 1 else {}
	audit_binding(target, true)
	if invocation.get("type") != "Call" or not target.is_empty() and not NativeAPI.target_valid(target):
		issue("Expected invoke <registered call>(...) [-> <state path>].", "native-invocation")
		return
	var call_name := Expressions.new().call_name(invocation.func)
	var context_call := NativeAPI.canonical_name(call_name)
	if context_call == "story.rollback" and not target.is_empty(): issue("Rollback cannot return a value.", "rollback")
	if context_call in NativeAPI.EXIT_COMMANDS and not target.is_empty(): issue("Exit commands have no result target.", "story-exit")
	if context_call == "story.reset_all_contexts" and not target.is_empty(): issue("A context reset cannot return a value.", "context-reset")
	if context_call == "story.jump_out_of_context" and not target.is_empty(): issue("A jump out of the context cannot return a value.", "context-jump")
	if call_name == "story.checkpoint" and not target.is_empty(): issue("A checkpoint has no result target.", "rollback")
	if call_name in NativeAPI.SLOT_COMMANDS and not target.is_empty():
		issue("Save slot commands have no result target.", "storage")
	if call_name == "story.exit" and not target.is_empty(): issue("Story exit has no result target; its value is returned to the host.", "story-exit")
	if call_name in Flow.NAMES + ["world3d.play", "world3d.parallax", "world3d.layout", "stage.environment", "stage.transition"] and not target.is_empty(): issue("Stage presentation calls have no result target.", "native-stage")
	if call_name in NativeAPI.FILTER_COMMANDS and not target.is_empty(): issue("Visual filter commands have no result target.", "visual-filters")
	if cg_catalog != null and call_name in CGGallery.COMMANDS and not target.is_empty(): issue("CG gallery commands have no result target.", "cg-gallery")
	for argument in invocation.get("args", []):
		if has_suspending_call(argument): issue("Suspending calls cannot be nested.", "native-suspension")
	for argument in invocation.get("keywords", []):
		if has_suspending_call(argument.value): issue("Suspending calls cannot be nested.", "native-suspension")
	if in_init:
		if has_suspending_call(invocation): issue("Initializers cannot suspend.", "native-suspension"); return
		record_initialization("invoke", {"call": invocation, "target": target})
		var declared_name := Expressions.new().call_name(target) if not target.is_empty() else ""
		if not declared_name.is_empty(): program.definitions[declared_name] = invocation
	else: emit("invoke", {"call": invocation, "target": target})

func has_suspending_call(node) -> bool:
	if node is Dictionary:
		if node.get("type") == "Call" and NativeAPI.canonical_name(Expressions.new().call_name(node.func)) in NativeAPI.SUSPENDING: return true
		for child in node.values():
			if has_suspending_call(child): return true
	elif node is Array:
		for child in node:
			if has_suspending_call(child): return true
	return false

func dialogue(text: String) -> Dictionary:
	var parser := Expr.new()
	var tokens := parser.lex(text)
	if not parser.error.is_empty(): return {}
	var who := ""
	var attributes := []
	var temporary_attributes := []
	var temporary := false
	var index := 0
	var literal_name = null
	if not tokens.is_empty() and tokens[0].kind == "literal" and tokens[0].value is String:
		var candidate := 1
		while candidate < tokens.size() and (tokens[candidate].kind == "name" or tokens[candidate].text in ["-", "@"]): candidate += 1
		if candidate < tokens.size() and tokens[candidate].kind == "literal" and tokens[candidate].value is String:
			literal_name = tokens[0].value
			who = text.substr(tokens[0].start, tokens[0].end - tokens[0].start)
	if not tokens.is_empty() and tokens[0].kind == "name": who = tokens[0].text
	if not who.is_empty():
		index = 1
		while index < tokens.size():
			if tokens[index].text == "@":
				if temporary: return {}
				temporary = true
				index += 1
				continue
			var negative: bool = tokens[index].text == "-"
			if negative: index += 1
			if index >= tokens.size() or tokens[index].kind != "name":
				if negative: return {}
				break
			(temporary_attributes if temporary else attributes).append(("-" if negative else "") + tokens[index].text)
			index += 1
	if temporary and temporary_attributes.is_empty(): return {}
	if index >= tokens.size() or tokens[index].kind != "literal" or not tokens[index].value is String: return {}
	var transition: Dictionary = {}
	var transition_source := ""
	var explicit_identifier := ""
	var interacts := true
	var decorated := false
	var multiple := {}
	var original_text: String = tokens[index].value
	var text_value := original_text
	var suffix_index := index + 1
	while suffix_index < tokens.size():
		match tokens[suffix_index].text:
			"(":
				if not multiple.is_empty(): return {}
				multiple = Document.say_multiple(tokens, suffix_index)
				if multiple.is_empty(): return {}
				if multiple.has("error"):
					issue(multiple.error, "say-multiple")
					return {}
				suffix_index = multiple.end
			"decorate":
				if authoring_profile != "rendot-v1" or decorated: return {}
				decorated = true
				var start: int = tokens[suffix_index].end
				suffix_index += 1
				var depth := 0
				while suffix_index < tokens.size():
					var token: String = tokens[suffix_index].text
					if depth == 0 and token in ["with", "id", "nointeract"]: break
					if token == "(": depth += 1
					if token == ")": depth -= 1
					suffix_index += 1
				var end: int = tokens[suffix_index].start if suffix_index < tokens.size() else text.length()
				if text_decorators == null:
					issue("Enable Text Decorators in GameConfig to use decorate.", "text-decorator")
					continue
				var effects := []
				var entries := split_expressions(text.substr(start, end - start))
				if entries.is_empty(): issue("Expected an effect or preset after decorate.", "text-decorator")
				for entry in entries:
					var parsed := DecoratorSyntax.invocation(entry, text_decorators)
					if parsed.has("error"): issue(parsed.error, "text-decorator")
					else: effects.append_array(parsed.effects)
				text_value = DecoratorSyntax.wrap(text_value, effects)
			"nointeract":
				if not interacts: return {}
				interacts = false
				suffix_index += 1
			"id":
				if not explicit_identifier.is_empty() or suffix_index + 1 >= tokens.size() or tokens[suffix_index + 1].kind != "name": return {}
				explicit_identifier = tokens[suffix_index + 1].text
				suffix_index += 2
			"with":
				transition_source = text.substr(tokens[suffix_index].end).strip_edges()
				if transition_source.is_empty(): return {}
				transition = expr(transition_source)
				suffix_index = tokens.size()
			_: return {}
	if text_decorators != null:
		var normalized := DecoratorSyntax.normalize(text_value, text_decorators)
		if normalized.has("error"): issue(normalized.error, "text-decorator")
		else: text_value = normalized.text
	audit_text(Expr.constant(text_value))
	if literal_name != null:
		audit_text(Expr.constant(literal_name))
		program.literal_names[who] = literal_name
	var result := {"who": who, "text": text_value, "attributes": attributes, "interact": interacts, "identifier": null}
	if not multiple.is_empty():
		if not interacts or who == "extend": issue("Multiple dialogue requires interactive say statements. Use extend after the group.", "say-multiple")
		result["multiple"] = multiple.count
	if not temporary_attributes.is_empty():
		result["temporary_attributes"] = temporary_attributes
		program["temporary_attributes_required"] = true
	if not transition.is_empty(): result.transition = transition
	if not explicit_identifier.is_empty():
		if dialogue_ids.has(explicit_identifier): issue("Duplicate dialogue identifier: " + explicit_identifier, "duplicate")
		dialogue_ids[explicit_identifier] = true
		result.identifier = explicit_identifier
		return result
	# Ren'Py translation IDs also identify automatic voice recordings.
	# Match Say.get_code serialization; line numbers and destination paths are irrelevant.
	var identity := result
	if decorated:
		identity = result.duplicate()
		identity.text = original_text
	var code := preload("res://addons/rendot/language/dialogue_code.gd").say(identity, false, transition_source, multiple.get("literal", ""))
	var digest := (code + "\r\n").md5_text().left(8)
	var base := (current_label.replace(".", "_") + "_" if not current_label.is_empty() else "") + digest
	var identifier := base
	var suffix := 0
	while dialogue_ids.has(identifier):
		suffix += 1
		identifier = base + "_" + str(suffix)
	dialogue_ids[identifier] = false
	result.identifier = identifier
	return result

func branch(text: String, indent: int) -> void:
	var index := emit("branch", {"branches": []})
	var exits := []
	var condition := text.substr(3).trim_suffix(":")
	var header := "If " + condition
	while true:
		branch_headers[program.instructions.size()] = header
		program.instructions[index].branches.append([expr(condition, false, false, true), program.instructions.size()])
		child_block(indent)
		exits.append(emit("noop"))
		if text == "else:" or cursor >= rows.size() or rows[cursor].indent != indent: break
		var next: String = rows[cursor].text
		if next != "else:" and not (next.begins_with("elif ") and next.ends_with(":")): break
		line = rows[cursor].line
		cursor += 1
		text = next
		condition = "True" if text == "else:" else text.substr(5).trim_suffix(":")
		header = "Otherwise" if text == "else:" else "Else if " + condition
	var end: int = program.instructions.size()
	program.instructions[index].next = end
	for exit_index in exits: program.instructions[exit_index].next = end

func menu(indent: int, data := {}) -> void:
	data.choices = []
	var menu_index := emit("menu", data)
	var last_caption := -1
	var exits := []
	while cursor < rows.size() and rows[cursor].indent > indent:
		var row: Dictionary = rows[cursor]
		cursor += 1
		line = row.line
		var text: String = row.text
		if text.begins_with("set "):
			if program.instructions[menu_index].has("set"): issue("A menu accepts only one set clause.", "menu-set")
			var target := expr(text.substr(4).strip_edges())
			if not preload("res://addons/rendot/runtime/menu_request.gd").set_target_valid(target): issue("Menu set requires a saved variable, dictionary field or list element.", "menu-set")
			if has_suspending_call(target): issue("Menu set indices cannot suspend.", "menu-set")
			program.instructions[menu_index]["set"] = target
			continue
		if not text.ends_with(":"):
			var caption := dialogue(text)
			if caption.is_empty(): issue("Unsupported menu caption.")
			elif caption.has("multiple"): issue("A menu caption cannot be part of multiple dialogue.", "say-multiple")
			else:
				var caption_index := emit("say", caption)
				var caption_op: Dictionary = program.instructions[caption_index]
				caption_op.interact = false
				if last_caption < 0:
					# Keep all incoming edges at the original entry, now the first caption.
					var menu_op: Dictionary = program.instructions[menu_index]
					var menu_id: String = menu_op.id
					menu_op.id = caption_op.id
					caption_op.id = menu_id
					program.instructions[menu_index] = caption_op
					program.instructions[caption_index] = menu_op
					last_caption = menu_index
					menu_index = caption_index
				else:
					program.instructions[last_caption].next = caption_index
					last_caption = caption_index
				caption_op.next = menu_index
			continue
		var parser := Expr.new()
		parser.tokens = parser.lex(text.trim_suffix(":"))
		if parser.tokens.is_empty(): issue("Invalid menu choice: " + text); continue
		var choice := parser.atom()
		var presentation := {}
		if parser.peek() == "(":
			var first: int = parser.tokens[parser.cursor].start
			var depth := 0
			var end := first
			while parser.cursor < parser.tokens.size():
				var token: Dictionary = parser.tokens[parser.cursor]
				parser.take()
				if token.text == "(": depth += 1
				elif token.text == ")": depth -= 1
				end = token.end
				if depth == 0: break
			if depth != 0: parser.fail("Unclosed menu choice arguments.")
			else: presentation.arguments = label_arguments(text.substr(first, end - first), "Menu choice")
		var condition := Expr.constant(true)
		if parser.accept("if"): condition = parser.expression(0)
		if not parser.error.is_empty() or choice.get("type") != "Constant" or not choice.get("value") is String or parser.cursor < parser.tokens.size():
			issue("Invalid menu choice: " + text)
			skip_children(row.indent)
			continue
		presentation.merge({"text": choice.value, "condition": condition, "target": program.instructions.size()})
		choice_lines[presentation.target] = line
		program.instructions[menu_index].choices.append(presentation)
		if extract_translations: record_translation(choice.value, "", "Choice in " + current_label)
		audit_text(choice)
		audit_expression(condition)
		if has_suspending_call(condition): issue("Menu conditions cannot suspend; invoke the service before the menu.", "call-arguments")
		child_block(row.indent)
		exits.append(emit("noop"))
	var end: int = program.instructions.size()
	program.instructions[menu_index].next = end
	for exit_index in exits: program.instructions[exit_index].next = end
	if exits.is_empty(): issue("Menu requires at least one choice.")

func python_statement(source: String) -> Dictionary:
	var parser := Expr.new()
	parser.tokens = parser.lex(source)
	var left := parser.expression(0)
	if parser.peek() in AUGMENT_OPERATORS:
		audit_binding(left)
		var operator: String = AUGMENT_OPERATORS[parser.take()]
		var expression := parser.expression(0)
		if not parser.error.is_empty() or parser.cursor < parser.tokens.size() or left.type not in ["Name", "Attribute", "Subscript"] or left.type == "Subscript" and left.slice.type == "Slice": issue("Invalid compound assignment: " + source, "python")
		audit_expression(left)
		audit_expression(expression)
		if has_suspending_call(expression) or has_suspending_call(left): issue("Compound assignment cannot suspend.", "call-arguments")
		return {"type": "AugAssign", "target": left, "op": {"type": operator}, "value": expression}
	var items := [left]
	while parser.accept(","): items.append(parser.expression(0))
	if items.size() > 1: left = {"type": "Tuple", "elts": items}
	var targets := []
	while parser.accept("="):
		audit_binding(left)
		targets.append(left)
		left = parser.expression(0)
	if not parser.error.is_empty() or parser.cursor < parser.tokens.size(): issue("Custom Python needs a native adapter: " + source, "python")
	if targets.is_empty() and left.get("type") == "Call" and left.func.type == "Attribute" and left.func.attr == "append" and left.args.size() == 1 and left.keywords.is_empty() and NativeAPI.target_valid(left.func.value) and Expressions.new().call_name(left.func) not in NativeAPI.SOURCE_NAMES:
		audit_binding(left.func.value)
		audit_expression(left.func.value)
		audit_expression(left.args[0])
		return {"type": "AugAssign", "target": left.func.value, "op": {"type": "Add"}, "value": {"type": "List", "elts": left.args}}
	if left.get("type") == "Call" and Expressions.new().call_name(left.func) == "renpy.invoke_in_new_context":
		return {"type": "ContextCall", "value": left, "targets": targets}
	if left.get("type") == "Call" and Expressions.new().call_name(left.func) in preload("res://addons/rendot/language/native_writer.gd").SCENARIO_COMMANDS:
		return {"type": "Scenario", "value": left, "targets": targets}
	audit_expression(left)
	return {"type": "Expr", "value": left} if targets.is_empty() else {"type": "Assign", "targets": targets, "value": left}

func python_children(indent: int, helper := false) -> Array:
	var result := []
	if cursor >= rows.size() or rows[cursor].indent <= indent: return result
	var level: int = rows[cursor].indent
	while cursor < rows.size() and rows[cursor].indent == level:
		var row: Dictionary = rows[cursor]
		cursor += 1
		line = row.line
		if helper and row.text.ends_with(":") and row.text.begins_with("for "):
			var parts: PackedStringArray = row.text.substr(4).trim_suffix(":").split(" in ", true, 1)
			if parts.size() != 2 or not parts[0].strip_edges().is_valid_identifier():
				issue("Expected a loop variable and iterable.", "python")
				return []
			result.append({"type":"For", "variable":parts[0].strip_edges(), "iterable":expr(parts[1]), "body":python_children(level, true)})
		elif helper and row.text.ends_with(":") and row.text.begins_with("while "):
			result.append({"type":"While", "test":expr(row.text.substr(6).trim_suffix(":")), "body":python_children(level, true)})
		elif helper and row.text in ["break", "continue"]:
			result.append({"type":row.text})
		elif row.text.begins_with("if ") and row.text.ends_with(":"):
			var node := {"type": "If", "test": expr(row.text.substr(3).trim_suffix(":")), "body": python_children(level, helper), "orelse": []}
			var tail: Dictionary = node
			while cursor < rows.size() and rows[cursor].indent == level and rows[cursor].text.begins_with("elif "):
				var next: Dictionary = rows[cursor]
				cursor += 1
				line = next.line
				var nested := {"type": "If", "test": expr(next.text.substr(5).trim_suffix(":")), "body": python_children(level, helper), "orelse": []}
				tail.orelse = [nested]
				tail = nested
			if cursor < rows.size() and rows[cursor].indent == level and rows[cursor].text == "else:":
				cursor += 1
				tail.orelse = python_children(level, helper)
			result.append(node)
		else:
			result.append(python_statement(row.text))
			if cursor < rows.size() and rows[cursor].indent > level:
				issue("Custom Python block needs a native adapter.", "python")
				skip_children(level)
	return result

func parameters(source: String) -> Array:
	var result := []
	for item in split_expressions(source):
		var parts: PackedStringArray = item.split("=", true, 1)
		var key := parts[0].strip_edges()
		if not key.is_valid_identifier(): issue("Unsupported parameter: " + key, "parameters")
		audit_binding({"type": "Name", "id": key})
		result.append({"name": key, "required": parts.size() == 1, "default": expr(parts[1]) if parts.size() > 1 else Expr.constant(null)})
	return result

func qualify_label(name: String) -> String:
	if name.begins_with(".") and current_label.is_empty(): issue("A local label requires a preceding global label.", "label")
	return Document.qualify_label(name, current_label)

func label_parameters(source: String) -> Array:
	var result := []
	var names := {}
	var keyword_only := false
	var positional_only := false
	var default_seen := false
	var bare_star := false
	var keyword_count := 0
	var rest_seen := false
	for item in split_expressions(source):
		if item == "/":
			if result.is_empty() or keyword_only or positional_only: issue("Misplaced positional-only separator.", "parameters")
			for parameter in result: parameter.kind = "positional_only"
			positional_only = true
			continue
		if item == "*":
			if keyword_only: issue("Duplicate keyword-only separator.", "parameters")
			keyword_only = true
			bare_star = true
			continue
		var parser := Expr.new()
		parser.tokens = parser.lex(item)
		var kind := "keyword_only" if keyword_only else "positional"
		if parser.accept("**"): kind = "keywords"
		elif parser.accept("*"): kind = "rest"
		var name := parser.take()
		audit_binding({"type": "Name", "id": name}, true)
		var required := not parser.accept("=")
		var fallback := Expr.constant(null) if required else parser.expression(0)
		if not name.is_valid_identifier() or name in LABEL_KEYWORDS or names.has(name) or not parser.error.is_empty() or parser.cursor < parser.tokens.size(): issue("Invalid or duplicate label parameter: " + item, "parameters")
		if rest_seen: issue("No parameter may follow **kwargs.", "parameters")
		if kind in ["rest", "keywords"] and not required: issue("Variadic parameters cannot have defaults.", "parameters")
		if kind == "rest":
			if keyword_only: issue("Duplicate positional variadic parameter.", "parameters")
			keyword_only = true
		elif kind == "keywords": rest_seen = true
		elif kind == "keyword_only": keyword_count += 1
		else:
			if required and default_seen: issue("A required positional parameter cannot follow a default.", "parameters")
			default_seen = default_seen or not required
		audit_expression(fallback)
		if has_suspending_call(fallback): issue("Label defaults cannot suspend; invoke the service in the scenario.", "call-arguments")
		names[name] = true
		result.append({"name": name, "kind": kind, "required": required, "default": fallback})
	if bare_star and keyword_count == 0: issue("A bare * must be followed by a keyword-only parameter.", "parameters")
	return result

func label_arguments(source: String, context := "Label") -> Array:
	var result := []
	if not source.begins_with("(") or not source.ends_with(")"):
		issue(context + " arguments must be enclosed in parentheses.", "call-arguments")
		return result
	var named := {}
	var keyword_seen := false
	var mapping_seen := false
	for item in split_expressions(source.substr(1, source.length() - 2)):
		var parser := Expr.new()
		parser.tokens = parser.lex(item)
		var key = null
		if parser.accept("**"): key = "**"; keyword_seen = true; mapping_seen = true
		elif parser.accept("*"):
			key = "*"
			if mapping_seen: issue("Positional unpacking cannot follow keyword unpacking.", "call-arguments")
		elif parser.peek(1) == "=":
			key = parser.take()
			parser.take()
			if not str(key).is_valid_identifier() or key in LABEL_KEYWORDS or named.has(key): issue("Invalid or duplicate " + context.to_lower() + " keyword: " + str(key), "call-arguments")
			named[key] = true
			keyword_seen = true
		elif keyword_seen: issue("A positional argument cannot follow a keyword argument.", "call-arguments")
		var argument := parser.expression(0)
		if not parser.error.is_empty() or parser.cursor < parser.tokens.size(): issue("Invalid " + context.to_lower() + " argument: " + item + ". " + parser.error, "call-arguments")
		audit_expression(argument)
		if has_suspending_call(argument): issue(context + " arguments cannot suspend; invoke the service before the call.", "call-arguments")
		result.append([key, argument])
	return result

static func split_expressions(source: String) -> Array[String]:
	var result: Array[String] = []
	var depth := 0
	var quote := ""
	var start := 0
	var escaped := false
	for i in source.length():
		var c := source[i]
		if escaped: escaped = false
		elif not quote.is_empty():
			if c == "\\": escaped = true
			elif c == quote: quote = ""
		elif c in ['"', "'"]: quote = c
		elif c in ["(", "[", "{"]: depth += 1
		elif c in [")", "]", "}"]: depth -= 1
		elif c == "," and depth == 0:
			result.append(source.substr(start, i - start).strip_edges())
			start = i + 1
	if not source.substr(start).strip_edges().is_empty(): result.append(source.substr(start).strip_edges())
	return result

static func split_clause(source: String, keyword: String) -> Array[String]:
	var depth := 0
	for token in Expr.new().lex(source):
		if token.text in ["(", "[", "{"]: depth += 1
		elif token.text in [")", "]", "}"]: depth -= 1
		elif depth == 0 and token.text == keyword and (token.kind == "name" or keyword == "->"):
			return [source.substr(0, token.start).strip_edges(), source.substr(token.end).strip_edges()]
	return [source]

static func image_clauses(tokens: Array) -> Array:
	var clauses := []
	var depth := 0
	for token in tokens:
		if token.kind == "symbol" and token.text in ["(", "[", "{"]: depth += 1
		elif token.kind == "symbol" and token.text in [")", "]", "}"]: depth -= 1
		elif depth == 0 and token.kind == "name" and token.text in ["at", "as", "onlayer", "zorder", "behind", "with"]: clauses.append(token)
	return clauses

# Link after all files have registered images, so a later declaration can override a builtin.
func resolve_text_images(automatic_images: PackedStringArray) -> void:
	var templates := {}
	for name in ["text", "vtext"]:
		if not program.images.has(name) and name not in automatic_images:
			templates[name] = [{"type":"keyword", "arg":"style", "value":Expr.constant("centered_" + name)}]
	for name in program.images:
		if program.images[name].has("text_template"): templates[name] = program.images[name].text_template
	var tags := {}
	for name: String in templates: tags[name.get_slice(" ", 0)] = true
	var old_file := file
	var old_line := line
	for op in program.instructions:
		if op.op not in ["scene", "show"] or op.image_expression != null: continue
		var tag: String = op.image.get_slice(" ", 0)
		if not tags.has(tag): continue
		if not templates.has(op.image) and (program.images.has(op.image) or op.image in automatic_images): continue
		var key := ""
		for name: String in templates:
			if name.length() > key.length() and (op.image == name or op.image.begins_with(name + " ")): key = name
		if key.is_empty(): continue
		file = op.file
		line = op.line
		var source: String = op.image.substr(key.length()).strip_edges()
		if source.is_empty():
			issue(key + " requires a text parameter.", "text-image")
			continue
		var argument := expr(source)
		if argument.get("type") == "Constant" and not argument.get("value") is String:
			issue(key + " requires a string.", "text-image")
		if not templates[key].any(func(kw): return kw.arg == "substitute" and kw.value.get("value") == false): audit_text(argument)
		op.image_expression = {"type":"Call", "func":{"type":"Name", "id":"Text"}, "args":[argument], "keywords":[] if program.images.has(key) else templates[key].duplicate(true)}
		program.get_or_add("calls", {})["Text"] = true
		op.image = ""
		op["text_image"] = key
		if op.tag == null: op.tag = tag
	file = old_file
	line = old_line

func image_statement(text: String, indent: int) -> void:
	var kind := text.get_slice(" ", 0)
	var tail := text.substr(kind.length()).strip_edges()
	var animated := tail.ends_with(":")
	tail = tail.trim_suffix(":")
	var tokens: Array = Expr.new().lex(tail)
	var clauses := image_clauses(tokens)
	var image_name := tail.left(clauses[0].start).strip_edges() if not clauses.is_empty() else tail
	var spec := {"image": image_name, "image_expression": null, "tag": null, "at": [], "layer": null, "zorder": null, "behind": [], "atl": null}
	if image_name.begins_with("expression "):
		spec.image = ""
		spec.image_expression = expr(image_name.substr(11))
	elif authoring_profile == "rendot-v1" and kind == "scene" and not tokens.is_empty() and tokens[0].kind == "literal" and tokens[0].get("value") is String:
		spec.image = ""
		spec.image_expression = expr(image_name)
	if image_name.is_empty() and kind != "scene": issue(kind + " requires an image or tag.", "image-clause")
	var transition = null
	var seen := {}
	for index in clauses.size():
		var clause: Dictionary = clauses[index]
		var value := tail.substr(clause.end, int(clauses[index + 1].start) - int(clause.end) if index + 1 < clauses.size() else -1).strip_edges()
		if seen.has(clause.text) or value.is_empty(): issue("Duplicate or empty image clause: " + clause.text, "image-clause"); continue
		seen[clause.text] = true
		if kind == "hide" and clause.text not in ["onlayer", "with"]: issue("Hide supports only onlayer and with clauses.", "image-clause"); continue
		match clause.text:
			"as", "onlayer":
				if not RegEx.create_from_string("^[A-Za-z_][A-Za-z_0-9]*$").search(value): issue(clause.text + " requires a single identifier.", "image-clause")
				spec["tag" if clause.text == "as" else "layer"] = value
			"at":
				for transform in split_expressions(value): spec.at.append(expr(transform))
			"zorder": spec.zorder = expr(value)
			"behind":
				for tag in value.split(","):
					if not RegEx.create_from_string("^[A-Za-z_][A-Za-z_0-9]*$").search(tag.strip_edges()): issue("Behind requires comma-separated image tags.", "image-clause")
					spec.behind.append(tag.strip_edges())
			"with": transition = expr(value)
	if animated: spec.atl = atl_block(indent, -1, true)
	if transition != null: spec["transition_checkpoint"] = true
	emit(kind, spec)
	if transition != null: emit("transition", {"expression": transition, "blocking": true})

func audio_statement(text: String) -> void:
	var command := text.get_slice(" ", 0)
	var channel := text.get_slice(" ", 1)
	var tail := text.substr(command.length() + channel.length() + 2).strip_edges()
	var parser := Expr.new()
	parser.tokens = parser.lex(tail)
	var asset := Expr.constant(null) if command == "stop" else parser.expression(0)
	var audio := {"file": asset, "channel": Expr.constant(channel), "fadein": Expr.constant(null), "fadeout": Expr.constant(null), "volume": Expr.constant(null)}
	var data := {}
	while parser.cursor < parser.tokens.size() and parser.error.is_empty():
		var key := parser.take()
		if key in ["loop", "noloop"]: data.loop = key == "loop"
		elif key in ["fadein", "fadeout", "volume"]: audio[key] = parser.expression(0)
		else: parser.fail("Unsupported audio clause: " + key)
	if not parser.error.is_empty(): issue(parser.error, "audio")
	audit_expression(asset)
	emit("statement", {"command": command + " " + channel, "data": data, "audio": audio})

func style(text: String, indent: int) -> void:
	var head := text.trim_suffix(":").split(" ", false)
	var properties := {}
	var parent = head[3] if head.size() == 4 and head[2] == "is" else null
	while cursor < rows.size() and rows[cursor].indent > indent:
		var row: Dictionary = rows[cursor]
		cursor += 1
		line = row.line
		if row.text.begins_with("is "): parent = row.text.substr(3).strip_edges()
		elif row.text.begins_with("variant "): properties["variant"] = expr(row.text.substr(8))
		else: parse_properties(row.text, properties)
	var variant = properties.get("variant")
	properties.erase("variant")
	program.styles[head[1]] = {"parent": parent, "properties": properties, "variant": variant}
	record_initialization("style", {"name": head[1], "value": program.styles[head[1]]})

func atl_block(indent: int, image_depth := -1, stage_events := false, raised = null) -> Dictionary:
	var outermost := raised == null
	var emitted: Dictionary = {} if outermost else raised
	var groups := []
	var nested_depth := image_depth + 1 if image_depth >= 0 else -1
	var statements := []
	var animation := false
	var merge_group := true
	while cursor < rows.size() and rows[cursor].indent > indent:
		var row: Dictionary = rows[cursor]
		cursor += 1
		line = row.line
		var text: String = row.text
		var words := text.split(" ", false, 1)
		if text == "animation":
			if image_depth != 0 or animation or not statements.is_empty(): issue("ATL animation timebase must start a convertible image block; other uses require native adaptation.", "atl-timebase")
			animation = true
			continue
		if text == "pass": merge_group = false; continue
		if words[0] == "repeat":
			statements.append({"type": "RawRepeat", "fields": {"repeats": store_expression(expr(text.substr(6).strip_edges())) if words.size() > 1 else null}})
			continue
		if words[0] == "time":
			statements.append({"type": "RawTime", "fields": {"time": store_expression(expr(text.substr(4).strip_edges()))}})
			continue
		if text == "block:":
			statements.append(atl_block(row.indent, nested_depth, false, emitted))
			continue
		if text == "choice:" or text.begins_with("choice ") and text.ends_with(":"):
			var weight := text.substr(6).trim_suffix(":").strip_edges()
			var choice := [store_expression(expr("1" if weight.is_empty() else weight)), atl_block(row.indent, nested_depth, false, emitted)]
			if merge_group and not statements.is_empty() and statements[-1].type == "RawChoice": statements[-1].fields.choices.append(choice)
			else: statements.append({"type": "RawChoice", "fields": {"choices": [choice]}})
			merge_group = true
			continue
		if text == "parallel:":
			var nested := atl_block(row.indent, nested_depth, false, emitted)
			if merge_group and not statements.is_empty() and statements[-1].type == "RawParallel": statements[-1].fields.blocks.append(nested)
			else: statements.append({"type": "RawParallel", "fields": {"blocks": [nested]}})
			merge_group = true
			continue
		if words[0] == "event" and words.size() > 1:
			var name := words[1].strip_edges()
			if not name.is_valid_identifier(): issue("ATL event requires a single event name.", "atl-event")
			else:
				statements.append({"type": "RawEvent", "fields": {"name": name}})
				emitted[name] = row.line
			continue
		if text.begins_with("on ") and text.ends_with(":"):
			var events := text.substr(3).trim_suffix(":").strip_edges().trim_suffix(",").split(",")
			if not merge_group or statements.is_empty() or statements[-1].type != "RawOn":
				var handlers := {}
				groups.append({"handlers": handlers, "lines": {}, "emitted": {}})
				statements.append({"type": "RawOn", "fields": {"handlers": handlers}})
			var group: Dictionary = groups.back()
			var nested := atl_block(row.indent, nested_depth, false, group.emitted)
			for word in events:
				var event := word.strip_edges()
				if not event.is_valid_identifier(): issue("Invalid ATL event name: " + event, "atl-event")
				group.handlers[event] = nested
				group.lines[event] = row.line
			merge_group = true
			continue
		if text.ends_with(":"):
			issue("ATL control block requires adaptation: " + text, "atl")
			skip_children(row.indent)
			continue
		var parser := Expr.new()
		parser.tokens = parser.lex(text)
		var fields := {"duration": "0", "warper": null, "properties": [], "expressions": [], "revolution": null, "circles": "0"}
		if parser.peek() in ATL_WARPERS:
			fields.warper = parser.take()
			fields.duration = store_expression(parser.expression(0))
		while parser.cursor < parser.tokens.size() and parser.error.is_empty():
			if parser.peek() in ["clockwise", "counterclockwise"]:
				fields.revolution = parser.take()
			elif parser.peek() == "circles":
				parser.take()
				fields.circles = store_expression(parser.expression(0))
			elif parser.peek() in ATL_PROPERTIES:
				var key := parser.take()
				var conflicting := preload("res://addons/rendot/language/property_conflicts.gd").conflicts(key, fields.properties.map(func(pair): return pair[0]), true)
				if not conflicting.is_empty(): property_conflicts.append({"file": file, "line": line, "message": "Conflicting ATL properties: " + conflicting + " and " + key})
				fields.properties.append([key, store_expression(parser.expression(0))])

			else:
				var child := store_expression(parser.expression(0))
				var transition = null
				if image_depth >= 0 and parser.peek() == "with":
					parser.take()
					var effect := parser.expression(0)
					if parser.error.is_empty(): audit_expression(effect)
					transition = store_expression(effect)
				fields.expressions.append([child, transition])
		if not parser.error.is_empty(): issue(parser.error, "atl")
		statements.append({"type": "RawMultipurpose", "fields": fields})
	# Resolve forward references after adjacent handlers have been grouped.
	for group in groups:
		for name in group.handlers:
			if name in ["show", "start", "default"] or group.emitted.has(name): continue
			if stage_events and name in ["replace", "replaced", "hide"]: continue
			issue("ATL lifecycle event requires presentation verification: " + name, "atl-event", "warning", file, group.lines[name])
		for name in group.emitted:
			if not group.handlers.has(name): emitted[name] = group.emitted[name]
		stage_events = false
	if outermost:
		for name in emitted:
			issue("No enclosing ATL handler for event: " + name, "atl-event", "warning", file, emitted[name])
	var result := {"type": "RawBlock", "fields": {"statements": statements}}
	if animation: result.fields["animation"] = true
	return result

func store_expression(value: Dictionary) -> String:
	var key := "@native:" + JSON.stringify(value, "", true, true).sha256_text()
	program.expressions[key] = value
	return key

func screen_children(parent: Dictionary, indent: int) -> void:
	while cursor < rows.size() and rows[cursor].indent > indent:
		var row: Dictionary = rows[cursor]
		cursor += 1
		line = row.line
		var text: String = row.text
		var word := text.get_slice(" ", 0).trim_suffix(":")
		var has_container := word == "has"
		if has_container:
			text = text.substr(4).strip_edges()
			word = text.get_slice(" ", 0).trim_suffix(":")
			if word not in ["vbox", "hbox", "fixed", "grid", "side", "viewport", "vpgrid", "frame", "window"]:
				issue("Unsupported has container: " + text, "screen")
				continue
		if word in ["tag", "modal", "zorder", "variant"] and parent.type == "SLScreen":
			parent[word] = text.substr(word.length()).strip_edges() if word == "tag" else expr(text.substr(word.length()))
			continue
		if word in ["if", "showif"]:
			var conditional := {"type": "SLIf" if word == "if" else "SLShowIf", "entries": [], "children": [], "properties": {}, "location": [file, line]}
			var condition := expr(text.substr(word.length()).trim_suffix(":"))
			while true:
				var branch_node := {"type": "SLBlock", "children": [], "properties": {}, "location": [file, line]}
				screen_children(branch_node, row.indent)
				conditional.entries.append([condition, branch_node])
				if cursor >= rows.size() or rows[cursor].indent != row.indent: break
				var next: String = rows[cursor].text
				if next != "else:" and not next.begins_with("elif "): break
				cursor += 1
				condition = Expr.constant(true) if next == "else:" else expr(next.substr(5).trim_suffix(":"))
			parent.children.append(conditional)
			continue
		if word == "for":
			var parts := text.substr(4).trim_suffix(":").split(" in ", true, 1)
			if parts.size() != 2: issue("Expected for variable in iterable:", "screen"); skip_children(row.indent); continue
			var loop := {"type": "SLFor", "variable": parts[0].strip_edges(), "iterable": expr(parts[1]), "children": [], "properties": {}, "location": [file, line]}
			audit_binding(Expr.new().parse(loop.variable))
			screen_children(loop, row.indent)
			parent.children.append(loop)
			continue
		if word == "default":
			var parts := text.substr(8).split("=", true, 1)
			audit_binding({"type": "Name", "id": parts[0].strip_edges()})
			if parts.size() == 2: parent.children.append({"type": "SLDefault", "variable": parts[0].strip_edges(), "value": expr(parts[1]), "children": [], "properties": {}, "location": [file, line]})
			else: issue("Invalid screen default.", "screen")
			continue
		if word in ["$", "python"]:
			parent.children.append({"type": "SLPython", "body": [python_statement(text.substr(2))] if word == "$" else python_children(row.indent), "children": [], "properties": {}, "location": [file, line]})
			continue
		if word in ["pass", "transclude"]:
			parent.children.append({"type": "SLPass" if word == "pass" else "SLTransclude", "children": [], "properties": {}, "location": [file, line]})
			continue
		if word == "use":
			var invocation := expr(text.substr(4).trim_suffix(":"))
			var target: String = invocation.get("id", "")
			var args := []
			if invocation.type == "Call":
				target = invocation.func.get("id", "")
				for arg in invocation.args: args.append([null, arg])
				for kw in invocation.keywords: args.append([kw.arg, kw.value])
			var node := {"type": "SLUse", "target": target, "arguments": args, "block": null, "children": [], "properties": {}, "location": [file, line]}
			if text.ends_with(":"):
				node.block = {"type": "SLBlock", "children": [], "properties": {}, "location": [file, line]}
				screen_children(node.block, row.indent)
			parent.children.append(node)
			continue
		var widgets := ["vbox", "hbox", "grid", "vpgrid", "fixed", "side", "frame", "window", "text", "label", "textbutton", "button", "imagebutton", "hotspot", "bar", "vbar", "hotbar", "viewport", "null", "add", "input", "imagemap", "timer", "key", "on", "dismiss", "mousearea", "nearrect", "transform", "drag", "draggroup"]
		if word not in widgets:
			var value := text.substr(word.length()).strip_edges()
			if value.is_empty(): issue("Unknown screen statement: " + text, "screen")
			else: parse_properties(text, parent.properties, parent.get("widget", ""))
			continue
		var node := {"type": "SLDisplayable", "widget": word, "args": [], "properties": {}, "children": [], "location": [file, line], "style": null, "defaults": {}, "atl": null}
		var parser := Expr.new()
		parser.tokens = parser.lex(text.substr(word.length()).trim_suffix(":").strip_edges())
		var count: int = {"text": 1, "label": 1, "textbutton": 1, "add": 1, "grid": 2, "side": 1, "hotspot": 1, "hotbar": 1, "timer": 1, "key": 1, "on": 1}.get(word, 0)
		for i in count:
			if parser.cursor < parser.tokens.size(): node.args.append(parser.expression(0))
		while parser.cursor < parser.tokens.size() and parser.error.is_empty():
			var key := parser.take()
			audit_screen_property(key)
			var conflicting := preload("res://addons/rendot/language/property_conflicts.gd").conflicts(key, node.properties.keys())
			if not conflicting.is_empty(): property_conflicts.append({"file": file, "line": line, "message": "Conflicting properties: " + conflicting + " and " + key})
			node.properties[key] = screen_property(word, key, parser.expression(0))
			audit_property_value(key, node.properties[key])
		if not parser.error.is_empty(): issue(parser.error, "screen")
		for value in node.args: audit_expression(value)
		for value in node.properties.values(): audit_expression(value)
		parent.children.append(node)
		screen_children(node, row.indent - 1 if has_container else row.indent)
		if word in ["text", "label", "textbutton"] and node.properties.get("substitute", {}).get("value") != false:
			var previous_line := line
			line = int(node.location[1])
			for value in node.args: audit_text(value)
			line = previous_line

func screen_property(widget: String, key: String, value: Dictionary) -> Dictionary:
	if button_actions.is_empty() or key not in ["action", "alternate"] or widget not in ["button", "textbutton", "imagebutton", "hotspot"]: return value
	if value.get("type") != "Call" or value.args.size() != 1 or not value.keywords.is_empty(): return value
	var name: String = value.func.get("id", "")
	if not button_actions.has(name): return value
	var actions: Dictionary = button_actions[name].duplicate(true)
	actions.elts[0].args[0] = value.args[0]
	return actions

func parse_properties(source: String, properties: Dictionary, widget := "") -> void:
	var parser := Expr.new()
	parser.tokens = parser.lex(source)
	while parser.cursor < parser.tokens.size() and parser.error.is_empty():
		var key := parser.take()
		audit_screen_property(key)
		var value := screen_property(widget, key, parser.expression(0))
		audit_expression(value)
		var conflicting := preload("res://addons/rendot/language/property_conflicts.gd").conflicts(key, properties.keys())
		if not conflicting.is_empty(): property_conflicts.append({"file": file, "line": line, "message": "Conflicting properties: " + conflicting + " and " + key})
		properties[key] = value
		audit_property_value(key, value)
	if not parser.error.is_empty(): issue(parser.error + " Properties: " + source, "screen-property")

func audit_property_value(key: String, value: Dictionary) -> void:
	if key in TextReveal.KEYS and value.get("type") == "Constant":
		var problem := TextReveal.problem({key:value.get("value")})
		if not problem.is_empty(): issue(problem, "screen-property")
	if key in ["foreground", "line_spacing", "key_events"] and not (value.get("type") == "Constant" and value.get("value") == null):
		issue("Incomplete support for " + key + ". Check the affected control in Game GUI.", "presentation-gap", "warning")
	if key == "predict" and value.get("type") == "Constant" and not value.get("value") is bool:
		issue("Screen prediction requires a Boolean.", "screen-property")

func audit_screen_property(key: String) -> void:
	if key.begins_with("side_") and key.trim_prefix("side_") in preload("res://addons/rendot/presentation/native_ui/layout.gd").GEOMETRY: return
	var drag = preload("res://addons/rendot/presentation/native_ui/drag.gd")
	if key in drag.FIELDS or key in drag.EVENTS or key in drag.PREDICATES or key == "min_overlap": return
	if key in preload("res://addons/rendot/presentation/native_ui/near_rect.gd").FIELDS: return
	if key in ["ruby_style", "altruby_style", "hover_underline", "properties", "size_group", "box_wrap", "box_wrap_spacing", "allow_underfull"]: return
	var normalized := key.trim_prefix("text_") if key != "text_align" else key
	if normalized == "minwidth": normalized = "min_width"
	for prefix in ["selected_idle_", "selected_hover_", "selected_insensitive_", "selected_", "idle_", "hover_", "insensitive_"]:
		if normalized.begins_with(prefix): normalized = normalized.trim_prefix(prefix); break
	if normalized not in SCREEN_PROPERTIES:
		issue("Screen/style property requires native implementation or adaptation: " + key, "screen-property")
