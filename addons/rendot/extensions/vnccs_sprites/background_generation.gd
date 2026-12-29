@tool
extends RefCounted
## Generate the scene once. Each edit uses the same full, uncropped base.
const Client = preload("comfy_client.gd")
const Simple = preload("simple_prompt.gd")
const Replacement = preload("sprite_replacement.gd")
const ENHANCER := "res://addons/rendot/extensions/vnccs_sprites/background_previews/background_prompt_enhancer_system.txt"
const EDIT_ENHANCER := """Write one concise English instruction for editing the supplied background.
Translate the requested changes and describe how they affect the visible light, colors, shadows and weather.
Preserve the requested time and every explicit detail. Keep the same scene, composition, viewpoint, architecture and objects.
Return only the edit instruction, without commentary, headings or markup."""

static func scene_prompt(scene: Dictionary) -> String:
	var parts := PackedStringArray()
	parts.append("Style: " + (scene.style if not scene.style.is_empty() else "As described"))
	parts.append("Time: As described in the scene")
	parts.append("Interior/Exterior: " + scene.location)
	parts.append("Scene description: " + scene.description)
	for key in ["front", "back", "left", "right"]:
		if not scene[key].is_empty(): parts.append(key.capitalize() + ": " + scene[key])
	return "\n".join(parts)

static func scene_constraints(design: Vector2i) -> String:
	return "Composition aspect ratio: %d:%d. Background only, no people or characters, no text or logos, no watermark, no border, no collage." % [design.x, design.y]

static func variant_prompt(card: Dictionary) -> String:
	var changes := PackedStringArray()
	if not card.time.is_empty(): changes.append("time of day to " + card.time)
	if not card.weather.is_empty(): changes.append("weather to " + card.weather)
	var prompt := "Change " + ", ".join(changes) + ". " if not changes.is_empty() else ""
	if not card.details.is_empty(): prompt += card.details + " "
	return prompt + "Preserve the scene, viewpoint, framing, composition, architecture and objects."

static func render(client: Client, model: Dictionary, size: Vector2i, prompt: String, negative: String, file := "", suffix := "") -> Dictionary:
	var graph: Dictionary
	if model.family == "Ideogram4.6":
		if not suffix.is_empty(): prompt += "\n" + suffix
		if not negative.is_empty(): prompt += "\nAvoid: " + negative
		graph = Simple.ideogram_sampler(model, prompt, randi(), size.x, size.y)
		if file.is_empty():
			graph.latent = Simple.node("EmptyFlux2LatentImage", {"width": size.x, "height": size.y, "batch_size": 1})
			graph.guider.inputs.conditioning = ["encode", 0]
			graph.sample.inputs.latent_image = ["latent", 0]
		else:
			Simple.add_ideogram_reference(graph, file, "source", 0)
	else:
		var turbo := Simple.relative_file(model).get_file() == Simple.QI2_TURBO
		graph = Simple.pipeline(model, {"steps": 8 if turbo else 25, "cfg": 1 if turbo else 3, "sampler": "euler", "scheduler": "simple"})
		var system := FileAccess.get_file_as_string(ENHANCER).strip_edges() if file.is_empty() else EDIT_ENHANCER
		if system.is_empty(): return {"error": "Cannot load the background prompt enhancer."}
		graph["enhance"] = Simple.node("TextGenerate", {"clip": ["pipe", 1], "prompt": prompt, "system_prompt": system,
			"max_length": 2048, "sampling_mode": "on", "sampling_mode.temperature": 0.7, "sampling_mode.top_k": 64,
			"sampling_mode.top_p": 0.95, "sampling_mode.min_p": 0.05, "sampling_mode.repetition_penalty": 1.05,
			"sampling_mode.seed": 0, "thinking": false, "use_default_template": true, "mtp": "auto"})
		graph["prompt"] = Simple.node("StringConcatenate", {"string_a": ["enhance", 0], "string_b": suffix, "delimiter": " "})
		graph["encode"] = Simple.node("TextEncodeQwenImage21", {"clip": ["pipe", 1], "vae": ["pipe", 2],
			"prompt": ["prompt", 0], "negative_prompt": negative, "resolution": 0})
		if not file.is_empty():
			graph["source"] = Simple.node("LoadImage", {"image": file})
			graph.encode.inputs["images.image_1"] = ["source", 0]
		graph["latent"] = Simple.node("EmptyLatentImage", {"width": size.x, "height": size.y, "batch_size": 1})
		graph["cache"] = Simple.node("QwenImage21Cache", {"model": ["pipe", 0], "device": "auto", "dtype": "int8"})
		graph["sample"] = Simple.node("KSampler", {"model": ["cache", 0], "positive": ["encode", 0], "negative": ["encode", 1],
			"seed": randi(), "steps": ["pipe", 6], "cfg": ["pipe", 7], "denoise": 1, "sampler_name": "euler",
			"scheduler": "simple", "latent_image": ["latent", 0]})
		graph["decode"] = Simple.node("VAEDecode", {"samples": ["sample", 0], "vae": ["pipe", 2]})
	graph["preview"] = Simple.node("PreviewImage", {"images": ["decode", 0]})
	var reply := await Replacement.wait_for_outputs(client, graph)
	if reply.has("error"): return reply
	return await Replacement.download_preview(client, reply.outputs, "preview")

static func generate(client: Client, model_name: String, mp: float, design: Vector2i, scene: Dictionary, variants: Dictionary,
		source: Image, progress: Callable) -> Dictionary:
	var model := await Simple.prepare(client, model_name, true)
	if model.has("error"): return model
	var size := Simple.qi2_grid(design if source == null else source.get_size(), Simple.qi2_resolution(mp))
	var results := {}
	if source == null:
		progress.call("")
		var reply := await render(client, model, size, scene_prompt(scene), scene.negative, "", scene_constraints(design))
		if reply.has("error"): return reply
		source = reply.image
		results[""] = source
	if not variants.is_empty():
		var copy := source.duplicate() as Image
		if copy.get_size() != size: copy.resize(size.x, size.y, Image.INTERPOLATE_LANCZOS)
		var uploaded := await client.upload(copy)
		if uploaded.has("error"): return uploaded
		for tag: String in variants:
			progress.call(tag)
			var reply := await render(client, model, size, variant_prompt(variants[tag]), "", uploaded.file)
			if reply.has("error"): return reply
			results[tag] = reply.image
	return {"images": results}
