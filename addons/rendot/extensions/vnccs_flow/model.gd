@tool
extends Resource
## Imported Flow data is immutable. Playback, physics and overrides belong to each actor.
const BORDER := 8
@export_storage var canvas: Vector2
## Optional native Kirie skeleton, indexed surfaces, animation and source PNGs.
@export_storage var body: Dictionary
@export_storage var parameters: Dictionary
@export_storage var expressions: Dictionary
@export_storage var motions: Dictionary
@export_storage var physics: Array
@export_storage var shapes: Array
@export_storage var seams: Array
@export_storage var images: Dictionary
## Additional drawings selected by costume poses and emotions, without new meshes.
@export_storage var sprites: Dictionary
## Authoring coordinates and layer bindings. Textures live only in images.
@export_storage var recipe: Dictionary

# Transition copies share live textures. The model retains no GPU memory
# once the last visible actor or outgoing copy has left the stage.
var _textures := {}

func texture(layer: String) -> ImageTexture:
	if _textures.has(layer):
		var cached = _textures[layer].get_ref()
		if cached: return cached
	var image := Image.new()
	var raw: PackedByteArray = images.get(layer, sprites.get(layer, body.get("textures", {}).get(layer, PackedByteArray())))
	if raw.is_empty() or image.load_png_from_buffer(raw) != OK: return null
	image.convert(Image.FORMAT_RGBA8)
	image.generate_mipmaps()
	var result := ImageTexture.create_from_image(image)
	_textures[layer] = weakref(result)
	return result
