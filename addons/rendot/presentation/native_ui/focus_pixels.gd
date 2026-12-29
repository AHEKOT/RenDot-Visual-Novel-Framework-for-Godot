@tool
extends RefCounted
## Sample native artwork in local canvas coordinates. A BitMap is reused until
## the texture changes, including when the pointer crosses a stretched patch.
const Intrinsic = preload("res://addons/rendot/presentation/native_ui/intrinsic_texture_box.gd")
const Foreground = preload("res://addons/rendot/presentation/native_ui/foreground.gd")
var masks := {}

func texture_hit(texture: Texture2D, point: Vector2) -> bool:
	if texture == null or not Rect2(Vector2.ZERO, texture.get_size()).has_point(point): return false
	if not masks.has(texture):
		var image := texture.get_image()
		if image == null or image.is_empty(): return false
		if image.is_compressed() and image.decompress() != OK: return false
		var bits := BitMap.new()
		bits.create_from_image_alpha(image, 0.0)
		masks[texture] = bits
		texture.changed.connect(invalidate.bind(texture), CONNECT_ONE_SHOT)
	var mask: BitMap = masks[texture]
	return mask.get_bitv(Vector2i(point / texture.get_size() * Vector2(mask.get_size())))

func invalidate(texture: Texture2D) -> void:
	masks.erase(texture)

static func patch_coordinate(at: float, extent: float, source: float, start: float, end: float, mode: int) -> float:
	if at < start: return at
	if at >= extent - end: return source + at - extent
	var tile := source - start - end
	var span := extent - start - end
	if tile <= 0 or span <= 0: return -1
	if mode == StyleBoxTexture.AXIS_STRETCH_MODE_TILE: return start + fposmod(at - start, tile)
	var repeats := maxf(1, roundf(span / tile)) if mode == StyleBoxTexture.AXIS_STRETCH_MODE_TILE_FIT else 1.0
	return start + fposmod((at - start) * repeats / span, 1.0) * tile

func patch_hit(box, extent: Vector2, point: Vector2) -> bool:
	if box.texture == null: return false
	var source: Rect2 = box.region_rect
	if not source.has_area(): source = Rect2(Vector2.ZERO, box.texture.get_size())
	var center := true
	for axis in 2:
		var start: float = box.get_texture_margin(axis) if box is StyleBoxTexture else box.get_patch_margin(axis)
		var end: float = box.get_texture_margin(axis + 2) if box is StyleBoxTexture else box.get_patch_margin(axis + 2)
		var mode: int = box.axis_stretch_horizontal if axis == 0 else box.axis_stretch_vertical
		if point[axis] < start or point[axis] >= extent[axis] - end: center = false
		point[axis] = patch_coordinate(point[axis], extent[axis], source.size[axis], start, end, mode)
	return (box.draw_center or not center) and texture_hit(box.texture, source.position + point)

func box_hit(box: StyleBox, extent: Vector2, point: Vector2) -> bool:
	if box == null or box is StyleBoxEmpty or not Rect2(Vector2.ZERO, extent).has_point(point): return false
	if box is Intrinsic: return texture_hit(box.texture, point)
	if box is StyleBoxTexture: return box.modulate_color.a > 0 and patch_hit(box, extent, point)
	if box is StyleBoxFlat:
		var right := point.x >= extent.x * 0.5
		var bottom := point.y >= extent.y * 0.5
		var corner := (CORNER_BOTTOM_RIGHT if right else CORNER_BOTTOM_LEFT) if bottom else (CORNER_TOP_RIGHT if right else CORNER_TOP_LEFT)
		var radius := minf(box.get_corner_radius(corner), minf(extent.x, extent.y) * 0.5)
		var edge := point.min(extent - point)
		if edge.x < radius and edge.y < radius and edge.distance_to(Vector2.ONE * radius) > radius: return false
		if box.border_color.a > 0 and (edge.x < box.get_border_width(SIDE_RIGHT if right else SIDE_LEFT) or edge.y < box.get_border_width(SIDE_BOTTOM if bottom else SIDE_TOP)): return true
		return box.draw_center and box.bg_color.a > 0
	return box.test_mask(point, Rect2(Vector2.ZERO, extent))

func children_hit(parent: Control, point: Vector2) -> bool:
	for child in parent.get_children():
		if not child is Control or not child.visible or child.modulate.a == 0 or child.is_set_as_top_level(): continue
		var transform: Transform2D = child.get_transform()
		if transform.determinant() == 0: continue
		var at := transform.affine_inverse() * point
		var inside := Rect2(Vector2.ZERO, child.size).has_point(at)
		if not inside and child.clip_contents: continue
		if inside and child.self_modulate.a > 0:
			if child is TextureRect and child.texture != null:
				var extent: Vector2 = child.texture.get_size() if child.stretch_mode == TextureRect.STRETCH_KEEP else child.size
				if texture_hit(child.texture, at / extent * child.texture.get_size()): return true
			elif child is ColorRect and child.color.a > 0: return true
			elif child is NinePatchRect and patch_hit(child, child.size, at): return true
			elif child is Foreground:
				if box_hit(child.state_boxes.get(child.current_state, child.state_boxes.get("normal")), child.size, at): return true
			elif child is RichTextLabel:
				if text_hit(child.get_parsed_text(), child.get_theme_font("normal_font"), child.get_theme_font_size("normal_font_size"), child.horizontal_alignment, child.size, at, false): return true
			elif child.get("draw_panel") == true and box_hit(child.get_theme_stylebox("panel"), child.size, at): return true
		if children_hit(child, at): return true
	return false

func caption_hit(button: Button, box: StyleBox, state: String, point: Vector2) -> bool:
	var color := "font_color" if state == "normal" else "font_" + state + "_color"
	if button.get_theme_color(color).a == 0: return false
	return text_hit(button.text, button.get_theme_font("font"), button.get_theme_font_size("font_size"), button.alignment, button.size - box.get_minimum_size(), point - box.get_offset(), true)

static func text_hit(text: String, font: Font, size: int, align: int, extent: Vector2, point: Vector2, centered: bool) -> bool:
	var line := TextLine.new()
	line.add_string(text, font, size)
	var extra := extent - line.get_size()
	var cursor := Vector2(extra.x if align == HORIZONTAL_ALIGNMENT_RIGHT else extra.x * 0.5 if align == HORIZONTAL_ALIGNMENT_CENTER else 0.0, extra.y * 0.5 if centered else 0.0).floor()
	cursor.y += line.get_line_ascent()
	var server := TextServerManager.get_primary_interface()
	for glyph in server.shaped_text_get_glyphs(line.get_rid()):
		var rid: RID = glyph.font_rid
		if not rid.is_valid(): cursor.x += glyph.advance * glyph.repeat; continue
		var scale := Vector2i(glyph.font_size, 0)
		var offset := server.font_get_glyph_offset(rid, scale, glyph.index)
		var dimensions := server.font_get_glyph_size(rid, scale, glyph.index)
		for repeat in glyph.repeat:
			var local: Vector2 = point - cursor - glyph.offset - offset
			cursor.x += glyph.advance
			if not Rect2(Vector2.ZERO, dimensions).has_point(local): continue
			var index := server.font_get_glyph_texture_idx(rid, scale, glyph.index)
			if index < 0: continue
			var atlas := server.font_get_texture_image(rid, scale, index)
			if atlas == null: continue
			var uv := server.font_get_glyph_uv_rect(rid, scale, glyph.index)
			if atlas.get_pixelv(Vector2i(uv.position + local / dimensions * uv.size)).a > 0: return true
	return false
