extends "res://addons/rendot/runtime/program_player.gd"
var faces: Dictionary
var pictures: Dictionary

func stage_displayable(_spec, image: String, scene := false, canvas: Vector2 = design_size) -> Control:
	var texture: Texture2D = faces.get(image.trim_prefix("dot ")) if image.begins_with("dot ") else pictures.get(image)
	if texture == null and scene: texture = pictures.get("bg " + image)
	if texture == null:
		vm.abort("Missing stage picture " + image)
		return null
	var rect := TextureRect.new()
	rect.texture = texture
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.size = canvas if scene else texture.get_size()
	if scene: rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	rect.set_meta("rendot_source_visual", true)
	return rect

func bind_stage(runner, portraits: Dictionary, assets: Dictionary, area: Vector2) -> void:
	design_size = area
	prefs.mute = true
	vm = runner
	compiled = runner.program
	atl_sampler.area = area
	atl_sampler.evaluate = raw_value
	atl_sampler.transforms = runner.program.transforms
	pictures = assets
	faces = portraits
