@tool
extends "res://addons/rendot/presentation/layered_actor.gd"
## Uses the normal stage tag clock, appearance selection and outer placement.
const Model = preload("res://addons/rendot/extensions/vnccs_flow/model.gd")
const Motion = preload("res://addons/rendot/extensions/vnccs_flow/motion.gd")
const Rig = preload("res://addons/rendot/extensions/vnccs_flow/rig.gd")
const Renderer = preload("res://addons/rendot/extensions/vnccs_flow/renderer.gd")
const Hybrid = preload("res://addons/rendot/extensions/vnccs_flow/hybrid/renderer.gd")
const DEFAULT_PORTRAIT_SIZE := Vector2(240, 270)
const DEFAULT_CROP := Rect2(0.30, 0, 0.40, 0.32)

@export var variants: Dictionary
@export var poses: Dictionary
@export var emotions: Dictionary
## Expressions outside the exclusive emotion group, e.g. blush.
@export var nonexclusive: PackedStringArray = []
## Named, mutually exclusive parameter presets grouped by purpose.
@export var parameter_groups: Dictionary
@export var aliases: Dictionary
## Optional SideImage family, e.g. "side guide". The GUI places the cropped
## view like an ordinary portrait. Each costume can override its source region.
@export var side_image := ""
@export var portrait_size := DEFAULT_PORTRAIT_SIZE
@export var side_emotions: Dictionary
var portrait := false
var model: Model
var costume := ""
var expression := ""
var overlays := []
var preset := {}
var values := {}
var motion := Motion.new()
var renderer: Renderer
var controls := {}
var clocks := {}
var clock_tag := ""
var elapsed := 0.0
var previous := -1.0
var frozen := false
var body_time := 0.0
var frozen_modes := {}

static func make_renderer(source: Model) -> Renderer:
	return Renderer.new() if source.body.is_empty() else Hybrid.new()

func _ready() -> void:
	resized.connect(_fit)
	refresh_appearance()

## Resolve from defaults on every change. Departing poses must release every
## replaced drawing even if the numeric animation sample is unchanged.
static func resolve(variant: Dictionary, shared_poses: Dictionary, shared_emotions: Dictionary, pose: String, emotion: String, extras := []) -> Dictionary:
	var result := {"parameters": variant.parameters.duplicate(), "layers": {}, "sprites": {}, "bones": {}}
	var groups := [["poses", pose, shared_poses], ["emotions", emotion, shared_emotions]]
	for id in extras: groups.append(["emotions", id, shared_emotions])
	for group in groups:
		result.parameters.merge(group[2].get(group[1], {}), true)
		var local: Dictionary = variant.get(group[0], {}).get(group[1], {})
		for key in result: result[key].merge(local.get(key, {}), true)
	return result

func refresh_appearance() -> void:
	if not appearance or variants.is_empty(): return
	var selected := _selected
	if Engine.is_editor_hint(): selected = Array(_preview_attribute_override if _preview_attribute_override != null else preview_attributes)
	var attrs := Profile.visible_attributes(appearance.data(), selected)
	var next: String = variants.keys()[0]
	var pose := ""
	expression = ""
	overlays.clear()
	for id in attrs:
		if variants.has(id): next = id
		if id in nonexclusive: overlays.append(id)
		if id in appearance.exclusive_groups.get("pose", []): pose = id
		if id in appearance.exclusive_groups.get("emotion", []): expression = id
	var variant: Dictionary = variants[next]
	var changed := costume != next
	costume = next
	var selection := resolve(variant, poses, emotions, pose, expression, overlays)
	preset = selection.parameters
	for group in parameter_groups.values():
		for id in attrs:
			if group.has(id): preset.merge(group[id], true)
	if not is_inside_tree(): return
	if model != variant.model:
		values = {} if not frozen else values
		model = variant.model
		motion = Motion.new()
		if renderer: renderer.free()
		renderer = make_renderer(model)
		add_child(renderer, false, INTERNAL_MODE_BACK)
		renderer.build(model)
		_fit()
		previous = -1.0
	elif portrait and changed: _fit()
	renderer.select_parts(model, selection.layers, selection.sprites)
	if renderer is Hybrid: renderer.skeleton.rotations = selection.bones
	if frozen and not values.is_empty():
		if renderer is Hybrid and not frozen_modes.is_empty():
			renderer.skeleton.modes = frozen_modes
			renderer.skeleton.warmed = true
		renderer.update_frame(model,values,body_time,0.0)
	else: _sample(true)

func _fit() -> void:
	if not renderer: return
	if portrait:
		var region: Rect2 = variants[costume].get("portrait_crop", DEFAULT_CROP)
		var extent := region.size * model.canvas
		var zoom := maxf(size.x / extent.x, size.y / extent.y)
		renderer.scale = Vector2.ONE * zoom
		renderer.position = size * 0.5 - region.get_center() * model.canvas * zoom
		return
	var factor := minf(size.x / model.canvas.x, size.y / model.canvas.y)
	renderer.scale = Vector2.ONE * factor
	renderer.position = (size - model.canvas * factor) * 0.5

func as_portrait(view: Control) -> void:
	portrait = true
	clip_contents = true
	size = portrait_size
	view.size = size
	_fit()

func bind_flow(state: Dictionary, tag_clocks: Dictionary, tag: String, restore := false) -> void:
	clock_tag = tag
	clocks = tag_clocks
	controls = state
	if restore:
		motion = Motion.new()
		previous = -1.0
		if renderer is Hybrid and not frozen: renderer.skeleton.warmed = false
	if model and not frozen: _sample(true)

func freeze_flow(source) -> void:
	frozen = true
	portrait = source.portrait
	values = source.values.duplicate()
	body_time = source.body_time
	if source.renderer is Hybrid: frozen_modes = source.renderer.skeleton.modes.duplicate()
	set_process(false)

func _process(delta: float) -> void:
	if frozen or not model or not is_visible_in_tree(): return
	if clock_tag.is_empty(): elapsed += delta
	_sample(false)

func _sample(force: bool) -> void:
	var time := float(clocks.get(clock_tag, elapsed))
	var rate := 30.0 if model.body.is_empty() else 60.0
	if not force and time >= previous and time - previous < 1.0 / rate - 0.00001: return
	var clip = controls.get("clip", "Idle")
	var pins := preset.merged(controls.get("parameters", {}), true)
	var sample := motion.sample(model, "" if clip == null else clip, maxf(0.0, time - controls.get("start", 0.0)),
		expression, pins, 0.0 if previous < 0.0 else time - previous, overlays, controls.get("queue", []))
	var first := previous < 0.0
	var delta := 0.0 if first else time - previous
	previous = time
	if first or sample != values or not model.body.is_empty() and (body_time != motion.body_time or force):
		values = sample
		body_time = motion.body_time
		renderer.update_frame(model,values,body_time,delta)
