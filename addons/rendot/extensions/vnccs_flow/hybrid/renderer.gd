@tool
extends "res://addons/rendot/extensions/vnccs_flow/renderer.gd"
## A private 3D world sits between the back hair and the front head meshes.
const Skeleton = preload("res://addons/rendot/extensions/vnccs_flow/hybrid/skeleton.gd")
const Rig = preload("res://addons/rendot/extensions/vnccs_flow/rig.gd")
const BodyShader = preload("res://addons/rendot/extensions/vnccs_flow/hybrid/body.gdshader")
const Cloth = preload("res://addons/rendot/extensions/vnccs_flow/hybrid/cloth.gdshader")
const ClothShadow = preload("res://addons/rendot/extensions/vnccs_flow/hybrid/cloth_shadow.gdshader")
const Contact = preload("res://addons/rendot/extensions/vnccs_flow/hybrid/contact.gdshader")
const HeadMorph = preload("res://addons/rendot/extensions/vnccs_flow/hybrid/head_morph.gdshader")
const HEIGHT := 1995.0
var width := 1440.0
var skeleton := Skeleton.new()
var view := SubViewport.new()
var camera := Camera3D.new()
var surface := Sprite2D.new()
var charts := {}
var materials := {}
var behind_body := []
var contacts := []
var head_material: ShaderMaterial
var data := {}
var canvas := Vector2.ZERO

func build(model: Model) -> void:
	super.build(model)
	canvas = model.canvas
	data = model.body
	if data.layers.has("HeadMorph"):
		var head: Piece = pieces[data.layers.HeadMorph]
		head_material = ShaderMaterial.new()
		head_material.shader = HeadMorph
		head_material.set_shader_parameter("atlas", head.texture)
		head_material.set_shader_parameter("border", float(Model.BORDER))
		if model.sprites.has("HeadFeatures"):
			head_material.set_shader_parameter("features", model.texture("HeadFeatures"))
		head.material = head_material
	for key in ["HairBack", "HoodFacing", "HoodLining"]:
		if data.layers.has(key): behind_body.append(data.layers[key])
	view.own_world_3d = true
	view.transparent_bg = true
	view.msaa_3d = Viewport.MSAA_4X
	view.render_target_update_mode = SubViewport.UPDATE_ONCE
	view.gui_disable_input = true
	add_child(view)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = HEIGHT
	camera.near = 100.0
	camera.far = 2900.0
	camera.position = Vector3(0,1880.0-Skeleton.FRAME_CENTER,1500)
	view.add_child(camera)
	surface.position = canvas*.5
	surface.texture = view.get_texture()
	surface.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	var blend := CanvasItemMaterial.new()
	blend.blend_mode = CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA
	surface.material = blend
	add_child(surface)
	for id in data.textures: charts[id] = model.texture(id)
	var skin := ImageTexture.create_from_image(data.skin_data)
	_part(data.parts[0],skin,BodyShader,1.15)
	_part(data.parts[0],skin,BodyShader,0)
	if data.has("fabric_data"):
		var cloth := ImageTexture.create_from_image(data.fabric_data)
		for i in range(1,data.parts.size()):
			var part: Dictionary = data.parts[i]
			_part(part,cloth,Cloth,0)
			if part.name.ends_with(".back"): continue
			if part.name.begins_with("Drawstring"): _part(part,cloth,ClothShadow,2.9)
			elif part.name.begins_with("Denim") or part.name.begins_with("Jacket") or part.name == "Shirt": _part(part,cloth,ClothShadow,4.0)
	_shadow("Head",.13,Vector2(2,20))
	_shadow("Head",.31,Vector2(1,13))
	_shadow("HoodCollar",.30,Vector2(1,5))
	for key in ["RingletL","RingletR"]: _shadow(key,.24,Vector2(2,4))
	set_notify_transform(true)
	_resize()

func select_parts(model: Model, layers: Dictionary, sprites: Dictionary) -> void:
	if active_layers == layers and active_sprites == sprites: return
	super.select_parts(model, layers, sprites)
	if head_material: head_material.set_shader_parameter("atlas", pieces[data.layers.HeadMorph].texture)

func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED and is_inside_tree() and not data.is_empty(): _resize()

func _part(part: Dictionary, streams: Texture2D, shader: Shader, offset: float) -> void:
	var mesh := MeshInstance3D.new()
	mesh.mesh = part.mesh
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mesh.custom_aabb = AABB(Vector3(-1400,-500,-1400),Vector3(2800,3000,2800))
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("streams",streams)
	mat.set_shader_parameter("first_vertex",part.start)
	mat.set_shader_parameter("art",charts[part.chart])
	mat.set_shader_parameter("detail",charts["hand" if shader == BodyShader else "turnaround"])
	if shader == BodyShader: mat.set_shader_parameter("contour",offset)
	else:
		mat.set_shader_parameter("dark",part.dark)
		mat.set_shader_parameter("shade",offset)
	materials.get_or_add(part.name.trim_suffix(".back"),[]).append(mat)
	mesh.material_override = mat
	view.add_child(mesh)

func _shadow(key: String, strength: float, offset: Vector2) -> void:
	if not data.layers.has(key): return
	var id: String = data.layers[key]
	var shadow := _piece(self, pieces[id].shape)
	var mat := ShaderMaterial.new()
	mat.shader = Contact
	mat.set_shader_parameter("silhouette",view.get_texture())
	mat.set_shader_parameter("offset",offset*Skeleton.PIXELS)
	shadow.material = mat
	contacts.append({"piece": shadow,"id":id,"strength":strength})

## Relative Z also affects the background and other actors on the stage.
## Keep every part at the actor's Z and order only its own children.
func _arrange(order: Array) -> void:
	var stack := []
	for id in order:
		if id in behind_body: stack.append(pieces[id])
	stack.append(surface)
	for record in contacts: stack.append(record.piece)
	for id in order:
		if id not in behind_body: stack.append(pieces[id])
	for i in stack.size():
		if stack[i].get_index() != i: move_child(stack[i], i)

## Reframe only the editor preview. Stage placement belongs to the story.
func fit_preview(area: Vector2) -> void:
	if area.x <= 0 or area.y <= 0: return
	var span := skeleton.span
	var zoom := minf(area.x / (span.y - span.x), area.y / HEIGHT)
	var half := area.x * .5 / zoom
	var center := minf(span.x + half, maxf(0, span.y - half))
	scale = Vector2.ONE * zoom / Skeleton.PIXELS
	position = (area - canvas * scale) * .5 - Vector2(center * zoom, 0)

func _resize() -> void:
	var axes := get_global_transform_with_canvas().get_scale().abs()
	var density := maxf(axes.x,axes.y) * Skeleton.PIXELS
	# Canvas stretch can map a 4K stage to a small game window.
	var stretch := get_viewport().get_final_transform().get_scale().abs()
	density *= minf(1.0, maxf(stretch.x, stretch.y) * 1.5)
	var height := clampi(roundi(HEIGHT*density*.5)*2,1024,4096)
	var size := Vector2i(roundi(height*width/HEIGHT*.5)*2,height)
	if view.size == size: return
	view.size = size
	surface.scale = Vector2.ONE * HEIGHT * Skeleton.PIXELS / size.y
	var extent := Vector2(size)*surface.scale
	var start := surface.position - extent*.5
	for record in contacts: record.piece.material.set_shader_parameter("bounds",Vector4(start.x,start.y,extent.x,extent.y))
	view.render_target_update_mode = SubViewport.UPDATE_ONCE

func update_frame(model: Model, values: Dictionary, seconds: float, delta: float) -> void:
	skeleton.update(data,seconds,delta,values)
	# Grow in steps so an extended hand can cross the original canvas edge
	# without reallocating the viewport on every frame of the motion.
	var required := maxf(-skeleton.span.x, skeleton.span.y) * 2.0
	if required > width: width = ceilf(required / 256.0) * 256.0
	_resize()
	for name in materials:
		for mat: ShaderMaterial in materials[name]:
			mat.set_shader_parameter("rows",skeleton.rows)
			if mat.shader != BodyShader: mat.set_shader_parameter("dynamics",skeleton.modes.get(name,Vector4.ZERO))
	var head := values.duplicate()
	for key in ["ParamBodyAngleX","ParamBodyAngleY","ParamBodyAngleZ","ParamBreath"]: head[key] = 0.0
	var world := Rig.evaluate(model,head)
	skeleton.attach(world,model.shapes,canvas)
	update_geometry(world)
	if head_material:
		var angles := Vector2(values.ParamAngleX, -values.ParamAngleY)
		head_material.set_shader_parameter("angle", angles / 45.0)
		if model.sprites.has("HeadFeatures"):
			_update_face(values)
	for record in contacts:
		var shadow: Piece = record.piece
		var source: Piece = pieces[record.id]
		shadow.visible = source.visible
		shadow.set_sprite(textures[source.shape.layer], source.texture)
		shadow.apply(world[record.id])
		shadow.self_modulate.a *= record.strength
	view.render_target_update_mode = SubViewport.UPDATE_ONCE

func _update_face(values: Dictionary) -> void:
	var gaze := Vector2(values.get("ParamEyeBallX", 0.0), -values.get("ParamEyeBallY", 0.0))
	var lids := Vector4(values.get("ParamEyeROpen", 1.0), values.get("ParamEyeLOpen", 1.0), values.get("ParamEyeRSmile", 0.0), values.get("ParamEyeLSmile", 0.0))
	var mouth := Vector2(values.get("ParamMouthForm", 0.0), values.get("ParamMouthOpenY", 0.0))
	var brow_r := Vector3(values.get("ParamBrowRY", 0.0), values.get("ParamBrowRAngle", 0.0), values.get("ParamBrowRForm", 0.0))
	var brow_l := Vector3(values.get("ParamBrowLY", 0.0), values.get("ParamBrowLAngle", 0.0), values.get("ParamBrowLForm", 0.0))
	head_material.set_shader_parameter("brow_r", brow_r)
	head_material.set_shader_parameter("brow_l", brow_l)
	head_material.set_shader_parameter("cheek", values.get("ParamCheek", 0.0))
	head_material.set_shader_parameter("gaze", gaze)
	head_material.set_shader_parameter("lids", lids)
	head_material.set_shader_parameter("mouth", mouth)
	head_material.set_shader_parameter("animate_face", gaze != Vector2.ZERO or lids != Vector4(1, 1, 0, 0) or mouth != Vector2.ZERO or values.get("ParamCheek", 0.0) > 0.0)
