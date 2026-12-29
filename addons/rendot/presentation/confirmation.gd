extends RefCounted
## A native callback behind source-defined confirmation Controls; never serialized as code.
var player
var callback: Callable
var declined: Callable
var screen := ""
var token := 0
var layer_index := 0
func active() -> bool: return not screen.is_empty()
func open(message: String, action: Callable, reject := Callable(), target := "", parameters := {}) -> bool:
	if target.is_empty() and player.game_config: target = player.game_config.screen_route("confirm")
	if target.is_empty() or not player.compiled.screens.has(target) or not is_instance_valid(player.screen_layer): return false
	if active(): return true
	callback = action
	declined = reject
	screen = target
	token += 1
	layer_index = player.screen_layer.get_index()
	player.ui.move_child(player.screen_layer, player.ui.get_child_count() - 1)
	var yes := {"constructor": "NativeConfirmation", "args": [token, true], "kwargs": {}}
	var no := {"constructor": "NativeConfirmation", "args": [token, false], "kwargs": {}}
	var expression = preload("res://addons/rendot/language/expression_parser.gd")
	var arguments := [[null, expression.constant(message)], [null, expression.constant(yes)], [null, expression.constant(no)]]
	for key in parameters:
		if not str(key).begins_with("_"): arguments.append([key, expression.constant(parameters[key])])
	player.vm.show_screen(screen, arguments)
	player.screen_layer.show()
	player.refresh_screens()
	return true
func respond(id: int, accepted: bool) -> void:
	if not active() or id != token: return
	var action := callback if accepted else declined
	callback = Callable()
	declined = Callable()
	player.vm.screens.erase(screen)
	screen = ""
	player.ui.move_child(player.screen_layer, mini(layer_index, player.ui.get_child_count() - 1))
	player.refresh_screens()
	if action.is_valid(): action.call()

func cancel() -> void:
	callback = Callable()
	declined = Callable()
	if not screen.is_empty(): player.vm.screens.erase(screen)
	screen = ""
	token += 1
