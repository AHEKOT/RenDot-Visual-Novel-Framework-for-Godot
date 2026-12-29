@tool
extends EditorInspectorPlugin

const PreviewLabel = preload("res://addons/rendot/extensions/text_decorators/decorated_label.gd")
const Preset = PreviewLabel.Preset

func _can_handle(object: Object) -> bool:
	return object is Preset

func _parse_begin(object: Object) -> void:
	var container := VBoxContainer.new()
	var sample := LineEdit.new()
	sample.text = "Sample text"
	sample.placeholder_text = "Preview text"
	var preview := PreviewLabel.new()
	preview.custom_minimum_size.y = 72.0
	preview.fit_content = true
	preview.scroll_active = false
	preview.decorated_text = sample.text
	preview.preset = object
	sample.text_changed.connect(func(value: String): preview.decorated_text = value)
	container.add_child(sample)
	container.add_child(preview)
	add_custom_control(container)
