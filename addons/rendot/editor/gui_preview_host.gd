@tool
extends RefCounted
## Presentation-only host for a detached copy of an authored native screen.
var vm := preload("res://addons/rendot/editor/gui_preview_state.gd").new()
var game_config: Resource
var assets: Dictionary = {}
var images: Dictionary = {}
var reading_plan: Array = []
var reading_auto := false
var design_size := Vector2(1280, 720)
var visual_depth := 0
var preview_catalog: Translation
var language_styles: Dictionary:
	get: return preview_catalog.get_meta(&"rendot_styles", {}) if preview_catalog else {}
var preview_messages := {}
var player: RefCounted:
	get: return self
signal ui_invalidated(changed_roots: Array)
func binding_failure(message: String):
	vm.abort(message)
	return null

func invalidate_ui(changed_roots: Array = []) -> void: ui_invalidated.emit(changed_roots)
func screen_context() -> Dictionary: return {}

func localized_style_value(style: String, key: String):
	return preload("res://addons/rendot/language/translated_style.gd").resolve(language_styles[style][key], key, vm.variables)

func translated(value: String) -> String:
	if preview_messages.has(value): return preview_messages[value]
	if preview_catalog != null:
		var result := str(preview_catalog.get_message(value))
		return value if result.is_empty() else result
	if game_config != null:
		var language = vm.variables.get("preferences", {}).get("language")
		if language == null: language = game_config.settings.default_language if game_config.settings != null else ""
		var catalog: Translation = game_config.translation_catalogs.get(language)
		if catalog != null:
			var result := str(catalog.get_message(value))
			if not result.is_empty(): return result
	return value
func bind_movies(_view: Control, _clocks: Dictionary, _prefix: String) -> void: pass
func resolve_asset(value: String) -> String:
	return value if value.begins_with("res://") else preload("res://addons/rendot/runtime/asset_catalog.gd").resolve(assets, value)
func texture(value: String) -> Texture2D:
	var path := resolve_asset(value)
	return load(path) as Texture2D if not path.is_empty() and ResourceLoader.exists(path, "Texture2D") else null
func button_caption(value: String, context: Dictionary, control: Control = null, substitute := true, translate := true) -> String:
	return format_text(value, context, substitute, control, translate)
func format_text(value: String, context: Dictionary, substitute := true, control: Control = null, translate := true) -> String:
	if substitute:
		if translate: value = translated(value)
		for token in RegEx.create_from_string("\\[([A-Za-z_][A-Za-z_0-9.]*)(?:!t)?\\]").search_all(value):
			var resolved = context
			for key in token.get_string(1).split("."):
				resolved = resolved.get(key) if resolved is Dictionary else null
			if resolved != null: value = value.replace(token.get_string(), str(resolved))
	var parsed := preload("res://addons/rendot/language/text_alternatives.gd").split(value)
	preload("res://addons/rendot/presentation/accessibility_text.gd").store_tags(control, parsed)
	if parsed.has("error"): binding_failure(parsed.error); return ""
	value = parsed.visible
	for tag in ["b", "i", "u", "s"]: value = value.replace("{" + tag + "}", "[" + tag + "]").replace("{/" + tag + "}", "[/" + tag + "]")
	return value.replace("\u0004", "{")
func place(control: Control, properties: Dictionary, available: Vector2) -> void:
	var layout := control.get_node_or_null("Layout")
	if layout == null:
		layout = preload("res://addons/rendot/presentation/native_ui/layout.gd").new()
		layout.name = "Layout"
		control.add_child(layout)
	layout.properties = properties
	preload("res://addons/rendot/presentation/native_ui/layout.gd").place(control, Rect2(Vector2.ZERO, available))
func displayable(specification) -> Control:
	visual_depth += 1
	if visual_depth > 32:
		vm.abort("Preview image alias nesting exceeds 32.")
		visual_depth -= 1
		return null
	var result := make_displayable(specification)
	visual_depth -= 1
	return result
func make_displayable(specification) -> Control:
	if specification == null: return Control.new()
	if specification is String:
		if images.has(specification): return displayable(images[specification])
		var path := resolve_asset(specification)
		if not path.is_empty() and ResourceLoader.exists(path, "Texture2D"):
			var texture := TextureRect.new()
			texture.texture = load(path)
			texture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			texture.size = texture.texture.get_size()
			return texture
	elif specification is Dictionary:
		var args: Array = specification.get("args", [])
		match specification.get("constructor"):
			"Solid":
				var solid := ColorRect.new()
				solid.color = Color(str(args[0])) if not args.is_empty() else Color.TRANSPARENT
				return solid
			"Null": return Control.new()
			"Image": return displayable(args[0]) if not args.is_empty() else null
			"Frame":
				var framed: Dictionary = specification.duplicate(true)
				framed.kwargs = {"tile": specification.get("kwargs", {}).get("tile", false)}
				var box := preload("res://addons/rendot/presentation/native_ui/box_style.gd").make_box(framed, "panel", self)
				if box is StyleBoxTexture:
					var image := NinePatchRect.new()
					image.texture = box.texture
					image.size = box.texture.get_size()
					for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]: image.set_patch_margin(side, int(box.get_texture_margin(side)))
					return image
				if box is StyleBoxFlat:
					var solid := ColorRect.new()
					solid.color = box.bg_color
					return solid
				return Control.new()

	var description := str(specification.get("constructor", "image")) if specification is Dictionary else str(specification)
	var message := "Preview unavailable: " + description
	if message not in vm.diagnostics: vm.diagnostics.append(message)
	var placeholder := Label.new()
	placeholder.text = message
	placeholder.custom_minimum_size = Vector2(240, 50)
	return placeholder
