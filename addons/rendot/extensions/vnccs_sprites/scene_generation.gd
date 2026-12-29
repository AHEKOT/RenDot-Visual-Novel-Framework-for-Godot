@tool
extends RefCounted
const Simple = preload("simple_prompt.gd")
const Batch = preload("batch.gd")
const Client = preload("comfy_client.gd")
const Output = preload("sprite_replacement.gd")
const QI2_REFERENCE_MP := 4.0

static func generate(client: Client, model_name: String, mp: float, staged: Image, cast: Array, prompt: String, extra: Array) -> Dictionary:
	# Reserve time for the last queue check, image download and MCP response.
	var deadline := Time.get_ticks_msec() + 12 * 60 * 1000
	if cast.is_empty(): return {"error":"Add a character to the scene."}
	var model := await Simple.prepare(client, model_name)
	if model.has("error"): return model
	var ideogram: bool = model.family == "Ideogram4.6"
	var frame_size := staged.get_size()
	var size := Simple.qi2_grid(frame_size, Simple.qi2_resolution(mp))
	# Qwen attends to all images together. Keep the camera at output resolution
	# and share a separate pixel budget across the cast and prop references.
	var reference_mp := mp if ideogram else minf(mp, QI2_REFERENCE_MP / (cast.size() + extra.size()))
	staged.convert(Image.FORMAT_RGB8)
	if staged.get_size() != size: staged.resize(size.x, size.y, Image.INTERPOLATE_LANCZOS)
	var shot := await client.upload(staged)
	if shot.has("error"): return shot
	var files := PackedStringArray([shot.file])
	for item: Dictionary in cast + extra:
		var image := Batch.read_source_image(item.file)
		if not image or image.is_empty(): return {"error":"Cannot read the reference for " + item.get("tag","image%d" % (files.size() + 1))}
		var upload := await client.upload(Simple.prepare_reference(image, model.family, reference_mp, size))
		if upload.has("error"): return upload
		files.append(upload.file)
	var graph: Dictionary
	if ideogram:
		graph = Simple.ideogram_sampler(model, prompt, randi(), size.x, size.y)
		for i in files.size(): Simple.add_ideogram_reference(graph, files[i], "frame%d" % i, i)
		graph["preview"] = Simple.node("PreviewImage", {"images":["decode",0]})
	else:
		# Pose Studio takes the first character as source and the staged shot as the pose.
		graph = Simple.build(model, files[1], files[0], frame_size, mp, prompt, randi())
		graph.cache.inputs.device = "cpu"
		for i in range(2, files.size()):
			var key := "frame%d" % i
			graph[key] = Simple.node("LoadImage", {"image":files[i]})
			graph.encode.inputs["images.image_%d" % (i + 1)] = [key,0]
	var reply := await Output.wait_for_outputs(client, graph, deadline)
	if reply.has("error"): return reply
	return await Output.download_preview(client, reply.outputs, "preview")
