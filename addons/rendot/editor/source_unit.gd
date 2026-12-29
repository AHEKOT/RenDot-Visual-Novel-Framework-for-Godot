@tool
extends Resource
## Source rows and symbols from one revision of an editable RDS document.

const Document = preload("res://addons/rendot/language/source_document.gd")
const Expr = preload("res://addons/rendot/language/expression_parser.gd")
@export_storage var rows: Array[Dictionary] = []
@export_storage var symbols: Array[Dictionary] = []

static var named_declaration := RegEx.create_from_string("^(label|transform|screen)\\s+([\\w.]+)")
static var image_declaration := RegEx.create_from_string("^image\\s+(.+?)\\s*(?:=|:|$)")
static var value_declaration := RegEx.create_from_string("^(?:(define|default)(?:\\s+-?\\d+)?|(set))\\s+([\\w.]+)\\s*(?:\\*\\*|//|[+*/%\\-])?=")
static var character_value := RegEx.create_from_string("^\\s*Character\\s*\\(")
static var transition_value := RegEx.create_from_string("^\\s*(?:Swing|Dissolve|Fade|ImageDissolve|AlphaDissolve|MoveTransition|Pixellate|PushMove|CropMove|MultipleTransition|ComposeTransition)\\s*\\(")
static var transform_value := RegEx.create_from_string("^\\s*(?:Transform|Position)\\s*\\(")

static func analyze(path: String, source: String) -> Resource:
	var unit: Resource = load("res://addons/rendot/editor/source_unit.gd").new()
	unit.rows.assign(Document.story_rows(source))
	var global_label := ""
	for row_index in unit.rows.size():
		var row: Dictionary = unit.rows[row_index]
		var declaration: Dictionary = row.get("declaration", {})
		if not declaration.has("kind"): declaration = draft_declaration(row.text)
		if declaration.is_empty(): continue
		var key: String = declaration.name
		var kind: String = declaration.kind
		var expression: String = declaration.get("expression", "")
		if kind in ["define", "default", "set"]:
			if key.begins_with("audio."): kind = "audio"
			elif character_value.search(expression): kind = "character"
			else: kind = "variable"
		var item := symbol(kind, key, path, row.line)
		if kind == "label":
			if not key.begins_with("."): global_label = key
			item["qualified"] = Document.qualify_label(key, global_label)
		elif kind == "image":
			var image := Expr.new().parse(expression) if not expression.is_empty() and not declaration.get("block", false) else {}
			item.reference = literal_image(image)
			if image.get("type") == "Call" and image.func.get("id") == "LayeredImageProxy" and not image.args.is_empty():
				var source_actor: Dictionary = image.args[0]
				if source_actor.get("type") == "Constant" and source_actor.get("value") is String: item["appearance_source"] = source_actor.value
			if row.text.begins_with("layeredimage "):
				var source_lines := PackedStringArray([row.raw])
				for child in range(row_index + 1, unit.rows.size()):
					if unit.rows[child].indent <= row.indent: break
					source_lines.append(unit.rows[child].raw)
				item["layered_source"] = "".join(source_lines)
		elif kind == "character":
			var expression_node := Expr.new().parse(expression)
			var binding := {}
			for keyword in expression_node.get("keywords", []):
				if keyword.arg in ["image", "image_layer"]:
					binding[keyword.arg] = keyword.value.get("value") if keyword.value.get("type") == "Constant" else null
				elif keyword.arg == "kind" and keyword.value.get("type") == "Name":
					binding["base"] = keyword.value.id
			item["character"] = binding
		elif kind == "audio":
			var value := Expr.new().parse(expression)
			item.reference = value.value if value.get("type") == "Constant" and value.get("value") is String else ""
		elif kind == "variable" and declaration.kind in ["define", "default"]:
			if transition_value.search(expression): item["also"] = "transition"
			elif transform_value.search(expression): item["also"] = "transform"
		if kind in ["label", "transform"]: item["parameters"] = declaration.get("parameters", "")
		unit.symbols.append(item)
	return unit

static func draft_declaration(text: String) -> Dictionary:
	# Keep offering names from a declaration while its author is still typing.
	if text.begins_with("menu"):
		var menu := Document.menu_header.search(text)
		if menu != null and not menu.get_string(1).is_empty(): return {"kind": "label", "name": menu.get_string(1)}
	if text.begins_with("layeredimage "):
		var layered_image := Document.layered_image_header.search(text)
		if layered_image != null: return {"kind": "image", "name": layered_image.get_string(1)}
	var match_result := named_declaration.search(text)
	if match_result: return {"kind": match_result.get_string(1), "name": match_result.get_string(2)}
	match_result = image_declaration.search(text)
	if match_result:
		var expression := text.substr(match_result.get_end()).strip_edges() if match_result.get_string().ends_with("=") else ""
		return {"kind": "image", "name": match_result.get_string(1).strip_edges(), "expression": expression}
	match_result = value_declaration.search(text)
	if match_result:
		var kind := match_result.get_string(2) if match_result.get_string(1).is_empty() else match_result.get_string(1)
		return {"kind": kind, "name": match_result.get_string(3), "expression": text.substr(match_result.get_end()).strip_edges()}
	return {}

static func symbol(kind: String, key: String, path: String, line: int) -> Dictionary:
	return {"kind": kind, "name": key, "path": path, "line": line}

static func literal_image(expression) -> String:
	if not expression is Dictionary: return ""
	if expression.get("type") == "Call" and expression.func.get("id") == "Image" and not expression.args.is_empty(): expression = expression.args[0]
	return expression.value if expression.get("type") == "Constant" and expression.get("value") is String else ""
