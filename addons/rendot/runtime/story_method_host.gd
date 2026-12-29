@tool
extends Node
## A scene root with explicitly published scenario methods.

const Method = preload("res://addons/rendot/runtime/story_method.gd")
@export var story_methods: Array[Method] = []

static func declared_methods(scene: PackedScene) -> Dictionary:
	if scene == null: return {"error": "Assign a story method scene."}
	var state := scene.get_state()
	var script := root_property(state, &"script") as Script
	var host_script := load("res://addons/rendot/runtime/story_method_host.gd") as Script
	while script != null and script != host_script: script = script.get_base_script()
	if script == null: return {"error": "Story method scene requires a StoryMethodHost root: " + scene.resource_path}
	var declarations = root_property(state, &"story_methods")
	var bindings: Array = declarations if declarations is Array else []
	for binding in bindings:
		if binding == null: continue
		var path: NodePath = binding.target_path
		if path.is_absolute() or ".." in path.get_concatenated_names().split("/"):
			return {"error": "Story method path must stay inside its host scene: " + binding.call_name}
	return {"bindings": bindings}

static func root_property(state: SceneState, property: StringName) -> Variant:
	if state == null or state.get_node_count() == 0: return null
	for index in state.get_node_property_count(0):
		if state.get_node_property_name(0, index) == property: return state.get_node_property_value(0, index)
	return root_property(state.get_base_scene_state(), property)
