@tool
extends EditorTranslationParserPlugin

const Compiler = preload("res://addons/rendot/language/native_compiler.gd")
const Config = preload("res://addons/rendot/runtime/game_config.gd")
const Document = preload("res://addons/rendot/language/source_document.gd")
const ProjectModel = preload("res://addons/rendot/editor/project_model.gd")
const SourceUnit = preload("res://addons/rendot/editor/source_unit.gd")

func _get_recognized_extensions() -> PackedStringArray:
	return [Document.STORY_EXTENSION]

func _parse_file(path: String) -> Array[PackedStringArray]:
	var source := FileAccess.open(path, FileAccess.READ)
	if source == null: return []
	var text := source.get_as_text()
	var game := Config.for_source(path, ProjectModel.registrations()) as Config
	var compiler := Compiler.new()
	compiler.extract_translations = true
	compiler.compile({path: text}, [], {}, "rendot-v1", [], {}, [], game.ending_ids if game else [], game.text_decorators if game else null, null, null, {path: SourceUnit.analyze(path, text).rows})
	return compiler.translation_messages
