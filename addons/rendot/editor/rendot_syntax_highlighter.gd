@tool
extends EditorSyntaxHighlighter

const Document = preload("res://addons/rendot/language/source_document.gd")
const Vocabulary = preload("res://addons/rendot/editor/source_completion.gd")
const Compiler = preload("res://addons/rendot/language/native_compiler.gd")
const COLOR_KEYS := ["number_color", "symbol_color", "function_color", "member_variable_color", "keyword_color", "string_color", "comment_color"]

var buffer: TextEdit
var dirty := true
var first_attachment := true
var attach_completion: Callable

func _get_name() -> String:
	return "RenDot Script"

func _get_supported_languages() -> PackedStringArray:
	return [Document.STORY_EXTENSION]

func _create() -> EditorSyntaxHighlighter:
	var instance = get_script().new()
	instance.attach_completion = attach_completion
	return instance

func _update_cache() -> void:
	var editor := get_text_edit()
	if editor != null and first_attachment:
		first_attachment = false
		restore_default.call_deferred(editor)
	if is_instance_valid(buffer): configure_buffer()

func restore_default(editor: TextEdit) -> void:
	if not is_instance_valid(editor): return
	# The editor may restore a tab's previously cached Plain Text mode after language selection.
	if editor.syntax_highlighter != null and editor.syntax_highlighter.is_class("EditorPlainTextSyntaxHighlighter"):
		editor.syntax_highlighter = self
	var resource := _get_edited_resource()
	if editor is CodeEdit and resource != null and attach_completion.is_valid(): attach_completion.call(editor, resource)

func _get_line_syntax_highlighting(line: int) -> Dictionary:
	var editor := get_text_edit()
	if editor == null: return {}
	if buffer == null:
		# CodeHighlighter needs an attached TextEdit to track multiline regions.
		buffer = TextEdit.new()
		configure_buffer()
		editor.lines_edited_from.connect(mark_dirty)
	if dirty:
		# shortcut: sync once per edit, switch to line-range updates if large scripts cause editor lag.
		buffer.text = editor.text
		buffer.clear_undo_history()
		dirty = false
	return buffer.syntax_highlighter.get_line_syntax_highlighting(line)

func mark_dirty(_from_line: int, _to_line: int) -> void:
	dirty = true

func configure_buffer() -> void:
	var editor := get_text_edit()
	if editor == null: return
	var foreground := editor.get_theme_color("font_color")
	buffer.add_theme_color_override("font_color", foreground)
	buffer.syntax_highlighter = create_highlighter(editor_colors(), foreground)

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and is_instance_valid(buffer): buffer.free()

static func editor_colors() -> Dictionary:
	var settings := EditorInterface.get_editor_settings()
	var colors := {}
	for key in COLOR_KEYS:
		var path: String = "text_editor/theme/highlighting/" + key
		if settings.has_setting(path): colors[key] = settings.get_setting(path)
	return colors

static func create_highlighter(colors: Dictionary, foreground: Color) -> CodeHighlighter:
	var highlighter := CodeHighlighter.new()
	for key in ["number_color", "symbol_color", "function_color", "member_variable_color"]:
		highlighter.set(key, colors.get(key, foreground))
	for word in Vocabulary.COMMANDS + Vocabulary.SOURCE_COMMANDS + Vocabulary.ATL + ["choice", "use", "for", "True", "False", "None", "and", "or", "not", "in", "as", "behind", "onlayer", "from", "expression", "loop", "noloop", "fadein", "fadeout", "volume", "text", "textbutton", "imagebutton", "frame", "vbox", "hbox", "fixed", "grid", "viewport", "add", "timer", "key", "input", "bar"]:
		highlighter.add_keyword_color(word, colors.get("keyword_color", foreground))
	for word in Compiler.SCREEN_PROPERTIES:
		highlighter.add_keyword_color(word, colors.get("member_variable_color", foreground))
	for quote in ['"""', "'''", '"', "'"]:
		highlighter.add_color_region(quote, quote, colors.get("string_color", foreground))
	highlighter.add_color_region("#", "", colors.get("comment_color", foreground), true)
	return highlighter
