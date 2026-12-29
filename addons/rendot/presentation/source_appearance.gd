extends "res://addons/rendot/presentation/layered_actor.gd"
## Materialize only the parts selected by the current appearance and story state.
const Geometry = preload("res://addons/rendot/presentation/image_proxy.gd")
const Expressions = preload("res://addons/rendot/language/expressions.gd")
var definition: Dictionary
var resolve_visual: Callable
var canvas: Vector2
var selectors: Array = []
var content: Control
var composition: Control
var root_transforms := []

func configure(image: Dictionary, resolver: Callable, extent: Vector2) -> void:
	definition = image
	resolve_visual = resolver
	canvas = extent
	if image.has("root_geometry"):
		var root: Dictionary = image.root_geometry.duplicate(true)
		if not Geometry.Numbers.restore(root, root.get("integer_paths", [])):
			binding_failure("Invalid layered actor geometry.")
			return
		root_transforms = root.transforms
		set_meta("rendot_image_placement", Geometry.placement(root_transforms))
		content = Control.new()
		content.name = "Parts"
		content.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(content)
	var profile := Profile.new()
	profile.attributes = PackedStringArray(image.appearance.attributes)
	profile.default_attributes = PackedStringArray(image.appearance.defaults)
	for group in image.appearance.groups:
		profile.exclusive_groups[group] = PackedStringArray(image.appearance.groups[group])
	for part in image.parts:
		var branches: Array[Part] = []
		for item in part.get("conditions", [part]):
			var selector := Part.new()
			selector.attribute = item.attribute
			selector.when_expression = item.get("when", "")
			branches.append(selector)
		selectors.append(branches)
	appearance = profile
	set_meta("rendot_source_visual", true)

func _update_story_conditions(context: Dictionary, attributes: Array) -> void:
	# Detached transition copies already contain the selected visual tree.
	if not resolve_visual.is_valid(): return
	var parent: Control = content if content != null else self
	var expressions := Expressions.new()
	var extent := Vector2.ZERO
	for index in definition.parts.size():
		var part: Dictionary = definition.parts[index]
		var selected := -1
		var candidates: Array = part.get("conditions", [part])
		for candidate_index in candidates.size():
			var item: Dictionary = candidates[candidate_index]
			if not selectors[index][candidate_index].matches(attributes): continue
			var condition = item.get("condition")
			if condition != null:
				var eligible = expressions.eval_node(condition, context)
				if not expressions.error.is_empty(): binding_failure(expressions.error); return
				if not expressions.truth(eligible): continue
			if item.image.get("value") != null: selected = candidate_index
			break
		var part_name := "Part" + str(index + 1)
		var old := parent.get_node_or_null(NodePath(part_name)) as Control
		if old != null and old.get_meta("choice") != selected:
			parent.remove_child(old)
			old.queue_free()
			old = null
		if selected < 0: continue
		if old == null:
			var item: Dictionary = candidates[selected].duplicate(true)
			if not Geometry.Numbers.restore(item, item.get("integer_paths", [])): binding_failure("Invalid layered image geometry."); return
			var visual: Control = resolve_visual.call(item.image.value)
			if visual == null: binding_failure("Cannot display layered image part " + str(item.image.value)); return
			var transforms: Array = item.get("transforms", [])
			if not transforms.is_empty(): visual = Geometry.wrap(visual, transforms)
			old = Control.new()
			old.name = part_name
			old.mouse_filter = Control.MOUSE_FILTER_IGNORE
			old.set_meta("choice", selected)
			old.add_child(visual)
			old.size = visual.size
			Geometry.Placement.place(old, Geometry.placement(transforms), canvas)
			parent.add_child(old)
		parent.move_child(old, -1)
		extent = extent.max(old.position + old.size)
	if content == null:
		size = extent
		return
	if content.size == extent: return
	# Preserve the selected children and their animation clocks on a resize.
	content.get_parent().remove_child(content)
	if composition != null:
		remove_child(composition)
		composition.queue_free()
		composition = null
	content.size = extent
	content.position = Vector2.ZERO
	if extent.x <= 0 or extent.y <= 0:
		add_child(content)
		size = extent
		return
	composition = Geometry.wrap(content, root_transforms)
	add_child(composition)
	size = composition.size

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for branches in selectors:
			for selector in branches: selector.free()
