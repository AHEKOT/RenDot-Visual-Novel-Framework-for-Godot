extends Node2D
## One isolated interpreter per replay. The browser can supply field values and
## decisions. Only the lesson bundle supplies executable story structure.
const Compiler = preload("res://addons/rendot/language/native_compiler.gd")
const Catalog = preload("res://addons/rendot/editor/story_catalog_import.gd")
const Runner = preload("res://addons/rendot/runtime/program_runner.gd")
const Substitution = preload("res://addons/rendot/language/text_substitution.gd")
const Filters = preload("res://addons/rendot/presentation/visual_filters/catalog.gd")
const MUTE := {"music_volume":0.0, "sound_volume":0.0, "voice_volume":0.0}
var art := {}
var assets := {}
var portraits := {}
var companions := {}
const CAST := """image black = Solid("#000")
image dot happy = "sprites.png"
image dot calm = "sprites.png"
image dot surprised = "sprites.png"
"""
var cast := CAST
var blocks := [
	{"id":"old_photo","enabled_on_start":false,"scope":"stage","filters":[Filters.new_filter("sepia")]},
	{"id":"negative","enabled_on_start":false,"scope":"stage","filters":[Filters.new_filter("invert")]}
]
var letters := preload("res://letters.gd").new()
# The two English strings have different uses in the sample game's catalog.
const OPEN_LABELS := {
	"ja":["開く", "営業中"],
	"zh_CN":["打开", "营业中"],
	"zh_TW":["開啟", "營業中"],
	"ru":["Открыть", "Открыто"],
	"fr":["Ouvrir", "Ouvert"],
}
var translations := {}
var lessons: Dictionary
var callback
var mixer := preload("res://sound.gd").new()
var modules := preload("res://modules.gd").new()
var motion := preload("res://motion.gd").new()
var pending := {}
var drawing := {}
var reading := {}
var input_fields := {}
var placement := TextureRect.new()
var mount := Panel.new()
var actor := Sprite2D.new()
var background := TextureRect.new()
var token := RegEx.create_from_string("%([a-zA-Z0-9_]+)%")

# Give each drawing its own texture. Filters sample the full texture, including
# its edges, so sprite frames must not bleed into their neighbours.
func load_sheet(file: String, keys: Array, columns: int, rows: int, border: int, target: Dictionary, prefix: String) -> void:
	var texture: Texture2D = load("res://" + file)
	var sheet := texture.get_image()
	var size := sheet.get_size() / Vector2i(columns, rows)
	for index in keys.size():
		var region := Rect2i(Vector2i(index % columns, floori(float(index) / columns)) * size, size)
		var key: String = prefix + keys[index]
		target[key] = ImageTexture.create_from_image(sheet.get_region(region.grow(-border)))

func _ready() -> void:
	for locale in OPEN_LABELS:
		var catalog := Translation.new()
		catalog.locale = locale
		catalog.add_message("{#open_a_book}Open", OPEN_LABELS[locale][0])
		catalog.add_message("{#shop_sign}Open", OPEN_LABELS[locale][1])
		translations[locale] = catalog
	translations.fr.add_message("Hello, [pet]!", "Bonjour, [pet] !")
	lessons = JSON.parse_string(FileAccess.get_file_as_string("res://scenes.json"))
	var blank := GradientTexture1D.new()
	blank.gradient = Gradient.new()
	blank.gradient.colors = PackedColorArray([Color.BLACK, Color.BLACK])
	assets["black"] = blank
	assets["heart"] = preload("res://heart.svg")
	assets["ribbon"] = preload("res://ribbon.svg")
	add_child(background)
	background.z_index = -2
	add_child(letters)
	letters.z_index = 10
	letters.hide()
	background.size = get_viewport_rect().size
	background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	background.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	add_child(actor)
	load_sheet("sprites.png", ["happy", "calm", "surprised"], 3, 1, 0, portraits, "")
	art = JSON.parse_string(FileAccess.get_file_as_string("res://art.json"))
	load_sheet("props.webp", art.props, 3, 3, 0, assets, "")
	for key in art.props:
		cast += 'image %s = "props.webp"\n' % key
	for sheet in art.poses:
		load_sheet(sheet + ".webp", art.poses[sheet], 3, 2, 0, portraits, "")
		for key in art.poses[sheet]:
			cast += 'image dot %s = "%s.webp"\n' % [key, sheet]
	for sheet in art.locations:
		load_sheet(sheet + ".webp", art.locations[sheet], 2, 2, 7, assets, "bg ")
		for key in art.locations[sheet]:
			cast += 'image bg %s = "%s.webp"\n' % [key, sheet]
	add_child(mixer)
	for file in art.sounds:
		mixer.bound_audio[file] = "res://" + file
	for key in art.backgrounds:
		assets["bg " + key] = load("res://" + key + ".png")
		cast += 'image bg %s = "%s.png"\n' % [key, key]
	for key in art.sprites:
		var sprite := Sprite2D.new()
		var file: String = art.sprites[key].file
		cast += 'image %s = "%s"\n' % [key, file]
		sprite.texture = load("res://" + file)
		sprite.hide()
		add_child(sprite)
		companions[key] = sprite
	placement.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	mount.show_behind_parent = true
	var border := StyleBoxFlat.new()
	border.bg_color = Color("#fff7dd")
	border.border_color = Color("#9a6645")
	border.set_border_width_all(5)
	border.set_corner_radius_all(12)
	mount.add_theme_stylebox_override("panel",border)
	placement.add_child(mount)
	mount.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	placement.hide()
	add_child(placement)
	add_child(motion)
	motion.setup(art, assets, portraits)
	if "probe" in OS.get_cmdline_user_args():
		probe()
	elif OS.has_feature("web"):
		RenderingServer.frame_post_draw.connect(painted)
		callback = JavaScriptBridge.create_callback(receive)
		JavaScriptBridge.get_interface("window").registerBook(callback)

func receive(args: Array) -> void:
	if args.size() != 1 or not args[0] is String or args[0].length() > 8192: return
	var request = JSON.parse_string(args[0])
	if not request is Dictionary: return
	if request.has("silence") or request.has("leave"):
		mixer.silence(request.get("silence", request.get("leave")))
		if request.has("silence"): return
	if request.has("leave"):
		letters.remove(str(request.leave))
		motion.remove(request.leave)
		if drawing.get("id") == request.leave: drawing = {}
		pending.erase(request.leave)
		reading.erase(request.leave)
		clear_input(request.leave)
		return
	if request.has("editControl"):
		var answer := motion.edit_control(request)
		JavaScriptBridge.get_interface("window").presentBook(JSON.stringify(answer))
		return
	if request.has("typing"):
		var field = input_fields.get(request.id)
		if field != null and field.get_meta("ticket") == request.ticket and request.typing is String:
			var answer := type_text(field, request.typing)
			JavaScriptBridge.get_interface("window").presentBook(JSON.stringify({"value":answer,"caret":field._filtered_caret}))
		return
	if request.has("read"):
		var active = reading.get(request.id)
		if active != null and active.ticket == request.ticket:
			if request.read is String and request.read == "click":
				active.reveal.advance()
			else:
				active.active = request.read
		return
	if request.has("pointer"):
		letters.move_pointer(request.id, Vector2(request.pointer[0], request.pointer[1]))
		return
	if request.has("environmentPress"):
		var handled := motion.environment_press(request)
		JavaScriptBridge.get_interface("window").presentBook(JSON.stringify({"handled":handled}))
		return
	if request.has("pan"):
		motion.pan(request)
		return
	if request.has("startMotion"):
		motion.start_motion(request)
		return
	var result := evaluate(request)
	var window := JavaScriptBridge.get_interface("window")
	if not result.has("error") and not result.done:
		var slot: int = lessons[request.id].plate
		if slot >= 0:
			letters.write(request.id, request.ticket, slot, result.text)
			result.text = letters.rows[request.id].label.get_parsed_text()
		var sample := {"id":request.id, "ticket":request.ticket, "frame":result, "step":request.get("step", false), "parked":request.get("park",false)}
		var problem := motion.attach(sample)
		if not problem.is_empty(): result = {"error":problem}
		else: pending[request.id] = sample
	window.presentBook(JSON.stringify(result))

func clear_input(id: String) -> void:
	if input_fields.has(id):
		input_fields[id].free()
		input_fields.erase(id)

func type_text(field: LineEdit, candidate: String) -> String:
	var accepted: String = field.filtered_text(candidate)
	field._accepted_text = accepted
	return accepted

func begin_input(req: Dictionary, vm, typing: String) -> String:
	# Use the same character, selection and font measurements as the game's
	# input control. The browser owns keyboard focus and displays the draft.
	var field := preload("res://addons/rendot/presentation/native_ui/input.gd").new()
	field._interaction_id = vm.waiting.id
	field.configure_story({"vm":vm})
	var value: String = field._accepted_text
	for character in typing:
		value = type_text(field, value + character)
	if req.has("ticket"):
		field.set_meta("ticket",req.ticket)
		input_fields[req.id] = field
	else:
		field.free()
	return value

func painted() -> void:
	if letters.visible:
		letters.publish(JavaScriptBridge.get_interface("window"))
		return
	if drawing.is_empty(): return
	var turning := drawing.has("turn") and motion.live.has(drawing.id)
	JavaScriptBridge.get_interface("window").paintBook(drawing.id, drawing.ticket, turning, drawing.get("status",""), drawing.get("finished",false))
	drawing = {}

func place_piece(frame: Dictionary, area: Vector2) -> void:
	var name: String = frame.piece
	mount.visible = frame.mounted
	placement.texture = companions[name].texture if companions.has(name) else portraits.get(name,assets.get(name))
	placement.set_meta("source_texture", placement.texture)
	placement.size = placement.texture.get_size()
	placement.position = Vector2.ZERO
	placement.material = null
	placement.stretch_mode = TextureRect.STRETCH_SCALE
	placement.texture_repeat = CanvasItem.TEXTURE_REPEAT_PARENT_NODE
	motion.Placement.place(placement, frame.placement, area, false)
	var middle := placement.get_transform() * (placement.size * 0.5)
	var faces_left := name in ["pip", "secret"]
	placement.flip_h = not frame.get("moving", false) and not assets.has(name) and not frame.mounted and (middle.x > area.x * 0.5) != faces_left and not frame.placement.has("xzoom")

func draw_scene(frame: Dictionary, composited: bool) -> void:
	var area := get_viewport_rect().size
	# Outside a warped picture the clear pixels must not reveal a second copy of the shot.
	background.visible = not composited
	background.texture = assets.get(frame.bg)
	var spot := float({"left":0.26,"right":0.74}.get(frame.at,0.5))
	var focus := spot if not frame.face.is_empty() else 0.5
	for sprite in companions.values(): sprite.hide()
	for item in frame.extras:
		var sprite: Sprite2D = companions[item.id]
		sprite.show()
		sprite.move_to_front()
		sprite.position = area * Vector2(item.x, item.y)
		sprite.flip_h = item.x < focus if item.id == "pip" else item.x > focus
		sprite.scale = Vector2.ONE * (area.y * item.height / sprite.texture.get_height())
	if frame.get("dot_order", 0) > 0:
		actor.move_to_front()
		for item in frame.extras.slice(frame.dot_order): companions[item.id].move_to_front()
	placement.visible = frame.has("placement")
	if placement.visible:
		place_piece(frame,area)
	actor.visible = not composited and portraits.has(frame.face) and not placement.visible
	actor.modulate = Color.WHITE
	actor.texture = portraits.get(frame.face, portraits.calm)
	actor.flip_h = (frame.at == "right") != (frame.face == "secret")
	var height := 0.80 if frame.get("prop", false) else 1.02
	actor.position = area * Vector2(spot,0.025+height/2.0)
	actor.scale = Vector2.ONE * (area.y * height / actor.texture.get_height())

func _process(delta: float) -> void:
	for id in reading.keys():
		var run = reading[id]
		if not run.active: continue
		run.reveal.tick(delta)
		var update: Array = run.progress()
		if update == run.last: continue
		run.last = update
		if run.reveal.complete: reading.erase(id)
		JavaScriptBridge.get_interface("window").readBook(id, run.ticket, JSON.stringify(update))
	letters.visible = pending.is_empty() and not letters.rows.is_empty() and (motion.schedule.is_empty() or not letters.visible)
	if letters.visible: return
	if not pending.is_empty():
		var id = pending.keys()[0]
		drawing = pending[id]
		pending.erase(id)
	elif not motion.schedule.is_empty():
		drawing = motion.next()
	else:
		return
	if not drawing.is_empty():
		if drawing.has("poses") and not drawing.parked: motion.pose(drawing)
		draw_scene(drawing.frame, drawing.has("print_view"))
		motion.project(drawing)

func expand(item: Dictionary, fields: Dictionary) -> Dictionary:
	var out := cast
	var cursor := 0
	var body: String = item.body
	for match_item in token.search_all(body):
		var key := match_item.get_string(1)
		var rule = item.inputs[key]
		var value = fields.get(key,rule[0] if rule is Array else rule)
		if not value is String or value.strip_edges().is_empty() or value.length() > 120:
			return {"error":"Enter a short line of text."}
		if rule is Array:
			if value not in rule: return {"error":"Select one of the listed values."}
		else:
			for forbidden in ["\n","\r","{","[","\\","\""]:
				if forbidden in value: return {"error":"Keep the quotes, tags and brackets outside the editable text."}
		out += body.substr(cursor,match_item.get_start()-cursor) + value
		cursor = match_item.get_end()
	out += body.substr(cursor)
	# The web sample packs paintings in sheets. Expose the same short
	# names a game's asset catalog derives from individual filenames.
	for name in assets:
		if not name.begins_with("bg "): continue
		var alias: String = name.trim_prefix("bg ")
		if out.contains("scene " + alias + "\n") and not out.contains("image " + alias + " ="):
			out = 'image %s = "%s.png"\n' % [alias,alias] + out
	var data: Dictionary = item.catalog.duplicate(true)
	for group in data.values():
		for field in group:
			var raw = group[field]
			if raw is float and raw == floor(raw): group[field] = int(raw)
			if not raw is String or not token.search(raw): continue
			var key: String = raw.trim_prefix("%").trim_suffix("%")
			var rule = item.inputs[key]
			var value = fields.get(key,rule[0] if rule is Array else rule)
			if not value is String or value.strip_edges().is_empty() or value.length() > 120:
				return {"error":"Enter a short value."}
			if rule is Array:
				if value not in rule: return {"error":"Select one of the listed values."}
				if value in ["True","False"]: value = value == "True"
				elif value.is_valid_int(): value = value.to_int()
				elif value.is_valid_float(): value = value.to_float()
			group[field] = value
	var characters := Catalog.Characters.new()
	var actor_data := {"dot":{"display_name":"Dot"}}
	var state := Catalog.State.new()
	var settings: Catalog.ProjectSettingsImport.Settings
	var native := {}
	var layers := ["master"]
	for group in data:
		if group == "presentation":
			if data[group].has("side_image_only_not_showing"):
				native["side_image_only_not_showing"] = data[group].side_image_only_not_showing
			if data[group].has("stage_layers"): layers = data[group].stage_layers
		elif group == "playback":
			settings = Catalog.ProjectSettingsImport.Settings.new()
			for field in data[group]: settings.set(field,data[group][field])
		elif group in ["new_game","profile","constants"]:
			state.get(group).assign(data[group])
		else:
			actor_data[group] = data[group]
	for alias in actor_data:
		var entry := Catalog.Characters.Character.new()
		entry.alias = alias
		for field in actor_data[alias]:
			if field in entry: entry.set(field,actor_data[alias][field])
			else: entry.dialogue_style_overrides[field] = actor_data[alias][field]
		characters.characters.append(entry)
	var issues := []
	var records := Catalog.records(characters, state, issues, settings)
	if not issues.is_empty(): return {"error":issues[0].message}
	return {"source":out, "records":records, "settings":settings, "native":native,"layers":layers}

func present(name: String, args: Array, kwargs: Dictionary, language: String, runner: WeakRef) -> Dictionary:
	if name in ["ui.has_screen","ui.get_screen","ui.get_screen_variable","ui.set_screen_variable"]:
		return modules.query(runner.get_ref(),name,args,kwargs)
	if name in ["rendot.image_bounds","rendot.placement"]:
		return motion.measure(runner.get_ref(), name, args, kwargs)
	if name in ["stage.flush_cache_file","media.loadable","media.image_size","media.list_files"]:
		return motion.player.presentation_call(name, args, kwargs)
	if name == "text.variable_font_info":
		var font = {"Lora.ttf":letters.FACE, "badge.fnt":letters.badge}.get(args[0] if not args.is_empty() else kwargs.font)
		return {"handled":true,"value":preload("res://addons/rendot/runtime/font_information.gd").describe(font)}
	if name != "text.translate": return {"handled":false}
	var locale = args[1] if args.size() > 1 else kwargs.get("language", language)
	var catalog: Translation = translations.get(locale)
	var translated := str(catalog.get_message(args[0])) if catalog != null else ""
	return {"handled":true,"value":args[0] if translated.is_empty() else translated}

func transition(vm: Runner, previous: String, interrupt := false) -> Dictionary:
	var blocking: bool = vm.waiting.get("op") == "transition"
	var turn := {"old":previous, "blocking":blocking}
	for entry in vm.transitions:
		if entry.kind == "checkpoint": turn.old = entry.stage.background
		if entry.kind == "queued": turn.requests = entry.requests
		if entry.kind == "target": turn.target = entry.target
		if blocking and entry.has("spec"): turn.spec = entry.spec
	if blocking:
		if interrupt and vm.waiting.get("with_result",false): vm.submit(true)
		else: vm.advance()
		if interrupt: return {}
	return turn if blocking or turn.has("requests") else {}

func evaluate(req: Dictionary) -> Dictionary:
	var item = lessons.get(req.get("id"))
	var fields = req.get("values",{})
	var steps = req.get("steps",[])
	if not item is Dictionary or not fields is Dictionary or not steps is Array or steps.size()>24:
		return {"error":"Unknown lesson or interaction."}
	if item.has("atlas") or item.has("panel") or item.has("track"):
		var kind := "track" if item.has("track") else "atlas" if item.has("atlas") else "panel"
		var values: Dictionary = item.panel.duplicate(true) if kind == "panel" and item.panel is Dictionary else {"target":item[kind]}
		for field in item.inputs:
			var options = item.inputs[field]
			var value = fields.get(field, options[0] if options is Array else options)
			if options is Array:
				if value not in options: return {"error":"Choose a setting from the list."}
			elif not value is String or value.length() > 95 or value.contains("\n") or value.contains("\r"):
				return {"error":"Use one short line of text."}
			elif ["{","[","\\","\""].any(func(symbol): return value.contains(symbol)):
				return {"error":"Keep quotes, tags and brackets outside the editable caption."}
			values[field] = value
		if kind == "panel":
			const Buttons = preload("res://button_examples.gd")
			const StateButtons = preload("res://buttons.gd")
			if values.target in StateButtons.TARGETS and not StateButtons.accepts(values,steps):
				return {"error":"Choose an available answer."}
			if values.target in Buttons.TARGETS and not Buttons.accepts(values,steps):
				return {"error":"Choose an available answer."}
			values.events = steps
		if values.target in ["enter_menu","leave_menu"]: values.play = not steps.is_empty()
		var location: String = item.track.bg if item.has("track") else values.get("bg","library")
		return {kind:values,"pause":true,"bg":"bg " + location,"face":values.get("pose",""),"at":values.get("at","center"),
			"prop":values.get("prop",false),"extras":[],"chains":{},"animation":{},
			"turn":{},"movie":{},"text":"","who":"","other":[],"choices":[],"done":false}
	var script := expand(item, fields)
	if script.has("error"): return script
	var build = Compiler.new().compile({"lesson.rds":script.source},[],{},"rendot-v1",[],{},script.records,[],letters.decorators.settings)
	if item.inspect == "module": modules.register(build)
	var company: Resource
	if item.has("performer"):
		company = preload("res://players.gd").register(item.performer, portraits, build)
	for issue in build.issues:
		if issue.severity == "error": return {"error":issue.message}
	var vm := Runner.new()
	vm.player_preferences = MUTE.duplicate()
	vm.native_settings = script.native
	vm.stage_layers = script.layers
	vm.presentation_calls = present.bind(item.locale, weakref(vm))
	if not item.inspect.is_empty(): vm.available_assets = motion.player.assets
	if item.inspect == "environment": vm.environment_names = PackedStringArray(motion.scenery.config.environment_scenes.keys())
	if item.inspect == "world": preload("res://world.gd").register(vm)
	if item.inspect == "voice":
		var issue := preload("res://addons/rendot/runtime/dialogue_voice.gd").set_preference(vm.persistent, "pilot", 0.25)
		if not issue.is_empty(): return {"error":issue}
	var profile: RefCounted
	if not item.profile.is_empty():
		profile = preload("res://album.gd").new()
		var issue: String = profile.prepare(vm, item.profile)
		if not issue.is_empty(): return {"error":issue}
	vm.visual_filter_block_ids = Filters.block_ids(blocks)
	vm.instruction_budget = 320
	if item.listen and req.get("step", false) and req.get("listen", false) and mixer.lesson == req.id and mixer.turn + 1 == steps.size():
		vm = mixer.active
		mixer.turn += 1
		steps = steps.slice(-1)
	else:
		if item.listen: mixer.prepare(vm, req, script.settings)
		vm.start(build.program)
	var turn := transition(vm,"")
	var prior_stage := {}
	var saved := {}
	for step in steps:
		if not vm.running or not vm.error.is_empty(): break
		if item.inspect == "transition": prior_stage = vm.stage.duplicate(true)
		if item.inspect == "layers":
			# A later camera command can inherit the previous interaction's
			# displayed properties, including those set through show_layer_at.
			var previous_stage := preload("res://paper_stage.gd").new()
			previous_stage.present(vm, portraits, assets, motion.SIZE)
			previous_stage.free()
			if not vm.error.is_empty(): return {"error":vm.error}
		var previous: String = vm.stage.background
		if item.inspect == "playlist":
			if not (step is int or step is float) or int(step) < 0 or int(step) >= mixer.TRANSPORT.size():
				return {"error":"Choose a playback button."}
			mixer.press(vm, int(step))
		elif step is Dictionary and step.has("link"):
			var target := str(step.link)
			if not str(vm.waiting.get("text","")).contains("{a=" + target + "}"):
				return {"error":"Choose a link from the current line."}
			if not ":" in target: target = vm.variables.config.hyperlink_protocol + ":" + target
			var destination := target.get_slice(":", 1)
			match target.get_slice(":", 0):
				"jump": vm.jump_to(destination)
				"call": vm.call_label(destination)
				"call_in_new_context":
					var error := vm.open_context(destination,[],{},{})
					if error != "": return {"error":error}
					vm.pump()
				_: return {"error":"Unknown link destination."}
		elif step is String and item.history == "snapshot":
			if step == "save": saved = vm.snapshot().duplicate(true)
			elif step == "load" and not saved.is_empty(): vm.restore(saved.duplicate(true))
			else: return {"error":"Save the scene first."}
		elif step is String and item.history == "rollback":
			if step == "back" and vm.can_rollback(): vm.rollback()
			elif step == "forward" and not vm.future.is_empty(): vm.rollforward()
			else: return {"error":"There is no other decision yet."}
		elif item.inspect == "module" and vm.waiting.get("op") == "screen": modules.press(vm,step)
		elif vm.waiting.get("op") == "video":
			vm.submit(str(step) != "finished")
		elif vm.waiting.get("op") == "input":
			if not step is String or step.length()>20 or "{" in step or "[" in step:
				return {"error":"Use up to 20 plain characters."}
			vm.submit(step)
		elif step is String and step == "timeout" and vm.waiting.get("op") == "pause" and vm.waiting.get("native_call", false):
			vm.submit(false)
		elif not vm.active_menu().is_empty():
			if not (step is int or step is float) or not vm.choice_enabled(int(step)): return {"error":"Choose an available answer."}
			vm.choose(int(step))
		else: vm.advance()
		turn = transition(vm,previous,step is String and step == "interrupt")
	if not vm.error.is_empty():
		if vm == mixer.active: mixer.silence(req.id)
		return {"error":vm.error}
	if vm == mixer.active:
		mixer.apply_sound()
		if not mixer.problem.is_empty():
			mixer.silence(req.id)
			return {"error":mixer.problem}
	var wait := vm.waiting
	clear_input(req.id)
	var stage := vm.stage
	var place: String = stage.background
	if not assets.has(place):
		var expression = vm.program.images.get(place,{}).get("expression")
		if expression is Dictionary and expression.get("value") is String:
			place = "bg " + expression.value.get_basename()
	var speaker: String = wait.get("who","")
	var text: String = wait.get("text","")
	var names: Dictionary = vm.program.characters
	var page_visible: bool = vm.window_state.get("display") == "nvl"
	if not vm.nvl.is_empty() and page_visible:
		var lines := PackedStringArray()
		for line in vm.nvl: lines.append(line.text)
		text = "\n".join(lines)
	var words := Substitution.new()
	text = words.substitute([text],{},vm.variables,vm.expressions,vm.program.expressions,vm.translated_string)
	if not words.error.is_empty(): return {"error":words.error}
	var together := []
	for line in wait.get("multiple_lines",[]):
		together.append([names.get(line.who,{}).get("name",line.who),line.text])
	var choices := []
	var roles := []
	var menu := vm.active_menu()
	for answer in menu.get("choices",[]):
		var enabled := vm.choice_enabled(choices.size())
		roles.append("button" if enabled else "caption" if menu.has("menu_request") else "disabled")
		choices.append(answer.text)
	var extras := []
	var dot_order := 0
	var dot_tag := "dot"
	var face := ""
	var movie := {}
	var movie_x := 0.5
	for tag in preload("res://addons/rendot/runtime/stage_state.gd").ordered(stage, vm.image_layers):
		if not stage.sprites.has(tag): continue
		var id = stage.get("visual_overrides",{}).get(tag,stage.sprites[tag])
		if not id is String: continue
		var expr = vm.program.images.get(id,{}).get("expression")
		if expr is Dictionary and expr.get("value") is String and str(expr.value).begins_with("dot "):
			id = expr.value
		if expr is Dictionary and expr.get("type") == "Call":
			var value = vm.expressions.evaluate(expr,vm.variables)
			if value is Dictionary and value.get("constructor") == "Movie":
				movie = value
				movie_x = {"left":0.26,"right":0.74}.get(position_for(stage,tag),0.5)
		if id.begins_with("dot "):
			dot_tag = tag
			face = id.trim_prefix("dot ")
			dot_order = extras.size()
		if item.inspect in ["placement", "measure", "motion"] or not companions.has(id): continue
		var spec: Dictionary = art.sprites[id].duplicate()
		spec.id = id
		if id == "pip" and item.framing in ["prop","floor"]:
			spec.y = 0.63 if item.framing == "floor" else 0.55
		spec.x = {"left":0.26,"right":0.74}.get(position_for(stage,tag),0.5)
		spec.width = spec.height * 614.0 / 1024.0 * companions[id].texture.get_width() / companions[id].texture.get_height()
		for item_at in stage.transforms.get(tag,{}).get("at", []):
			if item_at.get("constructor") not in ["Transform", "Position"]: continue
			var props := motion.Placement.normalize_properties(item_at.kwargs)
			for axis in ["x","y"]:
				if not props.has(axis + "pos"): continue
				var extent: float = motion.SIZE.x if axis == "x" else motion.SIZE.y
				var dimension: float = spec.width if axis == "x" else spec.height
				var pos := motion.Placement.coordinate(props[axis+"pos"],extent)
				var anchor := motion.Placement.coordinate(props.get(axis+"anchor",0.5),extent*dimension)
				spec[axis] = (pos - anchor) / extent + dimension / 2.0
		extras.append(spec)
	var effects: Dictionary = stage.get("visual_filters",{})
	var speaker_entry: Dictionary = names.get(speaker,{})
	var name_ink = speaker_entry.get("color","") if speaker_entry.get("properties",{}).has("color") or speaker_entry.get("properties",{}).has("who_color") else ""
	var display_name = wait.get("substitutions",{}).get("dynamic_name",names.get(speaker,{}).get("name",speaker))
	var reserve := ""
	var spoken := ""
	if item.speech:
		var split = preload("res://addons/rendot/language/text_alternatives.gd").split(text)
		if split.has("error"): return split
		text = split.visible
		spoken = split.spoken
	if item.timed >= 0 and vm.running:
		var run = preload("res://reading.gd").new(req.get("ticket",0.0),text,names.get(speaker,{}).get("properties",{}),item.timed)
		if req.has("ticket"): reading[req.id] = run
		text = run.text
		reserve = run.reserve
	var frame := {"text":text,"spoken":spoken,"timed":item.timed >= 0,"reserve":reserve,"who":display_name,"ink":name_ink,"other":together,
		"window":vm.window_state.get("display","none"),"seconds":wait.get("seconds",0),
		"history":vm.story_history().map(func(row):return row.what),
		"dot_order":dot_order,"prop":item.framing=="prop", "request":wait.get("input_request",{}),
		"input":begin_input(req,vm,item.typing) if wait.has("input_request") else null, "saved":not saved.is_empty(),
		"hard":wait.get("hard", false), "timeout":wait.get("op")=="pause" and wait.get("native_call",false) and wait.get("timed",false),
		"back":vm.can_rollback(), "forward":not vm.future.is_empty(),
		"choices":choices, "roles":roles, "done":not vm.running, "pause":wait.get("op")=="pause",
		"turn":turn,"bg":place, "face":face,
		"movie":movie,"movie_x":movie_x,"report":motion.report(item.inspect,vm),
		"at":position_for(stage,dot_tag), "extras":extras}
	if item.inspect == "module" and vm.running: modules.draw(vm,frame)
	if req.id.begins_with("effects/") and vm.running:
		if not assets.has(place): return {"error":"Missing landscape " + place}
		frame.filters = {"state":effects,"blocks":blocks,"hud":item.inspect=="scope","framing":item.framing}
		if item.framing == "glide":
			frame.filters.poses = motion.sample_poses(vm,dot_tag)
			if not vm.error.is_empty(): return {"error":vm.error}
			frame.filters.fps = motion.FPS
	if item.inspect == "environment" and vm.running and stage.has("environment"):
		frame.environment = stage.environment
		frame.underlay = true
	if item.inspect == "world" and vm.running and stage.has("world3d"):
		frame.world = stage.world3d
		frame.underlay = true
	if wait.get("op") == "video":
		frame.video = wait.asset
		frame.pause = true
		frame.window = "none"
		frame.report = "Click during the film to skip it, or let it finish."
		frame.face = ""
		frame.extras = []
	var scene_tag: String = item.get("performer",{}).get("tag","art")
	if item.inspect == "transition" and vm.running and (turn.has("spec") or turn.has("requests")):
		var change := preload("res://turn_player.gd").new()
		change.prepare(vm, portraits, assets, motion.SIZE, prior_stage, turn)
		frame.turn = {"blocking":turn.blocking}
		frame.change = change
		frame.bg = "black"
		frame.face = ""
		frame.extras = []
	elif item.inspect in ["layers","transition"] and vm.running:
		var projected := preload("res://paper_stage.gd").new()
		projected.present(vm, portraits, assets, motion.SIZE)
		if not vm.error.is_empty():
			projected.free()
			return {"error":vm.error}
		frame.drawing = projected
		frame.bg = "black"
		frame.face = ""
		frame.extras = []
	if vm.running and (item.inspect in ["backdrop", "drawing"] or company and stage.sprites.has(scene_tag)):
		var picture := preload("res://drawing.gd").new()
		var backdrop: bool = item.inspect == "backdrop"
		picture.present(vm, motion.player.assets, art.sprites, motion.SIZE, backdrop, company, scene_tag, position_for(stage,scene_tag))
		if not vm.error.is_empty():
			picture.free()
			return {"error":vm.error}
		frame.drawing = picture
		frame.underlay = backdrop
		if backdrop: frame.bg = "black"
	if item.inspect in ["portrait", "custom_portrait"] and wait.get("op") == "say":
		var slot := preload("res://portrait.gd").new()
		slot.present(vm,portraits,item.inspect == "custom_portrait")
		if not vm.error.is_empty():
			slot.free()
			return {"error":vm.error}
		frame.portrait = slot
		if item.inspect == "custom_portrait":
			var parts = vm.variables.get("portrait")
			frame.report = "portrait = " + ("None" if parts == null else JSON.stringify(parts))
		else:
			var present_side = vm.call_adapter("stage.has_side_image",[],{}).value
			frame.report = "stage.has_side_image() = " + str(present_side).capitalize()
	elif item.inspect == "voice" and wait.get("op") == "say":
		var info: Dictionary = vm.call_adapter("audio.voice_info", [], {}).value
		var gain = vm.call_adapter("audio.character_volume", [info.tag], {}).value if info.tag != null else null
		if info.filename != null:
			frame.report = "filename = %s · auto_filename = %s · tag = %s · sustain = %s · gain = %s" % [
				info.filename, info.auto_filename if info.auto_filename != null else "None",
				info.tag, str(info.sustain).capitalize(), gain]
	elif item.inspect == "dimensions":
		frame.report = "size = " + JSON.stringify(vm.variables["size"])
	elif item.inspect == "tags":
		frame.report = "cast = " + JSON.stringify(vm.variables["cast"])
	elif item.inspect == "order":
		frame.report = "order = " + JSON.stringify(vm.variables.order)
	elif item.inspect == "speaker":
		var tag = vm.call_adapter("stage.speaking_tag",[],{}).value
		frame.report = "stage.speaking_tag() = " + ("None" if tag == null else str(tag))
	elif item.inspect == "playlist":
		frame.choices = mixer.TRANSPORT
		frame.roles = ["button", "button", "button"]
		if not steps.is_empty():
			var track := preload("res://addons/rendot/runtime/music_room.gd").active(vm.audio.get("music", {}))
			frame.report = "Stopped" if track.is_empty() else "Started " + track
	elif item.inspect == "phase":
		frame.phase = mixer.phase_trace(vm.audio_filters.get("music", []))
	elif item.inspect == "timeline":
		frame.report = "story.can_rollback() = %s   ·   story.in_rollback() = %s" % [str(frame.back).capitalize(), str(frame.forward).capitalize()]
	elif item.inspect == "checkpoint":
		var data = vm.call_adapter("story.roll_forward_info", [], {}).value
		frame.report = "story.roll_forward_info() = " + ("None" if data == null else JSON.stringify(data))
		if wait.get("op") == "checkpoint": frame.window = "none"; frame.pause = true; frame.hard = false
	elif item.inspect == "fixed":
		frame.report = "story.in_fixed_rollback() = " + str(vm.in_fixed_rollback()).capitalize()
	if item.inspect in ["placement","measure","motion"] and vm.running:
		if not stage.sprites.is_empty():
			var subject: String = stage.sprites.keys()[0]
			var piece: String = str(stage.sprites[subject]).trim_prefix("dot ")
			if not companions.has(piece) and not portraits.has(piece) and not assets.has(piece):
				return {"error":"Missing drawing " + piece}
			frame.piece = piece
			frame.mounted = item.framing == "matte"
			if item.inspect == "motion":
				frame.moving = true
				frame.poses = motion.sample_poses(vm,subject)
				if not vm.error.is_empty(): return {"error":vm.error}
				frame.placement = frame.poses.front()
			else:
				frame.placement = motion.placement_of(vm,subject)
			if frame.placement.get("blur",0.0) > 0.0:
				frame.drawing = motion.soft_picture(vm,portraits[piece],frame.placement)
				frame.face = ""
				frame.erase("placement")
			elif frame.mounted:
				place_piece(frame,motion.SIZE)
				var middle := placement.get_transform() * (placement.size * 0.5)
				frame.lower_toolbar = middle.y < motion.SIZE.y * 0.5
			if not vm.error.is_empty(): return {"error":vm.error}
		if item.inspect == "measure":
			for name in ["bounds", "poses", "offsets"]:
				if vm.variables.has(name):
					var result = vm.variables[name]
					if name == "offsets": result = result.offset
					frame.report = ("pose.offset" if name == "offsets" else name) + " = " + ("None" if result == null else JSON.stringify(result))
	if item.inspect == "auto" and vm.running and steps.is_empty():
		var delay := motion.auto_delay(vm, text, script.settings.auto_time)
		if is_finite(delay):
			frame.auto_delay = delay
			frame.report = "Auto advances after %.2f seconds. Change the value to restart." % delay
		else:
			frame.report = "Auto waits for your click when the time is zero."
	return frame

func position_for(stage: Dictionary, tag: String) -> String:
	var pos: Array = stage.get("transforms",{}).get(tag,{}).get("at",[])
	if pos.is_empty(): return stage.get("transforms",{}).get(tag,{}).get("call_atl",{}).get("transform","center")
	return pos[0].get("transform","center") if pos[0] is Dictionary else str(pos[0])

func probe() -> void:
	var count := 0
	for key in lessons:
		var tests := [{}]
		for name in lessons[key].inputs:
			var values = lessons[key].inputs[name]
			if values is Array:
				for value in values.slice(1): tests.append({name:value})
		for fields in tests:
			var sample := evaluate({"id":key,"values":fields})
			if sample.is_empty() or sample.has("error") or sample.get("done",false):
				push_error(key+" "+str(fields)+" "+str(sample))
				get_tree().quit(1)
				return
			if sample.has("atlas") or sample.has("panel") or sample.has("track"):
				var problem := motion.attach({"id":key,"frame":sample})
				if not problem.is_empty():
					push_error(key + " " + problem)
					get_tree().quit(1)
					return
				motion.remove(key)
			elif key.begins_with("stage/") or key.begins_with("audio/prepare") or sample.has("drawing") or sample.has("change") or sample.has("filters") or lessons[key].get("inspect") in ["world","environment"]:
				var frame := sample
				var advances := []
				while not frame.get("done",false):
					var issue: String = frame.get("error","")
					if not frame.has("world") and not frame.has("environment") and not assets.has(frame.get("bg")): issue += " Missing background."
					if issue.is_empty():
						issue = motion.attach({"id":key,"frame":frame,"step":not advances.is_empty()})
					if not issue.is_empty() or advances.size() >= 24:
						push_error(key + " " + str(fields) + " " + issue)
						get_tree().quit(1)
						return
					advances.append(0)
					frame = evaluate({"id":key,"values":fields,"steps":advances})
				motion.remove(key)
			for i in sample.choices.size():
				var answer := evaluate({"id":key,"values":fields,"steps":[i]})
				if sample.has("roles") and sample.roles[i] != "button":
					if answer.get("error") != "Choose an available answer.":
						push_error(key+" accepted an unavailable menu item")
						get_tree().quit(1)
						return
				elif answer.has("error"):
					push_error(key+" "+str(answer))
					get_tree().quit(1)
					return
			if lessons[key].listen:
				var steps := []
				while not sample.done and steps.size() < 24:
					steps.append(0)
					sample = evaluate({"id":key, "values":fields, "steps":steps})
					if sample.has("error"):
						push_error(key+" "+str(fields)+" "+str(sample))
						get_tree().quit(1)
						return
			count += 1
	print("LESSON checked ",count," configurations")
	get_tree().quit()
