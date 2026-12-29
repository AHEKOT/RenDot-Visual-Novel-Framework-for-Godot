@tool
extends RefCounted
## Source exit settings and action defaults. The host owns the window and story storage.
const DEFAULT_QUIT := {"constructor": "Quit", "args": [], "kwargs": {}}
const SETTINGS := ["_confirm_quit", "_quit_slot", "config.quit_action"]

static func setting_error(name: String, value) -> String:
	match name:
		"_confirm_quit":
			if not value is bool: return "_confirm_quit requires a Boolean."
		"_quit_slot":
			if value != null and not preload("res://addons/rendot/runtime/storage.gd").valid_slot(value):
				return "_quit_slot requires a valid slot name or None."
		"config.quit_action":
			if value is Array:
				for action in value:
					var issue := setting_error(name, action)
					if not issue.is_empty(): return issue
			elif value != null and not (value is Dictionary and value.get("constructor") is String and value.get("args") is Array and value.get("kwargs") is Dictionary):
				return "config.quit_action requires a screen action, a list of actions or None."
	return ""

static func state_error(values: Dictionary) -> String:
	for key in ["_confirm_quit", "_quit_slot"]:
		if not values.has(key): continue
		var issue := setting_error(key, values[key])
		if not issue.is_empty(): return issue
	return setting_error("config.quit_action", values.get("config", {}).get("quit_action"))

static func perform(player, kind: String, args: Array, kwargs: Dictionary) -> void:
	var issue := preload("res://addons/rendot/language/call_contracts.gd").value_error(kind, args, kwargs)
	if not issue.is_empty():
		player.vm.abort(issue)
		return
	var ask = args[0] if not args.is_empty() else kwargs.get("confirm", true if kind == "MainMenu" else null)
	if kind == "MainMenu":
		if player.main_menu: return
		var save = args[1] if args.size() > 1 else kwargs.get("save", true)
		var accept: Callable = player.commit_main_menu.bind(save)
		if ask:
			player.confirm("Are you sure you want to return to the main menu?\nThis will lose unsaved progress.", accept)
		else: accept.call()
		return
	if ask == null: ask = not player.main_menu and player.vm.variables.get("_confirm_quit", true)
	if ask: player.confirm("Are you sure you want to quit?", player.exit_game)
	else: player.exit_game()
