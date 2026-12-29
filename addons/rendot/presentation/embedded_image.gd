@tool
extends RefCounted
const RuntimeGeometry = preload("res://addons/rendot/presentation/image_proxy.gd")

static func image_from_bytes(bytes: PackedByteArray, filename: String) -> Image:
	var image := Image.new()
	var result := ERR_FILE_UNRECOGNIZED
	match filename.get_extension().to_lower():
		"png": result = image.load_png_from_buffer(bytes)
		"jpg", "jpeg": result = image.load_jpg_from_buffer(bytes)
		"webp": result = image.load_webp_from_buffer(bytes)
		"bmp": result = image.load_bmp_from_buffer(bytes)
		"tga": result = image.load_tga_from_buffer(bytes)
		"svg": result = image.load_svg_from_buffer(bytes)
	return image if result == OK and not image.is_empty() else null

static func texture(descriptor: Dictionary, resources) -> Texture2D:
	var key: String = "embedded:" + str(descriptor.get("encoded", "")).sha256_text() + ":" + str(descriptor.get("filename", "")).get_extension().to_lower()
	if resources.loaded_resources.has(key): return resources.loaded_resources[key]
	var image := image_from_bytes(Marshalls.base64_to_raw(descriptor.get("encoded", "")), descriptor.get("filename", ""))
	if image == null: return null
	var result := ImageTexture.create_from_image(image)
	resources.loaded_resources[key] = result
	return result

static func visual(descriptor: Dictionary, resources) -> Control:
	var image := texture(descriptor, resources)
	if image == null: return null
	var picture := TextureRect.new(); picture.name = "Visual"; picture.texture = image; picture.size = image.get_size()
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE; picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	picture.set_meta("rendot_source_visual", true)
	var data := descriptor.duplicate(true)
	if not RuntimeGeometry.Numbers.restore(data, data.get("integer_paths", [])): picture.free(); return null
	var properties := RuntimeGeometry.normalized(data.geometry)
	var result := RuntimeGeometry.wrap(picture, [properties]) if not properties.is_empty() else picture
	result.set_meta("rendot_source_visual", true)
	var placement := RuntimeGeometry.placement([properties])
	if not placement.is_empty(): result.set_meta("rendot_image_placement", placement)
	return result
