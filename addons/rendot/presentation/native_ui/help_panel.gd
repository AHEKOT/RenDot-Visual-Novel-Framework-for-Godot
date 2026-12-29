@tool
extends VBoxContainer
func bind_player(_player) -> void:
	for control in get_children():
		if not control.has_meta("input_action"): continue
		var inputs: Array[String] = []
		for event in InputMap.action_get_events(control.get_meta("input_action")): inputs.append(event.as_text())
		control.text = str(control.get_meta("caption")) + ": " + ", ".join(inputs)
