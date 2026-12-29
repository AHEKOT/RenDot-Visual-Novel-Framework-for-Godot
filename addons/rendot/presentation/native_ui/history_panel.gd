@tool
extends ScrollContainer
func bind_player(player) -> void:
	var items: Array = []
	for index in player.vm.history.size():
		var entry: Dictionary = player.vm.history[index]
		var record: Dictionary = player.history_record(entry) if player.has_method("history_record") else {"who": player.compiled.characters.get(entry.get("who", ""), {}).get("name", ""), "what": player.markup(entry.text)}
		items.append({"id": str(entry.get("id", index)) + "/" + str(index), "who": record.get("who", ""), "text": record.get("what", ""), "record": record, "source": entry.text})
	$Rows.bind_items(items)
	var plan: Array = player.reading_plan if player.has_method("format_text") else []
	var auto_read: bool = player.reading_auto if player.has_method("format_text") else false
	for item in items:
		var row: Control = $Rows.rows[item.id]
		var who: Control = row.get_node("Speaker")
		who.text = player.button_caption(item.record.get("who", ""), player.vm.variables, who, false)
		var what: RichTextLabel = row.get_node("Text")
		what.text = player.format_text(item.record.get("what", ""), player.vm.variables, false, what) if player.has_method("format_text") else player.markup(item.source, what)
	if player.has_method("format_text"):
		player.reading_plan = plan
		player.reading_auto = auto_read
