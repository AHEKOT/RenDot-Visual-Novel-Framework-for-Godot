@tool
extends Node
## Propagates a containing button's interaction state to decorative native children.
var button: BaseButton
var applied := ""

func _ready() -> void:
	var ancestor := get_parent().get_parent()
	while ancestor != null:
		if ancestor is BaseButton: button = ancestor; break
		ancestor = ancestor.get_parent()
	if button == null:
		set_process(false)
		return
	var control := get_parent() as Control
	if control is RichTextLabel:
		var ordinary := control.get_theme_color("default_color")
		for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "rendot_selected_disabled"]:
			if not control.has_theme_color("rendot_text_" + state): control.add_theme_color_override("rendot_text_" + state, ordinary)
	refresh()

func _process(_delta: float) -> void:
	if is_instance_valid(button): refresh()

func refresh(force := false) -> void:
	if not is_instance_valid(button): return
	var state := "normal"
	if is_instance_valid(button):
		if button.disabled: state = "rendot_selected_disabled" if button.button_pressed else "disabled"
		elif button.is_hovered() or button.has_focus(): state = "hover_pressed" if button.button_pressed else "hover"
		elif button.button_pressed: state = "pressed"
	if not force and applied == state: return
	applied = state
	var control := get_parent() as Control
	if control is RichTextLabel:
		var color_key := "rendot_text_" + state
		if control.has_theme_color(color_key): control.add_theme_color_override("default_color", control.get_theme_color(color_key))
	elif control != null and control.has_method("insets"):
		var box_key := "panel" if state == "normal" else state
		var bound: Dictionary = control.get_meta("rendot_bound_boxes", {})
		if bound.has(box_key):
			control.add_theme_stylebox_override("panel", bound[box_key])
			control.queue_redraw()
			return
		if control.has_theme_stylebox(box_key):
			# Read the source Theme rather than a prior state override.
			var theme_owner := control
			while theme_owner.theme == null and theme_owner.get_parent() is Control: theme_owner = theme_owner.get_parent()
			if theme_owner.theme != null and theme_owner.theme.has_stylebox(box_key, control.theme_type_variation):
				control.add_theme_stylebox_override("panel", theme_owner.theme.get_stylebox(box_key, control.theme_type_variation))
		control.queue_redraw()
