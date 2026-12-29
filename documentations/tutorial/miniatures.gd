extends Node3D
## Small, self-contained Godot sets for the world lessons.
const CREAM := "ffebcd"
const TEAL := "25756e"
const CLAY := "db6153"
const HONEY := "efa642"
const WALNUT := "794838"
const OAK := "ce8348"

var paint := {}
var cameras := {}
var layouts := {}

func shape(parent: Node3D, mesh: PrimitiveMesh, tint: String, point: Vector3) -> MeshInstance3D:
	if not paint.has(tint):
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(tint)
		mat.roughness = 0.78
		paint[tint] = mat
	mesh.material = paint[tint]
	var part := MeshInstance3D.new()
	part.mesh = mesh
	parent.add_child(part)
	part.position = point
	return part

func block(parent: Node3D, tint: String, point: Vector3, extent: Vector3) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = extent
	return shape(parent, mesh, tint, point)

func round_part(parent: Node3D, tint: String, point: Vector3, height: float, radius: float, bottom := -1.0) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.radial_segments = 28
	mesh.rings = 0
	mesh.height = height
	mesh.top_radius = radius
	mesh.bottom_radius = radius if bottom < 0 else bottom
	return shape(parent, mesh, tint, point)

func bead(parent: Node3D, tint: String, point: Vector3, extent: Vector3) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radial_segments = 16
	mesh.rings = 8
	var part := shape(parent, mesh, tint, point)
	part.scale = extent
	return part

func view(id: String, eye: Vector3, focus: Vector3, fov := 42.0) -> void:
	var lens := Camera3D.new()
	lens.name = id.to_pascal_case()
	lens.fov = fov
	add_child(lens)
	lens.transform = Transform3D(Basis(),eye).looking_at(focus)
	cameras[id] = {"camera":str(lens.name)}

func light(sky: String) -> void:
	var air := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(sky)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("fff2eb")
	env.ambient_light_energy = 0.54
	air.environment = env
	add_child(air)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50,-32,0)
	sun.light_energy = 0.92
	add_child(sun)

func pot(at: Vector3, tint: String) -> void:
	round_part(self,tint,at + Vector3.UP * 0.23,0.46,0.31,0.23)
	round_part(self,CREAM,at + Vector3.UP * 0.41,0.10,0.33)
	round_part(self,WALNUT,at + Vector3.UP * 0.46,0.012,0.27)
	for i in 7:
		var leaf := bead(self, ["387966","93ba58","598d52"][i%3],at + Vector3.UP * (0.63 + 0.12 * (i%3)),Vector3(0.26,0.78,0.14))
		leaf.rotation = Vector3(0,i * 2.4,0.35 + (i%4)*0.25)
		leaf.position += leaf.basis.y * 0.23

func cup(point: Vector3, tint: String, side: float) -> void:
	bead(self,"b06f49",point + Vector3(0.07,0.002,0.05),Vector3(1.31,0.014,1.23))
	round_part(self,CREAM,point + Vector3.UP * 0.042,0.082,0.64,0.51)
	round_part(self,tint,point + Vector3.UP * 0.345,0.54,0.46,0.27)
	round_part(self,CREAM,point + Vector3.UP * 0.615,0.036,0.465)
	round_part(self,"653327",point + Vector3.UP * 0.635,0.006,0.412)
	for i in 3:
		bead(self,"f5cf8e",point + Vector3(0,0.64,i * 0.12 - 0.12),Vector3(0.47-i*0.08,0.012,0.09))
	var handle := TorusMesh.new()
	handle.inner_radius = 0.13
	handle.outer_radius = 0.21
	var ring := shape(self,handle,tint,point + Vector3(0.45 * side,0.38,0))
	ring.rotation.x = PI/2

func counter(wall: String, trim: String) -> void:
	block(self,wall,Vector3(0,1.5,-3),Vector3(28,14,0.2))
	for i in range(-8,9):
		block(self,trim,Vector3(i,-1.7,-2.86),Vector3(0.983,4.3,0.1))
	block(self,WALNUT,Vector3(0,0.45,-2.75),Vector3(21,0.13,0.26))
	block(self,OAK,Vector3(0,-0.4,0),Vector3(15,0.76,3.7))
	for i in range(-4,5):
		block(self,["d99a5a","edb777","e9ae6d"][posmod(i,3)],Vector3(i*1.65,0,0),Vector3(1.64,0.055,3.72))

func cafe() -> void:
	counter("f6d9a0",TEAL)
	block(self,"eab878",Vector3(-5,1.5,0),Vector3(0.2,16,26))
	block(self,TEAL,Vector3(-4.86,-1.7,0),Vector3(0.1,4.3,26))
	block(self,WALNUT,Vector3(-4.75,0.45,0),Vector3(0.26,0.13,26))
	block(self,"d4a165",Vector3(0,-1.49,0),Vector3(32,0.1,26))
	block(self,WALNUT,Vector3(1.54,1.97,-2.77),Vector3(3.9,2.91,0.23))
	block(self,"a9e4ee",Vector3(1.54,1.97,-2.645),Vector3(3.6,2.61,0.04))
	bead(self,"fff4ac",Vector3(2.72,2.88,-2.6),Vector3(0.56,0.56,0.05))
	block(self,"79a758",Vector3(1.54,1.02,-2.6),Vector3(3.6,0.67,0.03))
	for i in 8:
		bead(self,["589766","8fbf60","b7d976"][i%3],Vector3(0.2+i*0.39,1.31,-2.56+i*0.01),Vector3(0.88,1.0+0.33*sin(i*1.1),0.08))
	block(self,CREAM,Vector3(1.54,1.97,-2.38),Vector3(0.09,2.67,0.1))
	block(self,CREAM,Vector3(1.54,2.43,-2.38),Vector3(3.62,0.09,0.1))
	block(self,OAK,Vector3(1.54,0.55,-2.5),Vector3(4.1,0.14,0.94))
	pot(Vector3(2.81,0.62,-2.31),CLAY)
	pot(Vector3(-2.08,0.03,-0.76),TEAL)
	round_part(self,WALNUT,Vector3(-1.25,4.1,-1.6),3.7,0.021)
	round_part(self,HONEY,Vector3(-1.25,2.26,-1.6),0.42,0.17,0.59)
	bead(self,"ffffbb",Vector3(-1.25,2.05,-1.6),Vector3.ONE*0.33)
	cup(Vector3(-0.74,0.03,-0.2),TEAL,-1)
	cup(Vector3(0.77,0.03,0.05),CLAY,1)
	view("counter",Vector3(-0.38,2.3,4.15),Vector3(0,0.39,-0.45))
	view("window seat",Vector3(3.65,1.96,2.57),Vector3(0,0.08,-0.06))
	view("saucers",Vector3(0,4.31,0.92),Vector3(0,0.11,0.11))

func birthday() -> void:
	counter("a0cbd3","ec9083")
	for i in range(-6,7):
		var x := i*0.82
		var y := 1.99+x*x*0.062
		block(self,WALNUT,Vector3(x,y,-2.62),Vector3(0.87,0.028,0.025)).rotation.z = atan(x*0.124)
		block(self,[CLAY,CREAM,TEAL,HONEY][posmod(i,4)],Vector3(x,y-0.22,-2.59),Vector3(0.42,0.42,0.03)).rotation.z = PI/4
	var tray := Node3D.new()
	add_child(tray)
	tray.name = "Tray"
	tray.position.x = -2.15
	round_part(tray,TEAL,Vector3(0,0.1,0),0.14,1.13,0.84)
	round_part(tray,"ffaeaa",Vector3(0,0.54,0),0.8,0.91)
	round_part(tray,CREAM,Vector3(0,0.58,0),0.09,0.925)
	round_part(tray,CREAM,Vector3(0,0.95,0),0.14,0.93)
	for i in 18:
		var rim := Vector3(cos(i*TAU/18),0,sin(i*TAU/18))
		bead(tray,CREAM,rim*0.81+Vector3.UP*0.95,Vector3(0.26,0.37,0.26))
		if i%2==0:
			bead(tray,"c63245",rim*0.69+Vector3.UP*1.12,Vector3(0.27,0.32,0.27))
	round_part(tray,TEAL,Vector3.UP*1.33,0.65,0.056)
	bead(tray,HONEY,Vector3.UP*1.78,Vector3(0.15,0.31,0.15))
	var player := AnimationPlayer.new()
	player.name = "AnimationPlayer"
	add_child(player)
	var library := AnimationLibrary.new()
	var animation := Animation.new()
	animation.length = 2
	var track := animation.add_track(Animation.TYPE_POSITION_3D)
	animation.track_set_path(track,"Tray")
	animation.position_track_insert_key(track,0,Vector3(-2.15,0,0))
	animation.position_track_insert_key(track,2,Vector3(2.15,0,0))
	library.add_animation("serve",animation)
	player.add_animation_library("",library)
	view("party",Vector3(0,2.62,5.31),Vector3(0,0.49,0))

func prepare(id: String) -> void:
	if id in ["cafe","bakery"]: light("c5e6f0")
	name = "Set"
	match id:
		"cafe": cafe()
		"bakery": birthday()
		"field": field()
		"mill": mill()
		"coast": coast()
		"playroom": playroom()
		"fair": fair()

func grove(sky: String, ground: String, tree: String) -> void:
	light(sky)
	block(self,ground,Vector3(0,-0.15,0),Vector3(70,0.25,80))
	for i in range(-5,6):
		var x := i * 3.74
		bead(self,["84a987","78b395","abca76"][posmod(i,3)],Vector3(x,0,-13.1+2.3*cos(i)),Vector3(9.2,4.5+2.95*cos(i*2.1),6.8))
		round_part(self,WALNUT,Vector3(x*0.58,0.51,-4.1),1.14,0.11)
		round_part(self,tree,Vector3(x*0.58,1.41+0.23*sin(i),-4.1),1.87+0.5*sin(i),0.03,0.82)
		round_part(self,"608859",Vector3(x*0.58,2.05+0.23*sin(i),-4.1),1.5+0.5*sin(i),0.03,0.61)
		for j in [-1,0,1]:
			bead(self,CREAM,Vector3(x*2+j*0.94,6.3+2.12*sin(i*42)-0.45*abs(j),-19),Vector3(2.64,1.84,1.25))
	for i in range(-12,13):
		bead(self,["f4b44a","fff2b6","f4eee1"][posmod(i,3)],Vector3(i*0.33,0.04,1.2+0.75*cos(i*3.2)),Vector3(0.13,0.16,0.14))

func balloon(point: Vector3, tint: String) -> void:
	block(self,OAK,point + Vector3.UP*0.18,Vector3(0.58,0.32,0.49))
	for i in [-1,1]:
		block(self,WALNUT,point+Vector3(i*0.25,0.56,0),Vector3(0.034,0.66,0.047))
	round_part(self,CREAM,point + Vector3.UP*0.92,0.54,0.76,0.34)
	for i in 12:
		var rim := Vector3(cos(i*TAU/12),0,sin(i*TAU/12))
		bead(self,tint if i%2 else CREAM,point+rim*0.57+Vector3.UP*1.73,Vector3(0.98,2.07,0.98))

func field() -> void:
	grove("aadaea","b7c967","488562")
	balloon(Vector3(1.44,0,0),CLAY)
	balloon(Vector3(-0.2,1.15,-3.12),TEAL)
	view("hill",Vector3(-1,2.2,7.45),Vector3(0.1,1.1,-0.3))
	view("basket",Vector3(2.12,1.13,2.39),Vector3(1.11,0.21,0.14))
	view("takeoff",Vector3(0.41,3.67,3.77),Vector3(-1.7,2.04,-3.12))

func mill() -> void:
	grove("fcd89a","abbb56","547851")
	round_part(self,CREAM,Vector3(0,1.18,0),2.37,0.74,1.14)
	round_part(self,CLAY,Vector3(0,2.76,0),0.85,0.02,1.04)
	block(self,TEAL,Vector3(0,0.41,1.09),Vector3(0.51,0.82,0.12))
	bead(self,HONEY,Vector3(0.15,0.39,1.164),Vector3.ONE*0.095)
	for i in 4:
		var axle := Node3D.new()
		add_child(axle)
		axle.position = Vector3(0,2.2,1.27)
		axle.rotation.z = PI*(i*0.5+0.25)
		block(axle,WALNUT,Vector3(0,0.83,0),Vector3(0.073,1.68,0.09))
		block(axle,"f8ce94",Vector3(0.16,1.06,0),Vector3(0.29,1.20,0.058))
		for h in 4:
			block(axle,OAK,Vector3(0.17,0.53+h*0.35,0.032),Vector3(0.32,0.032,0.018))
	bead(self,CLAY,Vector3(0,2.2,1.29),Vector3.ONE*0.46)
	for x in [-5.46,5.46]:
		block(self,"d89b65",Vector3(x,0.62,0),Vector3(1.32,1.27,1.42))
		round_part(self,CLAY if x>0 else TEAL,Vector3(x,1.65,0),0.98,0.015,1.1)
		block(self,CREAM,Vector3(x,0.78,0.73),Vector3(0.58,0.62,0.07))
		block(self,TEAL,Vector3(x,0.78,0.77),Vector3(0.38,0.44,0.07))
	view("path",Vector3(0,1.12,8.25),Vector3(0,1.46,0))

func coast() -> void:
	light("8dbedf")
	block(self,"32969e",Vector3(0,-0.3,0),Vector3(100,0.56,120))
	for i in range(-9,10):
		block(self,"8cddcc",Vector3(i*1.18,0,1-5.56*cos(i*2.6)),Vector3(0.31+0.13*sin(i),0.02,0.08))
		block(self,"e1fff5",Vector3(i*1.31,0,2-7.32*sin(i*2.6)),Vector3(0.43,0.02,0.09))
	bead(self,"617776",Vector3(0,-0.12,0),Vector3(4.19,1.36,2.94))
	for i in 5:
		round_part(self,CREAM if i%2==0 else CLAY,Vector3(0,0.67+0.47*i,0),0.48,0.57-i*0.046,0.616-i*0.046)
	round_part(self,TEAL,Vector3(0,2.84,0),0.21,0.54)
	round_part(self,"ffe975",Vector3(0,3.12,0),0.42,0.32)
	round_part(self,CLAY,Vector3(0,3.5,0),0.38,0.024,0.51)
	for x in [-5.2,5.2]:
		bead(self,WALNUT,Vector3(x,0,0),Vector3(1.69,0.54,0.65))
		round_part(self,WALNUT,Vector3(x,0.94,0),1.93,0.035)
		block(self,CREAM if x<0 else HONEY,Vector3(x+0.38,1.14,0),Vector3(0.75,1.04,0.054))
	bead(self,"fff4af",Vector3(6.35,5.31,-14),Vector3.ONE*2.74)
	view("pier",Vector3(0,2.75,7.74),Vector3(0,1.4,0))

func at(x: float,y: float,z: float) -> Dictionary:
	return {"placement":Transform3D(Basis.IDENTITY,Vector3(x,y,z))}

func playroom() -> void:
	light("f8c66c")
	counter("b8d8cc","53868e")
	for i in 6:
		block(self,[CREAM,CLAY,HONEY,TEAL][i%4],Vector3(-3.56+i*0.24,1.14,-2.42),Vector3(0.23,1.27-0.1*(i%3),0.76))
	block(self,OAK,Vector3(-2.97,0.54,-2.52),Vector3(1.92,0.13,0.98))
	pot(Vector3(2.85,0.03,-0.52),HONEY)
	var bridge := {}
	var tower := {}
	for i in 4:
		var id := "Cube" + str(i)
		block(self,[CLAY,TEAL,HONEY,"688ca8"][i],Vector3(-1.91+i*0.87,0.4,0),Vector3.ONE*0.744).name = id
		bridge["Set/"+id] = at(-0.91+1.82*(i%2),0.4+floorf(i/2.0)*0.744,0)
		tower["Set/"+id] = at(0,0.4+i*0.744,0)
	block(self,CREAM,Vector3(-0.62,0.89,0),Vector3(3.32,0.22,0.83)).name = "Beam"
	bridge["Set/Beam"] = at(0,1.626,0)
	tower["Set/Beam"] = {"visible":false}
	bead(self,CLAY,Vector3(1.68,0.46,0),Vector3.ONE*0.86).name = "Ball"
	bridge["Set/Ball"] = at(0,0.46,0)
	tower["Set/Ball"] = at(-1.42,0.46,0)
	layouts = {"bridge":JSON.from_native(bridge),"tower":JSON.from_native(tower)}
	view("desk",Vector3(0,2.49,6.52),Vector3(0,0.87,0))
	view("side",Vector3(-3.5,2.27,6.45),Vector3(0,0.69,0))

func fair() -> void:
	grove("c3e9ea","87b372","317966")
	for x in [-1.52,1.52]:
		block(self,TEAL,Vector3(x,1.18,0),Vector3(0.31,2.37,0.32))
		bead(self,HONEY,Vector3(x,2.64,0),Vector3.ONE*0.48)
	block(self,CLAY,Vector3(0,2.34,0),Vector3(3.45,0.28,0.44))
	for i in 7:
		block(self,CREAM if i%2 else HONEY,Vector3(-1.34+i*0.45,2.34,0.235),Vector3(0.123,0.123,0.025)).rotation.z=PI/4
	for i in 4:
		block(self,CREAM,Vector3(-0.62+i*0.39,0.074,-1.3),Vector3(0.35,0.11,8.3))
	var open := {}
	for i in [-1,1]:
		var side := "Left" if i<0 else "Right"
		for j in 5:
			var id := side + str(j)
			var x: float = i*(j*0.28+0.14)
			block(self,[CLAY,"f39265"][j%2],Vector3(x,0.94,0),Vector3(0.276,1.69,0.14)).name = id
			open["Set/"+id] = at(x+i*1.72,0.94,0)
	for i in 3:
		open["Prize"+str(i)] = at((i-1)*0.72,1.08+0.64*sin(i*PI/2),-1.8).merged({"shape":"sphere","size":Vector3(0.79,0.96,0.79),"tint":[HONEY,CLAY,TEAL][i]})
	layouts = {"open":JSON.from_native(open)}
	view("gate",Vector3(0.25,1.54,5.58),Vector3(0,0.86,-0.54))
