extends ScrollContainer

const Gallery = preload("res://addons/rendot/extensions/gallery/gallery.gd")

func populate(player) -> void:
	name = "Scroll"
	horizontal_scroll_mode = SCROLL_MODE_DISABLED
	var grid := HFlowContainer.new()
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(grid)
	var tile_width := clampf(size.x / 4.0, 96.0, 320.0)
	var tile_size := Vector2(tile_width, tile_width * 9.0 / 16.0)
	var catalog: Dictionary = player.compiled.cg_gallery
	for id: String in catalog.order:
		var button := Button.new()
		button.custom_minimum_size = tile_size
		grid.add_child(button)
		button.disabled = not Gallery.is_unlocked(player.vm.persistent, id)
		if button.disabled:
			button.text = player.translated("Locked")
			continue
		button.accessibility_name = player.translated(id)
		button.tooltip_text = button.accessibility_name
		var preview: Control = player.displayable(catalog.entries[id][0])
		if preview != null:
			var area := tile_size - Vector2(12, 12)
			var extent := preview.size.max(Vector2.ONE)
			var zoom := minf(area.x / extent.x, area.y / extent.y)
			preview.scale = Vector2(zoom, zoom)
			preview.position = (tile_size - extent * zoom) / 2.0
			preview.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
			button.add_child(preview)
		button.pressed.connect(func(): player.open_gallery(Gallery.slides(catalog, id), button.grab_focus))
