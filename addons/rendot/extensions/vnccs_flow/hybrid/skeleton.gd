@tool
extends RefCounted
## Rest-space skin matrices, shared by the body, hand charts and garments.
const Fabric = preload("res://addons/rendot/extensions/vnccs_flow/hybrid/fabric.gd")
const X := Vector3.RIGHT
const Y := Vector3.UP
const Z := Vector3.BACK
const PIXELS := 3.2
const HEAD_CENTER := Vector2(2211.2, 1020.8)
const FRAME_CENTER := 966.0
var transforms: Array[Transform3D] = []
var local := {}
var rows := PackedVector4Array()
var anchor := Vector2.ZERO
var span := Vector2(-450, 450)
var roll := 0.0
var collar := Vector3.ZERO
var modes := {}
var rotations := {}
var fabric := Fabric.new()
var warmed := false

func _rotation(bone: Dictionary, frame: int, u: float, values: Dictionary, dressed: bool) -> Basis:
	var keys: PackedVector3Array = bone.frames
	var r := Basis.IDENTITY
	if not keys.is_empty():
		var a := frame * 3
		var b := (frame + 1) % 240 * 3
		r = Basis(keys[a].lerp(keys[b],u),keys[a+1].lerp(keys[b+1],u),keys[a+2].lerp(keys[b+2],u))
	var id: String = bone.id
	if rotations.has(id):
		var deg: Array = rotations[id]
		r = Basis.from_euler(Vector3(deg[0],deg[1],deg[2]) * (PI/180.0))
	if id == "Spine":
		r = Basis(Y, deg_to_rad(values.get("lean",0.0))) * Basis(X, deg_to_rad(values.get("bend",0.0))) * r
		if not dressed: r = Basis(Z, deg_to_rad(values.get("yaw",0.0))) * r
	elif id == "Chest":
		r = Basis(X, deg_to_rad(values.get("bend",0.0)*.45)) * r
	var angle := deg_to_rad(values.get(id,0.0))
	if angle != 0.0:
		var side := 1.0 if id.ends_with(".L") else -1.0
		if id.begins_with("UpperArm") or id.begins_with("Hand"): r = Basis(Y,-side*angle) * r
		elif id.begins_with("Forearm"): r = Basis(X,-angle) * Basis(Y,side*angle*.45) * r
		else: r = Basis(X,-angle if id.begins_with("Thigh") else angle) * r
	return r

func _solve(body: Dictionary, tick: float, values: Dictionary, draw: bool) -> void:
	var frame := floori(tick) % 240
	var u := tick - floorf(tick)
	var dressed := body.has("fabric_data")
	var turn := Transform3D(Basis(Z,deg_to_rad(values.get("yaw",0.0))) if dressed else Basis.IDENTITY,Vector3.ZERO)
	if draw: span = Vector2(-450, 450)
	for i in body.bones.size():
		var bone: Dictionary = body.bones[i]
		var parent := transforms[bone.parent] if bone.parent >= 0 else Transform3D.IDENTITY
		var rotation := _rotation(bone, frame, u, values, dressed)
		var pivot: Vector3 = parent * bone.head
		var r := parent.basis * rotation
		var pose := Transform3D(r, pivot - r * bone.head)
		transforms[i] = pose
		local[bone.id] = pose
		if not draw: continue
		var world := turn * pose
		var tip: float = (world * bone.tail).x
		var margin := 62.0 if bone.id.begins_with("UpperArm") else 38.0
		span.x = minf(span.x, tip - margin)
		span.y = maxf(span.y, tip + margin)
		var m := world.basis
		for k in 3: rows[3*i+k] = Vector4(m.x[k], m.y[k], m.z[k], world.origin[k])
		if bone.id == "HeadPin":
			var pin := turn * pivot
			anchor = Vector2(pin.x,1880.0-pin.z)
			span.x = minf(span.x, pin.x - 280.0)
			span.y = maxf(span.y, pin.x + 280.0)
			roll = atan2(m.z.x,m.z.z)
		elif bone.id == "Chest" and dressed:
			var delta := m * Vector3(0,-96,-78)
			collar = Vector3(delta.x + 78*m.z.x,-delta.z-78,m.x.x-1)

func update(body: Dictionary, seconds: float, delta: float, values: Dictionary) -> void:
	if transforms.is_empty():
		transforms.resize(body.bones.size())
		rows.resize(192)
	if body.has("fabric_data") and (not warmed or delta < 0):
		fabric = Fabric.new()
		var start := int(fposmod(seconds, 8.0) * 60.0)
		for n in 480:
			var frame := (start + n) % 480
			_solve(body, frame*.5, {}, false)
			modes = fabric.update(1.0/60.0, local, body.idle[frame >> 1])
		warmed = true
	_solve(body, seconds*30.0, values, true)
	if body.has("fabric_data") and delta != 0:
		modes = fabric.update(maxf(0,delta),local,values)

func attach(world: Dictionary, shapes: Array, canvas: Vector2) -> void:
	var center := canvas * .5 + Vector2(anchor.x, anchor.y - FRAME_CENTER) * PIXELS
	var t := Transform2D(roll, Vector2.ZERO)
	t.origin = center - t.basis_xform(HEAD_CENTER)
	for shape in shapes:
		if shape.kind != "artMesh": continue
		var original: PackedVector2Array = world[shape.id].points
		var points := t * original
		if not collar.is_zero_approx():
			for i in original.size():
				var v := original[i] - HEAD_CENTER
				var weight := smoothstep(-41.0*PIXELS,91.0*PIXELS,v.y)
				points[i] += weight * Vector2(collar.x*PIXELS + v.x*collar.z, collar.y*PIXELS)
		world[shape.id].points = points
