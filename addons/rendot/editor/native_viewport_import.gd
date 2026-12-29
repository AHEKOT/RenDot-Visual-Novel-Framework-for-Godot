@tool
extends RefCounted
## Transfers implicit viewport-side placement and scrollbar skins at import.
const Layout = preload("res://addons/rendot/presentation/native_ui/layout.gd")
const POSITION := ["pos", "xpos", "ypos", "anchor", "xanchor", "yanchor", "align", "xalign", "yalign", "xcenter", "ycenter", "offset", "xoffset", "yoffset"]

static func literal_resource(value: Dictionary) -> bool:
	if value.get("type") == "Constant": return true
	if value.get("type") in ["Tuple", "List"]: return value.elts.all(literal_resource)
	return value.get("type") == "Call" and value.get("args", []).all(literal_resource) and value.get("keywords", []).all(func(keyword): return literal_resource(keyword.value))

# Ren'Py places a viewport with separated scrollbars in an implicit side.
# Keep that side editable, with actual Godot ScrollBars sharing the view's ranges.
static func make_side(gui, node: Dictionary, properties: Dictionary, prefix: String, parent: Control, root: Control) -> Control:
	var bars: Dictionary = properties.get("scrollbars", {})
	if bars.get("type") != "Constant" or bars.get("value") not in ["vertical", "horizontal", "both"]: return null
	var style: Dictionary = gui.style_import.resolve((prefix + "_" if not prefix.is_empty() else "") + "side")
	for key in POSITION:
		if style.has(key) and not node.properties.has(key): properties[key] = style[key]
	for key in Layout.GEOMETRY:
		var side_key := "side_" + str(key)
		if properties.has(side_key):
			if not node.properties.has(key): properties[key] = properties[side_key]
			properties.erase(side_key)
	if node.widget == "viewport" and properties.has("spacing"):
		properties.side_spacing = properties.spacing
		properties.erase("spacing")
	if not properties.has("side_spacing") and style.has("spacing"): properties.side_spacing = style.spacing
	if not properties.has("side_spacing"): return null
	var side := preload("res://addons/rendot/presentation/native_ui/container.gd").new()
	side.arrangement = side.Mode.SIDE
	side.side_positions = PackedStringArray(["c", "r", "b"] if bars.value == "both" else ["c", "r"] if bars.value == "vertical" else ["c", "b"])
	side.spacing = Vector2.ZERO
	gui.attach(side, parent, root, "ViewportSide")
	return side

static func add_fill(control: Control, root: Control) -> void:
	var layout := Layout.new()
	layout.name = "Layout"
	layout.properties = {"xfill":true, "yfill":true}
	control.add_child(layout)
	layout.owner = root

static func add_bars(view, side, root: Control) -> void:
	add_fill(view, root)
	for position in side.side_positions:
		if position == "c": continue
		var bar: ScrollBar = VScrollBar.new() if position == "r" else HScrollBar.new()
		bar.name = "Vertical" if position == "r" else "Horizontal"
		side.add_child(bar)
		bar.owner = root
		add_fill(bar, root)
	view.separate_bars = true

static func apply(control, properties: Dictionary, inline: Dictionary, prefix: String, styles, theme: Theme, writer) -> Array:
	var bindings := []
	var bars: Dictionary = properties.get("scrollbars", {})
	if bars.get("type") != "Constant" or bars.get("value") not in ["vertical", "horizontal", "both"]: return bindings
	for axis in 2:
		if bars.value == ("horizontal" if axis == 0 else "vertical"): continue
		var vertical := axis == 0
		var role := "vscrollbar" if vertical else "scrollbar"
		var style_name: String = styles.literal_string(properties.get(role + "_style"), "scrollbar style", (prefix + "_" if not prefix.is_empty() else "") + role)
		var skin: Dictionary = styles.resolve(style_name)
		properties.erase(role + "_style")
		var supported: Array[String] = ["xsize" if vertical else "ysize", "base_bar", "thumb", "unscrollable"]
		for property in supported:
			var key := role + "_" + property
			if properties.has(key): skin[property] = properties[key]; properties.erase(key)
		# A track with no thumb may intentionally have no handle. An unstyled
		# scrollbar should retain its native theme, including the grabber.
		if skin.has("base_bar") and not skin.has("thumb"): skin.thumb = {"type": "Constant", "value": null}
		writer.errors.append_array(styles.errors)
		styles.errors.clear()
		var type_name: String = str(control.name) + role.capitalize()
		theme.set_type_variation(type_name, "VScrollBar" if vertical else "HScrollBar")
		control.set("vertical_bar_type" if vertical else "horizontal_bar_type", type_name)
		var thickness: Dictionary = skin.get("xsize" if vertical else "ysize", {})
		if supported.any(func(key): return skin.has(key) and not literal_resource(skin[key])):
			var values := {}
			for property in supported:
				if skin.has(property): values[property] = skin[property]
			bindings.append({"axis": axis, "properties": values, "reserve": Layout.dimension(inline, axis) == null and Layout.dimension(properties, axis) != null})
			continue
		if skin.has("unscrollable"):
			var mode = writer.literal(skin.unscrollable)
			if mode not in [null, "hide"]: writer.errors.append("Native scrollbar unscrollable supports None or hide; insensitive skins require adaptation.")
			else: control.options[role + "_unscrollable"] = mode
		var pixels: float = float(thickness.get("value", 0)) if thickness.get("type") == "Constant" else 0.0
		if not thickness.is_empty() and (not thickness.get("value") is int or pixels <= 0): writer.errors.append("Scrollbar thickness requires a positive integer size.")
		for pair in [["scroll", "base_bar", "normal"], ["scroll_focus", "base_bar", "hover"], ["grabber", "thumb", "normal"], ["grabber_highlight", "thumb", "hover"], ["grabber_pressed", "thumb", "hover"]]:
			if not skin.has(pair[1]): continue
			var box: StyleBox = writer.box(skin[pair[1]], pair[2])
			if box == null: continue
			if pixels > 0:
				box.set_content_margin(SIDE_LEFT if vertical else SIDE_TOP, pixels * 0.5)
				box.set_content_margin(SIDE_RIGHT if vertical else SIDE_BOTTOM, pixels * 0.5)
			theme.set_stylebox(pair[0], type_name, box)
		# Source side bars reserve space outside dimensions supplied by the
		# viewport style. Explicit screen dimensions bound the complete side.
		if Layout.dimension(inline, axis) == null and Layout.dimension(properties, axis) != null:
			control.reserved_bar_size[axis] = pixels
		if skin.has("base_bar"):
			var transparent := GradientTexture2D.new()
			transparent.width = 1; transparent.height = 1
			transparent.gradient = Gradient.new()
			transparent.gradient.colors = PackedColorArray([Color.TRANSPARENT, Color.TRANSPARENT])
			for icon in ["increment", "increment_highlight", "increment_pressed", "decrement", "decrement_highlight", "decrement_pressed"]: theme.set_icon(icon, type_name, transparent)
	return bindings
