@tool
extends Resource
## Native authoring resource: debug entry and reproducible state, excluded from story saves.
@export var request: Dictionary = {"label": "start", "variables": {}, "persistent": {}}

func validate(program: Dictionary) -> String:
	return preload("res://addons/rendot/runtime/debug_launch.gd").validate(request, program, true)
