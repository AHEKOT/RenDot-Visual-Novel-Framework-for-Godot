@tool
extends RefCounted
## Expanded property destinations are shared by screen and ATL validation.
const GROUPS := {
	"area": ["xpos", "ypos", "xanchor", "yanchor", "xsize", "ysize"],
	"align": ["xpos", "ypos", "xanchor", "yanchor"], "xalign": ["xpos", "xanchor"], "yalign": ["ypos", "yanchor"],
	"pos": ["xpos", "ypos"], "anchor": ["xanchor", "yanchor"], "offset": ["xoffset", "yoffset"],
	"xcenter": ["xpos", "xanchor"], "ycenter": ["ypos", "yanchor"], "xysize": ["xsize", "ysize"],
	"xycenter": ["xpos", "ypos", "xanchor", "yanchor"],
	"minimum": ["xminimum", "yminimum"], "maximum": ["xmaximum", "ymaximum"],
	"padding": ["left_padding", "right_padding", "top_padding", "bottom_padding"],
	"xpadding": ["left_padding", "right_padding"], "ypadding": ["top_padding", "bottom_padding"],
	"margin": ["left_margin", "right_margin", "top_margin", "bottom_margin"],
	"xmargin": ["left_margin", "right_margin"], "ymargin": ["top_margin", "bottom_margin"]}
static func destinations(property: String, atl := false) -> Array:
	var base := property
	var prefix := ""
	for state in ["selected_idle_", "selected_hover_", "selected_insensitive_", "selected_", "idle_", "hover_", "insensitive_"]:
		if base.begins_with(state): prefix = state; base = base.trim_prefix(state); break
	var result: Array = [base]
	if base == "size" and atl: result = ["xsize", "ysize"]
	elif GROUPS.has(base): result = GROUPS[base]
	return result.map(func(value): return prefix + value)
static func conflicts(property: String, previous: Array, atl := false) -> String:
	var fields := destinations(property, atl)
	for old in previous:
		if destinations(old, atl).any(func(field): return field in fields): return old
	return ""
