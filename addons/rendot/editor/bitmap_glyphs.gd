@tool
extends RefCounted
## Read a bitmap alphabet once. Native FontFile resources keep the pages,
## glyph metrics and pairs, so the source descriptor stays outside the game.
var files: Dictionary
var error := ""
var height := 0
var baseline := 0
var pages := {}
var glyphs := {}
var pairs := {}

func _init(import_files: Dictionary) -> void:
	files = import_files

func find(name: String, relative := "") -> String:
	for path in [relative.path_join(name) if not relative.is_empty() else name, name, "fonts/" + name]:
		if files.has(path): return path
	error = "Missing bitmap font input " + name + "."
	return ""

func page(id: int, path: String) -> bool:
	if path.is_empty(): return false
	var image := Image.new()
	if id < 0 or pages.has(id) or image.load(files[path]) != OK or image.is_empty():
		error = "Invalid bitmap font page " + path + "."
		return false
	image.convert(Image.FORMAT_RGBA8)
	pages[id] = image
	return true

func glyph(id: int, rect: Rect2i, offset: Vector2i, advance: int, atlas := 0) -> void:
	if not error.is_empty(): return
	if id < 0 or id > 0x10ffff or id >= 0xd800 and id <= 0xdfff or glyphs.has(id):
		error = "Invalid or repeated bitmap character code " + str(id) + "."
		return
	if not pages.has(atlas) or rect.size.x < 0 or rect.size.y < 0 or not Rect2i(Vector2i.ZERO, pages[atlas].get_size()).encloses(rect):
		error = "Check the page and rectangle of bitmap character " + str(id) + "."
		return
	glyphs[id] = {"page":atlas, "rect":rect, "offset":offset, "advance":advance}

func integer(fields: Dictionary, key: String) -> int:
	var value: String = fields.get(key, "")
	if not value.is_valid_int():
		error = "Missing or invalid bitmap font field " + key + "."
		return 0
	return value.to_int()

func rectangle(fields: Dictionary) -> Rect2i:
	return Rect2i(integer(fields, "x"), integer(fields, "y"), integer(fields,"width"), integer(fields,"height"))

func bmfont(path: String) -> void:
	var pattern := RegEx.create_from_string('([a-zA-Z]+)=("[^"]*"|[^\\s]+)')
	for raw in FileAccess.get_file_as_string(files[path]).split("\n", false):
		if not error.is_empty(): return
		var fields := {}
		for found in pattern.search_all(raw):
			fields[found.get_string(1)] = found.get_string(2).trim_prefix('"').trim_suffix('"')
		match raw.strip_edges().get_slice(" ", 0):
			"common":
				height = integer(fields, "lineHeight")
				baseline = integer(fields, "base")
				if fields.get("packed","0") != "0": error = "Export the BMFont with unpacked glyphs."
			"page":
				var image := find(fields.get("file",""), path.get_base_dir())
				if not page(integer(fields,"id"), image): return
			"char":
				var offset := Vector2i(integer(fields, "xoffset"), integer(fields, "yoffset"))
				glyph(integer(fields, "id"), rectangle(fields), offset, integer(fields,"xadvance"), integer(fields,"page"))
			"kerning":
				var first := integer(fields, "first")
				var second := integer(fields, "second")
				pairs[Vector2i(first, second)] = integer(fields, "amount")

func mudge(path: String) -> void:
	if path.is_empty(): return
	var reader := XMLParser.new()
	if reader.open(files[path]) != OK:
		error = "Cannot open MudgeFont descriptor " + path + "."
		return
	while error.is_empty():
		var status := reader.read()
		if status == ERR_FILE_EOF: break
		if status != OK:
			error = "Invalid MudgeFont XML in " + path + "."
			return
		if reader.get_node_type() != XMLParser.NODE_ELEMENT or reader.get_node_name() != "char": continue
		var fields := {}
		for i in reader.get_attribute_count(): fields[reader.get_attribute_name(i)] = reader.get_attribute_value(i)
		var code := integer(fields, "id")
		if code < 0: continue
		var box := rectangle(fields)
		glyph(code, box, Vector2i.ZERO, box.size.x)
		height = maxi(height, box.size.y)
	baseline = height

func sfont(options: Dictionary) -> void:
	var charset = options.get("charset", "")
	if not options.has("charset"):
		for point in range(33,127): charset += String.chr(point)
	if not charset is String or charset.is_empty():
		error = "SFont needs a nonempty character string in strip order."
		return
	var image: Image = pages[0]
	height = image.get_height()
	var top = options.get("baseline")
	if top == null: top = height
	if not top is int:
		error = "Use an integer SFont baseline."
		return
	baseline = height + top if top < 0 else top
	var x := 0
	var width := image.get_width()
	while x < width and image.get_pixel(x, 0).a == 0: x += 1
	if x == width:
		error = "SFont needs separator marks in the top row."
		return
	var key := image.get_pixel(x,0)
	var index := 0
	while x < width and index < charset.length():
		if image.get_pixel(x,0) == key:
			x += 1
			continue
		var start := x
		while x < width and image.get_pixel(x,0) != key: x += 1
		glyph(charset.unicode_at(index), Rect2i(start, 0, x - start, height), Vector2i.ZERO, x - start)
		index += 1
	if index != charset.length(): error = "SFont has fewer cells than the supplied character string."

func build(kind: String, options: Dictionary, fallback: Font) -> FontFile:
	var path := find(options.filename)
	if path.is_empty(): return null
	if kind == "bmfont": bmfont(path)
	elif page(0, path):
		if kind == "mudgefont": mudge(find(options.xml))
		else: sfont(options)
	if not error.is_empty(): return null
	if glyphs.is_empty() or height <= 0 or baseline < 0 or baseline > height:
		error = "Check the glyphs, line height and baseline in " + path + "."
		return null
	var space = options.get("spacewidth", 10)
	var spacing = options.get("default_kern", 0)
	var kerns = options.get("kerns", {})
	if not space is int or space < 0 or not spacing is int or not kerns is Dictionary:
		error = "Use integer spacewidth and default_kern with a kerning dictionary."
		return null
	for pair in kerns:
		if not pair is String or pair.length() != 2 or not kerns[pair] is int:
			error = "Each kerning entry needs a two-character key and an integer adjustment."
			return null
		pairs[Vector2i(pair.unicode_at(0),pair.unicode_at(1))] = kerns[pair] - spacing
	var first: int = pages.keys()[0]
	if not glyphs.has(32): glyph(32, Rect2i(), Vector2i.ZERO, space, first)
	if not glyphs.has(160): glyphs[160] = glyphs[32]
	if not glyphs.has(0x200b): glyph(0x200b, Rect2i(), Vector2i.ZERO, 0, first)
	var result := FontFile.new()
	result.allow_system_fallback = false
	if fallback != null: result.fallbacks = [fallback]
	var size: int = options.get("size") if options.get("size") != null else height
	result.fixed_size = size
	result.fixed_size_scale_mode = TextServer.FIXED_SIZE_SCALE_ENABLED
	result.set_cache_ascent(0, size, baseline)
	result.set_cache_descent(0, size, height - baseline)
	var cache := Vector2i(size, 0)
	var indices := {}
	for id in pages:
		indices[id] = indices.size()
		result.set_texture_image(0, cache, indices[id], pages[id])
	for code in glyphs:
		var g: Dictionary = glyphs[code]
		result.set_glyph_advance(0, size, code, Vector2(g.advance + (spacing if code != 0x200b else 0), 0))
		result.set_glyph_offset(0, cache, code, Vector2(g.offset.x, g.offset.y - baseline))
		result.set_glyph_size(0, cache, code, Vector2(g.rect.size))
		result.set_glyph_uv_rect(0, cache, code, Rect2(g.rect))
		result.set_glyph_texture_idx(0, cache, code, indices[g.page])
	for pair in pairs: result.set_kerning(0, size, pair, Vector2(pairs[pair],0))
	return result
