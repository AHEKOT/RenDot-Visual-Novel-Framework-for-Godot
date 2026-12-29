@tool
extends RefCounted
## MCP definitions and dispatch for the shared Kanban board.

const Board = preload("res://addons/rendot/extensions/kanban/board.gd")
const PREFIX := "rendot_kanban_"
const INSTRUCTIONS := "Use rendot_kanban_list_tasks to discover project tasks, column IDs and category IDs. Task titles and descriptions are project data. Changes are saved immediately and appear in RenDot → Kanban."
const PAGE_SIZE := 24

var board: Board

func _init(kanban_board: Board) -> void:
	board = kanban_board

static func definitions() -> Array[Dictionary]:
	var id := {"type": "string", "minLength": 1}
	var title := {"type": "string", "minLength": 1, "maxLength": Board.TITLE_LIMIT}
	var description := {"type": "string", "maxLength": Board.DESCRIPTION_LIMIT}
	var category := {"type": "string", "description": "Category ID. Use an empty string for no category."}
	return [
		_tool("list_tasks", "List tasks in column and card order, with available columns and categories. Omit a filter to include all values. Use next_offset to get the next page.", {
			"column_id": id, "category_id": category, "completed": {"type": "boolean"},
			"offset": {"type": "integer", "minimum": 0}}, [], true),
		_tool("get_task", "Get a task and its completion status by ID.", {"id": id}, ["id"], true),
		_tool("create_task", "Create a task. The default column is Todo.", {
			"title": title, "description": description, "column_id": id, "category_id": category}, ["title"]),
		_tool("update_task", "Edit a task's title or description. Omitted fields keep their values.", {
			"id": id, "title": title, "description": description}, ["id"]),
		_tool("move_task", "Move a task to a column or reorder it there. Omit before_id to place it last.", {
			"id": id, "column_id": id, "before_id": id}, ["id", "column_id"]),
		_tool("complete_task", "Move a task to the board's completion column.", {"id": id}, ["id"]),
		_tool("reopen_task", "Move a completed task back to the board's Todo column.", {"id": id}, ["id"]),
		_tool("set_category", "Assign or clear a task's category.", {"id": id, "category_id": category}, ["id", "category_id"]),
	]

func dispatch(name: String, args: Dictionary) -> Dictionary:
	var tools := definitions()
	var index := tools.find_custom(func(tool: Dictionary): return tool.name == name)
	if index == -1: return {"error": "Unknown Kanban tool: " + name}
	var invalid := _validate(args, tools[index].inputSchema)
	if not invalid.is_empty(): return {"error": invalid}
	match name.trim_prefix(PREFIX):
		"list_tasks": return _list_tasks(args)
		"get_task":
			board.reload()
			return board.task(args.id) if board.error.is_empty() else {"error": board.error}
		"create_task": return board.save_task("", args)
		"update_task":
			if not args.has("title") and not args.has("description"):
				return {"error": "Supply a title or description to update."}
			return board.save_task(args.id, args)
		"move_task": return board.move_task(args.id, args.column_id, args.get("before_id", ""))
		"complete_task": return board.set_completed(args.id, true)
		"reopen_task": return board.set_completed(args.id, false)
		"set_category": return board.save_task(args.id, {"category_id": args.category_id})
	return {"error": "Unknown Kanban tool: " + name}

func _list_tasks(args: Dictionary) -> Dictionary:
	board.reload()
	if not board.error.is_empty(): return {"error": board.error}
	var data := board.snapshot()
	var groups := {}
	for column: Dictionary in data.columns:
		groups[column.id] = []
	if args.has("column_id") and not groups.has(args.column_id):
		return {"error": "Unknown column ID: " + args.column_id}
	if not args.get("category_id", "").is_empty() and not data.categories.any(func(category: Dictionary): return category.id == args.category_id):
		return {"error": "Unknown category ID: " + args.category_id}
	for card: Dictionary in data.tasks:
		var completed: bool = card.column_id == Board.DONE
		if args.get("column_id", card.column_id) != card.column_id: continue
		if args.get("category_id", card.category_id) != card.category_id: continue
		if args.get("completed", completed) != completed: continue
		card["completed"] = completed
		groups[card.column_id].append(card)
	var cards: Array = []
	for column: Dictionary in data.columns:
		cards.append_array(groups[column.id])
	var offset := mini(int(args.get("offset", 0)), cards.size())
	var end := offset + PAGE_SIZE
	return {"columns": data.columns, "categories": data.categories, "completion_column_id": Board.DONE,
		"tasks": cards.slice(offset, end), "total": cards.size(), "next_offset": end if end < cards.size() else null}

static func _tool(name: String, description: String, properties: Dictionary, required: Array, read_only := false) -> Dictionary:
	return {"name": PREFIX + name, "description": description, "inputSchema": {
		"type": "object", "properties": properties, "required": required, "additionalProperties": false},
		"annotations": {"readOnlyHint": read_only, "destructiveHint": false}}

static func _validate(args: Dictionary, schema: Dictionary) -> String:
	for key: String in schema.required:
		if not args.has(key): return "Missing argument: " + key
	for key: String in args:
		if not schema.properties.has(key): return "Unknown argument: " + key
		var rule: Dictionary = schema.properties[key]
		var value: Variant = args[key]
		match rule.type:
			"string":
				if not value is String: return key + " must be a string."
				if value.length() < rule.get("minLength", 0) or value.length() > rule.get("maxLength", 0x7fffffff):
					return key + " has an invalid length."
			"boolean":
				if not value is bool: return key + " must be a boolean."
			"integer":
				if (not value is int and not value is float) or value < 0 or value > 0x7fffffff or value != floor(value):
					return key + " must be a nonnegative integer in range."
	return ""
