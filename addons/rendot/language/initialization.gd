@tool
extends RefCounted
## Stable initialization provenance after declarations move into catalog files.
const Document = preload("res://addons/rendot/language/source_document.gd")

static func origins(originals: Dictionary, sources: Dictionary, source_map: Array, line_maps := {}) -> Dictionary:
	var original_blocks := {}
	var candidates := {}
	for span in source_map:
		var original: String = span.source
		if not original_blocks.has(original):
			if not originals.has(original): continue
			var blocks := {}
			var offset := 0
			for block in Document.blocks(originals[original]):
				var found := RegEx.create_from_string("^init offset\\s*=\\s*(-?\\d+)\\s*$").search(block.header)
				if found: offset = int(found.get_string(1))
				blocks[int(block.line)] = {"header": block.header, "offset": offset}
			original_blocks[original] = blocks
		var block: Dictionary = original_blocks[original].get(int(span.get("owner", span.line)), {})
		if block.is_empty() or block.header.is_empty(): continue
		var target := Document.import_key(span.target)
		candidates.get_or_add(target, {})[int(span.target_line)] = {"file": original, "line": int(span.line), "offset": block.offset}
	var result := {}
	for target in sources:
		var locations := {}
		for block in Document.blocks(sources[target]):
			var origin: Dictionary = candidates.get(target, {}).get(int(block.line), {})
			if not origin.is_empty(): locations[int(block.line)] = origin
		result[target] = locations
	# Expanded statements may generate several native commands at the same source line.
	for span in source_map:
		if not line_maps.has(span.source): continue
		var locations: Dictionary = result.get(Document.import_key(span.target), {})
		if not locations.has(span.target_line): continue
		for i in range(1, span.line_count):
			var line: int = line_maps[span.source].get(span.expanded + i, span.expanded + i)
			if line != span.line + i:
				locations[span.target_line + i] = {"file": span.source, "line": line, "offset": locations[span.target_line].offset}
	return result

static func earlier(a: Dictionary, b: Dictionary) -> bool:
	if a.priority != b.priority: return a.priority < b.priority
	if a.origin.file != b.origin.file: return a.origin.file < b.origin.file
	if a.origin.line != b.origin.line: return a.origin.line < b.origin.line
	return a.sequence < b.sequence
