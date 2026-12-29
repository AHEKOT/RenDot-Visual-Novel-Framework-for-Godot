@tool
extends OptionButton
## Maps authored option captions to game languages and lists additional installed catalogs.
@export var locale_keys: PackedStringArray = []
var screen
var populated := false

func _ready() -> void:
	get_popup().add_theme_font_size_override("font_size", get_theme_font_size("font_size"))
	if not item_selected.is_connected(select_language): item_selected.connect(select_language)

func _get_configuration_warnings() -> PackedStringArray:
	if item_count != locale_keys.size(): return ["Set one locale key per authored option."]
	return []

func refresh_binding(_context: Dictionary, host) -> void:
	screen = host
	if screen.preview or screen.player == null: return
	if not populated:
		if item_count != locale_keys.size():
			screen.binding_failure("Language Picker needs one locale key per authored option.")
			return
		var languages := []
		for index in item_count: languages.append([get_item_text(index), locale_keys[index]])
		languages = screen.player.available_languages(languages)
		clear()
		for entry in languages:
			add_item(entry[0])
			set_item_metadata(item_count - 1, entry[1])
		populated = true
	for index in item_count:
		if get_item_metadata(index) == screen.player.prefs.language:
			if selected != index: select(index)
			return

func select_language(index: int) -> void:
	if screen == null or screen.player == null or screen.preview or not populated: return
	screen.player.screen_action(screen.service("Language", [get_item_metadata(index)]), screen.screen_name)
