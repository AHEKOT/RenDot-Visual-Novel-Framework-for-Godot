@tool
extends RefCounted
## Only collapse declarations that name an unchanged texture file. Complex displayables
## and order-sensitive registrations stay with the native scenario compiler.
const Document = preload("res://addons/rendot/language/source_document.gd")
const Parser = preload("res://addons/rendot/language/expression_parser.gd")
const Catalog = preload("res://addons/rendot/runtime/asset_catalog.gd")

static func extract(files: Dictionary, program: Dictionary, assets: Dictionary, aliases: Dictionary, root: String) -> void:
	var counts := {}
	var patterns := []
	for record in program.native_initialization:
		if record.kind == "copy_images":
			for copy in record.copies:
				# Preserve the declaration order of every copied binding.
				counts[copy.source] = counts.get(copy.source, 0) + 1
				counts[copy.name] = counts.get(copy.name, 0) + 1
		if record.kind != "image": continue
		counts[record.name] = counts.get(record.name, 0) + 1
		patterns.append_array(record.value.get("auto_patterns", []))
	var declaration := RegEx.create_from_string("^image\\s+([^=:]+?)\\s*=\\s*([\\s\\S]+)$")
	for path in files:
		var lines: PackedStringArray = files[path].split("\n")
		for row in Document.rows(files[path]):
			if row.indent != 0: continue
			var found := declaration.search(row.text)
			if found == null: continue
			var name := found.get_string(1).strip_edges()
			if counts.get(name, 0) != 1 or patterns.any(func(pattern): return name.begins_with(pattern)): continue
			var expression := Parser.new().parse(found.get_string(2))
			if expression.get("type") != "Constant" or not expression.get("value") is String: continue
			var filename: String = expression.value
			if filename.get_extension().to_lower() not in Catalog.IMAGE_EXTENSIONS or "@" in filename.get_file(): continue
			var target := Catalog.resolve(assets, filename)
			if not target.begins_with(root + "/"): continue
			# Explicit source bindings still win if another file later acquires this basename.
			aliases[name] = target.trim_prefix(root + "/")
			for index in range(row.line - 1, row.end): lines[index] = ""
		files[path] = "\n".join(lines)
