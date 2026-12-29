@tool
extends Control
## Each slot is an instance in the editable Grid. The enclosing screen supplies save services.
var screen

func refresh_binding(_context: Dictionary, host) -> void:
	screen = host
	var page := "1" if host.preview else str(host.player.page)
	var page_name: LineEdit = $PageName
	page_name.editable = page not in ["auto", "quick"]
	if host.preview: page_name.text = "Page 1"
	else:
		var descriptor = host.service("FilePageNameInputValue")
		var caption: String = host.player.file_actions.page_name(descriptor)
		if page_name.text != caption: page_name.text = caption
		if not page_name.text_changed.is_connected(rename_page): page_name.text_changed.connect(rename_page)
	for button in $Grid.get_children():
		if not button is Button or not button.has_meta("slot_index"): continue
		var args := [int(button.get_meta("slot_index"))]
		host.bind_action(button, host.service("FileAction", args))
		button.set_meta("action_name", "slot-" + page + "-" + str(args[0]))
		button.get_node("Time").text = host.service("FileTime", args, {"empty": host.service("_", ["empty slot"])})
		button.get_node("SaveName").text = host.service("FileSaveName", args)
		var screenshot: TextureRect = button.get_node("Screenshot")
		var descriptor = host.service("FileScreenshot", args)
		if not host.preview:
			var image: Control = host.player.file_actions.screenshot(descriptor)
			screenshot.texture = image.texture if image is TextureRect else null
			image.free()
		var remove_save := delete_slot.bind(button, args)
		if not button.gui_input.is_connected(remove_save): button.gui_input.connect(remove_save)
	for button in $Pages.get_children():
		if not button is Button or not button.has_meta("page"): continue
		var target: String = button.get_meta("page")
		if target == "<" or target == ">":
			host.bind_action(button, host.service("FilePagePrevious" if target == "<" else "FilePageNext"))
		else:
			target = "auto" if target == "A" else "quick" if target == "Q" else target
			host.bind_action(button, host.service("FilePage", [target]), true, target == page)

func rename_page(value: String) -> void:
	if screen == null or screen.preview: return
	screen.player.page_names[screen.player.page] = value
	screen.player.save_profile()

func delete_slot(event: InputEvent, button: Button, args: Array) -> void:
	if screen == null or screen.preview or not event is InputEventKey or not event.pressed or event.echo or event.keycode != KEY_DELETE: return
	screen.player.screen_action(screen.service("FileDelete", args), screen.screen_name)
	button.accept_event()
