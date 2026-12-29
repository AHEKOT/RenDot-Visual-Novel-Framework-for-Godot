@tool
extends RefCounted
## Native property dictionaries used by migrated GUI initialization.
const TEXT := ["antialias", "vertical", "black_color", "bold", "color", "drop_shadow", "drop_shadow_color", "emoji_font", "first_indent", "font", "font_features", "size", "hyperlink_functions", "italic", "justify", "kerning", "language", "layout", "line_leading", "line_overlap_split", "line_spacing", "minwidth", "min_width", "newline_indent", "outlines", "outline_scaling", "prefer_emoji", "rest_indent", "ruby_style", "shaper", "slow_cps", "slow_cps_multiplier", "slow_abortable", "strikethrough", "textalign", "textshader", "text_align", "text_y_fudge", "underline", "hinting", "adjust_spacing", "mipmap", "axis", "instance"]
const POSITION := ["anchor", "xanchor", "yanchor", "pos", "xpos", "ypos", "align", "xalign", "yalign", "offset", "xoffset", "yoffset", "maximum", "xmaximum", "ymaximum", "minimum", "xminimum", "yminimum", "area", "clipping", "xfill", "yfill", "xcenter", "ycenter", "xycenter", "xsize", "ysize", "xysize", "alt", "debug"]
const STATES := ["", "insensitive_", "hover_", "idle_", "activate_", "selected_", "selected_insensitive_", "selected_hover_", "selected_idle_", "selected_activate_"]

static func text_key(property: String, positions := true) -> bool:
	for state in STATES:
		if property.begins_with(state):
			var key := property.trim_prefix(state)
			if key in TEXT or positions and key in POSITION: return true
	return false

static func text_properties(gui: Dictionary, kind = null, accent := false, positions := true) -> Dictionary:
	var result := {}
	var prefix := (str(kind) + "_" if kind != null else "") + "text_"
	if accent and gui.get("accent_color") != null: result["color"] = gui.accent_color
	if kind != null and gui.get(prefix + "xalign") != null:
		var alignment = gui[prefix + "xalign"]
		result.merge({"xalign": alignment, "text_align": alignment, "textalign": alignment})
		if (alignment is int or alignment is float) and alignment > 0 and alignment < 1: result["layout"] = "subtitle"
	for key in gui:
		if str(key).begins_with(prefix) and gui[key] != null:
			var property: String = str(key).trim_prefix(prefix)
			if text_key(property, kind != null and positions): result[property] = gui[key]
	return result

static func button_properties(gui: Dictionary, kind: String, small := false) -> Dictionary:
	var borders = gui.get(kind + "_borders")
	var fallback_borders = gui.get("button_borders", {"constructor": "Borders", "args": [0, 0, 0, 0], "kwargs": {}, "padding": [0, 0, 0, 0]})
	var tile = gui.get(kind + "_tile")
	if tile == null: tile = gui.get("button_tile", false)
	var suffix := str(gui.get("button_image_extension", ".png"))
	var backgrounds: Array = []
	if kind != "button": backgrounds.append("gui/button/" + kind.left(maxi(0, kind.length() - 7)) + "_[prefix_]background" + suffix)
	backgrounds.append("gui/button/[prefix_]background" + suffix)
	if small: backgrounds = backgrounds.map(func(path): return path.replace("gui/button", "gui/phone/button")) + backgrounds
	var result := {"background": {"constructor": "Frame", "args": [backgrounds, borders if borders != null else fallback_borders], "kwargs": {"tile": tile}}}
	if borders is Dictionary and borders.has("padding"): result["padding"] = borders.padding
	if gui.get(kind + "_width") != null: result["xsize"] = gui[kind + "_width"]
	if gui.get(kind + "_height") != null: result["ysize"] = gui[kind + "_height"]
	return result

static func arguments_error(button: bool, args: Array, kwargs: Dictionary) -> String:
	var parameters: Array = ["kind"] if button else ["kind", "accent"]
	if args.size() > parameters.size(): return "Too many GUI property arguments."
	for key in kwargs:
		if key not in parameters or parameters.find(key) < args.size(): return "Unknown or repeated GUI property argument: " + str(key)
	var kind = args[0] if not args.is_empty() else kwargs.get("kind")
	if not kind is String and (button or kind != null): return "GUI property kind must be a string" + ("." if button else " or None.")
	var accent = args[1] if args.size() > 1 else kwargs.get("accent", false)
	if not accent is bool: return "GUI text accent must be a boolean."
	return ""
