@tool
extends Resource
## Ordered localized readings of a single scenario message ID.

@export var segments: Array[Dictionary] = []

static func collect_gui_fields(commands: Array, fields: Dictionary) -> void:
	for command in commands:
		if command.type == "If":
			collect_gui_fields(command.body, fields)
			collect_gui_fields(command.orelse, fields)
		elif command.type in ["Assign", "AugAssign"]:
			for target in command.targets if command.type == "Assign" else [command.target]:
				if target.type == "Attribute" and target.value.get("id") == "gui":
					fields[target.attr] = true
