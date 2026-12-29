extends RefCounted
## A browser field handles the caret and composition. The LineEdit receives
## the edit and owns the limit, signal connections and submitted value.
const Demo = preload("res://control_samples.gd")
const InputBridge = preload("res://control_input.gd")
var field := LineEdit.new()
var preview: Label
var pass_name: Label
var count: Label
var tiles: Array[Label] = []
var rejected := ""
var description := ""

func tag(parent: Control, caption: String, top: int, font: int, color: Color) -> Label:
	var label := Demo.label(parent,caption,font,color)
	label.size = Vector2(410,58)
	label.position = Vector2(21,top)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS_FORCE
	return label

func place(host: Control, sample: Dictionary) -> void:
	var paper := Panel.new()
	paper.position = Vector2(542 if sample.at == "left" else 30,110)
	paper.size = Vector2(452,436)
	paper.add_theme_stylebox_override("panel",Demo.paper(Demo.PAPER,24))
	host.add_child(paper)
	field.position = Vector2(32,84)
	field.size = Vector2(388,84)
	field.add_theme_font_override("font",Demo.FONT)
	field.add_theme_font_size_override("font_size",37)
	field.add_theme_color_override("font_color",Demo.INK)
	field.add_theme_color_override("font_placeholder_color",Color("#596661"))
	field.add_theme_stylebox_override("normal",Demo.paper(Color.WHITE,12,12))
	field.alignment = HORIZONTAL_ALIGNMENT_CENTER
	field.keep_editing_on_text_submit = true
	field.virtual_keyboard_enabled = false
	paper.add_child(field)
	if sample.target == "fair_pass":
		description = "Name for the fair pass"
		field.name = "Name"
		field.max_length = 12
		field.text = "Dot"
		field.placeholder_text = "Name"
		tag(paper,"Fair pass",13,42,Demo.INK)
		tag(paper,"Draft",178,29,Color("#4b6654"))
		preview = tag(paper,"",226,39,Demo.INK)
		tag(paper,"Printed",288,29,Color("#823d24"))
		pass_name = tag(paper,"—",342,39,Color("#823d24"))
		preview.name = "Preview"
		pass_name.name = "Badge"
		field.text_changed.connect(_draft)
		field.text_submitted.connect(_print_pass)
		_draft(field.text)
	else:
		description = "Word on the tiles"
		field.name = "Word"
		field.placeholder_text = "Word"
		tag(paper,"Letter tiles",13,40,Demo.INK)
		count = tag(paper,"",335,32,Color("#50344a"))
		count.name = "Notice"
		field.text = "CLOVER"
		field.text_change_rejected.connect(_reject)
		field.max_length = int(sample.limit)
		for i in field.max_length:
			var tile := Panel.new()
			tile.size = Vector2(47,74)
			tile.position = Vector2(226-26*field.max_length+52*i,222)
			tile.add_theme_stylebox_override("panel",Demo.paper(Color("#634467"),8,0))
			paper.add_child(tile)
			var letter := Demo.label(tile,"",37,Color.WHITE)
			letter.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			letter.size = tile.size
			letter.clip_text = true
			tiles.append(letter)
		field.text_changed.connect(_spell)
		_spell(field.text)

func _draft(value: String) -> void:
	preview.text = value

func _print_pass(value: String) -> void:
	pass_name.text = value.strip_edges()

func _reject(extra: String) -> void:
	rejected += extra
	count.text = "Left out “" + rejected + "”"

func _spell(value: String) -> void:
	for i in tiles.size():
		tiles[i].text = value.substr(i,1)
	if rejected.is_empty(): count.text = "%d / %d" % [value.length(),field.max_length]

func entry() -> Dictionary:
	var rect := field.get_global_rect()
	return {"x":rect.position.x,"y":rect.position.y,"w":rect.size.x,"h":rect.size.y,
		"name":description,"text":field.text,"placeholder":field.placeholder_text}

func edit(input: InputBridge, candidate: String, submit: bool) -> Dictionary:
	field.grab_focus()
	if not field.is_editing(): field.edit()
	# Replace just the changed span so a full field refuses a new character
	# in the middle without losing the letters after it.
	var old := field.text
	if candidate != old:
		rejected = ""
		var start := 0
		var tail := 0
		var common := mini(old.length(),candidate.length())
		while start < common and old[start] == candidate[start]: start += 1
		while tail < common-start and old[-1-tail] == candidate[-1-tail]: tail += 1
		field.deselect()
		field.caret_column = start
		if start < old.length()-tail: field.select(start,old.length()-tail)
		var added := candidate.substr(start,candidate.length()-tail-start)
		if added.is_empty(): input.key(KEY_BACKSPACE)
		for character in added:
			var event := InputEventKey.new()
			event.unicode = character.unicode_at(0)
			event.pressed = true
			input.view.push_input(event,true)
			event.pressed = false
			input.view.push_input(event,true)
	if submit: input.key(KEY_ENTER)
	var result := {"text":field.text,"caret":field.caret_column}
	field.release_focus()
	return result
