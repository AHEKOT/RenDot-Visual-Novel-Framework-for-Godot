@tool
extends RefCounted
## Modal springs in bind space. Rigid camera turns must not accelerate cloth.
var springs := {}
var previous := {}
var dt := 0.0

func _accel(id: String, pos: Vector3, limit: float) -> Vector3:
	var before: Array = previous.get(id, [pos, Vector3.ZERO])
	var velocity: Vector3 = ((pos - before[0]) / dt).clampf(-limit, limit)
	previous[id] = [pos, velocity]
	return ((velocity - before[1]) / dt).clampf(-limit * 13.0, limit * 13.0)

func _spring(id: String, target: float, freq: float, loss: float, kick := 0.0, limit := 1.25) -> float:
	var s: Vector2 = springs.get(id, Vector2(target, 0))
	var steps := ceili(dt * 120.0)
	var h := dt / steps
	var speed := freq * limit * 1.65
	for i in steps:
		s.y += (freq * freq * (target - s.x) + kick - 2 * loss * freq * s.y) * h
		s.y = clampf(s.y, -speed, speed)
		s.x = clampf(s.x + s.y * h, -limit, limit)
	springs[id] = s
	return s.x

func update(delta: float, bones: Dictionary, values: Dictionary) -> Dictionary:
	dt = clampf(delta, 0.002, 0.067)
	var chest: Transform3D = bones.Chest
	var breath := float(values.get("ParamBreath",0.0)) - 0.42
	var tilt := chest.basis.z.x
	var twist := chest.basis.x.y
	var center := chest * Vector3(0,-95,1330)
	var load_v := _accel("spine", center, 450)
	var swing := float(values.get("ParamJacketSwing",0.0))
	var opening := float(values.get("ParamJacketOpen",0.0))
	var shirt := Vector4(_spring("cotton",.61*swing-.7*tilt,10,.68,-load_v.x*.016),
		_spring("air",breath,12,.72,-load_v.y*.012),0,0)
	var modes := {}
	for side in ["L","R"]:
		var b := "." + str(side)
		var dir := 1.0 if side == "L" else -1.0
		var a := _accel("cord"+b, chest * Vector3(dir*83,-85,1475),620)
		var wrist: Vector3 = bones["Forearm"+b] * Vector3(dir*268,-17,1082)
		var w := _accel("wrist"+b, wrist,830)
		var f := _accel("feet"+b, bones["Foot"+b] * Vector3(dir*91,-37,105),910)
		var thigh: float = bones["Thigh"+b].basis.z.y
		var shin: float = bones["Shin"+b].basis.z.y
		var arm: float = bones["UpperArm"+b].basis.z.x
		var pull := clampf((dir*(wrist.x-center.x)-275.0)/350.0,-.15,.65)
		var gust := _spring("hem"+b,.94*swing+.66*tilt-.32*twist+arm*.3,6.85 if dir>0 else 7.36,.48,-.007*load_v.x-.002*w.x,.98)
		var gap := _spring("open"+b,.83*opening+.3*breath+.54*pull+.5*absf(thigh),8.8,.64,-load_v.y*.004+dir*w.x*.0018,.97)
		var gather := _spring("waist"+b,.75*dir*gust+.45*opening+.33*pull,10,.49,load_v.z*.011)
		var contact := clampf((thigh-.045)*1.45,0,1)
		modes["Jacket"+b] = Vector4(gust,gap,gather,contact)
		shirt[2 if dir>0 else 3] = contact
		var phi := _spring("tether"+b,tilt+.016*dir*breath+.023*swing,8.58,.275,-a.x/132.0,.195)
		var tip := _spring("tip"+b,phi,12.54,.31,-a.x/340.0,.216)
		var reach := 132.0*sin(tip)
		var lift := _spring("cordOut"+b,maxf(0,chest.basis.z.y*5.8),9,.44,a.y*.031,.86)
		modes["Drawstring"+b] = Vector4(8.25*phi,(reach-132*phi)/13,absf(lift)+maxf(0,-dir*reach)*.09,(132-sqrt(132*132-reach*reach))/9)
		var sag := _spring("sleeve"+b,.52*pull+.27*dir*arm+.13*float(values.get("ParamArm"+side+"B",0.0))/18.0,9,.41,.009*(w.z-.39*dir*w.x))
		var crease := _spring("crease"+b,.6*sag+.4*dir*swing,11,.38,w.y*.007+w.z*.005)
		modes["Sleeve"+b] = Vector4(sag,crease,0,0)
		modes["Tee sleeve"+b] = Vector4(.44*sag,.6*crease,0,0)
		modes["Denim"+b] = Vector4(_spring("knee"+b,.34*dir*gust+.76*thigh,13,.61,-.01*f.y),_spring("cuff"+b,.31*gather+.59*shin,11.1,.57,-.01*f.z),0,0)
		for k in [-1,1]:
			var lace := "Lace"+str(k)+b
			modes[lace] = Vector4(_spring(lace,k*.18*gather,15+k,.47,-.01*(f.x+.7*f.y)),0,0,0)
	modes.Shirt = shirt
	return modes
