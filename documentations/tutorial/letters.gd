extends ColorRect
## The five strips share one off-screen draw. Each is a native RichTextLabel
## so the tutorial uses the same glyph effects and presets as the project.
const Decorators = preload("res://addons/rendot/extensions/text_decorators/text_decorators.gd")
const TextEffect = preload("res://addons/rendot/presentation/dialogue_text_effect.gd")
const FACE = preload("res://Lora.ttf")
var badge: FontFile = preload("res://badge.fnt")
const ROW := Vector2(800, 120)
var decorators := Decorators.new()
var rows := {}

# A browser shows a cropped copy of this label. The window's mouse position
# belongs to the off-screen canvas, so pass the copy's coordinates to RenDot.
class PreviewEffect extends Decorators.GlyphEffect:
	var pointer := Vector2(-500, -500)

	func repel(glyph: CharFXTransform, _mouse: Vector2, base: Vector2, font_size: int, effect: Dictionary) -> Vector2:
		return super.repel(glyph, pointer, base, font_size, effect)

func move_pointer(id: String, point: Vector2) -> void:
	if not rows.has(id): return
	var label: RichTextLabel = rows[id].label
	var effect = label.get_meta("rendot_decorator_effect", null)
	if effect is PreviewEffect:
		effect.pointer = point - label.position

func _init() -> void:
	badge.allow_system_fallback = false
	badge.fallbacks = [FACE]
	color = Color("#fffdf0")
	size = Vector2(1024, 614)
	for name in ["tremble", "hop"]:
		var effect := Decorators.Settings.Preset.Effect.new()
		if name == "tremble":
			effect.range = 7
		else:
			effect.effect = "bounce"
			effect.amplitude = 9
		var preset := Decorators.Settings.Preset.new()
		preset.effects = [effect]
		decorators.settings.presets[name] = preset

func remove(id: String) -> void:
	if not rows.has(id): return
	rows[id].label.queue_free()
	rows.erase(id)

func write(id: String, ticket: float, slot: int, source: String) -> void:
	remove(id)
	var label := RichTextLabel.new()
	label.bbcode_enabled = true
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.size = ROW - Vector2(40, 0)
	label.position = Vector2(20, ROW.y * slot)
	label.scroll_active = false
	label.add_theme_font_override("normal_font", FACE)
	label.add_theme_font_size_override("normal_font_size", 36)
	label.add_theme_color_override("default_color", Color("#193b2e"))
	add_child(label)
	if source.contains("{font=badge.fnt}"):
		label.text = source.replace("[", "[lb]").replace("{font=badge.fnt}", "[font=res://badge.fnt]").replace("{/font}", "[/font]")
	elif source.contains("{shader="):
		var fx := TextEffect.new()
		fx.label = weakref(label)
		label.install_effect(fx)
		var markup := source
		for match_item in RegEx.create_from_string("\\{shader=([^}]+)\\}").search_all(source):
			markup = markup.replace(match_item.get_string(), TextEffect.motion_tag(match_item.get_string(1)))
		label.text = markup.replace("{/shader}", "[/rendot_fx]")
	else:
		if source.contains("{repel_cursor"):
			var fx := PreviewEffect.new()
			fx.label = weakref(label)
			label.install_effect(fx)
			label.set_meta("rendot_decorator_effect", fx)
		label.text = decorators.rich_text(source, label)
	rows[id] = {"ticket":ticket, "slot":slot, "label":label}

func publish(window) -> void:
	for id in rows:
		var item: Dictionary = rows[id]
		window.paintText(id, item.ticket, int(ROW.y) * item.slot)

