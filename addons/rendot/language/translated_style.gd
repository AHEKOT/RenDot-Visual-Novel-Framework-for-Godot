@tool
extends RefCounted
## Text style overlays stored as data on each native Translation resource.
const Expr = preload("res://addons/rendot/language/expression_parser.gd")
const MODES := ["unicode", "eastasian", "western", "korean-with-spaces", "thaic90", "japanese-loose", "japanese-normal", "japanese-strict", "anywhere"]
const TextReveal = preload("res://addons/rendot/presentation/text_reveal.gd")
const Paragraph = preload("res://addons/rendot/presentation/native_ui/paragraph_style.gd")
const KEYS := ["font", "size", "color", "bold", "italic", "language", "textalign", "line_spacing", "kerning", "layout"] + Paragraph.KEYS + TextReveal.KEYS
static var header := RegEx.create_from_string("^translate\\s+(\\w+)\\s+style\\s+([a-zA-Z_]\\w*)(?:\\s+(.*?))?\\s*(:?)$")

static func valid(key: String, value) -> bool:
	if key in TextReveal.KEYS: return value != null and TextReveal.problem({key:value}).is_empty()
	if key in Paragraph.KEYS: return value != null and Paragraph.error(key, value).is_empty()
	match key:
		"font": return value is String and not value.is_empty()
		"size": return value is int and value > 0
		"color": return value is String and Color.html_is_valid(value)
		"bold", "italic": return value is bool
		"language": return value in MODES
		"textalign": return (value is float or value is int) and value >= 0 and value <= 1
		"line_spacing": return value is int
		"kerning": return (value is float or value is int) and is_finite(value)
		"layout": return value in preload("res://addons/rendot/presentation/native_ui/text_breaks.gd").LAYOUTS
	return false

static func resolve(value, key: String, variables: Dictionary):
	if value is Dictionary and value.has("gui"):
		value = variables.get("gui", {}).get(value.gui)
	return value if valid(key, value) else null

static func collect(source: String, target: Dictionary, file: String, line: int, issues: Array) -> void:
	var parser := Expr.new()
	parser.tokens = parser.lex(source)
	while parser.cursor < parser.tokens.size() and parser.error.is_empty():
		var key := parser.take()
		if key not in KEYS:
			parser.fail("Translated style property requires native adaptation: " + key)
			break
		var node := parser.expression(0)
		if not parser.error.is_empty(): break
		if node.get("type") == "Attribute" and node.value == {"type": "Name", "id": "gui"}:
			target[key] = {"gui": node.attr}
		else:
			var value = node.get("value") if node.get("type") == "Constant" else null
			if node.get("type") == "UnaryOp" and node.op.type == "USub" and node.operand.type == "Constant" and (node.operand.value is int or node.operand.value is float):
				value = -node.operand.value
			if not valid(key, value):
				parser.fail("Use a supported literal or GUI field for translated style property " + key + ".")
				break
			target[key] = value
		if key == "language":
			issues.append({"file": file, "line": line, "code": "text-wrapping", "severity": "warning", "message": "Translated line breaks use Godot TextServer. Language-specific break rules can differ from Ren'Py."})
	if not parser.error.is_empty():
		issues.append({"file": file, "line": line, "code": "translation", "severity": "error", "message": parser.error})
