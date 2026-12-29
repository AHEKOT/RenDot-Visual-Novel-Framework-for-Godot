@tool
extends RichTextEffect

const Visual = preload("res://addons/rendot/extensions/text_decorators/visual_effects.gd")
const BASE_FONTS = [
	preload("res://addons/rendot/assets/fonts/DejaVuSans.ttf"),
	preload("res://addons/rendot/assets/fonts/DejaVuSans-Bold.ttf"),
]

var bbcode := "rendot_decorate"
var label: WeakRef
var settings: Resource
var characters_per_second := 0.0
var decoded := {}
var repulsion := {}
var chaos_samples := {}
var cached_bbcode := ""
var cached_plain := ""
var space_prefix := PackedInt32Array()

func _process_custom_fx(glyph: CharFXTransform) -> bool:
	if glyph.glyph_flags & TextServer.GRAPHEME_IS_VIRTUAL: return true
	var data := str(glyph.env.get("data", ""))
	if data.is_empty(): return true
	if not decoded.has(data):
		if decoded.size() >= 64: decoded.clear()
		decoded[data] = JSON.parse_string(data.trim_prefix("x").hex_decode().get_string_from_utf8())
	var effects = decoded[data]
	if not effects is Array: return true
	var target := label.get_ref() as RichTextLabel if label != null else null
	var base := glyph.transform.origin
	# shortcut: CharFXTransform omits the glyph size; use the label's theme until Godot exposes it.
	var font_size := target.get_theme_font_size("normal_font_size") if target != null else 22
	var codepoint := 0
	var hide_remainder := false
	var chaos: Dictionary = {}
	var layers := []
	var redact := {}
	var hollow := false
	for effect in effects:
		var time := glyph.elapsed_time
		match effect.kind:
			"shake":
				glyph.offset += jitter(Vector2i(int(time * 60.0), glyph.relative_index)) * (float(effect.range) * 0.5)
			"bounce":
				glyph.offset.y += sin(float(effect.period) * (time * float(effect.speed) - glyph.relative_index * 0.1)) * float(effect.amplitude)
			"fade_in":
				var position := glyph.relative_index
				if target != null: position -= preceding_spaces(target, glyph)
				var delay := (position + float(effect.offset)) / characters_per_second if characters_per_second > 0.0 else 0.0
				var progress := clampf((time - delay) / float(effect.duration), 0.0, 1.0)
				glyph.color.a *= progress
				glyph.offset.x += float(effect.distance) * (1.0 - progress)
			"rotate":
				glyph.transform *= Transform2D(deg_to_rad(time * float(effect.degrees_per_second)), Vector2.ZERO)
			"swap":
				var cycle := int(time / float(effect.interval))
				var replacement: String = effect.get("first", "") if cycle % 2 == 0 else effect.alternate
				if not replacement.is_empty():
					hide_remainder = glyph.relative_index >= replacement.length()
					if not hide_remainder: codepoint = replacement.unicode_at(glyph.relative_index)
			"repel_cursor":
				if target != null: glyph.offset += repel(glyph, target.get_local_mouse_position(), base, font_size, effect)
			"chaos":
				if target != null: plain_text(target)
				var key := Vector2i(glyph.range.x, glyph.range.x - glyph.relative_index)
				var animate: bool = settings != null and settings.animate_chaos
				if animate or not chaos_samples.has(key):
					chaos_samples[key] = chaos_style(Vector2i(int(time * 60.0) if animate else 0, glyph.relative_index))
				chaos = chaos_samples[key]
			"mirror", "flip":
				Visual.reflect(glyph, font_size, effect.kind == "mirror")
			"runes":
				if effect.split > 0.0:
					layers.append(effect)
				elif glyph.range.y == glyph.range.x + 1 and not glyph.glyph_flags & TextServer.GRAPHEME_IS_SPACE:
					var frame := int(time * float(effect.rate))
					var alphabet: String = effect.alphabet
					var index := hash(Vector2i(frame, glyph.relative_index)) % alphabet.length()
					codepoint = alphabet.unicode_at(index)
					glyph.offset += jitter(Vector2i(frame, glyph.relative_index)) * float(effect.jitter)
			"static_noise":
				var noise := jitter(Vector2i(int(time * float(effect.rate)), glyph.relative_index))
				glyph.color.a *= 1.0 - absf(noise.x) * float(effect.opacity)
				glyph.offset.x += noise.y * float(effect.jitter)
			"redact":
				redact = effect
			_:
				Visual.tint(effect, glyph)
				if effect.kind in Visual.LAYERS:
					layers.append(effect)
					if effect.kind == "glow" and effect.hollow: hollow = true
	if hide_remainder:
		glyph.color.a = 0.0
	elif not redact.is_empty():
		if target != null and redact.jitter > 0.0: Visual.draw_layers(target, glyph, font_size, [redact])
		glyph.color.a = 0.0
	elif hollow:
		if target != null: Visual.draw_layers(target, glyph, font_size, layers)
		glyph.color.a = 0.0
	elif not chaos.is_empty() and target != null and glyph.font.is_valid():
		if not layers.is_empty(): Visual.draw_layers(target, glyph, font_size, layers)
		draw_chaos(target, glyph, chaos, codepoint)
	else:
		if codepoint != 0 and glyph.font.is_valid() and glyph.glyph_index != 0:
			var replacement := TextServerManager.get_primary_interface().font_get_glyph_index(glyph.font, font_size, codepoint, 0)
			if replacement != 0: glyph.glyph_index = replacement
		if target != null and not layers.is_empty(): Visual.draw_layers(target, glyph, font_size, layers)
	return true

func preceding_spaces(target: RichTextLabel, glyph: CharFXTransform) -> int:
	var plain := plain_text(target)
	if space_prefix.is_empty():
		space_prefix.resize(plain.length() + 1)
		space_prefix[0] = 0
		for index in plain.length():
			space_prefix[index + 1] = space_prefix[index] + int(plain[index] == " ")
	if glyph.range.x >= space_prefix.size() or glyph.range.x < glyph.relative_index: return 0
	return space_prefix[glyph.range.x] - space_prefix[glyph.range.x - glyph.relative_index]

func plain_text(target: RichTextLabel) -> String:
	if target.text != cached_bbcode:
		cached_bbcode = target.text
		cached_plain = target.get_parsed_text()
		space_prefix.clear()
		repulsion.clear()
		chaos_samples.clear()
	return cached_plain

func repel(glyph: CharFXTransform, mouse: Vector2, base: Vector2, font_size: int, effect: Dictionary) -> Vector2:
	var key := Vector2i(glyph.range.x, glyph.range.x - glyph.relative_index)
	var state: Dictionary = repulsion.get(key, {"elapsed": -1.0, "offset": Vector2.ZERO})
	if glyph.elapsed_time < state.elapsed:
		state = {"elapsed": -1.0, "offset": Vector2.ZERO}
	if glyph.elapsed_time > state.elapsed:
		var direction: Vector2 = base + state.offset + Vector2(font_size * 0.25, -font_size * 0.35) - mouse
		var distance := direction.length()
		var scale := clampf((glyph.elapsed_time - maxf(state.elapsed, 0.0)) * 60.0, 0.0, 4.0)
		if distance > 0.0 and distance < float(effect.radius):
			state.offset += direction / distance * float(effect.strength) * (1.0 - distance / float(effect.radius)) * scale
		state.elapsed = glyph.elapsed_time
		repulsion[key] = state
	return state.offset

func draw_chaos(target: RichTextLabel, glyph: CharFXTransform, style: Dictionary, replacement: int) -> void:
	var codepoint := replacement
	if codepoint == 0:
		var plain := plain_text(target)
		if glyph.range.x < 0 or glyph.range.x >= plain.length(): return
		codepoint = plain.unicode_at(glyph.range.x)
	if codepoint <= 0: return
	var fonts: Array = settings.chaos_fonts if settings != null and not settings.chaos_fonts.is_empty() else BASE_FONTS
	var font: Font = fonts[int(style.font_index) % fonts.size()]
	if font == null or not font.has_char(codepoint): font = target.get_theme_font("normal_font")
	if not font.has_char(codepoint): return
	var tint := Color(style.color, glyph.color.a)
	glyph.color.a = 0.0
	if glyph.outline or not glyph.visible or tint.a <= 0.0: return
	if target.visible_characters >= 0 and glyph.range.y > target.visible_characters: return
	var origin := glyph.transform.origin
	var canvas := target.get_canvas_item()
	# Godot applies CharFX glyph indices but renders with the original font RID.
	# Draw the replacement face on the same canvas, leaving shaping and reveal intact.
	RenderingServer.canvas_item_add_set_transform(canvas, glyph.transform * Transform2D(0.0, -origin))
	var at := origin + glyph.offset
	var outline := target.get_theme_constant("outline_size")
	if outline > 0:
		font.draw_char_outline(canvas, at, codepoint, style.size, outline, Color(target.get_theme_color("font_outline_color"), tint.a))
	font.draw_char(canvas, at, codepoint, style.size, tint)
	RenderingServer.canvas_item_add_set_transform(canvas, Transform2D.IDENTITY)

static func chaos_style(key: Vector2i) -> Dictionary:
	var rgb := hash([key, 2]) & 0xffffff
	return {"color": Color.hex((rgb << 8) | 0xff), "size": maxi(1, hash([key, 3]) % 51), "font_index": hash([key, 4])}

static func jitter(key: Vector2i) -> Vector2:
	return Visual.random_sample(key)
