@tool
extends "res://addons/rendot/presentation/native_ui/screen.gd"
## Connects editable CommandButtons to the same player services as the quick menu.
const Command = preload("res://addons/rendot/presentation/native_ui/command_button.gd")

func _update_bindings(context: Dictionary) -> void:
	if has_node("Actions"): $Actions.visible = bool(context.get("quick_menu", true))
	var title_menu := bool(context.get("main_menu", screen_name == "main_menu"))
	if has_node("Title") and player != null and player.game_config != null:
		$Title.text = player.translated(player.game_config.title)
		$Edition.text = player.game_config.version
	var game_menu := has_node("%Heading")
	if game_menu:
		update_caption(%Heading, context)
		bind_key(self, "game_menu", {"constructor": "Return", "args": [], "kwargs": {}})
	for control in find_children("*", "Control", true, false):
		if control is Command:
			var action := str(control.action)
			control.visible = not (control.hide_on_web and OS.has_feature("web"))
			if game_menu:
				if action in ["Save", "History", "Main Menu"]: control.visible = not title_menu
				elif action == "Start": control.visible = title_menu
			update_caption(control, context)
			control.set_meta("action_name", action)
			if preview or player == null: continue
			if not control.requested.is_connected(run_command): control.requested.connect(run_command)
			var speech := _speak_control.bind(control)
			if not control.focus_entered.is_connected(speech): control.focus_entered.connect(speech)
			if not control.mouse_entered.is_connected(speech): control.mouse_entered.connect(speech)
			if game_menu and action != "Return":
				control.toggle_mode = true
				control.set_pressed_no_signal(action.to_lower() == screen_name)
			if action in ["Auto", "Skip"]:
				control.toggle_mode = true
				control.set_pressed_no_signal(player.auto_read if action == "Auto" else player.skipping)
			if action == "Skip": control.disabled = not player.skip_sensitive()
			elif action == "Back": control.disabled = not player.vm.can_rollback()
			elif action == "Q.Load": control.disabled = player.request_slot_info("quick-1").is_empty()
		elif control.has_method("bind_player") and not preview and player != null and not control.has_meta("starter_bound"):
			control.bind_player(player)
			control.set_meta("starter_bound", true)
		elif control.has_method("render_preview") and preview:
			control.render_preview({})

func run_command(action: StringName) -> void:
	if preview or player == null: return
	if action == &"Return": player.screen_action({"constructor": "Return", "args": [], "kwargs": {}}, screen_name)
	else: player.dispatch(str(action))
