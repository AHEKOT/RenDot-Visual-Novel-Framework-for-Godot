@tool
extends FontVariation
## A native font whose faces have disjoint Unicode coverage. Only the rules
## and original font references are saved. Rendering uses ordinary FontFiles.
const MappedFace = preload("res://addons/rendot/presentation/mapped_font_face.gd")
const LAST := 0x10ffff
var error := ""
@export var rules: Array[Dictionary] = []:
	set(value):
		rules = value
		error = rebuild()

func _validate_property(property: Dictionary) -> void:
	if property.name in ["base_font", "fallbacks"]: property.usage = PROPERTY_USAGE_NONE

static func code(value) -> int:
	if value is String and value.length() == 1: return value.unicode_at(0)
	if value is int and value >= 0 and value <= LAST and (value < 0xd800 or value > 0xdfff): return value
	return -1

static func face_at(owners: PackedInt32Array, point: int, default_face: int) -> int:
	return owners[point] if point < owners.size() and owners[point] >= 0 else default_face

func rebuild() -> String:
	var faces: Array[FontFile] = []
	var owners := PackedInt32Array()
	var default_face := -1
	var replacements := {}
	for rule in rules:
		var target := code(rule.get("target"))
		if rule.has("target") and target < 0: return "Invalid FontGroup target code point."
		if rule.has("characters"):
			if not rule.characters is Array or target < 0: return "FontGroup.remap requires characters and a target."
			for item in rule.characters:
				var point := code(item)
				if point < 0 or face_at(owners, point, default_face) < 0: return "FontGroup.remap requires characters already covered by a font."
				replacements.get_or_add(point, target)
			continue
		var font := rule.get("font") as FontFile
		if font == null or font.allow_system_fallback: return "FontGroup requires a bundled font file."
		if not faces.has(font): faces.append(font)
		var index := faces.find(font)
		if rule.get("start") == null:
			if default_face < 0: default_face = index
			continue
		var first := code(rule.start)
		var last := code(rule.get("end"))
		if first < 0 or last < first: return "Invalid FontGroup Unicode range."
		if not rule.get("target_increment", false) is bool: return "FontGroup target_increment must be a Boolean."
		var previous := owners.size()
		if last >= previous:
			owners.resize(last + 1)
			for point in range(previous, last + 1): owners[point] = -1
		for point in range(first, last + 1):
			if owners[point] >= 0: continue
			owners[point] = index
			if target < 0: continue
			if code(target) < 0: return "FontGroup target exceeds the Unicode range."
			replacements[point] = target
			if rule.get("target_increment", false): target += 1
	var resolved: Array[Font] = []
	for index in faces.size():
		var face := faces[index]
		var mapping := {}
		var chars := face.get_supported_chars()
		for pos in chars.length():
			var point := chars.unicode_at(pos)
			if replacements.has(point) or face_at(owners, point, default_face) != index: continue
			var glyph := face.get_glyph_index(16, point, 0)
			if glyph != 0: mapping[point] = glyph
		# Ren'Py remaps before it looks up the destination character's face.
		for point in replacements:
			var target: int = replacements[point]
			var destination := face_at(owners, target, default_face)
			if destination < 0: return "No FontGroup face covers remapped character U+%04X." % target
			if destination == index:
				var glyph := face.get_glyph_index(16, target, 0)
				if glyph != 0: mapping[point] = glyph
		if mapping.is_empty(): continue
		if mapping.size() == chars.length() and replacements.is_empty():
			resolved.append(face)
		else:
			var subset := MappedFace.restricted(face, mapping)
			if subset == null: return "FontGroup needs individual TrueType or OpenType files."
			resolved.append(subset)
	if resolved.is_empty():
		var empty := FontFile.new()
		empty.allow_system_fallback = false
		resolved.append(empty)
	base_font = resolved.pop_front()
	fallbacks = resolved
	return ""
