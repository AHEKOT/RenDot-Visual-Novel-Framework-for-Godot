extends RefCounted
## Mount one world below the sprite canvas. Camera cuts keep the rig alive.
const SceneView = preload("res://addons/rendot/presentation/scene_view.gd")
const WorldStage = preload("res://addons/rendot/presentation/world_stage.gd")
const Scenes = preload("res://addons/rendot/presentation/stage_scenes.gd")

var surface: SceneView
var identifier := ""
var generation := 0
var filters: Array = []:
	set(chain):
		if filters == chain: return
		filters = chain
		if surface: surface.set_picture_filters(filters)

func clear() -> void:
	if is_instance_valid(surface):
		surface.get_parent().remove_child(surface)
		surface.queue_free()
	surface = null
	identifier = ""

func draw(record: Dictionary, host, restore: bool) -> void:
	if restore or record.get("world", "") != identifier or record.get("generation", 0) != generation: clear()
	if record.is_empty(): return
	var rig: WorldStage
	if not surface:
		var data: Dictionary = host.world_stream.worlds.get(record.world, {})
		var scene: PackedScene = host.world_stream.fetch(data.path) if data.has("path") else host.game_config.worlds_3d.get(record.world)
		if scene == null:
			host.vm.abort("Missing 3D world: " + record.world)
			return
		var instance := scene.instantiate()
		if not instance is Node3D:
			instance.free()
			host.vm.abort("3D world root must be Node3D: " + record.world)
			return
		identifier = record.world
		generation = record.get("generation", 0)
		if instance is WorldStage:
			rig = instance
		else:
			rig = WorldStage.new()
			rig.content = instance
			rig.add_child(instance)
		rig.configure_views(data.get("views", rig.views))
		surface = SceneView.new()
		surface.name = "World3D"
		surface.configure(rig, host.design_size, false)
		surface.picture.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		surface.picture.material.set_shader_parameter("filter_world", true)
		surface.set_picture_filters(filters)
		rig.stream = host.world_stream
		rig.surface = surface
		rig.can_move = func(): return not host.stage_animation_paused()
	else:
		rig = surface.world_root
	if rig.revision != record.revision or rig.view_id != record.view:
		var error := rig.select_view(record.view)
		if not error.is_empty():
			host.vm.abort(error)
			return
		rig.revision = record.revision
	if not surface.get_parent():
		host.stage_root.add_child(surface)
		host.stage_root.move_child(surface, 0)
		if record.has("state") and not Scenes.restore(surface, record.state):
			host.vm.abort("Cannot restore 3D world: " + identifier)
			return
	var layout: String = record.get("layout","")
	var layouts: Dictionary = host.world_stream.worlds[record.world].get("layouts",{})
	if layout != "" and not layouts.has(layout):
		host.vm.abort("Unknown 3D layout: " + layout)
		return
	rig.object_layout.select(rig,layout,layouts)
	rig.set_look(record.look)
	var problem := rig.play_cues(record.cues)
	if not problem.is_empty(): host.vm.abort(problem)

func capture(record: Dictionary) -> String:
	if surface and record.get("world") == identifier and record.get("generation", 0) == generation:
		var state := Scenes.capture(surface)
		if state.is_empty(): return "Cannot save 3D world: " + identifier
		record["state"] = state
	return ""
