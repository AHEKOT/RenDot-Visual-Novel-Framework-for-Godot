@tool
extends RefCounted
## Build the ComfyUI request for the selected sprite model.
const Client = preload("res://addons/rendot/extensions/vnccs_sprites/comfy_client.gd")
const STANDARD_QI2 := "Qwen Image 2.1 INT8 ConvRot"
const PREFERRED_QI2 := "Qwen Image 2.1 Turbo INT8 ConvRot"
const IDEOGRAM := "Ideogram 4.6 INT8 ConvRot"
const MODELS := {
	STANDARD_QI2: "Qwen Image 2.1",
	PREFERRED_QI2: "Qwen Image 2.1 Turbo",
	IDEOGRAM: "Ideogram 4.6",
}
const QI2_TURBO := "qwen_image_2.1_turbo_int8_convrot.safetensors"
const TRANSPARENT_BACKGROUND := "Transparent image with alpha channel"
const GREEN_BACKGROUND := "Use a solid green background."
const POSE_LORAS := {
	"QI2": "VNCCS Pose Studio QI2",
	"Klein9b": "VNCCS Pose Studio Klein9b",
	"MiniMaxH3": "MiniMax H3 Pose Studio",
}

static func prepare(client: Client, model_name := "", direct := false, adapter := "") -> Dictionary:
	var reply := await client.json("/vnccs/control_center/check" + Client.query({"repo_id": Client.REPO}))
	if reply.has("error"): return reply
	var catalog: Variant = reply.value
	if not catalog is Dictionary or not catalog.get("models") is Array: return {"error": "VNCCS did not return the Control Center model catalog."}
	if model_name == IDEOGRAM:
		var selected := installed_model(catalog.models, "Ideogram4.6", model_name)
		if selected.is_empty(): return {"error": "Install Ideogram 4.6 in VNCCS Control Center (3.4.6 or later)."}
		var magic := ""
		var rgba := false
		for entry in catalog.get("lora", []):
			if not entry is Dictionary or entry.get("status") not in ["installed", "outdated"]: continue
			if entry.get("name") == "Ideogram 4.6 Magic Prompt": magic = relative_file(entry)
			if entry.get("name") == "VNCCS RGBA Ideogram 4.6": rgba = true
		if not rgba or magic.is_empty():
			return {"error": "Install Ideogram 4.6 Magic Prompt and VNCCS RGBA Ideogram 4.6 in Control Center."}
		var files := await client.context_lists()
		if files.has("error"): return files
		for file: String in files.value.get("loras", []):
			if file.replace("\\", "/") == magic:
				return selected.merged({"family": "Ideogram4.6", "magic": file})
		return {"error": "ComfyUI does not list the installed Magic Prompt LoRA. Refresh its model list."}
	if direct:
		var selected := installed_model(catalog.models, "QI2", model_name)
		if selected.is_empty(): return {"error": "Install %s in ComfyUI." % model_name}
		if adapter.is_empty(): return selected.merged({"family": "QI2"})
		for entry in catalog.get("lora", []):
			if not entry is Dictionary or entry.get("status") not in ["installed","outdated"]: continue
			if str(entry.get("name","")).strip_edges().nocasecmp_to(adapter) != 0: continue
			var files := await client.context_lists()
			if files.has("error"): return files
			for file: String in files.value.get("loras", []):
				if file.replace("\\","/") == relative_file(entry):
					return selected.merged({"family":"QI2", "adapter":file})
		return {"error":"Install %s in VNCCS Control Center and refresh the ComfyUI model list." % adapter}
	var schemas := await client.json("/object_info/LoraLoaderModelOnly")
	if schemas.has("error"): return schemas
	var schema: Variant = schemas.value
	var choices: Array = schema.get("LoraLoaderModelOnly", {}).get("input", {}).get("required", {}).get("lora_name", [[]])[0] if schema is Dictionary else []
	var families := ["QI2", "Klein9b", "MiniMaxH3"] if model_name.is_empty() else ["QI2"]
	for family: String in families:
		var model := installed_model(catalog.models, family, model_name)
		if model.is_empty() and not model_name.is_empty():
			return {"error": "Install %s in ComfyUI to generate this batch." % model_name}
		if model.is_empty(): continue
		var pose_lora := ""
		for lora in catalog.get("lora", []):
			if not lora is Dictionary or lora.get("status") not in ["installed", "outdated"] or str(lora.get("name", "")).nocasecmp_to(POSE_LORAS[family]) != 0:
				continue
			for choice: String in choices:
				if choice.replace("\\", "/") == relative_file(lora):
					pose_lora = choice
					break
			if not pose_lora.is_empty(): break
		if pose_lora.is_empty(): continue
		var selected := model.merged({"family": family, "pose_lora": pose_lora})
		if family != "MiniMaxH3": return selected
		for vae in catalog.get("vae", []):
			if vae is Dictionary and kind(vae) == "minimaxh3" and vae.get("status") in ["installed", "outdated"]:
				var role := str(vae.get("vae_role", vae.get("role", ""))).to_lower()
				if role == "audio" or "audio" in str(vae.get("local_path", "")).to_lower():
					return selected.merged({"audio_vae": relative_file(vae)})
	if not model_name.is_empty():
		return {"error": "Install %s in ComfyUI to generate this batch." % POSE_LORAS.QI2}
	return {"error": "Install a VNCCS model and its matching Pose Studio LoRA in Control Center. MiniMax H3 also requires its Audio VAE."}

static func installed_model(models: Array, family: String, model_name := "") -> Dictionary:
	var selected := {}
	var preferred := PREFERRED_QI2 if model_name.is_empty() else model_name
	for item in models:
		if item is Dictionary and item.get("name") is String and item.get("status") in ["installed", "outdated"] and kind(item) == family.to_lower() and str(item.get("type", item.get("Type", "unet"))).to_lower() in ["", "unet"]:
			if item.name == preferred: return item
			if model_name.is_empty() and selected.is_empty(): selected = item
	return selected

static func kind(item: Dictionary) -> String:
	var key := str(item.get("kind", item.get("Kind", ""))).to_lower().replace(" ", "")
	return "minimaxh3" if key == "h3" else key

static func relative_file(item: Dictionary) -> String:
	var path := str(item.get("local_path", "")).replace("\\", "/")
	return path.split("/", false, 2)[2] if path.begins_with("models/") and path.count("/") >= 2 else path.get_file()

static func with_background(prompt: String, family: String) -> String:
	var lines := PackedStringArray()
	for line in prompt.strip_edges().split("\n"):
		if line.strip_edges() not in [TRANSPARENT_BACKGROUND, GREEN_BACKGROUND]:
			lines.append(line)
	lines.append(TRANSPARENT_BACKGROUND if family in ["QI2", "Ideogram4.6"] else GREEN_BACKGROUND)
	return "\n".join(lines)

static func pipeline(model: Dictionary, params: Dictionary) -> Dictionary:
	var family: String = model.family
	var state := {"active_kind": family, "selected_type": "unet", "selected_model": model.name,
		"selected_models": {family + ":unet": model.name}, "selected_types_by_kind": {family: "unet"},
		"model_params": params, "model_params_by_kind": {family: params}}
	return {
		"control": node("VNCCS_ControlCenter", {"repo_id": Client.REPO, "node_state": JSON.stringify(state)}),
		"pipe": node("VNCCS_Pipe", {"pipe": ["control", 0]}),
	}

# LoadImage splits alpha into an inverted mask. The VAE needs the original alpha,
# while Magic Prompt takes RGB composited over white.
static func add_ideogram_reference(graph: Dictionary, file: String, key: String, index: int) -> void:
	graph[key] = node("LoadImage", {"image": file})
	graph[key + "_size"] = node("GetImageSize", {"image": [key, 0]})
	graph[key + "_white"] = node("EmptyImage", {"width": [key + "_size", 0], "height": [key + "_size", 1], "batch_size": 1, "color": 0xffffff})
	graph[key + "_rgb"] = node("ImageCompositeMasked", {"destination": [key, 0], "source": [key + "_white", 0],
		"mask": [key, 1], "x": 0, "y": 0, "resize_source": false})
	graph[key + "_rgba"] = node("JoinImageWithAlpha", {"image": [key, 0], "alpha": [key, 1]})
	graph.magic.inputs["images.image%d" % (index + 1)] = [key + "_rgb", 0]
	graph.latent.inputs["images.image%d" % index] = [key + "_rgba", 0]

static func build_ideogram(model: Dictionary, file: String, prompt: String, seed: int, portrait := "", mannequin := "") -> Dictionary:
	var canvas := "source_size" if mannequin.is_empty() else "mannequin_size"
	var graph := ideogram_sampler(model, prompt, seed, [canvas, 0], [canvas, 1])
	graph["rgba"] = node("VNCCSSnapback", {"image": ["decode", 0], "reference": ["source_rgba", 0],
		"change_threshold": 15, "blur": 8, "feather": 60, "shade_match": true})
	graph["preview"] = node("SaveImage", {"images": ["rgba", 0], "filename_prefix": "ideogram_4_6_image_edit"})
	if not mannequin.is_empty(): add_ideogram_reference(graph, mannequin, "mannequin", 0)
	add_ideogram_reference(graph, file, "source", 0 if mannequin.is_empty() else 1)
	if not portrait.is_empty(): add_ideogram_reference(graph, portrait, "portrait", 1 if mannequin.is_empty() else 2)
	return graph

static func ideogram_sampler(model: Dictionary, prompt: String, seed: int, width: Variant, height: Variant) -> Dictionary:
	# Control Center loads the managed RGBA adapter, encoder and four-channel VAE.
	var graph := pipeline(model, {"steps": 12, "cfg": 1, "sampler": "euler", "scheduler": "ideogram4"})
	graph.merge({
		"writer": node("LoraLoader", {"model": ["pipe", 0], "clip": ["pipe", 1],
			"lora_name": model.magic, "strength_model": 0, "strength_clip": 1}),
		"magic": node("Ideogram46MagicPrompt", {"clip": ["writer", 1], "prompt": prompt, "width": width, "height": height,
			"seed": 42, "max_length": 8192, "temperature": 0.7, "top_k": 20, "top_p": 0.8}),
		"encode": node("CLIPTextEncode", {"clip": ["pipe", 1], "text": ["magic", 0]}),
		"latent": node("ReferenceMultiLatent", {"positive": ["encode", 0], "vae": ["pipe", 2], "resolution": "keep resolution"}),
		"noise": node("RandomNoise", {"noise_seed": seed}),
		"guider": node("BasicGuider", {"model": ["pipe", 0], "conditioning": ["latent", 0]}),
		"sampler": node("KSamplerSelect", {"sampler_name": "euler"}),
		"sigmas": node("Ideogram4Scheduler", {"steps": ["pipe", 6], "width": width, "height": height, "mu": 1.25, "std": 2.25, "alpha": 0.25}),
		"sample": node("SamplerCustomAdvanced", {"noise": ["noise", 0], "guider": ["guider", 0], "sampler": ["sampler", 0],
			"sigmas": ["sigmas", 0], "latent_image": ["latent", 2]}),
		"decode": node("VAEDecode", {"samples": ["sample", 0], "vae": ["pipe", 2]}),
	})
	return graph

static func build(model: Dictionary, file: String, mannequin_file: String, size: Vector2i, megapixels: float, prompt: String, seed: int, portrait := "", square_portrait := false) -> Dictionary:
	var family: String = model.family
	var turbo := family == "QI2" and relative_file(model).get_file() == QI2_TURBO
	var sampler := "res_multistep" if family == "MiniMaxH3" else "euler"
	var steps := 8 if turbo else int({"QI2": 25, "Klein9b": 4, "MiniMaxH3": 20}[family])
	var params := {"steps": steps, "cfg": 3 if family == "QI2" and not turbo else 1, "sampler": sampler, "scheduler": "simple"}
	var graph := pipeline(model, params)
	graph["source"] = node("LoadImage", {"image": file})
	if not portrait.is_empty(): graph["portrait"] = node("LoadImage", {"image": portrait})
	if not mannequin_file.is_empty():
		graph["mannequin"] = node("LoadImage", {"image": mannequin_file})
		graph["pose_lora"] = node("LoraLoaderModelOnly", {"model": ["pipe", 0], "lora_name": model.pose_lora, "strength_model": 1})
	var source := ["source", 0]
	var mannequin := ["mannequin", 0]
	var diffusion := ["pose_lora", 0]
	var clip := ["pipe", 1]
	var vae := ["pipe", 2]
	var samples := ["sample", 0]
	var latent := ["encode", 2]
	match family:
		"QI2":
			var resolution := qi2_resolution(megapixels)
			graph["encode"] = node("TextEncodeQwenImage21", {"clip": clip, "vae": vae, "prompt": prompt, "negative_prompt": "",
				"resolution": resolution, "images.image_1": source})
			if mannequin_file.is_empty():
				diffusion = ["pipe", 0]
			else:
				# A nonzero encoder resolution enlarges every reference. Apply the
				# original grid to the pose alone and keep native sizes for the rest.
				var grid := qi2_grid(size, resolution)
				graph["pose_grid"] = node("ImageScale", {"image": mannequin, "width": grid.x, "height": grid.y,
					"upscale_method": "lanczos", "crop": "disabled"})
				graph.encode.inputs.resolution = 0
				graph.encode.inputs["images.image_1"] = ["pose_grid", 0]
				graph.encode.inputs["images.image_2"] = source
			if not portrait.is_empty():
				graph.encode.inputs["images.image_2" if mannequin_file.is_empty() else "images.image_3"] = ["portrait", 0]
			# VNCCS scales the sampling canvas independently of the encoder's 32-pixel grid.
			if square_portrait:
				graph["latent"] = node("EmptyLatentImage", {"width": resolution, "height": resolution, "batch_size": 1})
			else:
				graph["scale"] = node("ImageScaleToTotalPixels", {"image": source if mannequin_file.is_empty() else mannequin, "megapixels": megapixels, "upscale_method": "nearest-exact", "resolution_steps": 1})
				graph["size"] = node("GetImageSize", {"image": ["scale", 0]})
				graph["latent"] = node("EmptyLatentImage", {"width": ["size", 0], "height": ["size", 1], "batch_size": 1})
			latent = ["latent", 0]
			graph["cache"] = node("QwenImage21Cache", {"model": diffusion, "device": "auto", "dtype": "int8"})
			diffusion = ["cache", 0]
		"Klein9b":
			graph["encode"] = node("VNCCS_Flux_Klein_Encoder", {"clip": clip, "vae": vae, "prompt": prompt,
				"image1": mannequin, "image2": source, "megapixels": megapixels, "upscale_method": "lanczos", "resolution_steps": 1})
			if not portrait.is_empty(): graph.encode.inputs.image3 = ["portrait", 0]
		"MiniMaxH3":
			var scale := sqrt(megapixels * 1048576.0 / (float(size.x) * size.y))
			graph["audio"] = node("VAELoader", {"vae_name": model.audio_vae})
			graph["encode"] = node("MiniMaxH3ReferenceToVideo", {"clip": clip, "vae": vae, "audio_vae": ["audio", 0], "prompt": prompt,
				"width": maxi(32, 32 * roundi(size.x * scale / 32.0)), "height": maxi(32, 32 * roundi(size.y * scale / 32.0)),
				"length": 5, "ref_image_size": "match", "ref_images.ref_image_1": mannequin, "ref_images.ref_image_2": source})
			if not portrait.is_empty(): graph.encode.inputs["ref_images.ref_image_3"] = ["portrait", 0]
			graph["noise"] = node("RandomNoise", {"noise_seed": seed})
			graph["guider"] = node("BasicGuider", {"model": diffusion, "conditioning": ["encode", 0]})
			graph["sampler"] = node("KSamplerSelect", {"sampler_name": sampler})
			graph["sigmas"] = node("BasicScheduler", {"model": diffusion, "steps": ["pipe", 6], "scheduler": "simple", "denoise": 1})
			graph["sample"] = node("SamplerCustomAdvanced", {"noise": ["noise", 0], "guider": ["guider", 0], "sampler": ["sampler", 0],
				"sigmas": ["sigmas", 0], "latent_image": ["encode", 1]})
			graph["video"] = node("LTXVSeparateAVLatent", {"av_latent": samples})
			graph["still"] = node("LatentCut", {"samples": ["video", 0], "dim": "t", "index": 0, "amount": 1})
			samples = ["still", 0]
	if family != "MiniMaxH3":
		graph["sample"] = node("KSampler", {"model": diffusion, "positive": ["encode", 0], "negative": ["encode", 1],
			"seed": seed, "steps": ["pipe", 6], "cfg": ["pipe", 7], "denoise": 1, "sampler_name": sampler, "scheduler": "simple", "latent_image": latent})
	graph["decode"] = node("VAEDecode", {"samples": samples, "vae": vae})
	graph["preview"] = node("PreviewImage", {"images": ["decode", 0]})
	return graph

static func node(class_type: String, inputs: Dictionary) -> Dictionary:
	return {"class_type": class_type, "inputs": inputs}

static func has_transparency(image: Image) -> bool:
	return image.detect_alpha() != Image.ALPHA_NONE and image.get_used_rect().has_area()

static func qi2_resolution(megapixels: float) -> int:
	return 32 * roundi(32.0 * sqrt(megapixels))

static func qi2_grid(size: Vector2i, resolution: int) -> Vector2i:
	var ratio := sqrt(Vector2(size).aspect())
	var cells := resolution / 32.0
	return Vector2i(maxi(1, roundi(cells * ratio)), maxi(1, roundi(cells / ratio))) * 32

# Keep the local pose at camera resolution. Only the inference copy is scaled.
static func prepare_mannequin(image: Image, megapixels: float, ideogram := false) -> Image:
	var size := image.get_size()
	var scale := sqrt(megapixels * 1048576.0 / (float(size.x) * size.y))
	var canvas := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
	canvas.fill(Color.WHITE)
	image.convert(Image.FORMAT_RGBA8)
	canvas.blend_rect(image, Rect2i(Vector2i.ZERO, size), Vector2i.ZERO)
	var step := 32 if ideogram else 1
	canvas.resize(step * roundi(size.x * scale / step), step * roundi(size.y * scale / step), Image.INTERPOLATE_LANCZOS)
	return canvas

static func prepare_reference(image: Image, family: String, megapixels: float = 1.0, frame := Vector2i.ZERO) -> Image:
	image.convert(Image.FORMAT_RGBA8)
	if family == "Ideogram4.6":
		# Fit the entire character into the pose canvas without cropping.
		if frame != Vector2i.ZERO:
			var fit := Vector2(frame) / Vector2(image.get_size())
			var scaled := Vector2i((Vector2(image.get_size()) * minf(fit.x, fit.y)).round()).max(Vector2i.ONE)
			image.resize(scaled.x, scaled.y, Image.INTERPOLATE_LANCZOS)
			var framed := Image.create_empty(frame.x, frame.y, false, Image.FORMAT_RGBA8)
			framed.blit_rect(image, Rect2i(Vector2i.ZERO, scaled), (frame - scaled) / 2)
			return framed
		var scale := sqrt(megapixels * 1048576.0 / (float(image.get_width()) * image.get_height()))
		image.resize(maxi(32, 32 * roundi(image.get_width() * scale / 32)), maxi(32, 32 * roundi(image.get_height() * scale / 32)), Image.INTERPOLATE_LANCZOS)
		return image
	var canvas := Image.create_empty(image.get_width(), image.get_height(), false, Image.FORMAT_RGBA8)
	canvas.fill(Color.WHITE if family == "QI2" else Color.GREEN)
	canvas.blend_rect(image, Rect2i(Vector2i.ZERO, image.get_size()), Vector2i.ZERO)
	if family == "QI2" and frame != Vector2i.ZERO:
		var size := canvas.get_size()
		var limit := qi2_grid(size, qi2_resolution(megapixels))
		var target := size.min(limit)
		if target != size: canvas.resize(target.x, target.y, Image.INTERPOLATE_LANCZOS)
	return canvas

static func cutout(client: Client, file: String) -> Dictionary:
	var reply := await client.json("/object_info/VNCCSChromaKey")
	if reply.has("error"): return reply
	var schema: Variant = reply.value
	var required: Variant = schema.get("VNCCSChromaKey", {}).get("input", {}).get("required") if schema is Dictionary else null
	if not required is Dictionary: return {"error": "Install VNCCS Chroma Key to remove the generated background."}
	var inputs := {"image": ["source", 0]}
	for key in required:
		var spec: Variant = required[key]
		if key != "image" and spec is Array and spec.size() >= 2 and spec[1] is Dictionary and spec[1].has("default"):
			inputs[key] = spec[1].default
	return {"graph": {"source": node("LoadImage", {"image": file}), "cutout": node("VNCCSChromaKey", inputs),
		"preview": node("PreviewImage", {"images": ["cutout", 0]})}}
