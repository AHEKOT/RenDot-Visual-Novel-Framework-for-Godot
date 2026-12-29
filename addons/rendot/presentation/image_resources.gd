extends RefCounted
## Resource access for native displayables constructed from image definitions.
const Catalog = preload("res://addons/rendot/runtime/asset_catalog.gd")
var assets: Dictionary
var loaded_resources: Dictionary = {}
var fetch_texture: Callable

func resource(expression: Dictionary, expected: String) -> Resource:
	if expression.get("type") != "Constant" or not expression.get("value") is String: return null
	var path := Catalog.resolve(assets, expression.value)
	if path.is_empty(): return null
	if expected == "texture": return fetch_texture.call(path) as Texture2D
	return ResourceLoader.load(path, "VideoStream") as VideoStream
