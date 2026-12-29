@tool
extends Node2D
## One transient canvas per instance. All pieces sharing a clipping group
## sample the same transparent viewport, fitted to the moving mask.
const Model = preload("res://addons/rendot/extensions/vnccs_flow/model.gd")
const Multiply = preload("res://addons/rendot/extensions/vnccs_flow/multiply.gdshader")
const Mask = preload("res://addons/rendot/extensions/vnccs_flow/mask.gdshader")

class Piece extends Node2D:
	var shape: Dictionary
	var vertices: PackedVector2Array
	var texture: Texture2D
	var uv: PackedVector2Array

	func set_sprite(original: Texture2D, selected: Texture2D) -> void:
		if texture == selected: return
		texture = selected
		uv = shape.uv
		# UVs refer to the padded original. Keep the drawing aligned even
		# when a new sprite has a different pixel resolution.
		if original.get_size() != selected.get_size():
			uv = uv.duplicate()
			var border := Vector2.ONE * Model.BORDER
			var from_size := original.get_size()
			var to_size := selected.get_size()
			var ratio := (to_size - border * 2) / (from_size - border * 2)
			for i in uv.size(): uv[i] = ((uv[i] * from_size - border) * ratio + border) / to_size
		queue_redraw()

	func _draw() -> void:
		if vertices.is_empty(): return
		RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), shape.indices, vertices,
			PackedColorArray([Color.WHITE]), uv, PackedInt32Array(), PackedFloat32Array(), texture.get_rid())

	func apply(form: Dictionary) -> void:
		vertices = form.points
		self_modulate.a = form.opacity
		queue_redraw()

var pieces := {}
var groups := {}
var textures := {}
var active_layers := {}
var active_sprites := {}

func build(model: Model) -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	texture_repeat = CanvasItem.TEXTURE_REPEAT_DISABLED
	for shape in model.shapes:
		if shape.kind != "artMesh": continue
		if not textures.has(shape.layer): textures[shape.layer] = model.texture(shape.layer)
		pieces[shape.id] = _piece(self, shape)
		pieces[shape.id].visible = model.recipe.get("layers", {}).get(shape.layer, {}).get("visible", true)
	for piece: Piece in pieces.values():
		var shape := piece.shape
		if not shape.masks.is_empty():
			var key := " ".join(shape.masks)
			if not groups.has(key): groups[key] = _mask(shape.masks)
			var group: Dictionary = groups[key]
			var material_key := str(shape.multiply) + str(shape.invert)
			if not group.materials.has(material_key):
				var mat := ShaderMaterial.new()
				mat.shader = Multiply if shape.multiply else Mask
				mat.set_shader_parameter(&"mask_texture", group.view.get_texture())
				mat.set_shader_parameter(&"inverted", shape.invert)
				group.materials[material_key] = mat
			piece.material = group.materials[material_key]
		elif shape.multiply:
			var mat := CanvasItemMaterial.new()
			mat.blend_mode = CanvasItemMaterial.BLEND_MODE_MUL
			piece.material = mat

func _piece(parent: Node, shape: Dictionary) -> Piece:
	var piece := Piece.new()
	piece.shape = shape
	piece.set_sprite(textures[shape.layer], textures[shape.layer])
	parent.add_child(piece)
	return piece

func select_parts(model: Model, layers: Dictionary, sprites: Dictionary) -> void:
	if active_layers == layers and active_sprites == sprites: return
	active_layers = layers
	active_sprites = sprites
	var defaults: Dictionary = model.recipe.get("layers", {})
	for piece: Piece in pieces.values():
		var layer: String = piece.shape.layer
		var sprite: String = sprites.get(layer, layer)
		if not textures.has(sprite): textures[sprite] = model.texture(sprite)
		piece.set_sprite(textures[layer], textures[sprite])
		piece.visible = layers.get(layer, defaults.get(layer, {}).get("visible", true))
	# A clipping mask has its own copy of the same mesh.
	for group in groups.values():
		for id in group.masks:
			var mask: Piece = group.masks[id]
			mask.set_sprite(textures[mask.shape.layer], pieces[id].texture)
			mask.visible = pieces[id].visible
		group.view.render_target_update_mode = SubViewport.UPDATE_ONCE

func _mask(ids: Array) -> Dictionary:
	var view := SubViewport.new()
	view.disable_3d = true
	view.transparent_bg = true
	view.render_target_update_mode = SubViewport.UPDATE_ONCE
	view.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var masks := {}
	var extent := 256
	for id in ids:
		var p: Piece = pieces[id]
		extent = maxi(extent, mini(1024, maxi(p.texture.get_width(), p.texture.get_height())))
		masks[id] = _piece(view, p.shape)
		masks[id].visible = p.visible
	view.size = Vector2i(extent, extent)
	add_child(view)
	return {"view": view, "masks": masks, "materials": {}}

func _arrange(order: Array) -> void:
	for i in order.size():
		var piece: Piece = pieces[order[i]]
		if piece.get_index() != i: move_child(piece, i)

func update_geometry(world: Dictionary) -> void:
	var order := pieces.keys()
	order.sort_custom(func(a, b): return world[a].order < world[b].order)
	_arrange(order)
	for id in order: pieces[id].apply(world[id])
	for group in groups.values():
		var bounds := Rect2()
		for id in group.masks:
			var piece: Piece = group.masks[id]
			piece.apply(world[id])
			var rect := Rect2(piece.vertices[0], Vector2.ZERO)
			for point in piece.vertices: rect = rect.expand(point)
			bounds = bounds.merge(rect) if bounds.has_area() else rect
		bounds = bounds.grow(bounds.size.length() * 0.01 + 1.0)
		var view: SubViewport = group.view
		var factor := Vector2(view.size) / bounds.size
		view.canvas_transform = Transform2D(0.0, factor, 0.0, -bounds.position * factor)
		for mat in group.materials.values():
			mat.set_shader_parameter(&"bounds", Vector4(bounds.position.x, bounds.position.y, bounds.size.x, bounds.size.y))
		view.render_target_update_mode = SubViewport.UPDATE_ONCE

func update_frame(model: Model, values: Dictionary, _seconds: float, _delta: float) -> void:
	update_geometry(preload("res://addons/rendot/extensions/vnccs_flow/rig.gd").evaluate(model, values))
