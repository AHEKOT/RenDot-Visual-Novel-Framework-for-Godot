@tool
extends RefCounted
## Convert literal font registrations before theme and character resolution.
const Family = preload("res://addons/rendot/presentation/bitmap_family.gd")
const Glyphs = preload("res://addons/rendot/editor/bitmap_glyphs.gd")
const Document = preload("res://addons/rendot/language/source_document.gd")
const Headers = preload("res://addons/rendot/editor/persistent_helper_import.gd")
const Parser = preload("res://addons/rendot/language/expression_parser.gd")
const Data = preload("res://addons/rendot/editor/import_data.gd")
const COMMON := ["name", "size", "bold", "italics", "underline", "filename"]
const PARAMETERS := {
	"bmfont":COMMON,
	"mudgefont":COMMON + ["xml", "spacewidth", "default_kern", "kerns"],
	"sfont":COMMON + ["spacewidth", "baseline", "default_kern", "kerns", "charset"],
}
var issues := []
var families := {}
var error := ""

func convert(sources: Dictionary, assets: Dictionary, root: String, files: Dictionary) -> void:
	var pattern := RegEx.create_from_string(r"^renpy\.register_(bmfont|sfont|mudgefont)\s*\(")
	for path in sources:
		if "renpy.register_" not in sources[path]: continue
		var rows := Document.rows(sources[path])
		var lines: PackedStringArray = sources[path].split("\n")
		var indent := -1
		for i in rows.size():
			var row: Dictionary = rows[i]
			if row.indent == 0:
				indent = rows[i+1].indent if Headers.initializer.search(row.text) and i+1 < rows.size() else -1
			if row.indent != indent: continue
			var found := pattern.search(row.text)
			if not found: continue
			error = ""
			var kind := found.get_string(1)
			var args := arguments(kind, row.text)
			if error.is_empty(): register(kind, args, files, root, assets)
			if not error.is_empty():
				issues.append(problem(path, row.line, error))
			for line in range(row.line-1, row.end): lines[line] = ""
			lines[row.line-1] = " ".repeat(indent) + "pass"
		sources[path] = "\n".join(lines)
	for name in families:
		var family: Family = families[name]
		family.base_font = family.select(family.faces[0].size)
		var target := root.path_join("fonts/" + name.sha256_text().left(16) + ".bitmapfont.res")
		if FileAccess.file_exists(target) or ResourceSaver.save(family, target) != OK:
			issues.append(problem(target, 1, "Cannot save bitmap family " + name + "."))
			continue
		family.take_over_path(target)
		assets[name] = target

func problem(path: String, line: int, message: String) -> Dictionary:
	return {"severity":"error","code":"bitmap-font","file":path,"line":line,"message":message}

func arguments(kind: String, source: String) -> Dictionary:
	var parser := Parser.new()
	var call := parser.parse(source)
	var keys: Array = PARAMETERS[kind]
	if not parser.error.is_empty() or call.get("type") != "Call" or call.args.size() > keys.size() or call.func.get("attr") != "register_" + kind:
		error = "Use one literal bitmap font registration per statement."
		return {}
	var nodes := {}
	for i in call.args.size(): nodes[keys[i]] = call.args[i]
	for keyword in call.keywords:
		if keyword.arg not in keys or keyword.arg in nodes:
			error = "Unknown or repeated bitmap font argument " + str(keyword.arg) + "."
			return {}
		nodes[keyword.arg] = keyword.value
	var args := {}
	var expressions := Data.Expressions.new()
	for key in nodes:
		if not Data.literal(nodes[key]):
			error = "Bitmap font registration needs a literal " + key + "."
			return {}
		args[key] = expressions.eval_node(nodes[key], {})
	for key in ["name","filename","xml"] if kind == "mudgefont" else ["name","filename"]:
		if not args.get(key) is String or args[key].strip_edges().is_empty():
			error = "Specify the bitmap font " + key + "."
			return {}
	for key in ["bold","italics","underline"]:
		if not args.get(key,false) is bool: error = "Use a Boolean for " + key + "."
	if args.get("size") != null and (not args.size is int or args.size < 1 or args.size > 65535):
		error = "Use a positive bitmap font size up to 65535."
	return args

func register(kind: String, args: Dictionary, files: Dictionary, root: String, assets: Dictionary) -> void:
	var name: String = args.name
	if assets.has(name):
		error = "Bitmap font name conflicts with a game asset: " + name
		return
	var reader := Glyphs.new(files)
	var font := reader.build(kind, args, preload("res://addons/rendot/assets/fonts/DejaVuSans.ttf"))
	if font == null:
		error = reader.error
		return
	var style := {"size":font.fixed_size, "bold":args.get("bold",false), "italics":args.get("italics",false), "underline":args.get("underline",false)}
	var family: Family = families.get(name)
	if family == null: family = Family.new()
	for face in family.faces:
		if face.size == style.size and face.bold == style.bold and face.italics == style.italics and face.underline == style.underline:
			error = "Repeated bitmap font style and size for " + name + "."
			return
	var resource := (name + JSON.stringify(style)).sha256_text().left(16)
	var target := root.path_join("fonts/" + resource + ".fontface.res")
	if DirAccess.make_dir_recursive_absolute(target.get_base_dir()) != OK or FileAccess.file_exists(target) or ResourceSaver.save(font, target, ResourceSaver.FLAG_COMPRESS) != OK:
		error = "Cannot save bitmap face " + name + "."
		return
	font.take_over_path(target)
	style.font = font
	family.faces.append(style)
	families[name] = family
