@tool
extends RefCounted
## Sequential SeedVR2 processing and immediate sprite replacement.

const Client = preload("res://addons/rendot/extensions/vnccs_sprites/comfy_client.gd")
const Simple = preload("res://addons/rendot/extensions/vnccs_sprites/simple_prompt.gd")
const Batch = preload("res://addons/rendot/extensions/vnccs_sprites/batch.gd")
const Replacement = preload("res://addons/rendot/extensions/vnccs_sprites/sprite_replacement.gd")
const MAX_EDGE := 16384

static func run(client: Client, root: String, paths: Array[String], model: String, vae: String,
		short_edge: int, maximum_edge: int, report: Callable) -> Dictionary:
	var prepared := Replacement.prepare(root, paths)
	if prepared.has("error"): return prepared
	var entries: Array[Dictionary] = prepared.entries
	var total := entries.size()
	var skipped := 0
	for entry in entries:
		if entry.installed:
			skipped += 1
			report.call(entry.path, "installed", null)
	if skipped == total: return {"saved": 0, "skipped": skipped}

	var id := Crypto.new().generate_random_bytes(16).hex_encode()
	var staging := Replacement.staging_prefix(Replacement.UPSCALE) + id
	var backup := Replacement.backup_root(Replacement.UPSCALE).path_join(id)
	if not Replacement.safe_directory(staging) or DirAccess.make_dir_recursive_absolute(staging) != OK:
		return {"error": "Could not create a sprite staging directory."}
	var saved := 0
	var error := ""
	for entry in entries:
		if entry.installed: continue
		error = await upscale(client, entry, staging, backup, model, vae, short_edge, maximum_edge, report)
		if not error.is_empty():
			report.call(entry.path, "failed", null)
			error = "%s: %s" % [entry.path.get_file(), error]
			break
		saved += 1
	for file: String in DirAccess.get_files_at(staging): DirAccess.remove_absolute(staging.path_join(file))
	DirAccess.remove_absolute(staging)
	var result := {"saved": saved, "skipped": skipped}
	if not error.is_empty(): result["error"] = error
	return result

static func upscale(client: Client, entry: Dictionary, staging: String, backup: String,
		model: String, vae: String, short_edge: int, maximum_edge: int, report: Callable) -> String:
	var path: String = entry.path
	await client.get_tree().process_frame
	if not Replacement.safe_directory(path) or FileAccess.get_sha256(path) != entry.original_sha:
		return "The sprite changed before processing."
	var original := Batch.read_source_image(path)
	if original == null: return "Could not decode the sprite."
	var source := original.get_size()
	if mini(source.x, source.y) < 2: return "SeedVR2 requires at least 2 × 2 px."
	var size := target_size(source, short_edge, maximum_edge)
	if maxi(size.x, size.y) > MAX_EDGE:
		return "The target exceeds %d px. Set a smaller maximum edge." % MAX_EDGE
	report.call(path, "uploading", original)
	var uploaded := await client.upload(original)
	if uploaded.has("error"): return uploaded.error
	report.call(path, "upscaling", null)
	var finished := await Replacement.wait_for_outputs(client, graph(uploaded.file, model, vae, size))
	if finished.has("error"): return finished.error
	report.call(path, "downloading", null)
	var result := await Replacement.download_preview(client, finished.outputs, "preview")
	if result.has("error"): return result.error
	var image: Image = result.image
	if image.get_size() != size:
		return "ComfyUI returned %s px, expected %s px." % [image.get_size(), size]
	if original.detect_alpha() != Image.ALPHA_NONE:
		image = restore_alpha(original, image)
	report.call(path, "saving", null)
	await client.get_tree().process_frame
	var output := staging.path_join("sprite." + path.get_extension().to_lower())
	var error := Replacement.install(entry, image, output, backup)
	if error.is_empty(): await report.call(path, "saved", image)
	return error

static func target_size(source: Vector2i, short_edge: int, maximum_edge: int) -> Vector2i:
	var size := Vector2i(short_edge, int(float(short_edge * source.y) / source.x)) if source.x <= source.y \
		else Vector2i(int(float(short_edge * source.x) / source.y), short_edge)
	var longest := maxi(size.x, size.y)
	if maximum_edge > 0 and longest > maximum_edge:
		size = Vector2i(roundi(float(size.x * maximum_edge) / longest), roundi(float(size.y * maximum_edge) / longest))
	# SeedVR2 post-processing trims odd dimensions.
	return (size - size % Vector2i(2, 2)).max(Vector2i(2, 2))

static func graph(file: String, model: String, vae: String, size: Vector2i) -> Dictionary:
	return {
		"source": Simple.node("LoadImage", {"image": file}),
		"model": Simple.node("UNETLoader", {"unet_name": model, "weight_dtype": "default"}),
		"vae": Simple.node("VAELoader", {"vae_name": vae}),
		"resize": Simple.node("ImageScale", {"image": ["source", 0], "upscale_method": "bicubic",
			"width": size.x, "height": size.y, "crop": "disabled"}),
		"preprocess": Simple.node("SeedVR2Preprocess", {"resized_images": ["resize", 0]}),
		"encode": Simple.node("VAEEncodeTiled", {"pixels": ["preprocess", 0], "vae": ["vae", 0],
			"tile_size": 1024, "overlap": 128, "temporal_size": 64, "temporal_overlap": 8}),
		"conditioning": Simple.node("SeedVR2Conditioning", {"model": ["model", 0], "vae_conditioning": ["encode", 0]}),
		"sample": Simple.node("KSampler", {"model": ["model", 0], "positive": ["conditioning", 0], "negative": ["conditioning", 1],
			"latent_image": ["encode", 0], "seed": 42, "steps": 1, "cfg": 1.0, "sampler_name": "euler", "scheduler": "simple", "denoise": 1.0}),
		"decode": Simple.node("VAEDecodeTiled", {"samples": ["sample", 0], "vae": ["vae", 0],
			"tile_size": 1024, "overlap": 128, "temporal_size": 64, "temporal_overlap": 8}),
		"postprocess": Simple.node("SeedVR2PostProcessing", {"images": ["decode", 0],
			"original_resized_images": ["resize", 0], "color_correction_method": "lab"}),
		"preview": Simple.node("PreviewImage", {"images": ["postprocess", 0]}),
	}

static func restore_alpha(source: Image, result: Image) -> Image:
	source.convert(Image.FORMAT_RGBA8)
	source.resize(result.get_width(), result.get_height(), Image.INTERPOLATE_BILINEAR)
	result.convert(Image.FORMAT_RGBA8)
	var color := result.get_data()
	var alpha := source.get_data()
	for offset in range(3, color.size(), 4): color[offset] = alpha[offset]
	return Image.create_from_data(result.get_width(), result.get_height(), false, Image.FORMAT_RGBA8, color)
