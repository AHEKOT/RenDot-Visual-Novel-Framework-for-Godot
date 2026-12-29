extends "res://addons/rendot/presentation/scene_view.gd"
## Apply the runner's shot to a native viewport dedicated to this example.
const Rig = preload("res://addons/rendot/presentation/world_stage.gd")
const Set3D = preload("res://miniatures.gd")
var rig := Rig.new()
var room := Set3D.new()
var pointer := Vector2.ZERO
var last_tick := 0

static func register(vm) -> void:
	vm.world_views = {"cafe":["counter","window seat","saucers"],"bakery":["party"],
		"field":["hill","basket","takeoff"],"mill":["path"],"coast":["pier"],"playroom":["desk","side"],"fair":["gate"]}
	vm.world_layouts = {"playroom":["bridge","tower"],"fair":["open"]}

func prepare(record: Dictionary, area: Vector2) -> String:
	room.prepare(record.world)
	rig.content = room
	rig.add_child(room)
	rig.configure_views(room.cameras)
	configure(rig,area,false)
	var issue := rig.select_view(record.view)
	if not issue.is_empty(): return issue
	rig.set_look(record.look)
	return ""

func start(record: Dictionary) -> String:
	rig.object_layout.select(rig,record.layout,room.layouts)
	return rig.play_cues(record.cues)

func playing() -> bool:
	if rig.look_degrees != Vector2.ZERO and not rig.cinematic:
		var now := Time.get_ticks_msec()
		var before := rig.angles
		rig.look(pointer,minf((now-last_tick)*0.001,0.05))
		last_tick = now
		if rig.angles != before: return true
	for path in rig.applied:
		if room.get_node(path).is_playing(): return true
	return false
