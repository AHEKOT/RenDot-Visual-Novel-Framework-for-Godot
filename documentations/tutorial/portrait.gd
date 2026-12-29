extends "res://addons/rendot/presentation/native_ui/screen.gd"
## Use the native portrait selection and Visual binding. The sample's
## character art is bundled in atlases instead of individual game files.
const Visual = preload("res://addons/rendot/presentation/native_ui/visual.gd")
const Binding = preload("res://addons/rendot/presentation/native_ui/control_binding.gd")
const EDGE := 226.0

class Images extends RefCounted:
	var vm
	var pictures: Dictionary

	func place(control: Control, props: Dictionary, area: Vector2) -> void:
		var helper = preload("res://addons/rendot/presentation/stage_placement.gd")
		var issue: String = helper.properties_error(props)
		if issue.is_empty(): helper.place(control,props,area)
		else: vm.abort(issue)

	func displayable(name) -> Control:
		if name == null: return null
		var definition: Dictionary = vm.program.images.get(name, {})
		var path: String = definition.get("expression", {}).get("value", "")
		var key := path.get_file().get_basename()
		if not pictures.has(key):
			vm.abort("Unknown portrait " + str(name))
			return null
		var crop := Control.new()
		crop.size = Vector2.ONE * EDGE
		crop.clip_contents = true
		var art := TextureRect.new()
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.texture = pictures[key]
		art.size = Vector2(EDGE * 1.32, EDGE * 1.45)
		art.position.x = (EDGE - art.size.x) / 2.0
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		art.flip_h = key == "secret"
		crop.add_child(art)
		return crop

func present(vm, pictures: Dictionary, custom: bool) -> void:
	player = Images.new()
	player.vm = vm
	player.pictures = pictures
	preview = true
	var paper := Panel.new()
	paper.position = Vector2(60, 140)
	paper.size = Vector2.ONE * (EDGE + 14)
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#fffae7")
	style.border_color = Color("#af8760")
	style.set_corner_radius_all(12)
	style.set_border_width_all(3)
	paper.add_theme_stylebox_override("panel", style)
	add_child(paper)
	var face := Visual.new()
	face.position = Vector2(7,7)
	face.size = Vector2.ONE * EDGE
	paper.add_child(face)
	if custom:
		var parts = vm.variables.get("portrait")
		face.update_portrait(" ".join(parts) if parts else null, self)
	else:
		var binding := Binding.new()
		binding.side_image = true
		face.add_child(binding)
		binding.refresh_binding({}, self)
	paper.visible = face.get_minimum_size().x > 0
