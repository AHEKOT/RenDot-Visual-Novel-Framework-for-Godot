@tool
extends RefCounted
## Give a transient FontFile only the Unicode entries selected for this face.
## TextServer still owns shaping, metrics, OpenType features and rasterization.

static func table(data: PackedByteArray, tag: String) -> int:
	if data.size() < 12: return -1
	var count := data[4] * 256 + data[5]
	if 12 + 16 * count > data.size(): return -1
	for pos in range(12, 12 + 16 * count, 16):
		if data.slice(pos, pos + 4).get_string_from_ascii() == tag: return pos
	return -1

static func put(data: PackedByteArray, where: int, value: int) -> void:
	data.encode_u32(where, value & 0xffffffff)
	data.bswap32(where, 1)

static func sum32(data: PackedByteArray) -> int:
	var copy := data.duplicate()
	copy.bswap32(0, copy.size() / 4)
	var result := 0
	for word in copy.to_int32_array(): result += word
	return result & 0xffffffff

static func restricted(original: FontFile, mapping: Dictionary) -> FontFile:
	var data := original.data.duplicate()
	if data.size() < 12 or data.slice(0, 4).hex_encode() not in ["00010000", "4f54544f", "74727565"]: return null
	var cmap := table(data, "cmap")
	var header := table(data, "head")
	if cmap < 0 or header < 0: return null
	var offset := data.slice(header + 8, header + 12)
	offset.bswap32(0, 1)
	var head := offset.decode_u32(0)
	if head + 12 > data.size(): return null
	# A format 12 character map covers both BMP and supplementary code points.
	# Compress consecutive glyphs into runs, each stored as (first, last, glyph).
	var keys := mapping.keys()
	keys.sort()
	var words := PackedInt32Array([1, 0x0003000a, 12, 0x000c0000, 0, 0, 0])
	var previous := -1
	for code: int in keys:
		var glyph: int = mapping[code]
		if words.size() > 7 and code == words[-2] + 1 and glyph == previous + 1:
			words[-2] = code
		else:
			words.append(code)
			words.append(code)
			words.append(glyph)
		previous = glyph
	words[4] = words.size() * 4 - 12
	words[6] = (words.size() - 7) / 3
	var bytes := words.to_byte_array()
	bytes.bswap32(0, words.size())
	data.resize((data.size() + 3) & ~3)
	put(data, cmap + 4, sum32(bytes))
	put(data, cmap + 8, data.size())
	put(data, cmap + 12, bytes.size())
	data.append_array(bytes)
	put(data, head + 8, 0)
	put(data, head + 8, 0xb1b0afba - sum32(data))
	var result := FontFile.new()
	result.allow_system_fallback = false
	result.data = data
	for setting in ["generate_mipmaps", "disable_embedded_bitmaps", "antialiasing", "subpixel_positioning", "keep_rounding_remainders", "multichannel_signed_distance_field", "msdf_pixel_range", "msdf_size", "force_autohinter", "hinting", "opentype_feature_overrides", "oversampling"]:
		result.set(setting, original.get(setting))
	return result
