@tool
extends RefCounted

const LAYERS := ["glow", "fire", "ghost", "shadow", "extrude"]

static func tint(effect: Dictionary, glyph: CharFXTransform) -> void:
	if glyph.outline: return
	var time := glyph.elapsed_time
	var index := glyph.relative_index
	match effect.kind:
		"gradient":
			recolor(glyph, palette(effect, clampf(index / float(effect.width), 0.0, 1.0)))
		"sweep":
			var gap := float(effect.spacing)
			var distance := absf(fposmod(index - time * float(effect.rate) + gap / 2.0, gap) - gap / 2.0)
			recolor(glyph, Color.html(effect.color), 1.0 - smoothstep(0.0, float(effect.width), distance))
		"pulse":
			var weight := (1.0 - cos(TAU * time * float(effect.rate))) * 0.5
			recolor(glyph, Color.html(effect.color), weight * float(effect.opacity))
		"fire":
			var heat := 0.35 + 0.3 * sin(time * float(effect.rate) * TAU + index * 1.2)
			recolor(glyph, fire_color(effect, heat, time))
		"highlight":
			var color := Color.html(effect.text_color)
			if color.a > 0.0: recolor(glyph, color)

static func palette(effect: Dictionary, weight: float) -> Color:
	return Color.html(effect.color).lerp(Color.html(effect.end_color), weight)

static func recolor(glyph: CharFXTransform, color: Color, weight := 1.0) -> void:
	var source := glyph.color
	glyph.color = source.lerp(Color(color, source.a), weight * color.a)

static func fire_color(effect: Dictionary, phase: float, time: float) -> Color:
	if effect.rainbow: return Color.from_hsv(fposmod(time * 0.2 + phase, 1.0), 0.85, 1.0)
	return palette(effect, phase)

static func reflect(glyph: CharFXTransform, font_size: int, horizontal: bool) -> void:
	if not glyph.font.is_valid(): return
	var server := TextServerManager.get_primary_interface()
	if horizontal:
		var advance := server.font_get_glyph_advance(glyph.font, font_size, glyph.glyph_index).x
		glyph.transform *= Transform2D(Vector2.LEFT, Vector2.DOWN, Vector2(advance, 0.0))
	else:
		var center := server.font_get_descent(glyph.font, font_size) - server.font_get_ascent(glyph.font, font_size)
		glyph.transform *= Transform2D(Vector2.RIGHT, Vector2.UP, Vector2(0.0, center))

static func random_sample(key: Vector2i) -> Vector2:
	var x := hash([key, 0]) % 65536
	var y := hash([key, 1]) % 65536
	return Vector2(x, y) / 32767.5 - Vector2.ONE

static func draw_layers(target: RichTextLabel, glyph: CharFXTransform, font_size: int, effects: Array) -> void:
	if glyph.outline or not glyph.visible or not glyph.font.is_valid() or glyph.color.a <= 0.0: return
	if target.visible_characters >= 0 and glyph.range.y > target.visible_characters: return
	var server := TextServerManager.get_primary_interface()
	var canvas := target.get_canvas_item()
	var origin := glyph.transform.origin
	var position := origin + glyph.offset
	RenderingServer.canvas_item_add_set_transform(canvas, glyph.transform * Transform2D(0.0, -origin))
	for effect in effects:
		draw_layer(server, canvas, glyph, font_size, position, effect)
	RenderingServer.canvas_item_add_set_transform(canvas, Transform2D.IDENTITY)

static func draw_layer(server: TextServer, canvas: RID, glyph: CharFXTransform, font_size: int, position: Vector2, effect: Dictionary) -> void:
	var time := glyph.elapsed_time
	var index := glyph.relative_index
	var alpha := glyph.color.a
	var font := glyph.font
	var letter := glyph.glyph_index
	var color := Color.html(effect.get("color", "#ffffff"))
	match effect.kind:
		"glow":
			if Color.html(effect.end_color).a > 0.0: color = palette(effect, clampf(index / float(effect.width), 0.0, 1.0))
			color.a *= alpha * float(effect.opacity)
			for layer in [3, 2, 1]:
				var radius := maxi(1, roundi(int(effect.blur) * layer / 3.0))
				server.font_draw_glyph_outline(font, canvas, font_size, radius, position, letter, Color(color, color.a / (layer + 0.6)))
			if effect.hollow:
				server.font_draw_glyph_outline(font, canvas, font_size, 1, position, letter, Color(color, alpha))
		"fire":
			for layer in [2, 1, 0]:
				var phase := fposmod(time * float(effect.rate) + index * 0.173 + layer / 3.0, 1.0)
				var rise := Vector2(sin(TAU * phase + index) * float(effect.height) * 0.17, -phase * float(effect.height))
				var flame := fire_color(effect, phase, time)
				flame.a *= alpha * (1.0 - phase) * 0.54
				server.font_draw_glyph(font, canvas, font_size, position + rise, letter, flame)
		"ghost":
			var phase := time * float(effect.rate) * TAU + index * 0.31
			var shift := Vector2(sin(phase), 0.35 * cos(phase)) * float(effect.shift)
			color.a *= alpha * float(effect.opacity) * (0.6 + 0.4 * cos(phase))
			server.font_draw_glyph(font, canvas, font_size, position + shift, letter, color)
		"shadow":
			color.a *= alpha * float(effect.opacity)
			server.font_draw_glyph(font, canvas, font_size, position + Vector2(effect.x, effect.y), letter, color)
		"extrude":
			color.a *= alpha
			for step in range(int(effect.depth), 0, -1):
				var distance := float(step) / float(effect.depth)
				server.font_draw_glyph(font, canvas, font_size, position + Vector2(effect.x, effect.y) * distance, letter, color.darkened(distance * 0.45))
		"runes":
			var shift := random_sample(Vector2i(int(time * float(effect.rate)), index)) * float(effect.jitter)
			var split := Vector2(float(effect.split), 0.0)
			server.font_draw_glyph(font, canvas, font_size, position + shift - split, letter, Color(1.0, 0.15, 0.32, alpha * 0.75))
			server.font_draw_glyph(font, canvas, font_size, position - shift + split, letter, Color(0.0, 0.86, 1.0, alpha * 0.75))
		"redact":
			var noise := random_sample(Vector2i(int(time * float(effect.rate)), index))
			var advance := server.font_get_glyph_advance(font, font_size, letter).x
			var ascent := server.font_get_ascent(font, font_size)
			var descent := server.font_get_descent(font, font_size)
			var rect := Rect2(position + Vector2(0.0, -ascent * 0.85) + noise * float(effect.jitter), Vector2(maxf(advance, 1.0), ascent * 0.85 + descent * 0.45))
			RenderingServer.canvas_item_add_rect(canvas, rect, Color(color, color.a * alpha))
