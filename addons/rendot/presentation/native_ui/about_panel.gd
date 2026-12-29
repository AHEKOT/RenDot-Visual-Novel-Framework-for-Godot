@tool
extends VBoxContainer

func bind_player(player) -> void:
	$Title.text = player.game_title
	$Version.text = player.game_version
	var settings = player.game_config.settings if player.game_config != null else null
	if settings == null: return
	var lines := PackedStringArray()
	for entry in [settings.about_description, settings.about_team_heading] + Array(settings.about_team):
		if not entry.is_empty(): lines.append(player.translated(entry))
	$Credits.text = "\n".join(lines)
	$Credits.visible = not lines.is_empty()
