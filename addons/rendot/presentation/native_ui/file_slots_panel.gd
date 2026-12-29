@tool
extends Control
## Fixed slot controls are authored; save data and thumbnails are runtime inputs.
const DEFAULT_THUMBNAIL_SIZE := Vector2i(256, 144)
## Resolution of the PNG captured for a save. Each slot controls its display layout.
@export var save_thumbnail_size := DEFAULT_THUMBNAIL_SIZE
var player

static func capture_size(scene: PackedScene) -> Vector2i:
	var state := scene.get_state() if scene != null else null
	while state != null and state.get_node_count() > 0:
		for index in state.get_node_property_count(0):
			if state.get_node_property_name(0, index) == &"save_thumbnail_size":
				var value = state.get_node_property_value(0, index)
				if value is Vector2i: return value.clampi(1, 8192)
		state = state.get_base_scene_state()
	return DEFAULT_THUMBNAIL_SIZE

func bind_player(owner_player) -> void:
	player = owner_player
	var page: String = player.page
	var page_label: LineEdit = get_node("PageName")
	page_label.text = player.page_names.get(page, player.translated("Page {}").replace("{}", page)) if page not in ["auto", "quick"] else player.translated("Automatic saves" if page == "auto" else "Quick saves")
	page_label.editable = page not in ["auto", "quick"]
	page_label.text_changed.connect(func(value): player.page_names[page] = value; player.save_profile())
	for button in get_node("Grid").get_children():
		if not button is Button: continue
		var slot := page + "-" + str(button.get_meta("slot_index"))
		var data: Dictionary = player.request_slot_info(slot)
		button.set_meta("action_name", "slot-" + slot)
		button.pressed.connect(player.slot_action.bind(slot))
		button.gui_input.connect(player.slot_delete_input.bind(button, slot))
		button.get_node("Time").text = player.slot_caption(slot, data)
		button.get_node("SaveName").text = str(data.get("save_name", ""))
		var image: Image = player.storage.thumbnail("slot-" + slot, data)
		if image != null: button.get_node("Screenshot").texture = ImageTexture.create_from_image(image)
	for button in get_node("Pages").get_children():
		if not button is Button: continue
		var target := str(button.get_meta("page"))
		button.pressed.connect(player.change_page.bind(target))
		button.toggle_mode = true
		button.set_pressed_no_signal(target == page or target == "A" and page == "auto" or target == "Q" and page == "quick")
