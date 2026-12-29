@tool
extends VBoxContainer
## Live queue and comparison of the latest installed sprite.

const Batch = preload("res://addons/rendot/extensions/vnccs_sprites/batch.gd")
const LABELS := {
	"queued": "Queued", "uploading": "Uploading", "upscaling": "Upscaling", "downloading": "Downloading",
	"saving": "Replacing", "saved": "In project", "installed": "Skipped", "failed": "Failed",
}

var scale_factor := 1.0
var queue: Tree
var count: Label
var activity: Label
var meter: ProgressBar
var comparison: VBoxContainer
var heading: Label
var before: Dictionary
var after: Dictionary
var pending_before: Dictionary
var rows: Dictionary = {}
var completed := 0
var active_path := ""
var foreground: Color
var base: Color
var accent: Color
var success: Color
var error_color: Color

func _ready() -> void:
	foreground = get_theme_color("font_color", "Label")
	base = get_theme_color("base_color", "Editor")
	accent = get_theme_color("accent_color", "Editor")
	success = get_theme_color("success_color", "Editor").lerp(foreground, 0.25)
	error_color = get_theme_color("error_color", "Editor")
	add_theme_constant_override("separation", px(10))
	var summary := HBoxContainer.new()
	add_child(summary)
	count = label(summary)
	count.add_theme_font_size_override("font_size", px(16))
	activity = label(summary)
	activity.add_theme_font_size_override("font_size", px(14))
	activity.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	meter = ProgressBar.new()
	meter.show_percentage = false
	meter.custom_minimum_size.y = px(6)
	meter.accessibility_name = "Upscale progress"
	var track := StyleBoxFlat.new()
	track.bg_color = base.lerp(foreground, 0.12)
	track.set_corner_radius_all(px(3))
	var fill := track.duplicate() as StyleBoxFlat
	fill.bg_color = accent
	meter.add_theme_stylebox_override("background", track)
	meter.add_theme_stylebox_override("fill", fill)
	add_child(meter)

	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", px(14))
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(body)
	queue = Tree.new()
	queue.custom_minimum_size = Vector2(px(300), px(262))
	queue.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	queue.size_flags_stretch_ratio = 0.7
	queue.add_theme_font_size_override("font_size", px(13))
	queue.add_theme_font_size_override("title_button_font_size", px(13))
	queue.hide_root = true
	queue.columns = 2
	queue.column_titles_visible = true
	queue.set_column_title(0, "Sprite")
	queue.set_column_title(1, "Status")
	queue.set_column_expand(1, false)
	queue.set_column_custom_minimum_width(1, px(132))
	queue.accessibility_name = "Sprite upscale queue"
	body.add_child(queue)

	comparison = VBoxContainer.new()
	comparison.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(comparison)
	heading = label(comparison)
	heading.add_theme_font_size_override("font_size", px(15))
	var pair := HBoxContainer.new()
	pair.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pair.add_theme_constant_override("separation", px(8))
	comparison.add_child(pair)
	var checker := make_checker()
	before = preview(pair, "Before", checker)
	after = preview(pair, "After", checker)

func begin(paths: Array[String]) -> void:
	queue.clear()
	rows.clear()
	var root := queue.create_item()
	for path in paths:
		if rows.has(path): continue
		var row := queue.create_item(root)
		row.set_text(0, path.get_file())
		row.set_text_overrun_behavior(0, TextServer.OVERRUN_TRIM_ELLIPSIS)
		row.set_tooltip_text(0, path)
		row.set_text(1, LABELS.queued)
		row.set_selectable(0, false)
		row.set_selectable(1, false)
		rows[path] = row
	completed = 0
	active_path = ""
	meter.max_value = maxi(1, rows.size())
	pending_before = {}
	comparison.show()
	heading.text = "Sprite comparison"
	set_preview(before, {}, "Waiting for sprite")
	set_preview(after, {}, "Waiting for result")
	update_count()
	set_activity("Preparing sprites…")
	show()

func update_sprite(path: String, state: String, image: Image) -> void:
	var row: TreeItem = rows[path]
	row.set_text(1, LABELS[state])
	if state == "installed":
		row.set_tooltip_text(1, "Already upscaled")
		row.set_custom_color(1, success)
		completed += 1
		update_count()
		return
	if active_path != path:
		if rows.has(active_path):
			var previous: TreeItem = rows[active_path]
			previous.clear_custom_bg_color(0)
			previous.clear_custom_bg_color(1)
		active_path = path
		var highlight := base.lerp(accent, 0.18)
		row.set_custom_bg_color(0, highlight)
		row.set_custom_bg_color(1, highlight)
		queue.scroll_to_item(row)
	row.set_custom_color(1, accent.lightened(0.25))
	set_activity("%s · %s" % [row.get_text(1), path.get_file()])
	match state:
		"uploading":
			pending_before = image_preview(image)
			if after.texture.texture == null:
				set_heading(path)
				set_preview(before, pending_before, "Waiting for sprite")
		"saved":
			row.set_custom_color(1, success)
			completed += 1
			update_count()
			set_heading(path)
			set_preview(before, pending_before, "Original unavailable")
			set_preview(after, image_preview(image), "Waiting for result")
		"failed":
			row.set_custom_color(1, error_color)

func set_heading(path: String) -> void:
	heading.text = path.get_file()
	heading.tooltip_text = path

func set_activity(value: String) -> void:
	activity.text = value
	activity.tooltip_text = value

func show_all_skipped() -> void:
	comparison.hide()
	set_activity("All selected sprites are already upscaled")

func update_count() -> void:
	count.text = "%d of %d in project" % [completed, rows.size()]
	meter.value = completed

func preview(parent: Control, caption: String, checker: Texture2D) -> Dictionary:
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(column)
	var info := HBoxContainer.new()
	column.add_child(info)
	var title := label(info)
	title.text = caption
	title.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	title.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	title.add_theme_font_size_override("font_size", px(13))
	var dimensions := label(info)
	dimensions.add_theme_font_size_override("font_size", px(12))
	dimensions.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var frame := Panel.new()
	frame.clip_contents = true
	frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	frame.custom_minimum_size.y = px(210)
	column.add_child(frame)
	var backdrop := TextureRect.new()
	backdrop.texture = checker
	backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	backdrop.stretch_mode = TextureRect.STRETCH_TILE
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var texture := TextureRect.new()
	texture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	texture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	texture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture.accessibility_name = caption + " upscale"
	frame.add_child(texture)
	texture.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, px(8))
	var empty := Label.new()
	empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	empty.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(empty)
	empty.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, px(8))
	return {"texture": texture, "empty": empty, "dimensions": dimensions}

func image_preview(image: Image) -> Dictionary:
	var size := image.get_size()
	var thumbnail := {}
	Batch.set_thumbnail(thumbnail, image.duplicate())
	return {"texture": ImageTexture.create_from_image(thumbnail.image), "dimensions": "%d × %d" % [size.x, size.y]}

func set_preview(pane: Dictionary, content: Dictionary, placeholder: String) -> void:
	pane.texture.texture = content.get("texture")
	pane.dimensions.text = content.get("dimensions", "")
	pane.empty.text = placeholder
	pane.empty.visible = content.is_empty()

func make_checker() -> Texture2D:
	var cell := maxi(1, px(12))
	var tiles := Image.create_empty(cell * 2, cell * 2, false, Image.FORMAT_RGB8)
	tiles.fill(base.lerp(foreground, 0.04))
	var fill := base.lerp(foreground, 0.09)
	tiles.fill_rect(Rect2i(0, 0, cell, cell), fill)
	tiles.fill_rect(Rect2i(cell, cell, cell, cell), fill)
	return ImageTexture.create_from_image(tiles)

func label(parent: Control) -> Label:
	var item := Label.new()
	item.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	item.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	parent.add_child(item)
	return item

func px(value: int) -> int:
	return roundi(value * scale_factor)
