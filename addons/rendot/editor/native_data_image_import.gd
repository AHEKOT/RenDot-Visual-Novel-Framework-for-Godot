@tool
extends "res://addons/rendot/presentation/embedded_image.gd"
## Import-only embedded image decoding; published scenes own ordinary textures.
const Names = preload("res://addons/rendot/language/expressions.gd")
const Geometry = preload("res://addons/rendot/editor/native_proxy_import.gd")
const MAX_BYTES := 16 * 1024 * 1024
const EXTENSIONS := ["png", "jpg", "jpeg", "webp", "bmp", "tga", "svg"]
var error := ""

func fail(message: String) -> void:
	if error.is_empty(): error = message

func read(node: Dictionary, values) -> Dictionary:
	var arguments := preload("res://addons/rendot/editor/image_arguments.gd").read(node, values, "im.Data", ["data", "filename"], [], "im.Data requires image bytes and a filename hint.")
	if arguments.has("error"): fail(arguments.error); return {}
	var supplied: Dictionary = arguments.supplied
	var geometry: Dictionary = arguments.geometry
	var filename = values.pure(supplied.get("filename", {}))
	if not filename is String or filename.get_extension().to_lower() not in EXTENSIONS: fail("im.Data requires a supported image filename hint: PNG, JPEG, WebP, BMP, TGA or SVG.")
	var data: Dictionary = supplied.get("data", {})
	if data.get("type") != "Call" or Names.new().call_name(data.get("func", {})) != "base64.b64decode" or data.get("args", []).size() != 1 or not data.get("keywords", []).is_empty():
		fail("im.Data bytes require base64.b64decode of a pure constant string; other byte producers need native adaptation.")
	var encoded = values.pure(data.args[0]) if error.is_empty() else null
	if values.context.has("base64") or values.context.has("im"): fail("Embedded image decoder names must not be reassigned.")
	if not values.error.is_empty(): fail(values.error)
	var validator := Geometry.new(); validator.validate(geometry)
	if not validator.error.is_empty(): fail(validator.error)
	var bytes := decode(encoded) if error.is_empty() else PackedByteArray()
	if not error.is_empty(): return {}
	var image := image_from_bytes(bytes, filename)
	if image == null: fail("im.Data contains invalid or unsupported image data for " + str(filename)); return {}
	var result := {"encoded": Marshalls.raw_to_base64(bytes), "filename": filename, "geometry": geometry}
	var paths := []; Geometry.Numbers.collect(result, [], paths); result["integer_paths"] = paths
	return result

func decode(encoded) -> PackedByteArray:
	if not encoded is String or encoded.length() > (MAX_BYTES * 4 / 3 + 4) * 2: fail("Embedded image data requires a bounded base64 string."); return PackedByteArray()
	var compact: String = RegEx.create_from_string("[\\t\\r\\n ]").sub(encoded, "", true)
	if compact.is_empty() or compact.length() > MAX_BYTES * 4 / 3 + 4 or compact.length() % 4 != 0 or not RegEx.create_from_string("^[A-Za-z0-9+/]*={0,2}$").search(compact):
		fail("Embedded image data contains invalid base64."); return PackedByteArray()
	var bytes := Marshalls.base64_to_raw(compact)
	if bytes.is_empty() or bytes.size() > MAX_BYTES or Marshalls.raw_to_base64(bytes) != compact:
		fail("Embedded image data must use canonical base64 and at most 16 MiB."); return PackedByteArray()
	return bytes
