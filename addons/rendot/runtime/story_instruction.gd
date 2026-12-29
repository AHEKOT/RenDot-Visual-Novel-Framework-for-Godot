@tool
extends Resource
## A compiled instruction with typed operands for the presentation and call boundaries.

@export_storage var operation: String
@export_storage var identifier: String
@export_storage var source_file: String
@export_storage var source_line: int
@export_storage var next_index: int
@export_storage var speaker: String
@export_storage var text: String
@export_storage var waits_for_advance: bool
@export_storage var choices: Array[Dictionary] = []
@export_storage var expression: Dictionary
@export_storage var arguments: Array = []
@export_storage var label_scope: String
@export_storage var operands: Dictionary = {}

func read_record(record: Dictionary) -> void:
	operation = record.op
	identifier = record.id
	source_file = record.file
	source_line = record.line
	next_index = record.next
	operands = record.duplicate()
	for key in ["op", "id", "file", "line", "next"]: operands.erase(key)
	match operation:
		"say":
			speaker = operands.who
			text = operands.text
			waits_for_advance = operands.interact
			for key in ["who", "text", "interact"]: operands.erase(key)
		"menu":
			choices.assign(operands.choices)
			operands.erase("choices")
		"invoke", "transition":
			var key := expression_key(operation)
			expression = operands[key]
			operands.erase(key)
		"jump", "call":
			expression = operands.target
			arguments.assign(operands.get("arguments", []))
			label_scope = operands.get("global_label", "")
			for key in ["target", "arguments", "global_label"]: operands.erase(key)

func to_record() -> Dictionary:
	var record := operands.duplicate()
	record.merge({"op": operation, "id": identifier, "file": source_file, "line": source_line, "next": next_index})
	match operation:
		"say": record.merge({"who": speaker, "text": text, "interact": waits_for_advance})
		"menu": record["choices"] = choices
		"invoke", "transition": record[expression_key(operation)] = expression
		"jump", "call":
			if not record.has("target"):
				record.merge({"target": expression, "arguments": arguments, "global_label": label_scope})
	return record

func transfer_target() -> Dictionary:
	return operands.get("target", expression)

func transfer_arguments() -> Array:
	return operands.get("arguments", arguments)

func transfer_scope() -> String:
	return operands.get("global_label", label_scope)

func diagnostic(message: String) -> String:
	return "%s:%d: %s" % [source_file, source_line, message]

static func expression_key(op: String) -> String:
	return "call" if op == "invoke" else "expression"

static func contract_error(record: Dictionary, count: int) -> String:
	if not address_valid(record.get("next"), count): return "Instruction has an invalid continuation."
	match record.op:
		"say":
			if not record.get("who") is String or not record.get("text") is String or not record.get("interact") is bool:
				return "Dialogue requires a speaker, text and advance policy."
			if record.has("multiple"):
				var size = record.multiple
				var index = record.get("multiple_index")
				if not size is int or size < 1 or size > 10000 or not index is int or index < 1 or index > size or not record.interact or record.who == "extend":
					return "Invalid multiple dialogue instruction."
				if index == size:
					var offsets = record.get("multiple_offsets")
					if not offsets is Array or offsets.size() != size - 1: return "Invalid multiple dialogue offsets."
					var previous := -count - 1
					for offset in offsets:
						if not offset is int or offset <= previous or offset >= 0: return "Invalid multiple dialogue offset."
						previous = offset
		"menu":
			if not record.get("choices") is Array: return "Menu requires an array of choices."
			for choice in record.choices:
				if not choice is Dictionary or not choice.get("text") is String or not address_valid(choice.get("target"), count):
					return "Menu choice has invalid text or continuation."
		"branch":
			for branch in record.branches:
				if not address_valid(branch[1], count): return "Branch has an invalid continuation."
		"invoke", "transition":
			if not record.get(expression_key(record.op)) is Dictionary: return "Instruction requires a compiled expression."
		"jump", "call":
			if not record.get("target") is Dictionary or not record.get("arguments") is Array:
				return "Label transfer requires a compiled target and argument list."
			for argument in record.arguments:
				if not argument is Array or argument.size() != 2 or not (argument[0] == null or argument[0] is String) or not argument[1] is Dictionary:
					return "Label arguments require a name or None and a compiled expression."
	return ""

static func address_valid(address: Variant, count: int) -> bool:
	return address is int and address >= -1 and address <= count
