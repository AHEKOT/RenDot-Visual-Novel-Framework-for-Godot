@tool
extends RefCounted
const Placement = preload("res://addons/rendot/presentation/stage_placement.gd")
const Movie = preload("res://addons/rendot/presentation/movie_view.gd")
const Catalog = preload("res://addons/rendot/runtime/asset_catalog.gd")
const Expr = preload("res://addons/rendot/language/expression_parser.gd")
const Numbers = preload("res://addons/rendot/runtime/json_numbers.gd")

static func texture(name, program: Dictionary, resources, chain: Array = []) -> Texture2D:
	if name == null: return null
	if not name is String or name in chain or chain.size() >= 32: return null
	if program.get("images", {}).has(name):
		if program.images[name].has("embedded_image"):
			if not program.images[name].get("native_ready", false) or not program.images[name].embedded_image.get("geometry", {}).is_empty(): return null
			return preload("res://addons/rendot/presentation/embedded_image.gd").texture(program.images[name].embedded_image, resources)
		if program.images[name].has("composition"):
			return preload("res://addons/rendot/presentation/image_composition.gd").texture({"kind": "reference", "name": name}, program, resources)
		var expression: Dictionary = program.images[name].get("expression", {}) if program.images[name].get("expression") is Dictionary else {}
		if expression.get("type") != "Constant" or not expression.get("value") is String: return null
		return texture(expression.value, program, resources, chain + [name])
	return resources.resource(Expr.constant(name), "texture")

static func visual(descriptor: Dictionary, program: Dictionary, resources, report_missing := Callable()) -> Movie:
	descriptor = descriptor.duplicate(true)
	if not Numbers.restore(descriptor, descriptor.get("integer_paths", [])): return null
	var movie := Movie.new()
	movie.name = "Movie"
	movie.setup(descriptor)
	movie.start_texture = texture(descriptor.get("start_image"), program, resources)
	movie.end_texture = texture(descriptor.get("image"), program, resources)
	var posters := {"start_image": movie.start_texture, "image": movie.end_texture}
	for field in posters:
		var poster = descriptor.get(field)
		if poster == null or posters[field] != null: continue
		if not report_missing.is_valid(): movie.free(); return null
		report_missing.call("movie poster", poster)
	var path := Catalog.resolve(resources.assets, descriptor.play)
	if report_missing.is_valid() and (path.is_empty() or not ResourceLoader.exists(path)):
		report_missing.call("movie", descriptor.play)
		path = ""
	if not path.is_empty(): movie.stream = resources.resource(Expr.constant(descriptor.play), "video")
	if not path.is_empty() and movie.stream == null: movie.free(); return null
	if movie.stream == null and movie.end_texture == null: movie.free(); return null
	for file in descriptor.get("queue", []):
		var clip = resources.resource(Expr.constant(file), "video")
		if not clip is VideoStream:
			if report_missing.is_valid(): report_missing.call("queued movie", file)
			movie.free()
			return null
		movie.queued_streams.append(clip)
	movie.size = movie.movie_size() if movie.stream else Placement.texture_size(movie.end_texture)
	if movie.size.x <= 0 or movie.size.y <= 0: movie.free(); return null
	movie.set_meta("rendot_source_visual", true)
	movie.set_meta("rendot_image_placement", descriptor.geometry.duplicate(true))
	movie.auto_extent = not descriptor.geometry.has("size")
	var design: Array = program.get("design_size", [1280, 720])
	Placement.place(movie, {}, Vector2(design[0], design[1]))
	# Fixed constructor size is baked once; the native rectangle is authoritative.
	var placement: Dictionary = movie.get_meta("rendot_image_placement")
	placement.erase("size")
	if descriptor.geometry.has("nearest"): movie.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST if descriptor.geometry.nearest else CanvasItem.TEXTURE_FILTER_LINEAR
	movie.prepare_poster()
	return movie
