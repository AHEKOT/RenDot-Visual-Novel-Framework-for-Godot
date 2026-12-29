@tool
extends RefCounted
## Report the axes used by Godot. Standalone TrueType/OpenType files can
## also provide named presets through their fvar and name tables.
const Face = preload("res://addons/rendot/presentation/mapped_font_face.gd")

static func describe(font: Font):
	if font == null: return null
	var coordinates := font.get_supported_variation_list()
	if coordinates.is_empty(): return null
	var axes := {}
	var server := TextServerManager.get_primary_interface()
	for tag in coordinates:
		var limits: Vector3i = coordinates[tag]
		var key := server.tag_to_name(tag)
		var raw := String.chr((tag >> 24) & 255) + String.chr((tag >> 16) & 255) + String.chr((tag >> 8) & 255) + String.chr(tag & 255)
		axes[key] = {"minimum":limits.x, "maximum":limits.y, "default":limits.z, "tag":raw}
	while font is FontVariation: font = font.base_font
	return {"axis":axes, "instance":instances(font.data) if font is FontFile else {}}

static func word(data: PackedByteArray, pos: int) -> int:
	return data[pos] * 256 + data[pos + 1]

static func table(data: PackedByteArray, tag: String) -> PackedByteArray:
	var at := Face.table(data,tag)
	if at < 0: return PackedByteArray()
	var start := word(data,at+8) * 65536 + word(data,at+10)
	var length := word(data,at+12) * 65536 + word(data,at+14)
	if start + length > data.size(): return PackedByteArray()
	return data.slice(start, start + length)

static func instances(data: PackedByteArray) -> Dictionary:
	var vars := table(data,"fvar")
	var names := table(data,"name")
	if vars.size() < 16 or names.size() < 6 or word(vars,0) != 1: return {}
	var offset := word(vars,4) + word(vars,8) * word(vars,10)
	var count := word(vars,12)
	var stride := word(vars,14)
	if stride < 4 or offset + stride * count > vars.size(): return {}
	var records := word(names,2)
	var storage := word(names,4)
	if 6 + records * 12 > names.size(): return {}
	var labels := {}
	for i in records:
		var at := 6 + i * 12
		if word(names, at) not in [0,3]: continue
		var id := word(names, at+6)
		if labels.has(id) and word(names,at+4) != 0x0409: continue
		var start := storage + word(names,at+10)
		var length := word(names,at+8)
		if length == 0 or length % 2 != 0 or start + length > names.size(): continue
		var characters := names.slice(start,start + length)
		characters.bswap16(0,length/2)
		labels[id] = characters.get_string_from_utf16().to_lower()
	var result := {}
	for i in count:
		var id := word(vars,offset + stride * i)
		if labels.has(id): result[labels[id]] = i
	return result
