@tool
extends RefCounted
## State precedence shared by conversion and native Character/inline bindings.
const PREFIXES := ["idle_", "hover_", "selected_idle_", "selected_hover_", "insensitive_", "selected_insensitive_"]
const FALLBACKS := [["idle_", ""], ["hover_", ""], ["selected_idle_", "selected_", "", "idle_"], ["selected_hover_", "hover_", "selected_", ""], ["insensitive_", "", "idle_"], ["selected_insensitive_", "insensitive_", "selected_", "", "selected_idle_", "idle_"]]

static func apply(result: Dictionary, own: Dictionary) -> void:
	for index in PREFIXES.size():
		for prefix in FALLBACKS[index]:
			if own.has(prefix + "color"):
				result[PREFIXES[index] + "color"] = own[prefix + "color"]
				break
