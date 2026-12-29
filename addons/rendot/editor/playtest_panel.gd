@tool
extends VBoxContainer
signal command(action: String)
signal watches_changed(paths: Array)
signal source_requested(path: String, line: int, source_hash: String)
var player_picker: OptionButton
var watch_field: LineEdit
var status: Label
var source_button: Button
var values: Tree
var players := {}
var controls := {}
var rows := {}

func _ready() -> void:
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	name = "RenDot"
	var bar := HBoxContainer.new(); add_child(bar)
	player_picker = OptionButton.new(); player_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL; bar.add_child(player_picker)
	player_picker.item_selected.connect(func(_index): refresh())
	for pair in [["pause", "Pause Next"], ["step", "Step"], ["continue", "Continue"], ["inspect", "Refresh"]]:
		var action := Button.new(); action.text = pair[1]; bar.add_child(action); controls[pair[0]] = action
		action.pressed.connect(func(): command.emit(pair[0]))
	status = Label.new(); add_child(status)
	source_button = Button.new(); source_button.alignment = HORIZONTAL_ALIGNMENT_LEFT; add_child(source_button)
	source_button.pressed.connect(func():
		var item: Dictionary = players.get(selected_player(), {})
		var state: Dictionary = item.get("state", {})
		source_requested.emit(str(item.get("root", "")).path_join(state.get("file", "")).simplify_path(), int(state.get("line", 1)), item.get("sources", {}).get(state.get("file", ""), "")))
	var watches_bar := HBoxContainer.new(); add_child(watches_bar)
	watch_field = LineEdit.new(); watch_field.placeholder_text = "trust, persistent.route, inventory.0"; watch_field.size_flags_horizontal = Control.SIZE_EXPAND_FILL; watches_bar.add_child(watch_field)
	var apply := Button.new(); apply.text = "Watch"; watches_bar.add_child(apply)
	apply.pressed.connect(apply_watches); watch_field.text_submitted.connect(func(_text): apply_watches())
	values = Tree.new(); values.columns = 3; values.hide_root = true; values.column_titles_visible = true; values.size_flags_vertical = Control.SIZE_EXPAND_FILL; values.custom_minimum_size.y = 140
	for index in 3: values.set_column_title(index, ["Variable", "Type", "Value"][index])
	add_child(values)
	refresh()

func selected_player() -> String:
	return str(player_picker.get_item_metadata(player_picker.selected)) if player_picker.selected >= 0 else ""

func register_player(info: Dictionary) -> void:
	players[info.player] = info.duplicate(true)
	player_picker.add_item(info.root)
	player_picker.set_item_metadata(player_picker.item_count - 1, info.player)
	refresh()

func update_state(state: Dictionary) -> void:
	if not players.has(state.get("player")): return
	players[state.player]["state"] = state.duplicate(true)
	if state.player == selected_player(): refresh()

func apply_watches() -> void:
	var paths := []
	for path in watch_field.text.split(",", false):
		var clean := path.strip_edges()
		if clean.length() > 256 or paths.size() >= 64: status.text = "Use up to 64 variable paths, each at most 256 characters."; return
		if not clean.is_empty() and clean not in paths: paths.append(clean)
	watches_changed.emit(paths)

func refresh() -> void:
	var item: Dictionary = players.get(selected_player(), {})
	var state: Dictionary = item.get("state", {})
	var active: bool = not item.is_empty()
	status.text = state.get("error", "") if not state.get("error", "").is_empty() else "%s · %s · Call depth %d" % [state.get("status", "Ready"), state.get("operation", ""), state.get("depth", 0)] if active else "Run a game from the editor."
	for action in controls:
		controls[action].disabled = not active or state.get("status") in ["Finished", "Failed"] or action == "continue" and state.get("status") != "Paused"
	source_button.disabled = state.get("file", "").is_empty() or int(state.get("line", 0)) <= 0
	source_button.text = "Locate Source (%s:%d)" % [state.get("file", ""), int(state.get("line", 0))] if not source_button.disabled else "Locate Source"
	var tree_root := values.get_root()
	if tree_root == null: tree_root = values.create_item()
	for path in rows.keys():
		if not state.get("watches", {}).has(path): rows[path].free(); rows.erase(path)
	for path in state.get("watches", {}):
		var row = rows.get(path)
		if row == null: row = values.create_item(tree_root); rows[path] = row
		for column in 3: row.set_text(column, str([path, state.watches[path].type, state.watches[path].value][column]))

func stopped() -> void:
	players.clear(); player_picker.clear(); refresh()
