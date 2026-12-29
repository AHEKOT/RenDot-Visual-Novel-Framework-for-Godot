@tool
extends Node
## Display, open or delete a save slot without a per-row controller.
const Visual = preload("res://addons/rendot/presentation/native_ui/visual.gd")

@export var index_variable := "item"
@export var index_offset := 0
## Empty uses the player's current save page.
@export var page := ""
@export_node_path("BaseButton") var button_path: NodePath
@export_node_path("Control") var screenshot_path: NodePath
@export var screenshot_size := Vector2i.ZERO
@export_node_path("Label", "RichTextLabel") var time_path: NodePath
@export_node_path("Label", "RichTextLabel") var name_path: NodePath
@export_node_path("Label") var number_path: NodePath
@export var number_caption := ""
@export var date_format := "{#file_time}%A, %B %d %Y, %H:%M"
@export var empty_caption := ""

func refresh_binding(context: Dictionary, host) -> void:
	var button := get_node_or_null(button_path) as BaseButton
	var screenshot := get_node_or_null(screenshot_path) as Visual
	var time_label := get_node_or_null(time_path) as Control
	var name_label := get_node_or_null(name_path) as Control
	if button == null or screenshot == null or time_label == null or name_label == null:
		host.binding_failure("A file slot requires a button, Visual screenshot, time label and name label.")
		return
	var slot = context.get(index_variable)
	if index_offset != 0: slot = host.binary_value("Add", slot, index_offset)
	var args := [slot]
	var address := {} if page.is_empty() else {"page": page}
	var format := address.merged({"format": host.service("_", [date_format])})
	if not empty_caption.is_empty(): format["empty"] = host.service("_", [empty_caption])
	host.bind_action(button, host.service("FileAction", args, address), true, null)
	var screenshot_options := address.duplicate()
	if screenshot_size != Vector2i.ZERO: screenshot_options["xysize"] = [screenshot_size.x, screenshot_size.y]
	screenshot.update_value(host.service("FileScreenshot", args, screenshot_options), host)
	host.update_text(time_label, host.service("FileTime", args, format), context, true)
	host.update_text(name_label, host.service("FileSaveName", args, address), context, true)
	if not number_path.is_empty():
		var number := get_node_or_null(number_path) as Label
		if number == null:
			host.binding_failure("The file slot number path must point to a Label.")
			return
		var prefix := str(host.service("_", [number_caption]))
		host.update_text(number, (prefix + " " + str(slot)).strip_edges(), context, true)
	host.bind_key(button, "save_delete", host.service("FileDelete", args, address))
