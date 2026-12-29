@tool
extends RefCounted
const Catalog = preload("res://addons/rendot/runtime/asset_catalog.gd")
var error := ""

func fail(message: String) -> void:
	if error.is_empty(): error = message

func texture(descriptor: Dictionary, resources) -> Texture2D:
	var path := Catalog.resolve(resources.assets, descriptor.filename)
	if path.is_empty(): fail("Missing Image file: " + str(descriptor.filename)); return null
	var key := "file-image:" + path + ":" + str(descriptor)
	if resources.loaded_resources.has(key): return resources.loaded_resources[key]
	var pixels: Image
	if path.get_extension().to_lower() == "svg" and descriptor.dpi != 96:
		pixels = Image.new()
		var source := path if FileAccess.file_exists(path) else path + ".rendot-source"
		if pixels.load_svg_from_buffer(FileAccess.get_file_as_bytes(source), float(descriptor.dpi) / 96.0) != OK: pixels = null
	else:
		var original := resources.resource({"type": "Constant", "value": descriptor.filename}, "texture") as Texture2D
		if original: pixels = original.get_image()
	if pixels == null or pixels.is_empty(): fail("Image file needs a native decoder or media adaptation: " + str(descriptor.filename)); return null
	var full := Rect2i(Vector2i.ZERO, pixels.get_size())
	var region := full
	if descriptor.optimize_bounds:
		var used := pixels.get_used_rect()
		if used.has_area(): region = used.grow(int(descriptor.padding)).intersection(full)
	var mipmap: bool = not descriptor.mipmap is bool or descriptor.mipmap
	var result: Texture2D
	# Keep editable masters as external dependencies when no baking is necessary.
	if region == full and not mipmap and (path.get_extension().to_lower() != "svg" or descriptor.dpi == 96):
		result = resources.resource({"type": "Constant", "value": descriptor.filename}, "texture")
	else:
		var cropped := pixels.get_region(region)
		if mipmap and cropped.generate_mipmaps() != OK: fail("Cannot generate native Image mipmaps: " + str(descriptor.filename)); return null
		result = ImageTexture.create_from_image(cropped)
	if result == null: fail("Missing native Image texture: " + str(descriptor.filename)); return null
	# Atlas margins retain transparent layout space while storing only used pixels.
	var atlas := AtlasTexture.new(); atlas.atlas = result; atlas.region = Rect2(Vector2.ZERO, region.size)
	atlas.margin = Rect2(region.position, full.size - region.size)
	atlas.set_meta("rendot_logical_size", Vector2(full.size) / float(descriptor.oversample))
	atlas.set_meta("rendot_mipmap", mipmap)
	atlas.set_meta("rendot_image_source", descriptor.filename)
	resources.loaded_resources[key] = atlas
	return atlas
