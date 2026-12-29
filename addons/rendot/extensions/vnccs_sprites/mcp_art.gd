@tool
extends RefCounted
## Common wire format for VNCCS image review. Paths come only from editor-owned indexes.
const Batch = preload("batch.gd")
const STRING := {"type": "string", "minLength": 1}
const INDEX := {"type": "integer", "minimum": 0}
const IDS := {"type": "array", "items": STRING, "uniqueItems": true, "minItems": 1,
	"description": "Exact accepted IDs to publish. Other pending images stay in the editor."}

static func page(items: Array, offset: int, size := Batch.PAGE_SIZE) -> Dictionary:
	var end := offset + size
	return {"total": items.size(), "items": items.slice(offset, end), "next_offset": end if end < items.size() else null}

static func preview(id: String, path: String, source: String) -> Dictionary:
	if path.is_empty() or not FileAccess.file_exists(path): return {"error": "No %s image for %s." % [source, id]}
	var image := Batch.read_source_image(path)
	if image == null or image.is_empty(): return {"error": "Cannot read the requested preview."}
	var size := image.get_size()
	var ratio := 1280.0 / maxi(size.x, size.y)
	if ratio < 1.0:
		image.resize(maxi(1, roundi(size.x * ratio)), maxi(1, roundi(size.y * ratio)), Image.INTERPOLATE_LANCZOS)
	var result := {"id": id, "source": source, "width": size.x, "height": size.y, "image_png": image.save_png_to_buffer()}
	if source == "result": result.review_id = review_id(id, path)
	return result

static func review_id(id: String, path: String) -> String:
	if path.is_empty() or not FileAccess.file_exists(path): return ""
	return (id + "\n" + FileAccess.get_sha256(path)).sha256_text()

static func valid_ids(ids: Variant, accepted: Array) -> bool:
	if not ids is Array or ids.is_empty(): return false
	var seen := {}
	for id in ids:
		if not id is String or not id in accepted or seen.has(id): return false
		seen[id] = true
	return true
