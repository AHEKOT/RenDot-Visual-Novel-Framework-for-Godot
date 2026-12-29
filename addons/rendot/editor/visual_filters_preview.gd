@tool
extends VBoxContainer
## A passive stage built from textures, with the same filter passes as the player.
const Config = preload("res://addons/rendot/runtime/game_config.gd")
const PreviewHost = preload("res://addons/rendot/editor/gui_preview_host.gd")
const NativeScreen = preload("res://addons/rendot/presentation/native_ui/screen.gd")
const Placement = preload("res://addons/rendot/presentation/stage_placement.gd")
const Catalog = preload("res://addons/rendot/presentation/visual_filters/catalog.gd")
const Assets = preload("res://addons/rendot/runtime/asset_catalog.gd")
const FilterSurface = preload("res://addons/rendot/presentation/visual_filters/stage_surface.gd")
const ScreenFilters = preload("res://addons/rendot/presentation/visual_filters/screen_layer.gd")
const SAMPLE_CANVAS := Vector2(640, 360)
const PREVIEW_HINT := "Shows startup filters and the selected block, including unsaved changes."
const AREAS := {
	"backgrounds": Rect2(0, 0, 640, 360),
	"cg": Rect2(30, 36, 226, 134),
	"characters": Rect2(262, 5, 346, 355),
}
const FOLDERS := {"backgrounds": "backgrounds", "cg": "cg", "characters": "sprites"}

var scale_factor := 1.0
var heading: HBoxContainer
var image: TextureRect
var frame: SubViewport
var stage: Control
var stage_contents: Control
var stage_filter: FilterSurface
var slots := {}
var textures := {}
var screen: ScreenFilters
var game: Config
var loaded_game: Config
var scene_sample: Dictionary = {}
var dialogue: Control
var hint: Label
var draft := {}
var rendered := {}

func _ready() -> void:
	heading = HBoxContainer.new()
	add_child(heading)
	var title := Label.new()
	title.text = "Scene Preview"
	title.add_theme_font_override("font", get_theme_font("bold", "EditorFonts"))
	title.add_theme_font_size_override("font_size", roundi(19 * scale_factor))
	add_theme_constant_override("separation", roundi(12 * scale_factor))
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	heading.add_child(title)
	image = TextureRect.new()
	image.custom_minimum_size.y = roundi(196 * scale_factor)
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	image.texture_filter = TEXTURE_FILTER_LINEAR
	image.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(image)
	hint = Label.new()
	hint.text = PREVIEW_HINT
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_font_size_override("font_size", roundi(13 * scale_factor))
	if has_theme_color("base_color", "Editor"):
		hint.add_theme_color_override("font_color", get_theme_color("font_color", "Label").lerp(get_theme_color("base_color", "Editor"), 0.24))
	add_child(hint)

	frame = FilterSurface.make_view()
	frame.size = Vector2i(SAMPLE_CANVAS)
	frame.gui_disable_input = true
	add_child(frame)
	image.texture = frame.get_texture()
	stage = Control.new()
	frame.add_child(stage)
	stage_contents = Control.new()
	stage.add_child(stage_contents)
	for scope in AREAS:
		var slot := Control.new()
		stage_contents.add_child(slot)
		slots[scope] = slot
	visibility_changed.connect(refresh)
	refresh()

func set_image_height(height: float) -> void:
	image.custom_minimum_size.y = height

func show_draft(config: Config, blocks: Array) -> void:
	game = config
	draft = Catalog.chains(blocks)
	refresh()

func refresh() -> void:
	if not is_node_ready() or not is_visible_in_tree() or DisplayServer.get_name() == "headless":
		return
	if textures.is_empty() or game != loaded_game:
		load_sample()
	for scope in AREAS:
		var chain: Array = [] if scope == "cg" else draft.get(scope, [])
		if rendered.get(scope) == chain:
			continue
		var slot: Control = slots[scope]
		var current := slot.get_child(0) as Control if slot.get_child_count() > 0 else null
		if current is FilterSurface and rendered.has(scope) and current.filters.size() == chain.size():
			current.update_filters(chain)
			continue
		if current != null:
			slot.remove_child(current)
			current.queue_free()
		if textures.get(scope) == null:
			continue
		var sample := make_picture(scope)
		if chain.is_empty():
			slot.add_child(sample)
		else:
			var filtered := FilterSurface.new()
			filtered.configure(sample, chain, stage.size)
			slot.add_child(filtered)

	var stage_chain: Array = draft.get("stage", [])
	if rendered.get("stage") != stage_chain:
		refresh_stage_filter(stage_chain)
	var screen_chain: Array = draft.get("screen", [])
	if rendered.get("screen") != screen_chain:
		if is_instance_valid(screen) and screen.materials.size() == screen_chain.size():
			screen.update_filters(screen_chain)
		else:
			if is_instance_valid(screen):
				stage.remove_child(screen)
				screen.queue_free()
				screen = null
			if not screen_chain.is_empty():
				screen = ScreenFilters.new()
				screen.configure(stage, stage, screen_chain, false)
	rendered = draft

func refresh_stage_filter(chain: Array) -> void:
	if is_instance_valid(stage_filter):
		if stage_filter.filters.size() == chain.size() and stage_filter.stage_size == stage.size:
			stage_filter.update_filters(chain)
			return
		stage_contents.reparent(stage, false)
		stage.remove_child(stage_filter)
		stage_filter.queue_free()
		stage_filter = null
	if not chain.is_empty():
		stage_contents.get_parent().remove_child(stage_contents)
		stage_filter = FilterSurface.new()
		stage_filter.configure(stage_contents, chain, stage.size)
		stage.add_child(stage_filter)
	stage.move_child(stage_filter if is_instance_valid(stage_filter) else stage_contents, 0)

func load_sample() -> void:
	loaded_game = game
	frame.size = Vector2i(game.design_size if game != null else SAMPLE_CANVAS)
	stage.size = Vector2(frame.size)
	stage_contents.size = stage.size
	for slot: Control in slots.values():
		slot.size = stage.size
	scene_sample = game.visual_filter_preview if game != null else {}
	rendered.clear()
	for scope in AREAS:
		if scene_sample.is_empty():
			textures[scope] = sample_texture(scope)
		else:
			var path: String = scene_sample.get("images", {}).get(scope, "")
			textures[scope] = load(path) as Texture2D if not path.is_empty() and ResourceLoader.exists(path, "Texture2D") else null
	if is_instance_valid(dialogue):
		stage.remove_child(dialogue)
		dialogue.queue_free()
		dialogue = null
	hint.text = PREVIEW_HINT
	hint.tooltip_text = scene_sample.get("source", "")
	if scene_sample.is_empty():
		build_dialogue()
	else:
		hint.text = "%s · Includes unsaved changes" % scene_sample.get("title", "Story frame")
		build_story_dialogue()
	if is_instance_valid(screen):
		stage.move_child(screen, -1)

func make_picture(scope: String) -> TextureRect:
	var picture := TextureRect.new()
	picture.mouse_filter = MOUSE_FILTER_IGNORE
	picture.texture = textures[scope]
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	if scene_sample.is_empty():
		picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED if scope == "characters" else TextureRect.STRETCH_KEEP_ASPECT_COVERED
		var area: Rect2 = AREAS[scope]
		var ratio := stage.size / SAMPLE_CANVAS
		picture.position = area.position * ratio
		picture.size = area.size * ratio
	else:
		picture.set_meta("source_texture", picture.texture)
		picture.size = Placement.texture_size(picture.texture)
		var properties: Dictionary = scene_sample.get("placement", {}).get(scope, {})
		Placement.place(picture, properties, stage.size)
	return picture

func build_story_dialogue() -> void:
	var packed := game.dialogue_scene()
	if packed == null:
		return
	var view := packed.instantiate()
	if not view is NativeScreen:
		view.free()
		return
	var host := PreviewHost.new()
	host.game_config = game
	host.design_size = game.design_size
	host.vm.variables = scene_sample.get("dialogue", {}).duplicate(true)
	if textures.get("cg") != null:
		host.vm.stage_images["cg"] = scene_sample.images.cg
	dialogue = Control.new()
	dialogue.size = game.design_size
	dialogue.mouse_filter = MOUSE_FILTER_IGNORE
	dialogue.theme = game.interface_theme()
	stage.add_child(dialogue)
	view.player = host
	view.preview = true
	view.editor_preview = true
	view.state = {"preview": true}
	dialogue.add_child(view)
	if view.anchor_left == view.anchor_right and view.anchor_top == view.anchor_bottom:
		view.size = game.design_size
	view.show()
	view.set_process(false)
	view.refresh(host.vm.variables)

func sample_texture(scope: String) -> Texture2D:
	if game != null and not game.asset_root.is_empty():
		var paths := Assets.resource_files(game.asset_root.path_join(FOLDERS[scope]))
		paths.sort()
		for path in paths:
			if path.get_extension().to_lower() in Assets.IMAGE_EXTENSIONS:
				var texture := load(path) as Texture2D
				if texture != null:
					return texture
	if scope == "characters":
		return preload("res://addons/rendot/assets/missing_sprite.png")
	var gradient := Gradient.new()
	gradient.colors = PackedColorArray([Color("#f0ba70"), Color("#324d69")] if scope == "backgrounds" else [Color("#81ccb6"), Color("#3e3055")])
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill_to = Vector2(1, 1)
	return texture

func build_dialogue() -> void:
	var box := ColorRect.new()
	var ratio := stage.size / SAMPLE_CANVAS
	box.position = Vector2(20, 270) * ratio
	box.size = Vector2(600, 74)
	box.scale = ratio
	box.color = Color("#171a26ec")
	stage.add_child(box)
	dialogue = box
	var speaker := Label.new()
	speaker.text = "Guide"
	speaker.position = Vector2(16, 8)
	speaker.add_theme_font_size_override("font_size", 18)
	speaker.add_theme_color_override("font_color", Color("#ffc783"))
	box.add_child(speaker)
	var line := Label.new()
	line.text = "We should be there before dark."
	line.position = Vector2(16, 32)
	line.add_theme_font_size_override("font_size", 22)
	line.add_theme_color_override("font_color", Color("#f6f0e6"))
	box.add_child(line)
