@tool
extends RefCounted
## Keep inline source styles nested when converting them to RichTextLabel spans.
const STYLE_PREFIX := "RenDotInline_"
const STYLE_FLAGS := {"bold": "b", "italic": "i", "underline": "u", "strikethrough": "s"}
const EMPHASIS := ["b", "i", "s", "u"]
const AXES := {"weight": "wght", "width": "wdth", "slant": "slnt", "italic": "ital", "optical_size": "opsz"}
static var opentype := RegEx.create_from_string("^[a-z0-9]{4}$")
var stack := []
var snapshots := []
var styles := []
var colors := [Color.WHITE]
var sizes := [22]
const Bitmap = preload("res://addons/rendot/presentation/bitmap_family.gd")
var bitmap := {}

func _init(control: Control) -> void:
	if control is RichTextLabel:
		sizes[0] = control.get_theme_font_size("normal_font_size")
		colors[0] = control.get_theme_color("default_color")
		bitmap = control.get_meta("rendot_bitmap", {})
		if bitmap.is_empty() and control.get_theme_font("normal_font") is Bitmap:
			bitmap = {"family":control.get_theme_font("normal_font")}

func bitmap_face(key: String, family: Bitmap = null) -> String:
	var flags := {"b":false,"i":false,"u":false}
	flags.merge(bitmap,true)
	if key in flags: flags[key] = true
	for entry in stack:
		if entry.key in flags: flags[entry.key] = true
		if key != "font" and entry.key == "font": flags.family = entry.get("family")
	if key != "font": family = flags.get("family")
	if family == null: return ""
	var selected := family.select(sizes.back(), flags.b, flags.i, flags.u)
	# Keep the label's normal underline when the glyphs have none painted in.
	if key == "u" and selected == family.select(sizes.back(), flags.b, flags.i, false):
		return ""
	return selected.resource_path

static func fragment(text: String, hidden: bool) -> String:
	var escaped := text.replace("[", "[lb]")
	return "[rendot_fx reserved=1]" + escaped + "[/rendot_fx]" if hidden and not escaped.is_empty() else escaped

func begin(key: String, opening: String, closing: String) -> String:
	stack.append({"key": key, "opening": opening, "closing": closing})
	return opening

func finish(key: String, fallback: String) -> String:
	if stack.is_empty() or stack.back().key != key: return fallback
	return stack.pop_back().closing

func plain(end: bool) -> String:
	if end and snapshots.is_empty(): return ""
	var output := ""
	for index in range(stack.size() - 1, -1, -1): output += stack[index].closing
	if end:
		stack = snapshots.pop_back()
	else:
		snapshots.append(stack)
		stack = stack.filter(func(span): return span.key not in EMPHASIS)
	for span in stack: output += span.opening
	return output

func style(theme: Theme, type: String) -> String:
	var output := plain(false)
	var start := stack.size()
	if theme.has_font("normal_font", type):
		var path := theme.get_font("normal_font", type).resource_path
		if path.begins_with("res://") and not path.contains("["): output += span("font", path)
	if theme.has_font_size("normal_font_size", type): output += span("size", str(theme.get_font_size("normal_font_size", type)))
	if theme.has_color("default_color", type): output += span("color", "#" + theme.get_color("default_color", type).to_html())
	if theme.has_constant("kerning", type): output += span("k", str(theme.get_constant("kerning", type)))
	for field in STYLE_FLAGS:
		if theme.has_constant(field, type) and theme.get_constant(field, type): output += span(STYLE_FLAGS[field], "")
	styles.append(start)
	return output

func end_style() -> String:
	var start: int = styles.pop_back()
	var result := ""
	while stack.size() > start: result += span("/" + stack.back().key, "")
	return result + plain(true)

func font_option(key: String, value: String) -> String:
	var kind := key.get_slice(":", 0)
	var tag := key.trim_prefix(kind + ":").to_lower()
	if kind == "axis": tag = AXES.get(tag, tag)
	if not opentype.search(tag): return ""
	if kind == "axis":
		if not value.is_valid_float() or not is_finite(value.to_float()): return ""
	elif not value.is_valid_int(): return ""
	var options := {}
	for span in stack:
		if span.key == kind: options[span.tag] = span.value
	options[tag] = value
	var fields := PackedStringArray()
	for name in options: fields.append(name + "=" + options[name])
	var opening := '[font %s="%s"]' % ["otv" if kind == "axis" else "otf", ",".join(fields)]
	begin(kind, opening, "[/font]")
	stack.back().merge({"tag": tag, "value": value})
	return opening

func span(key: String, argument: String) -> String:
	if key == "plain" or key == "/plain": return plain(key == "/plain")
	var closing := key.begins_with("/")
	var name := key.trim_prefix("/")
	var native: String = {"a": "url", "size": "font_size", "alpha": "color", "outlinecolor": "outline_color", "k": "font", "axis": "font", "feature": "font"}.get(name, name)
	var close := "[/" + native + "]"
	if closing:
		if name == "size" and sizes.size() > 1: sizes.pop_back()
		if name in ["color", "alpha"] and colors.size() > 1: colors.pop_back()
		return finish(name, close)
	if name == "font":
		var family: Bitmap
		if argument.ends_with(".bitmapfont.res"): family = load(argument) as Bitmap
		if family != null: argument = bitmap_face(name, family)
		var result := begin(name, "[font=" + argument + "]", close)
		stack.back()["family"] = family
		return result
	if name in EMPHASIS:
		if name in ["b","i","u"]:
			var face := bitmap_face(name)
			if not face.is_empty(): return begin(name, "[font=" + face + "]", "[/font]")
		return begin(name, "[" + name + "]", close)
	match name:
		"size":
			var points: int = sizes.back()
			if argument.begins_with("*"): points = int(points * argument.substr(1).to_float())
			elif argument.begins_with("+") or argument.begins_with("-"): points += argument.to_int()
			else: points = argument.to_int()
			sizes.append(points)
			argument = str(points)
			var face := bitmap_face(name)
			if not face.is_empty(): return begin(name, "[font_size=" + argument + "][font=" + face + "]", "[/font]" + close)
		"color": colors.append(Color.from_string(argument, colors.back()))
		"alpha":
			var color: Color = colors.back()
			var opacity := argument.to_float()
			if argument.begins_with("*"): opacity = color.a * argument.substr(1).to_float()
			elif argument.begins_with("+") or argument.begins_with("-"): opacity += color.a
			color.a = clampf(opacity, 0, 1)
			colors.append(color)
			argument = "#" + color.to_html()
		"k": return begin(name, "[font glyph_spacing=" + str(roundi(argument.to_float())) + "]", close)
	return begin(name, "[" + native + "=" + argument + "]", close)
