@tool
extends VBoxContainer
## Authored preference controls; game state is bound only by the runtime player.
const LANGUAGES := [["Original script", ""], ["Czech", "czech"], ["Danish", "danish"], ["French", "french"], ["Italian", "italian"], ["Malay", "malay"], ["Russian", "russian"], ["Spanish", "spanish"], ["Ukrainian", "ukrainian"], ["Japanese", "japanese"], ["Korean", "korean"], ["Simplified Chinese", "schinese"], ["Traditional Chinese", "tchinese"]]
var player

func bind_player(owner_player) -> void:
	player = owner_player
	for control in find_children("*", "Control", true, false):
		if control is Label or control is CheckButton: control.text = player.translated(control.text)
		var category: String = control.get_meta("audio_category", "")
		if not category.is_empty() and not player.vm.variables.get("config", {}).get("has_" + category, true):
			control.hide()
			continue
		if not control.has_meta("preference"): continue
		var key := str(control.get_meta("preference"))
		control.set_meta("action_name", key)
		if control is CheckButton:
			control.set_pressed_no_signal(not player.prefs[key] if key == "transitions" else player.prefs[key])
			control.toggled.connect(func(value): change_preference(not value if key == "transitions" else value, key))
		elif control is Range:
			control.set_value_no_signal(200.0 if key == "text_speed" and player.prefs[key] == 0 else float(player.prefs[key]))
			control.value_changed.connect(func(value): change_preference(0.0 if key == "text_speed" and value >= 200 else value, key))
	var languages: OptionButton = get_node("Options/Language/Language")
	languages.clear()
	var available: Array = player.available_languages(LANGUAGES)
	for entry in available:
		languages.add_item(entry[0])
		languages.set_item_metadata(languages.item_count - 1, entry[1])
		if entry[1] == player.prefs.language: languages.select(languages.item_count - 1)
	languages.item_selected.connect(func(index): player.set_language(str(languages.get_item_metadata(index))))
	var display: OptionButton = get_node("Options/Display/Mode")
	display.select(0 if DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_WINDOWED else 1)
	display.disabled = player.embedded
	display.item_selected.connect(func(index): player.set_window_mode(DisplayServer.WINDOW_MODE_WINDOWED if index == 0 else DisplayServer.WINDOW_MODE_FULLSCREEN))

func change_preference(value, key: String) -> void:
	if Engine.is_editor_hint() or player == null: return
	player.prefs[key] = value
	player.apply_volume()
	player.save_profile()
