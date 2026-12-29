@tool
extends RefCounted
## Native StyleBox bindings for initialized or live backgrounds and padding.
const Layout = preload("res://addons/rendot/presentation/native_ui/layout.gd")
const PREFIXES := {"normal": ["idle_", ""], "panel": ["idle_", ""], "hover": ["hover_", ""], "pressed": ["selected_idle_", "selected_", "", "idle_"], "disabled": ["insensitive_", "", "idle_"], "hover_pressed": ["selected_hover_", "hover_", "selected_", ""], "rendot_selected_disabled": ["selected_insensitive_", "insensitive_", "selected_", "", "selected_idle_", "idle_"]}
const BACKGROUNDS := ["background", "idle_background", "hover_background", "selected_background", "selected_idle_background", "selected_hover_background", "insensitive_background", "selected_insensitive_background"]
const PADDING := ["padding", "xpadding", "ypadding", "left_padding", "top_padding", "right_padding", "bottom_padding"]

static func texture(value, state: String, host) -> Texture2D:
	if value is Texture2D: return value
	for candidate in value if value is Array else [value]:
		if not candidate is String: continue
		for prefix in PREFIXES.get(state, [""]):
			var name: String = candidate.replace("[prefix_]", prefix)
			var path: String = host.player.resolve_asset(name) if host != null and host.player != null else name
			if not path.is_empty() and ResourceLoader.exists(path, "Texture2D"):
				var loaded = load(path)
				if loaded is Texture2D: return loaded
	if host != null: host.binding_failure("Missing native background artwork for " + state + ": " + str(value))
	return null

static func round_rect(args: Array, kwargs: Dictionary, width: int) -> StyleBoxFlat:
	if args.size() > 2 or kwargs.keys().any(func(key): return ["color", "small"].find(key) < args.size()): return null
	var color = args[0] if not args.is_empty() else kwargs.get("color")
	var small = args[1] if args.size() > 1 else kwargs.get("small", false)
	if not color is String or not Color.html_is_valid(color) or not small is bool: return null
	var box := StyleBoxFlat.new()
	box.bg_color = Color.html(color)
	box.set_corner_radius_all(6 if small or width <= 640 else 12)
	return box

static func make_box(value, state: String, host) -> StyleBox:
	if value is StyleBox: return value.duplicate()
	if value == null: return StyleBoxEmpty.new()
	if value is String and Color.html_is_valid(value):
		var solid := StyleBoxFlat.new()
		solid.bg_color = Color.html(value)
		return solid
	if value is Texture2D or value is String or value is Array:
		var image := texture(value, state, host)
		if image == null: return null
		var intrinsic := preload("res://addons/rendot/presentation/native_ui/intrinsic_texture_box.gd").new()
		intrinsic.texture = image
		return intrinsic
	if value is Dictionary and value.get("constructor") == "RoundRect":
		var box := round_rect(value.get("args", []), value.get("kwargs", {}), host.player.design_size.x if host != null and host.player != null else 1280)
		if box == null and host != null: host.binding_failure("RoundRect requires an HTML color and optional Boolean small.")
		return box
	if not value is Dictionary or value.get("constructor") not in ["Frame", "Solid"]:
		if host != null: host.binding_failure("Native theme backgrounds require a Frame, Solid or StyleBox.")
		return null
	var args: Array = value.get("args", [])
	if value.constructor == "Solid":
		if args.size() == 1 and value.get("kwargs", {}).is_empty(): return make_box(args[0], state, host)
		if args.size() == 1:
			var solid := preload("res://addons/rendot/presentation/native_ui/positioned_solid.gd").new()
			var problem := solid.configure(args[0], value.kwargs)
			if problem.is_empty(): return solid
			if host != null: host.binding_failure(problem)
			return null
		if host != null: host.binding_failure("A native Solid theme background requires one color.")
		return null
	if args.is_empty() or value.get("kwargs", {}).keys().any(func(key): return key != "tile"):
		if host != null: host.binding_failure("A native Frame theme background requires artwork, optional borders and tile.")
		return null
	var is_color: bool = args[0] is String and Color.html_is_valid(args[0])
	var image := texture(args[0], state, host) if not is_color else null
	if not is_color and image == null: return null
	var margins: Array = [0, 0, 0, 0]
	if args.size() == 2 and args[1] is Dictionary and args[1].get("constructor") == "Borders": margins = args[1].get("args", []).duplicate()
	elif args.size() in [3, 5]: margins = [args[1], args[2], args[1], args[2]] if args.size() == 3 else args.slice(1)
	elif args.size() == 2 and (args[1] is int or args[1] is float): margins = [args[1], 0, args[1], 0]
	elif args.size() != 1:
		if host != null: host.binding_failure("Native Frame requires Borders or numeric margins.")
		return null
	if margins.size() != 4 or not margins.all(func(margin): return margin is int and margin >= 0):
		if host != null: host.binding_failure("Native Frame margins require four non-negative integers.")
		return null
	if is_color: return make_box(args[0], state, host)
	for axis in 2:
		var total: int = margins[axis] + margins[axis + 2]
		var available := maxi(0, (image.get_width() if axis == 0 else image.get_height()) - 2)
		if total > available and total > 0:
			margins[axis] = floori(float(margins[axis]) * available / total)
			margins[axis + 2] = floori(float(margins[axis + 2]) * available / total)
	var box := StyleBoxTexture.new()
	box.texture = image
	for index in 4:
		box.set_texture_margin([SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM][index], margins[index])
		box.set_content_margin(index, 0)
	if value.get("kwargs", {}).get("tile", false):
		box.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE
		box.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_TILE
	return box

static func apply(control: Control, properties: Dictionary, host) -> void:
	if control.has_meta("rendot_box_values") and control.get_meta("rendot_box_values") == properties: return
	if host != null and host.player == null: return
	var states: Array = ["normal", "hover", "pressed", "disabled", "hover_pressed", "rendot_selected_disabled"] if control is BaseButton else ["panel", "hover", "pressed", "disabled", "hover_pressed", "rendot_selected_disabled"] if control.has_method("insets") else ["normal", "read_only", "focus"] if control is LineEdit else ["normal"]
	if not control.has_meta("rendot_original_boxes"):
		var original := {}
		for state in states: original[state] = control.get_theme_stylebox(state).duplicate()
		control.set_meta("rendot_original_boxes", original)
	var boxes := {}
	for state in states:
		var box: StyleBox = control.get_meta("rendot_original_boxes")[state].duplicate()
		for prefix in PREFIXES.get(state, [""]):
			if properties.has(prefix + "background"):
				box = make_box(properties[prefix + "background"], state, host)
				break
		if box == null: return
		var padding := {"margin": [box.get_margin(SIDE_LEFT), box.get_margin(SIDE_TOP), box.get_margin(SIDE_RIGHT), box.get_margin(SIDE_BOTTOM)]}
		for key in PADDING:
			if properties.get(key) != null: padding[str(key).replace("padding", "margin")] = properties[key]
		var margins := Layout.margins(padding)
		if margins.x < 0 or margins.y < 0 or margins.z < 0 or margins.w < 0:
			if host != null: host.binding_failure("Negative final content padding requires a native container layout.")
			return
		for index in 4: box.set_content_margin([SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM][index], margins[index])
		boxes[state] = box
	for state in boxes: control.add_theme_stylebox_override(state, boxes[state])
	if boxes.has("disabled"): control.add_theme_stylebox_override("rendot_disabled", boxes.disabled)
	control.set_meta("rendot_box_values", properties.duplicate(true))
	control.set_meta("rendot_bound_boxes", boxes)
	var state_style := control.get_node_or_null("StateStyle")
	if state_style != null: state_style.refresh(true)
	control.update_minimum_size()
	control.queue_redraw()
