extends "res://miniatures.gd"
## Three cameras share a single miniature set. The lake illustration is visible
## through the transparent viewport, even as the camera turns.
var basket := Node3D.new()
var prize := Node3D.new()
var clock := 0.0

func build() -> void:
	light("162e50")
	for child in get_children():
		if child is WorldEnvironment:
			child.environment.ambient_light_color = Color("a3c7ff")
			child.environment.ambient_light_energy = 0.64
		if child is DirectionalLight3D:
			child.light_color = Color("ffe0b6")
			child.light_energy = 0.69
	var island := Vector3(2.5, -0.45, 0)
	bead(self, "163746", island, Vector3(5.0, 1.25, 3.6))
	bead(self, "39645a", island + Vector3.UP * 0.14, Vector3(4.94, 1.14, 3.58))
	for i in 11:
		var angle := i * 0.47
		var foot := island + Vector3(1.8*cos(angle), 0.43, 1.25*sin(angle))
		pine(foot, 0.7 + 0.26 * sin(i * 4.2))
	for i in 5:
		round_part(self, "e97757" if i % 2 else CREAM, Vector3(2.5,0.5+i*0.54,0),0.55,0.78-i*0.074,0.86-i*0.074)
	round_part(self, "173347", Vector3(2.5,2.98,0),0.18,0.87)
	round_part(self, "ffcb55", Vector3(2.5,3.43,0),0.74,0.53)
	for i in 8:
		var rim := Vector3(cos(i*PI/4),0,sin(i*PI/4))
		round_part(self,"263552",Vector3(2.5,3.43,0)+rim*0.55,0.8,0.046)
	round_part(self,"c64943",Vector3(2.5,4.09,0),0.66,0.04,0.87)
	bead(self,"ffcb55",Vector3(2.5,4.46,0),Vector3.ONE * 0.18)
	var lantern := OmniLight3D.new()
	lantern.light_color = Color("ffbc58")
	lantern.position = Vector3(2.5,3.4,0.66)
	lantern.light_energy = 1.65
	lantern.omni_range = 3
	add_child(lantern)
	for i in 8:
		var rim := Vector3(cos(i*PI/4),0,sin(i*PI/4))
		round_part(self, "193349", Vector3(2.5,3.12,0)+rim*0.82,0.32,0.018)
	var rail := TorusMesh.new()
	rail.inner_radius = 0.79
	rail.outer_radius = 0.85
	shape(self,rail,"193349",Vector3(2.5,3.28,0))
	for i in 2:
		block(self, "193349", Vector3(2.5,1.05+i*1.04,0.765-i*0.15),Vector3(0.32,0.51,0.095))
		block(self, "ffcb55", Vector3(2.5,1.05+i*1.04,0.797-i*0.15),Vector3(0.2,0.4,0.07))
	add_child(basket)
	block(basket, "b95737", Vector3.ZERO, Vector3(0.94,0.52,0.78))
	block(basket, "ffcb55", Vector3.UP*0.25, Vector3(1,0.08,0.82))
	for i in 3:
		block(basket, "773e33", Vector3(0,-0.2+i*0.144,0), Vector3(0.96,0.027,0.8))
	for x in [-1,1]:
		for z in [-1,1]:
			round_part(basket, WALNUT, Vector3(x*0.36,0.75,z*0.3),1.1,0.025)
	round_part(basket, "b63537", Vector3.UP*1.48,0.72,1.0,0.52)
	for i in 12:
		var rim := Vector3(cos(i*PI/6),0,sin(i*PI/6))
		bead(basket, "ff6354" if i%2 else "fff2c6", Vector3.UP*2.65 + rim*0.83, Vector3(1.42,3.04,1.42))
	bead(basket,"ffcb55", Vector3.UP*4.18,Vector3(0.39,0.19,0.39))
	add_child(prize)
	for i in 5:
		var ray := round_part(prize, "ffdf71", Vector3.ZERO, 0.46, 0.015, 0.21)
		ray.rotation.z = i * TAU / 5
		ray.position = ray.basis.y * 0.24
	for tint in ["ffcb55", "ffdf71"]:
		paint[tint].emission_enabled = true
		paint[tint].emission = Color(tint)
		paint[tint].emission_energy_multiplier = 0.75
	view("overlook", Vector3(0,4.1,12),Vector3(0,1.98,0),39)
	view("sky", Vector3(-3.7,3.12,4.32),Vector3(-1.14,1.93,0),51)
	view("tower", Vector3(3.65,3.82,5.6),Vector3(1.3,2.49,0),46)
	_process(0)

func pine(point: Vector3, height: float) -> void:
	for i in 3:
		round_part(self, ["123b3d","1c5952","47816a"][i], point + Vector3.UP*(0.31+i*0.24)*height,
			0.67*height,0.02,(0.37-i*0.066)*height)

func _process(delta: float) -> void:
	clock += delta
	basket.position = Vector3(-2.4, 1.05 + 0.15*sin(clock*1.7), 0)
	basket.rotation.z = 0.045*sin(clock)
	prize.position = Vector3(0, 2.87 + 0.1*sin(clock*2.4), 0.6)
	prize.rotation = Vector3(0,0.56*sin(clock*2.0),0.24*cos(clock*1.7))
