extends Control
## Run the interface resource and the menu player inside a private viewport.
const Demo = preload("res://control_samples.gd")
const Starter = preload("res://starter.gd")
const Settings = preload("res://addons/rendot/runtime/playback_settings.gd")
const InterfaceEffect = preload("res://addons/rendot/runtime/interface_transition.gd")
const Expressions = preload("res://addons/rendot/language/expressions.gd")
const MenuTransition = preload("res://addons/rendot/presentation/menu_transition.gd")

var change := MenuTransition.new()
var story := preload("res://panel.gd").new()
var menu := Control.new()
var spec: Dictionary
var boundary: String
var requested := false
var issue := ""

func prepare(sample: Dictionary, background: Texture2D, face: Texture2D, area: Vector2) -> void:
	size = area
	add_child(story)
	story.size = area
	var art := TextureRect.new()
	art.texture = background
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.size = area
	story.add_child(art)
	var dot := Sprite2D.new()
	dot.texture = face
	dot.flip_h = sample.at == "right"
	dot.position = area * Vector2(0.70 if dot.flip_h else 0.30,0.43)
	dot.scale = Vector2.ONE * (area.y * 0.80 / face.get_height())
	story.add_child(dot)
	Starter.preview(story,Starter.SAY,{"who":"Dot","what":sample.line})
	if not story.issue.is_empty():
		issue = story.issue
		return
	var lines := story.get_node("say/Window/Margins/Lines")
	lines.get_node("Dialogue").add_theme_font_size_override("normal_font_size",33)
	lines.get_node("Speaker").add_theme_font_size_override("normal_font_size",34)

	var entering: bool = sample.target == "enter_menu"
	add_child(menu)
	menu.size = area
	var cover := ColorRect.new()
	cover.size = area
	cover.color = Color("#203d35") if entering else Color("#23364b")
	menu.add_child(cover)
	var center := CenterContainer.new()
	center.size = area
	menu.add_child(center)
	var list := Demo.stack(center,16)
	Demo.label(list,"History" if entering else "Help",52,Color("#ffdb8b"))
	for pair in sample.entries:
		var row := Demo.stack(Demo.pane(list,Demo.paper(Demo.PAPER,12,15),736),2)
		Demo.label(row,pair[0],25,Color("#954724"))
		Demo.label(row,pair[1],33,Demo.INK)
	menu.visible = not entering
	story.visible = entering
	add_child(change)

	var config := Settings.new()
	var effect := InterfaceEffect.new()
	effect.effect = int(sample.effect == "Fade")
	effect.seconds = float(sample.seconds)
	config.set(sample.target,effect)
	boundary = Settings.MENU_EFFECTS.find_key(sample.target)
	var node: Dictionary = config.get(sample.target).expression()
	var evaluator := Expressions.new()
	var builtins := {}
	for key in ["fade","dissolve"]:
		builtins[key] = {"constructor":"BuiltinTransition","args":[key],"kwargs":{}}
	var value = evaluator.eval_node(node,builtins)
	if not evaluator.error.is_empty():
		issue = evaluator.error
		return
	spec = value
	requested = sample.get("play",false)

func start() -> void:
	requested = false
	change.begin(spec,boundary,null,size)
	story.visible = not story.visible
	menu.visible = not menu.visible
