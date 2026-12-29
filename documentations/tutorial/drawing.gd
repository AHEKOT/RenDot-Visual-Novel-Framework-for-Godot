extends Control
## Displayables keep their own runner for condition changes, text and save state.
## A second example on the page must never change the first one's image.
const Player = preload("res://addons/rendot/runtime/program_player.gd")
var player := Player.new()

func present(vm, catalog: Dictionary, sprites: Dictionary, area: Vector2, backdrop: bool, config = null, tag := "art", at_position := "") -> void:
	size = area
	player.vm = vm
	player.game_config = config
	player.ui = self
	player.compiled = vm.program
	player.design_size = area
	player.prefs = {"language":""}
	player.assets = catalog.duplicate()
	for entry in sprites.values():
		player.assets[entry.file] = "res://" + entry.file
	var id: String = vm.stage.background if backdrop else vm.stage.sprites.get(tag, "")
	var view := player.stage_displayable(id,id,backdrop,area)
	if view == null: return
	if view.has_meta("rendot_missing_visual"):
		vm.abort("Unknown image " + id)
		view.free()
		return
	add_child(view)
	if config != null:
		var aligned := float({"left":0.0, "right":1.0}.get(at_position, 0.5))
		player.place(view, {"xalign":aligned, "yalign":1.0}, area)
		var actor = view.get_meta("rendot_actor_root", view)
		if actor is TextureRect: actor.flip_h = aligned == 1.0
	elif not backdrop:
		view.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_KEEP_SIZE)
		if view is RichTextLabel:
			view.grow_horizontal = Control.GROW_DIRECTION_BOTH
			view.grow_vertical = Control.GROW_DIRECTION_BOTH
			view.reset_size()

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		player.free()
