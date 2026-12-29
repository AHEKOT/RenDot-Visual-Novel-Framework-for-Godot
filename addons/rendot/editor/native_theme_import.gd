@tool
extends RefCounted
## Converts literal visual resources once. Generated themes hold Godot resources.
const Catalog = preload("res://addons/rendot/runtime/asset_catalog.gd")
const NativeContainer = preload("res://addons/rendot/presentation/native_ui/container.gd")
var assets: Dictionary = {}
var canvas_width := 1280
var errors: Array[String] = []
var loaded_resources: Dictionary = {}
const SIDES := [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]
const BOX_STATES := ["normal", "hover", "pressed", "disabled", "hover_pressed", "rendot_selected_disabled"]
const PREFIXES := {"normal": ["idle_", ""], "hover": ["hover_", ""], "pressed": ["selected_idle_", "selected_", "", "idle_"], "disabled": ["insensitive_", "", "idle_"], "hover_pressed": ["selected_hover_", "hover_", "selected_", ""], "rendot_selected_disabled": ["selected_insensitive_", "insensitive_", "selected_", "", "selected_idle_", "idle_"]}
const PADDING := ["padding", "xpadding", "ypadding", "left_padding", "top_padding", "right_padding", "bottom_padding"]

func resource(expression: Dictionary, expected: String) -> Resource:
	if expression.get("type") != "Constant" or not expression.get("value") is String:
		errors.append("Computed " + expected + " requires a native resource binding."); return null
	var path := Catalog.resolve(assets, expression.value)
	if loaded_resources.has(path):
		var cached: Resource = loaded_resources[path]
		if matches(cached, expected): return cached
		errors.append("Asset is not a " + expected + ": " + str(expression.value)); return null
	if path.is_empty() or not FileAccess.file_exists(path) and not ResourceLoader.exists(path):
		errors.append("Missing imported " + expected + ": " + str(expression.value)); return null
	var loaded: Resource = load(path) if imported_resource_ready(path) else null
	# A fresh import has not necessarily been scanned by EditorFileSystem yet.
	# Keep the original external path; Godot will import that asset normally.
	if loaded == null and expected == "texture":
		var decoded := Image.load_from_file(path)
		if decoded != null and not decoded.is_empty():
			loaded = ImageTexture.create_from_image(decoded)
			loaded.take_over_path(path)
	if loaded == null and expected == "font":
		var font := FontFile.new()
		if font.load_dynamic_font(path) == OK:
			font.allow_system_fallback = false
			loaded = font
			loaded.take_over_path(path)
	if matches(loaded, expected):
		loaded_resources[path] = loaded
		return loaded
	errors.append("Asset is not a " + expected + ": " + str(expression.value))
	return null

static func matches(resource: Resource, expected: String) -> bool:
	return expected == "texture" and resource is Texture2D or expected == "font" and resource is Font or expected == "video" and resource is VideoStream

static func imported_resource_ready(path: String) -> bool:
	if ResourceLoader.has_cached(path): return true
	if FileAccess.file_exists(path + ".import"):
		var metadata := ConfigFile.new()
		if metadata.load(path + ".import") != OK: return false
		# Copied sidecars can refer to a different project's absent cache.
		# Decode the preserved master until EditorFileSystem imports it here.
		var imported: String = metadata.get_value("remap", "path", "")
		if imported.is_empty() and metadata.get_value("remap", "importer", "") == "font_data_dynamic": return false
		if not imported.is_empty() and not FileAccess.file_exists(imported): return false
	return ResourceLoader.exists(path)

func literal(expression: Dictionary):
	if expression.get("type") == "Constant": return expression.value
	if expression.get("type") in ["Tuple", "List"]:
		var result := []
		for entry in expression.elts: result.append(literal(entry))
		return result
	errors.append("Visual resource properties must be literal during conversion.")
	return null

func frame_image(expression: Dictionary, state: String) -> Dictionary:
	if expression.get("type") != "Constant" or not expression.get("value") is String or not str(expression.value).contains("[prefix_]"): return expression
	var pattern: String = expression.value
	for prefix in PREFIXES.get(state, [""]):
		var name := pattern.replace("[prefix_]", prefix)
		var path := Catalog.resolve(assets, name)
		if not path.is_empty() and (FileAccess.file_exists(path) or ResourceLoader.exists(path)): return {"type": "Constant", "value": name}
	errors.append("No imported artwork matches state " + state + ": " + pattern)
	return {"type": "Constant", "value": null}

func box(expression: Dictionary, state := "normal") -> StyleBox:
	if expression.get("type") == "Constant" and expression.get("value") == null: return StyleBoxEmpty.new()
	if expression.get("type") == "Constant" and expression.get("value") is String and Color.html_is_valid(expression.value):
		var flat := StyleBoxFlat.new()
		flat.bg_color = Color.html(expression.value)
		return flat
	if expression.get("type") == "Constant" and expression.get("value") is String:
		var intrinsic := preload("res://addons/rendot/presentation/native_ui/intrinsic_texture_box.gd").new()
		intrinsic.texture = resource(frame_image(expression, state), "texture")
		return intrinsic if intrinsic.texture != null else null
	if expression.get("type") != "Call" or expression.func.get("type") != "Name":
		errors.append("Background requires a literal Solid or Frame; image backgrounds need intrinsic-size placement."); return null
	var args: Array = expression.args
	if expression.func.id == "RoundRect":
		var named := {}
		for keyword in expression.keywords: named[keyword.arg] = literal(keyword.value)
		var rounded := preload("res://addons/rendot/presentation/native_ui/box_style.gd").round_rect(args.map(literal), named, canvas_width)
		if rounded == null: errors.append("RoundRect requires an HTML color and optional Boolean small.")
		return rounded
	if expression.func.id == "Solid":
		if args.size() != 1: errors.append("Solid background requires one literal color."); return null
		var color = literal(args[0])
		if not expression.keywords.is_empty():
			var properties := {}
			for kw in expression.keywords:
				if properties.has(kw.arg): errors.append("Duplicate Solid property: " + str(kw.arg)); return null
				properties[kw.arg] = literal(kw.value)
			var solid_box := preload("res://addons/rendot/presentation/native_ui/positioned_solid.gd").new()
			var problem := solid_box.configure(color, properties)
			if not problem.is_empty(): errors.append(problem); return null
			return solid_box
		if not color is String or not Color.html_is_valid(color): errors.append("Solid background requires an HTML color."); return null
		var flat := StyleBoxFlat.new()
		flat.bg_color = Color.html(color)
		return flat
	if expression.func.id != "Frame" or args.is_empty() or args.size() > 5 or args.size() == 4:
		errors.append("Background constructor requires native conversion: " + str(expression.func.id)); return null
	var image := frame_image(args[0], state)
	var color = image.get("value") if image.get("type") == "Constant" else null
	var solid: bool = color is String and Color.html_is_valid(color)
	var texture := resource(image, "texture") as Texture2D if not solid else null
	if not solid and texture == null: return null
	var margins := [0, 0, 0, 0]
	if args.size() == 2 and args[1].get("type") == "Call" and args[1].func.get("id") == "Borders":
		var border_args: Array = args[1].args.map(literal)
		var border_kwargs := {}
		for kw in args[1].keywords: border_kwargs[kw.arg] = literal(kw.value)
		var borders := preload("res://addons/rendot/language/borders.gd").create(border_args, border_kwargs)
		if borders.has("error"): errors.append(borders.error); return null
		margins = borders.value.args
	else:
		for index in args.size() - 1: margins[index] = literal(args[index + 1])
		if args.size() < 4: margins[2] = margins[0]; margins[3] = margins[1]
	if not margins.all(func(value): return value is int and value >= 0): errors.append("Frame margins must be non-negative integer pixels."); return null
	if not solid:
		# Ren'Py proportionally reduces source slices to keep a central strip.
		# Oversized borders are legal, including narrow scrollbar textures.
		for axis in 2:
			var total: int = margins[axis] + margins[axis + 2]
			var available := maxi(0, (texture.get_width() if axis == 0 else texture.get_height()) - 2)
			if total > available and total > 0:
				margins[axis] = floori(float(margins[axis]) * available / total)
				margins[axis + 2] = floori(float(margins[axis + 2]) * available / total)
	for keyword in expression.keywords:
		if keyword.arg != "tile" or keyword.value.get("type") != "Constant" or not keyword.value.get("value") is bool:
			errors.append("Frame option requires native conversion: " + str(keyword.arg)); return null
	if solid:
		var flat := StyleBoxFlat.new()
		flat.bg_color = Color.html(color)
		return flat
	var style := StyleBoxTexture.new()
	style.texture = texture
	for index in 4: style.set_texture_margin(SIDES[index], margins[index])
	for keyword in expression.keywords:
		if keyword.value.value:
			style.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE
			style.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_TILE
	# Frame slices preserve artwork. Content padding is a separate style property.
	for side in SIDES: style.set_content_margin(side, 0)
	return style

func apply_inline(theme: Theme, name: String, fields: Dictionary) -> void:
	const InlineText = preload("res://addons/rendot/presentation/inline_text.gd")
	var type := InlineText.STYLE_PREFIX + name
	for key in fields:
		if key not in ["font", "size", "color", "kerning"] and key not in InlineText.STYLE_FLAGS: continue
		var value = fields[key].get("value") if fields[key].get("type") == "Constant" else null
		if value == null:
			errors.append("Inline style requires a static " + key + ".")
			continue
		match key:
			"font":
				var font := resource(fields[key], "font") as Font
				if font != null: theme.set_font("normal_font", type, font)
			"size":
				if value is int and value > 0: theme.set_font_size("normal_font_size", type, value)
				else: errors.append("Inline size requires a positive integer.")
			"color":
				if value is String and Color.html_is_valid(value): theme.set_color("default_color", type, Color.html(value))
				else: errors.append("Inline color requires an HTML color.")
			"kerning":
				if value is int or value is float: theme.set_constant(key, type, roundi(value))
				else: errors.append("Inline kerning requires a number.")
			_:
				if value is bool or value is int: theme.set_constant(key, type, int(value))
				else: errors.append("Inline " + key + " requires a Boolean or integer.")

func apply_ruby(theme: Theme, variation: StringName, kind: String, fields: Dictionary) -> void:
	for key in ["size", "color", "font", "xoffset", "yoffset"]:
		if not fields.has(key): continue
		var value = literal(fields[key])
		if value == null: continue
		match key:
			"size":
				if value is int and value > 0: theme.set_font_size(kind + "_font_size", variation, value)
				else: errors.append("Ruby size requires a positive integer.")
			"color":
				if value is String and Color.html_is_valid(value): theme.set_color(kind + "_color", variation, Color.html(value))
				else: errors.append("Ruby color requires an HTML color.")
			"font":
				var font := resource(fields[key], "font") as Font
				if font != null: theme.set_font(kind + "_font", variation, font)
			_:
				if value is int: theme.set_constant(kind + "_" + key, variation, value)
				else: errors.append("Ruby offsets require integer pixels.")

func apply(control: Control, theme: Theme, properties: Dictionary) -> Array[String]:
	var handled: Array[String] = []
	if properties.has("font"):
		var font := resource(properties.font, "font") as Font
		if font != null:
			for key in ["normal_font", "bold_font", "italics_font", "bold_italics_font"] if control is RichTextLabel else ["font"]: theme.set_font(key, control.theme_type_variation, font)
		handled.append("font")
	if not (control is RichTextLabel or control is LineEdit or control is PanelContainer or control is Button or control is NativeContainer and control.draw_panel): return handled
	var interactive_style: bool = control is Button or control is NativeContainer and control.draw_panel
	var states: Array = BOX_STATES if control is Button else ["panel", "hover", "pressed", "disabled", "hover_pressed", "rendot_selected_disabled"] if interactive_style else ["normal"] if control is RichTextLabel else ["panel"]
	if control is LineEdit:
		states = ["normal", "read_only", "focus"]
	# Source widgets without a background must not inherit Godot's panel
	# borders or content margins. Explicit source skins are applied below.
	for state in states: theme.set_stylebox(state, control.theme_type_variation, StyleBoxEmpty.new())
	for property in ["background", "idle_background", "hover_background", "selected_background", "selected_idle_background", "selected_hover_background", "insensitive_background", "selected_insensitive_background"]:
		if properties.has(property) and (interactive_style or property == "background"): handled.append(property)
	var fallbacks := {"normal": ["idle_", ""], "panel": ["idle_", ""], "hover": ["hover_", ""], "pressed": ["selected_idle_", "selected_", "", "idle_"], "hover_pressed": ["selected_hover_", "hover_", "selected_", ""], "disabled": ["insensitive_", "", "idle_"], "rendot_selected_disabled": ["selected_insensitive_", "insensitive_", "selected_", "", "selected_idle_", "idle_"]}
	for state in states:
		for prefix in fallbacks.get(state, [""]) if interactive_style else [""]:
			var property: String = str(prefix) + "background"
			if not properties.has(property): continue
			var native_box := box(properties[property], "normal" if state == "panel" else state)
			if native_box != null: theme.set_stylebox(state, control.theme_type_variation, native_box)
			break
	var padding := [0, 0, 0, 0]
	var has_padding := false
	for property in PADDING:
		if not properties.has(property): continue
		has_padding = true
		handled.append(property)
		var value = literal(properties[property])
		if property == "padding":
			if not value is Array or value.size() not in [2, 4]: errors.append("Padding requires two or four integer pixel values."); continue
			padding = [value[0], value[1], value[0], value[1]] if value.size() == 2 else value.duplicate()
		elif property == "xpadding": padding[0] = value; padding[2] = value
		elif property == "ypadding": padding[1] = value; padding[3] = value
		else: padding[["left_padding", "top_padding", "right_padding", "bottom_padding"].find(property)] = value
	if has_padding:
		if not padding.all(func(value): return value is int and value >= 0): errors.append("Padding requires non-negative integer pixels.")
		else:
			for state in states:
				var native_box: StyleBox = theme.get_stylebox(state, control.theme_type_variation).duplicate() if theme.has_stylebox(state, control.theme_type_variation) else StyleBoxEmpty.new()
				for index in 4: native_box.set_content_margin(SIDES[index], padding[index])
				theme.set_stylebox(state, control.theme_type_variation, native_box)
	if control is BaseButton and theme.has_stylebox("disabled", control.theme_type_variation):
		theme.set_stylebox("rendot_disabled", control.theme_type_variation, theme.get_stylebox("disabled", control.theme_type_variation))
	return handled
