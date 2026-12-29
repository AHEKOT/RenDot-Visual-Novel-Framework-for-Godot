@tool
extends RichTextEffect
## Native glyph effects for the supported source text tags.
var bbcode := "rendot_fx"
var label: WeakRef
static var ruby := RegEx.create_from_string("\\{rb\\}([^{}\\n]+)\\{/rb\\}\\{(a?rt)\\}([^{}\\n]+)\\{/\\2\\}|([^{}\\n])\\{(a?rt)\\}([^{}\\n]+)\\{/\\5\\}|【([^【】{}｜|\\n]+)[｜|]([^【】{}\\n]+)】")

static func ruby_tags(source: String) -> String:
	if not (source.contains("{rt}") or source.contains("{art}") or source.contains("【")): return source
	source = source.replace("【【", "\u0005")
	var result := ""
	var cursor := 0
	for span in ruby.search_all(source):
		result += source.substr(cursor, span.get_start() - cursor)
		var base := span.get_string(1) + span.get_string(4) + span.get_string(7)
		var top := span.get_string(3) + span.get_string(6) + span.get_string(8)
		var alternate := span.get_string(2) == "art" or span.get_string(5) == "art"
		result += "{rd_ruby=x%s.x%s.%d}%s{/rd_ruby}" % [base.to_utf8_buffer().hex_encode(), top.to_utf8_buffer().hex_encode(), int(alternate), base]
		cursor = span.get_end()
	return (result + source.substr(cursor)).replace("\u0005", "【")

static func motion_tag(source: String) -> String:
	var fields := source.split(":")
	var mode := fields[0]
	if mode not in ["wave", "jitter"]: return ""
	var values := {"amplitude": 5.0, "frequency": 2.0, "wavelength": 20.0} if mode == "wave" else {"jitter": 3.0, "duration": 0.0, "individual": 0.0}
	var names := values.keys()
	if fields.size() > names.size() + 1: return ""
	for index in range(1, fields.size()):
		var field := fields[index]
		var name: String = field.get_slice("=", 0).trim_prefix("u__").trim_prefix("_") if field.contains("=") else names[index - 1]
		var numbers := field.substr(field.find("=") + 1).split(",")
		if name not in names or numbers.size() != (2 if name == "jitter" else 1): return ""
		for number in numbers:
			if not number.strip_edges().is_valid_float() or not is_finite(number.to_float()): return ""
		values[name] = numbers[0].to_float()
		if name == "jitter": values["vertical"] = numbers[1].to_float()
	if mode == "wave" and values.wavelength == 0: return ""
	var tag := "[rendot_fx"
	for key in values: tag += " " + key + "=" + str(values[key])
	return tag + "]"

func _process_custom_fx(glyph: CharFXTransform) -> bool:
	var settings := glyph.env
	if settings.has("reserved"):
		glyph.color.a = 0.0
	elif settings.has("ruby"):
		if glyph.relative_index == 0 and not glyph.outline and glyph.visible: draw_ruby(glyph)
	elif settings.has("amplitude"):
		var phase: float = glyph.elapsed_time * settings.frequency - glyph.relative_index / float(settings.wavelength)
		glyph.offset.y += sin(TAU * phase) * float(settings.amplitude)
	elif settings.has("jitter") and (settings.duration <= 0 or glyph.elapsed_time < settings.duration):
		var key := Vector2i(Engine.get_frames_drawn(), glyph.relative_index if settings.individual != 0 else 0)
		var sample := Vector2(hash([key, 0]) % 65536, hash([key, 1]) % 65536) / 32767.5 - Vector2.ONE
		glyph.offset += sample * Vector2(settings.jitter, settings.get("vertical", settings.jitter))
	return true

static func ruby_settings(target: RichTextLabel, alternate: bool) -> Dictionary:
	var kind := "altruby" if alternate else "ruby"
	var font := target.get_theme_font(kind + "_font") if target.has_theme_font(kind + "_font") else target.get_theme_font("normal_font")
	var size := target.get_theme_font_size(kind + "_font_size") if target.has_theme_font_size(kind + "_font_size") else maxi(1, target.get_theme_font_size("normal_font_size") / 2)
	var offset := Vector2(target.get_theme_constant(kind + "_xoffset"), target.get_theme_constant(kind + "_yoffset"))
	return {"font": font, "size": size, "offset": offset, "height": ceili(font.get_height(size) - minf(0, offset.y)), "color": target.get_theme_color(kind + "_color") if target.has_theme_color(kind + "_color") else null}

func draw_ruby(glyph: CharFXTransform) -> void:
	var target := label.get_ref() as RichTextLabel
	if target == null or target.visible_characters >= 0 and glyph.range.y > target.visible_characters: return
	var font := target.get_theme_font("normal_font")
	var size := target.get_theme_font_size("normal_font_size")
	var settings := ruby_settings(target, glyph.env.get("alternate", 0) == 1)
	var reading: Font = settings.font
	var small: int = settings.size
	var base := str(glyph.env.ruby).trim_prefix("x").hex_decode().get_string_from_utf8()
	var top := str(glyph.env.top).trim_prefix("x").hex_decode().get_string_from_utf8()
	var width := font.get_string_size(base, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var annotation := reading.get_string_size(top, HORIZONTAL_ALIGNMENT_LEFT, -1, small).x
	var offset := Vector2((width - annotation) * 0.5, -font.get_ascent(size) - reading.get_descent(small))
	var color: Color = settings.color if settings.color != null else glyph.color
	if settings.color != null: color.a *= glyph.color.a
	reading.draw_string(target.get_canvas_item(), glyph.transform.origin + glyph.offset + offset + settings.offset, top, HORIZONTAL_ALIGNMENT_LEFT, -1, small, color)
