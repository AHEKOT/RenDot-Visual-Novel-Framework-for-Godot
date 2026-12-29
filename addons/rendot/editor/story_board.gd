@tool
extends VBoxContainer
## The board reads saved RenDot and never starts or changes the game.
const Config = preload("res://addons/rendot/runtime/game_config.gd")
const Project = preload("res://addons/rendot/editor/project_model.gd")
const Service = preload("res://addons/rendot/editor/project_service.gd")
const Compiler = preload("res://addons/rendot/language/native_compiler.gd")
const Model = preload("res://addons/rendot/editor/story_board_model.gd")
const EndingEstimate = preload("res://addons/rendot/editor/story_ending_estimate.gd")
const CHECK_WORKER := "res://addons/rendot/editor/story_check_worker.gd"
const DOT_GRID := """
shader_type canvas_item;
render_mode unshaded;

uniform vec4 grid_view = vec4(0.0, 0.0, 20.0, 0.0);
uniform vec4 major_ink : source_color;
uniform vec4 minor_ink : source_color;
varying vec2 local_position;

void vertex() {
	local_position = VERTEX;
}

float on_dot(vec2 point, float spacing) {
	vec2 distance_to_center = abs(mod(point + spacing * 0.5, spacing) - spacing * 0.5);
	return step(max(distance_to_center.x, distance_to_center.y), 1.5);
}

void fragment() {
	vec2 point = local_position + grid_view.xy;
	vec4 minor = vec4(minor_ink.rgb, minor_ink.a * grid_view.w * on_dot(point, grid_view.z));
	COLOR = mix(minor, major_ink, on_dot(point, grid_view.z * 5.0));
}
"""

class BoardGraph extends GraphEdit:
	var bend_width: int

	func approach_start(from: Vector2, to: Vector2) -> Vector2:
		return Vector2(from.x + minf(bend_width * zoom, (to.x - from.x) * 0.52), to.y)

	func _get_connection_line(from: Vector2, to: Vector2) -> PackedVector2Array:
		var approach := approach_start(from, to)
		var tangent := Vector2((approach.x - from.x) * 0.55, 0.0)
		var curve := Curve2D.new()
		curve.add_point(from, Vector2.ZERO, tangent)
		curve.add_point(approach, -tangent, Vector2.ZERO)
		curve.add_point(to)
		return curve.tessellate(4, 3.0)

var graph: BoardGraph
var grid_material := ShaderMaterial.new()
var overlay: Control
var summary: Label
var empty: Label
var foreground: Color
var surface: Color
var story_color: Color
var data_color: Color
var board := {}
var exits := {}
var entrances := {}
var variable_links := {}
var focus := ""
var trace := ""
var cards := {}
var wires: Array[Dictionary] = []
var live_trace := {}
var live_label := ""
var live_from := ""
var last_source_root := ""
var last_sources := {}
var last_game := ""
var last_ending_ids := PackedStringArray()
var last_ending_defaults := {}
var last_check_inputs := []
var dirty := true
var last_view := Vector3.ZERO
var arrows := []
var caption_stems := []
var highlighted_paths: Array[PackedVector2Array] = []
var view_generation := 0
var condition_popup: PopupPanel
var ending_picker: OptionButton
var ending_labels: Array = []
var route_info: Button
var check_button: Button
var check_info: Button
var check_progress: ProgressBar
var check_pid := -1
var check_preparing := false
var check_directory := ""
var check_poll_at := 0
var check_state := {}
var ending_routes := {}
var observed_endings := {}
var check_target := ""
var check_generation := 0
var check_report_text := ""
var selected_ending := ""
var selected_route := {}
var route_nodes := {}
var route_edges := {}
var route_endings := {}
var coverage_color: Color
var page_actions: HBoxContainer

func _ready() -> void:
	add_theme_constant_override("separation", px(8))
	foreground = get_theme_color("font_color", "Label")
	surface = get_theme_color("base_color", "Editor")
	story_color = get_theme_color("accent_color", "Editor")
	data_color = get_theme_color("warning_color", "Editor")
	coverage_color = get_theme_color("success_color", "Editor")

	var toolbar := page_actions if page_actions else HBoxContainer.new()
	toolbar.add_theme_constant_override("separation", px(10))
	if not page_actions: add_child(toolbar)
	summary = Label.new()
	if not page_actions: summary.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	toolbar.add_child(summary)
	var refresh_button := make_button("", refresh.bind(true))
	refresh_button.icon = get_theme_icon("Reload", "EditorIcons")
	refresh_button.tooltip_text = "Refresh from saved story files"
	refresh_button.accessibility_name = refresh_button.tooltip_text
	toolbar.add_child(refresh_button)

	graph = BoardGraph.new()
	graph.bend_width = px(78)
	graph.size_flags_vertical = Control.SIZE_EXPAND_FILL
	graph.clip_contents = true
	graph.show_grid = false
	graph.show_arrange_button = false
	graph.show_grid_buttons = false
	graph.snapping_enabled = false
	graph.zoom_min = 0.25
	graph.connection_lines_thickness = px(1)
	graph.add_theme_stylebox_override("panel", board_style(surface.lerp(Color.BLACK, 0.13), Color.TRANSPARENT, 7))
	graph.add_theme_color_override("activity", data_color)
	add_child(graph)
	graph.get_menu_hbox().z_index = 2
	# GraphEdit submits a separate rectangle for each dot on every pan and zoom.
	var grid := ColorRect.new()
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	grid_material.shader = Shader.new()
	grid_material.shader.code = DOT_GRID
	grid_material.set_shader_parameter("major_ink", Color(foreground, 0.12))
	grid_material.set_shader_parameter("minor_ink", Color(foreground, 0.045))
	grid.material = grid_material
	graph.add_child(grid)
	graph.move_child(grid, 0)
	grid.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	overlay = Control.new()
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.z_index = 1
	graph.add_child(overlay)
	overlay.draw.connect(draw_arrows)
	empty = Label.new()
	empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	empty.mouse_filter = Control.MOUSE_FILTER_IGNORE
	graph.add_child(empty)
	empty.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_check_menu()
	move_child(graph, -1)
	visibility_changed.connect(refresh_if_visible)
	EditorInterface.get_resource_filesystem().filesystem_changed.connect(refresh_if_visible, CONNECT_DEFERRED)
	refresh_if_visible()

func px(value: int) -> int:
	return roundi(value * EditorInterface.get_editor_scale())

func make_button(caption: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = caption
	button.pressed.connect(action, CONNECT_DEFERRED)
	return button

func board_style(fill: Color, border: Color, radius: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(px(1))
	style.set_corner_radius_all(px(radius))
	for side in [SIDE_LEFT, SIDE_RIGHT]: style.set_content_margin(side, px(10))
	for side in [SIDE_TOP, SIDE_BOTTOM]: style.set_content_margin(side, px(5))
	return style

func refresh_if_visible() -> void:
	if is_visible_in_tree(): refresh()

func refresh(force := false) -> void:
	var registration := Project.registration()
	var game := load(registration) as Config if ResourceLoader.exists(registration) else null
	var sources := {}
	if game:
		for file in Service.source_files(game):
			sources[file] = FileAccess.get_file_as_string(game.source_root.path_join(file))
	var ids := game.ending_ids if game else PackedStringArray()
	var defaults = game.initial_state.field_values().groups.profile.get("endings", {}) if game and game.initial_state else {}
	if not defaults is Dictionary: defaults = {}
	var inputs := [game.story_check_start_variables, game.story_check_cases] if game else []
	var changed: bool = last_game != registration or last_sources != sources or last_ending_ids != ids or last_ending_defaults != defaults or last_check_inputs != inputs
	if not force and not changed and not board.is_empty(): return
	if changed:
		stop_check()
		check_state.clear()
		ending_routes.clear()
		observed_endings.clear()
		update_check_menu()
		selected_ending = ""
		clear_route()
	if last_game != registration:
		board.clear()
		focus = ""
		trace = ""
	last_game = registration
	last_sources = sources
	last_source_root = game.source_root if game else ""
	last_ending_ids = ids.duplicate()
	last_ending_defaults = defaults.duplicate(true)
	last_check_inputs = inputs.duplicate(true)
	var rows := {}
	for file in sources:
		rows[file] = Service.SourceUnit.analyze(game.source_root.path_join(file), sources[file]).rows
	var result := Compiler.new().compile(sources, [], {}, "rendot-v1", [], {}, [], ids, game.text_decorators if game else null, game.achievements if game else null, null, rows)
	var model := Model.new().build(result.program, ids)
	model.ending_ids = Array(ids)
	model.ending_estimates = EndingEstimate.new().estimate(result.program, ids, defaults)
	show_board(model)
	refresh_live_trace()
	empty.text = "No transitions in the saved story." if game else "Register a game to see its story."

func show_board(model: Dictionary) -> void:
	board = model
	if selected_ending not in board.get("ending_ids", []):
		selected_ending = ""
		clear_route()
	exits.clear()
	entrances.clear()
	variable_links.clear()
	for wire in board.links:
		if wire.kind == "data":
			variable_links.get_or_add(wire.from, {}).get_or_add(wire.output, []).append(wire)
		else:
			exits.get_or_add(wire.from, []).append(wire)
			entrances.get_or_add(wire.to, []).append(wire)
	if not board.nodes.has(focus):
		focus = ""
		trace = ""
	elif not write_groups(board.nodes[focus].rows).has(trace): trace = ""
	refresh_endings()
	render_view()

func add_check_menu() -> void:
	if not page_actions: add_child(HSeparator.new())
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", px(10))
	add_child(bar)
	var heading := Label.new()
	heading.text = "Ending route"
	bar.add_child(heading)
	ending_picker = OptionButton.new()
	ending_picker.custom_minimum_size.x = px(156)
	ending_picker.fit_to_longest_item = false
	ending_picker.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ending_picker.item_selected.connect(select_ending)
	bar.add_child(ending_picker)
	route_info = make_button("", show_route_details)
	route_info.flat = true
	route_info.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	route_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	route_info.alignment = HORIZONTAL_ALIGNMENT_LEFT
	bar.add_child(route_info)
	check_progress = ProgressBar.new()
	check_progress.custom_minimum_size.x = px(82)
	check_progress.show_percentage = false
	check_progress.hide()
	bar.add_child(check_progress)
	check_info = make_button("", show_check_details)
	check_info.flat = true
	check_info.hide()
	bar.add_child(check_info)
	check_button = make_button("Check story…", open_check)
	check_button.icon = get_theme_icon("Play", "EditorIcons")
	check_button.theme_type_variation = &"AccentButton"
	bar.add_child(check_button)

func refresh_endings() -> void:
	if ending_picker == null: return
	var labels: Array = board.get("ending_ids", []).duplicate()
	labels.sort()
	if ending_picker.item_count == 0 or ending_labels != labels:
		ending_labels = labels
		ending_picker.clear()
		ending_picker.add_item("Choose an ending" if not labels.is_empty() else "No registered endings")
		for label in labels: ending_picker.add_item(label)
	ending_picker.select(labels.find(selected_ending) + 1)
	ending_picker.disabled = labels.is_empty()
	check_button.disabled = last_game.is_empty() or not ResourceLoader.exists(last_game)
	route_info.hide()
	if not selected_ending.is_empty():
		if not selected_route.is_empty():
			var status := "Test route" if selected_route.get("test_route", false) else "Route found"
			route_info.text = "%s · playthrough %d · %d actions" % [status, selected_route.playthroughs, selected_route.steps.size()]
		else:
			var estimate: int = board.get("ending_estimates", {}).get(selected_ending, 0)
			var searching: bool = (check_preparing or check_pid > 0 and not check_state.get("done", false)) and check_target in ["", selected_ending]
			var status := "Searching for route…" if searching else "No route found"
			route_info.text = "Estimated · %d playthroughs · %s" % [estimate, status] if estimate > 1 else status
		route_info.disabled = selected_route.is_empty()
		route_info.show()

func select_ending(index: int) -> void:
	selected_ending = ending_labels[index - 1] if index > 0 else ""
	set_route()
	if selected_ending.is_empty() or not selected_route.is_empty(): return
	if check_pid > 0 or check_preparing:
		if not check_state.get("done", false) and check_target in ["", selected_ending]: return
		stop_check()
	start_check(selected_ending)

func clear_route() -> void:
	selected_route = {}
	route_nodes.clear()
	route_edges.clear()
	route_endings.clear()

func set_route() -> void:
	clear_route()
	selected_route = route_for(selected_ending)
	var prior := ""
	for event in selected_route.get("events", []):
		var label: String = event.label
		if event.has("route_endings"):
			route_endings.get_or_add(label, {}).merge(event.route_endings)
		var values: Dictionary = route_nodes.get_or_add(label, {})
		for name in event.values:
			var observed: String = event.values[name]
			if not values.has(name): values[name] = observed
			elif values[name] != observed and not values[name].ends_with(" → " + observed):
				values[name] += " → " + observed
		if not prior.is_empty() and prior != label and not event.get("restart", false):
			route_edges.get_or_add(prior, {})[label] = true
		prior = label
	render_view()
	refresh_endings()

func route_for(ending: String) -> Dictionary:
	return ending_routes.get(ending, {})

func show_route_details() -> void:
	if selected_route.is_empty(): return
	var lines: Array[String] = []
	var pass_number := 0
	var entries: Array = selected_route.events if selected_route.steps.is_empty() else selected_route.steps
	for entry in entries:
		var number := int(entry.playthrough)
		if number != pass_number:
			if pass_number > 0: lines.append("")
			lines.append("Playthrough %d" % number)
			pass_number = number
		lines.append("%s  →  %s" % [entry.label, entry.text] if entry.has("text") and not entry.label.is_empty() else entry.get("text", entry.label))
	show_condition("\n".join(lines), route_info)

func open_check() -> void:
	if check_pid > 0 or check_preparing:
		stop_check()
		update_check_menu("Stopped")
		return
	var wizard := ConfirmationDialog.new()
	wizard.title = "Check story"
	wizard.dialog_text = "Check RenDot dialogue and choices using fresh profiles and configured test inputs. The map updates as dialogue is reached."
	wizard.ok_button_text = "Start check"
	wizard.confirmed.connect(start_check)
	wizard.confirmed.connect(wizard.queue_free)
	wizard.canceled.connect(wizard.queue_free)
	add_child(wizard)
	wizard.popup_centered(Vector2i(px(480), 0))

func start_check(target := "") -> void:
	if check_pid > 0 or check_preparing: return
	var config := load(last_game) as Config
	if config == null: return
	check_preparing = true
	check_generation += 1
	var generation := check_generation
	check_target = target
	check_state.clear()
	if target.is_empty(): ending_routes.clear()
	check_report_text = ""
	set_route()
	update_check_menu("Preparing story…")
	await get_tree().process_frame
	if not check_preparing or check_generation != generation: return
	check_preparing = false
	var result := Service.new().build_registration(last_game, Service.BuildMode.BUILD, {"editor_tree": true})
	if not result.get("runnable", false):
		check_state.issues = result.get("report", {}).get("issues", []).filter(func(item): return item.severity == "error").map(func(item): return "%s:%d  %s" % [item.file, item.line, item.message])
		if check_state.issues.is_empty(): check_state.issues.append(result.message)
		update_check_menu("Build failed")
		return
	var scratch := OS.get_environment("TMPDIR")
	if scratch.is_empty(): scratch = OS.get_environment("TEMP")
	if scratch.is_empty(): scratch = OS.get_cache_dir()
	check_directory = scratch.path_join("rendot-story-check/%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	if DirAccess.make_dir_recursive_absolute(check_directory) != OK:
		update_check_menu("Cannot create check workspace")
		return
	var request := FileAccess.open(check_directory.path_join("story.dat"), FileAccess.WRITE)
	if request == null:
		stop_check()
		update_check_menu("Cannot write check request")
		return
	var interactions := {}
	for id in config.interaction_scenes: interactions[id] = {"cancellable": true}
	var achievement_entries = null
	if config.achievements != null:
		achievement_entries = config.achievements.entries.filter(func(entry): return entry != null).map(
			func(entry): return {"id": entry.id, "target": entry.target, "requires": Array(entry.requires)})
	request.store_var({"program_path": config.compiled_program, "start_variables": config.story_check_start_variables,
		"test_cases": config.story_check_cases, "target_ending": target,
		"achievements": achievement_entries,
		"ending_ids": Array(config.ending_ids), "stage_layers": Array(config.stage_layers),
		"native_image_names": config.stage_scenes.keys(), "environment_names": config.environment_scenes.keys(),
		"visual_filter_block_ids": Array(preload("res://addons/rendot/presentation/visual_filters/catalog.gd").block_ids(config.visual_filter_blocks)),
		"interaction_definitions": interactions, "choice_screen": config.screen_route("choice"),
		"nvl_screen": config.screen_route("nvl"), "voice_channel": config.dialogue_voice_channel,
		"native_settings": {"screen_width": int(config.design_size.x), "screen_height": int(config.design_size.y),
			"side_image_only_not_showing": config.side_image_only_not_showing,
			"skip_delay": config.settings.skip_delay if config.settings != null and not config.settings.initialization_order.has("config.skip_delay") else 50,
			"auto_voice": config.automatic_voice_pattern, "afm_voice_delay": config.auto_forward_voice_delay,
			"overlay_screens": Array(config.overlay_scenes)}})
	var write_error := request.get_error()
	request.close()
	if write_error != OK:
		stop_check()
		update_check_menu("Cannot write check request")
		return
	var args := ["--headless", "--path", ProjectSettings.globalize_path("res://"),
		"--log-file", check_directory.path_join("godot.log"), "--script", CHECK_WORKER, "--",
		"--story-check", check_directory]
	# A text-only worker must not claim the third-party Toolkit's live game slot.
	var inherited := OS.has_environment("GODOT_MCP_RUNTIME")
	var runtime := OS.get_environment("GODOT_MCP_RUNTIME")
	OS.set_environment("GODOT_MCP_RUNTIME", "0")
	check_pid = OS.create_process(OS.get_executable_path(), args)
	if inherited: OS.set_environment("GODOT_MCP_RUNTIME", runtime)
	else: OS.unset_environment("GODOT_MCP_RUNTIME")
	if check_pid <= 0:
		update_check_menu("Cannot launch the checker")
		stop_check()
		return
	update_check_menu()
	refresh_endings()

func stop_check() -> void:
	check_generation += 1
	check_preparing = false
	var active: String = check_state.get("active", "")
	var stopped := check_pid <= 0 or not OS.is_process_running(check_pid) or OS.kill(check_pid) == OK
	check_pid = -1
	if not check_directory.is_empty():
		if stopped: remove_check_directory(check_directory)
		check_directory = ""
	if check_button != null: update_check_menu()
	if ending_picker != null: refresh_endings()
	if cards.has(active): paint_node(cards[active], active, active == focus)

func remove_check_directory(path: String) -> void:
	var directory := DirAccess.open(path)
	if directory == null: return
	for file in directory.get_files(): directory.remove(file)
	for folder in directory.get_directories():
		if directory.is_link(folder): directory.remove(folder)
		else: remove_check_directory(path.path_join(folder))
	DirAccess.remove_absolute(path)

func _exit_tree() -> void:
	stop_check()

func poll_check() -> void:
	var now := Time.get_ticks_msec()
	if check_pid <= 0 or now < check_poll_at: return
	check_poll_at = now + 200
	var path := check_directory.path_join("progress.json")
	var content := FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""
	var result = JSON.parse_string(content) if not content.is_empty() and content != check_report_text else null
	if result is Dictionary:
		check_report_text = content
		apply_check_report(result)
	if check_state.get("done", false):
		if not OS.is_process_running(check_pid): stop_check()
	elif not OS.is_process_running(check_pid):
		check_state.get_or_add("issues", []).append("The text-check process exited before completing.")
		stop_check()
		update_check_menu("Check interrupted")
		refresh_endings()

func apply_check_report(result: Dictionary) -> void:
	var previous := check_state
	check_state = result
	for id in result.get("endings", {}):
		var route: Dictionary = result.endings[id]
		var prior: Dictionary = ending_routes.get(id, {})
		var tested: bool = route.get("test_route", false)
		var prior_tested: bool = prior.get("test_route", false)
		if prior.is_empty() or prior_tested and not tested or prior_tested == tested and route.playthroughs < prior.playthroughs:
			ending_routes[id] = route
	var new_badges := false
	for label in result.get("ending_sites", {}):
		if not board.nodes.has(label): continue
		for id in result.ending_sites[label]:
			if board.nodes[label].endings.has(id) or observed_endings.get(label, {}).has(id): continue
			observed_endings.get_or_add(label, {})[id] = true
			new_badges = true
	if route_for(selected_ending) != selected_route: set_route()
	else:
		refresh_endings()
		if new_badges: render_view()
		else:
			for label in cards:
				if coverage_style(previous, label) != coverage_style(check_state, label):
					paint_node(cards[label], label, label == focus)
	update_check_menu()

func update_check_menu(message := "") -> void:
	var total := 0
	var covered := 0
	for n in check_state.get("total", {}).values(): total += int(n)
	for n in check_state.get("covered", {}).values(): covered += int(n)
	check_progress.visible = total > 0
	check_progress.max_value = maxi(1, total)
	check_progress.value = covered
	check_button.text = "Stop check" if check_pid > 0 or check_preparing else "Check story…"
	check_button.icon = get_theme_icon("Stop" if check_pid > 0 else "Play", "EditorIcons")
	check_info.visible = not message.is_empty() or check_pid > 0 or not check_state.is_empty()
	var status := message
	if status.is_empty():
		if check_pid > 0 and not check_state.get("done", false): status = "Checking"
		elif check_state.get("done", false):
			if not check_target.is_empty() and ending_routes.has(check_target): status = "Route found"
			elif not check_state.get("issues", []).is_empty(): status = "Incomplete"
			elif not check_target.is_empty(): status = "No route found"
			elif covered < total: status = "Unreached dialogue"
			else: status = "Passed"
	check_info.text = "%s · %d/%d lines" % [status, covered, total] if total > 0 else status
	check_info.tooltip_text = "Show verification details"

func show_check_details() -> void:
	var lines: Array[String] = []
	if check_state.has("runs"): lines.append("Started %d of %d queued playthroughs" % [check_state.runs, check_state.queued])
	for label in check_state.get("total", {}):
		var total: int = int(check_state.total[label])
		var count: int = int(check_state.covered.get(label, 0))
		if count < total: lines.append("%s  ·  %d/%d dialogue reached" % [label, count, total])
	lines.append_array(check_state.get("issues", []))
	if not lines.is_empty(): show_condition("\n".join(lines), check_info)

func open_label(label: String, follow := false) -> void:
	if not board.nodes.has(label): return
	var node: GraphNode = cards.get(label)
	var anchor := node.position_offset if node else Vector2.INF
	focus = "" if not follow and focus == label else label
	trace = ""
	render_view(label, anchor, follow)

func open_trace(variable: String) -> void:
	if not cards.has(focus): return
	var anchor: Vector2 = cards[focus].position_offset
	trace = "" if trace == variable else variable
	render_view(focus, anchor)

func render_view(label := "", anchor := Vector2.INF, follow := false) -> void:
	view_generation += 1
	var prior_scroll := graph.scroll_offset
	if is_instance_valid(condition_popup): condition_popup.hide()
	graph.clear_connections()
	for item in cards.values(): item.free()
	cards.clear()
	for child in overlay.get_children(): child.free()
	wires.clear()
	arrows.clear()
	caption_stems.clear()
	highlighted_paths.clear()
	overlay.queue_redraw()
	render_overview()
	graph.minimap_enabled = cards.size() > 1
	empty.visible = cards.is_empty()
	var count := 0
	for links in exits.values(): count += links.size()
	summary.text = "%d labels  ·  %d transitions" % [cards.size(), count]
	if board.dynamic_targets: summary.text += "  ·  %d dynamic targets" % board.dynamic_targets
	restore_view.call_deferred(label, anchor, follow, prior_scroll, view_generation)
	dirty = true

func restore_view(label: String, anchor: Vector2, follow: bool, prior_scroll: Vector2, generation: int) -> void:
	if generation != view_generation: return
	var node: GraphNode = cards.get(label)
	var offset := prior_scroll
	if node != null and follow:
		offset = (node.position_offset + node.size / 2.0) * graph.zoom - graph.size / 2.0
	elif node != null and anchor != Vector2.INF:
		offset += (node.position_offset - anchor) * graph.zoom
	graph.scroll_offset = offset

func new_node(key: String, width: int, selected := false) -> GraphNode:
	var node := GraphNode.new()
	node.custom_minimum_size.x = px(width)
	node.selectable = false
	node.draggable = false
	node.add_theme_constant_override("separation", px(4 if selected else 2))
	node.set_meta("story_label", key)
	node.add_theme_stylebox_override("titlebar", StyleBoxEmpty.new())
	graph.add_child(node)
	cards[key] = node
	node.resized.connect(func(): dirty = true)
	return node

func coverage_style(state: Dictionary, label: String) -> Vector4i:
	return Vector4i(int(state.get("total", {}).get(label, 0)), int(state.get("covered", {}).get(label, 0)),
		int(state.get("visited", {}).has(label)), int(not state.get("done", false) and state.get("active", "") == label))

func set_live_trace(state: Dictionary) -> void:
	live_trace = state
	refresh_live_trace()

func refresh_live_trace() -> void:
	var file: String = live_trace.get("file", "")
	var label := ""
	var from := ""
	if live_trace.get("root", "").trim_suffix("/") == last_source_root.trim_suffix("/") and last_sources.has(file):
		if last_sources[file].sha256_text() == live_trace.get("source_hash", ""):
			label = live_trace.get("label", "")
			from = live_trace.get("from_label", "")
	if label == live_label and from == live_from: return
	var previous := live_label
	live_label = label
	live_from = from
	for key in [previous, live_label]:
		if cards.has(key): paint_node(cards[key], key, key == focus)
	for wire in wires:
		var active: bool = wire.on_route or is_live_edge(wire.from, wire.to)
		graph.set_connection_activity(wire.from.name, 0, wire.to.name, wire.port, float(active))
	dirty = true

func is_live_edge(from: GraphNode, to: GraphNode) -> bool:
	return from.get_meta("story_label") == live_from and to.get_meta("story_label") == live_label

func paint_node(node: GraphNode, key: String, selected: bool) -> void:
	var fill := surface.lerp(foreground, 0.075 if selected else 0.04)
	var border := fill.lerp(story_color if selected else foreground, 0.47 if selected else 0.18)
	var coverage := coverage_style(check_state, key)
	var total := coverage.x
	var count := coverage.y
	if coverage.z:
		fill = fill.lerp(coverage_color, lerpf(0.13, 0.44, float(count) / maxi(1, total)))
	if key == live_label: border = coverage_color
	elif route_nodes.has(key): border = data_color
	elif check_pid > 0 and coverage.w: border = coverage_color
	var style := board_style(fill, border, 7)
	if key == live_label or route_nodes.has(key): style.set_border_width_all(px(2))
	node.add_theme_stylebox_override("panel", style)
	if node.get_child_count() > 0:
		var header: Button = node.get_child(0)
		header.tooltip_text = "%s:%d" % [board.nodes[key].file, board.nodes[key].line]
		if total > 0: header.tooltip_text += "\n%d/%d dialogue reached" % [count, total]
		if key == live_label: header.tooltip_text += "\nActive in Playtest"

func label_button(label: String, follow := false) -> Button:
	var button := make_button(label, open_label.bind(label, follow))
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.custom_minimum_size.y = px(27)
	button.tooltip_text = "%s:%d" % [board.nodes[label].file, board.nodes[label].line]
	button.flat = true
	return button

func set_port(node: GraphNode, slot: int, input: bool, output: bool, color: Color) -> void:
	node.set_slot(slot, input, -1, color, output, -1, color)

func render_overview() -> void:
	var labels: Array = board.nodes.keys().filter(func(label):
		return exits.has(label) or entrances.has(label) or label == focus or route_nodes.has(label) \
			or observed_endings.has(label) or not board.nodes[label].endings.is_empty() or board.nodes[label].dialogues > 0)
	var positions := overview_order(labels)
	var bands: Array = positions.bands
	var predecessors: Dictionary = positions.parents
	var columns: Dictionary = positions.columns
	var drawable: Array = []
	for label in labels:
		var selected: bool = label == focus
		var node := new_node(label, 315 if selected else 184, selected)
		var header := label_button(label)
		header.icon = get_theme_icon("GuiTreeArrowDown" if selected else "GuiTreeArrowRight", "EditorIcons")
		header.accessibility_name = ("Collapse " if selected else "Expand ") + label
		node.add_child(header)
		paint_node(node, label, selected)
		add_endings(node, label)
		if selected: add_details(node, label)
		var values: Dictionary = route_nodes.get(label, {})
		if not values.is_empty(): add_route_variables(node, values)
		var targets := {}
		for wire in exits.get(label, []): targets.get_or_add(wire.to, []).append(wire)
		for target in targets:
			var condition := overview_condition(targets[target])
			if columns[target] - columns[label] == Vector2i(1, 0):
				drawable.append({"from": label, "to": target, "condition": condition})
			else: add_shortcut(node, target, condition)
		for target in route_edges.get(label, {}):
			if not targets.has(target) and board.nodes.has(target): add_shortcut(node, target, {})

	var input_rows := {}
	var inputs := {}
	# Only adjacent links within the visible lane distance get a wire.
	while true:
		inputs = reserve_input_rows(drawable, input_rows)
		var gaps := {}
		for link in drawable:
			var width: int = link.condition.get("width", 0)
			if width > 0: gaps[link.from] = maxi(gaps.get(link.from, 0), width + graph.bend_width + px(24))
		place_overview(bands, predecessors, gaps)
		var nearby := []
		for link in drawable:
			if absf(cards[link.to].position_offset.y - cards[link.from].position_offset.y) <= px(250):
				nearby.append(link)
			else:
				add_shortcut(cards[link.from], link.to, link.condition)
		if drawable.size() == nearby.size(): break
		drawable = nearby
	var outputs := {}
	for link in drawable:
		outputs[link.from] = true
	for label in cards:
		var node: GraphNode = cards[label]
		set_port(node, 0, inputs.has(label), outputs.has(label), story_color)
		if not inputs.has(label): continue
		var incoming: Array = inputs[label]
		incoming.sort_custom(func(a, b): return cards[a.from].position_offset.y < cards[b.from].position_offset.y)
		for index in input_rows.get(label, []).size(): set_port(node, index + 1, true, false, story_color)
		for index in incoming.size(): incoming[index].port = index if not input_rows.get(label, []).is_empty() else 0
	for link in drawable:
		var condition: Dictionary = link.condition
		var badge: Button
		if not condition.is_empty():
			badge = condition_button(condition.short, condition.full, condition.width)
			badge.flat = false
			var backing := board_style(surface, Color.TRANSPARENT, 4)
			for side in [SIDE_TOP, SIDE_BOTTOM]: backing.set_content_margin(side, px(3))
			badge.add_theme_stylebox_override("normal", backing)
		add_wire(cards[link.from], cards[link.to], link.port, badge)

func reserve_input_rows(drawable: Array, rows: Dictionary) -> Dictionary:
	var inputs := {}
	for link in drawable: inputs.get_or_add(link.to, []).append(link)
	for label in cards:
		var incoming: Array = inputs.get(label, [])
		var separate := incoming.size() > 1 and incoming.any(func(link): return not link.condition.is_empty())
		var count := incoming.size() - 1 if separate else 0
		var slots: Array = rows.get_or_add(label, [])
		while slots.size() > count:
			var slot: Control = slots.pop_back()
			slot.free()
		var node: GraphNode = cards[label]
		while slots.size() < count:
			var slot := Control.new()
			slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
			slot.custom_minimum_size.y = px(30)
			node.add_child(slot)
			slots.append(slot)
			node.move_child(slot, slots.size())
	return inputs

func overview_condition(links: Array) -> Dictionary:
	var guards: Array[String] = []
	var captions: Array[String] = []
	for wire in links:
		if wire.captions.is_empty() or "Call" in wire.captions: return {}
		var row: Dictionary = board.nodes[wire.from].rows.get(wire.output, {})
		var short = row.get("short")
		var caption: String = short if short is String and short not in ["", "Else"] else str(wire.captions[0])
		if caption not in captions: captions.append(caption)
		for guard in wire.captions:
			if guard not in guards: guards.append(guard)
	var text := " or ".join(captions)
	var font := condition_font()
	var text_width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, get_theme_font_size("font_size", "Button")).x
	return {"short": text, "full": "\n".join(guards), "width": clampi(ceili(text_width) + px(22), px(64), px(242))}

func add_shortcut(node: GraphNode, target: String, condition: Dictionary) -> void:
	var shortcut := label_button(target, true)
	shortcut.icon = get_theme_icon("GuiTreeArrowRight", "EditorIcons")
	var on_route: bool = route_edges.get(node.get_meta("story_label"), {}).has(target)
	shortcut.add_theme_color_override("font_color", data_color if on_route else story_color)
	shortcut.accessibility_name = "Go to " + target
	if not condition.is_empty(): shortcut.tooltip_text += "\n" + condition.full
	node.add_child(shortcut)

func add_endings(node: GraphNode, label: String) -> void:
	var ids: Array = board.nodes[label].endings.merged(observed_endings.get(label, {})).keys()
	ids.sort()
	var marked: Dictionary = route_endings.get(label, {})
	for id in ids:
		var on_route := marked.has(id)
		var ink := data_color if on_route else foreground
		var badge := Label.new()
		badge.text = "⚑  " + id
		badge.tooltip_text = "Ending on this route: " + id if on_route else "Ending: " + id
		badge.mouse_filter = Control.MOUSE_FILTER_PASS
		badge.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		badge.add_theme_color_override("font_color", ink)
		var style := board_style(surface.lerp(ink, 0.13 if on_route else 0.06), surface.lerp(ink, 0.55 if on_route else 0.22), 5)
		style.set_content_margin(SIDE_TOP, px(2))
		style.set_content_margin(SIDE_BOTTOM, px(2))
		badge.add_theme_stylebox_override("normal", style)
		node.add_child(badge)

func add_route_variables(node: GraphNode, values: Dictionary) -> void:
	var lines: Array[String] = []
	for name in values: lines.append("%s = %s" % [name, values[name]])
	var chip := condition_button(lines[0] if lines.size() == 1 else "%d route variables" % lines.size(), "\n".join(lines), 0)
	overlay.remove_child(chip)
	node.add_child(chip)
	chip.add_theme_color_override("font_color", data_color)

func place_overview(bands: Array, predecessors: Dictionary, gaps: Dictionary) -> void:
	var top := px(68)
	for band in bands:
		var bottom := top
		var x := px(28)
		for column in band.size():
			var y := top
			var width := px(184)
			var gap := px(114)
			for label in band[column]:
				var node: GraphNode = cards[label]
				if predecessors.has(label):
					y = maxf(y, cards[predecessors[label]].position_offset.y)
				node.position_offset = Vector2(x, y)
				var minimum := node.get_combined_minimum_size()
				y += minimum.y + px(28)
				width = maxi(width, ceili(minimum.x))
				gap = maxi(gap, gaps.get(label, 0))
			bottom = maxf(bottom, y)
			x += width + gap
		top = bottom + px(26)

func overview_order(labels: Array) -> Dictionary:
	var seeds := []
	if "start" in labels: seeds.append("start")
	for label in labels:
		if not entrances.has(label) and label not in seeds: seeds.append(label)
	seeds.append_array(labels)
	var bands := []
	var parents := {}
	var placed := {}
	var locations := {}
	for seed in seeds:
		if placed.has(seed): continue
		var columns := [[seed]]
		placed[seed] = true
		var column := 0
		while column < columns.size():
			var next := []
			for label in columns[column]:
				locations[label] = Vector2i(column, bands.size())
				for wire in exits.get(label, []):
					if placed.has(wire.to): continue
					placed[wire.to] = true
					parents[wire.to] = label
					next.append(wire.to)
			if not next.is_empty(): columns.append(next)
			column += 1
		bands.append(columns)
	return {"bands": bands, "parents": parents, "columns": locations}

func write_groups(rows: Dictionary) -> Dictionary:
	var groups := {}
	for id in rows:
		if rows[id].kind == "write": groups.get_or_add(rows[id].text, []).append(id)
	return groups

func add_details(node: GraphNode, label: String) -> void:
	var entry: Dictionary = board.nodes[label]
	var location := detail_label(node, "%s:%d" % [str(entry.file).get_file(), entry.line], true)
	location.tooltip_text = "%s:%d" % [entry.file, entry.line]
	node.add_child(location)
	var variations: Dictionary = entry.get("variations", {})
	if not variations.is_empty():
		node.add_child(HSeparator.new())
		var heading := detail_label(node, "Local variations")
		heading.tooltip_text = "The paths merge again in this label."
		node.add_child(heading)
		for predicate in variations:
			var variation: Dictionary = variations[predicate]
			var condition := detail_label(node, predicate)
			condition.add_theme_font_override("font", condition_font())
			var examples: String = "\n\n".join(variation.examples)
			condition.tooltip_text = examples if not examples.is_empty() else predicate
			node.add_child(condition)
			var caption := " · ".join(variation.effects.keys())
			if variation.checks > 1: caption += "  ·  %d checks" % variation.checks
			node.add_child(detail_label(node, caption, true))
		var outgoing: Array = exits.get(label, [])
		if outgoing.size() == 1 and outgoing[0].captions.is_empty() and outgoing[0].to != label:
			var next := label_button(outgoing[0].to, true)
			next.text = "Continues to " + str(outgoing[0].to)
			next.icon = get_theme_icon("GuiTreeArrowRight", "EditorIcons")
			next.add_theme_color_override("font_color", story_color)
			node.add_child(next)
	var writes := write_groups(entry.rows)
	if writes.is_empty(): return
	node.add_child(HSeparator.new())
	for variable in writes:
		var chip := make_button(variable, open_trace.bind(variable))
		chip.alignment = HORIZONTAL_ALIGNMENT_LEFT
		chip.tooltip_text = "Show checks for " + variable.trim_prefix("Set ")
		chip.add_theme_stylebox_override("normal", board_style(surface.lerp(data_color, 0.10 if variable != trace else 0.24), surface.lerp(data_color, 0.55), 5))
		chip.add_theme_color_override("font_color", data_color)
		node.add_child(chip)
		if variable == trace: add_variable_checks(node, label, writes[variable])

func detail_label(node: GraphNode, caption: String, muted := false) -> Label:
	var label := Label.new()
	# Measure wrapping at the card's content width before GraphNode fits its rows.
	var margins := node.get_theme_stylebox("panel").get_minimum_size().x + node.get_theme_stylebox("slot").get_minimum_size().x
	label.size.x = maxf(1.0, node.custom_minimum_size.x - margins)
	label.text = caption
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if muted: label.modulate.a = 0.78
	return label

func add_variable_checks(node: GraphNode, label: String, writes: Array) -> void:
	var destinations := {}
	for port in writes:
		for wire in variable_links.get(label, {}).get(port, []):
			var checks: Dictionary = destinations.get_or_add(wire.to, {})
			for caption in wire.captions: checks[caption] = true
	if destinations.is_empty():
		node.add_child(detail_label(node, "No checks in other labels.", true))
		return
	for target in destinations:
		var link := label_button(target, true)
		link.icon = get_theme_icon("GuiTreeArrowRight", "EditorIcons")
		link.add_theme_color_override("font_color", data_color)
		node.add_child(link)
		for caption in destinations[target]:
			var condition := detail_label(node, caption, true)
			condition.add_theme_font_override("font", condition_font())
			node.add_child(condition)

func condition_font() -> Font:
	return get_theme_font("source", "EditorFonts") if has_theme_font("source", "EditorFonts") else get_theme_font("font", "Button")

func condition_button(caption: String, full: String, width: int) -> Button:
	var badge := Button.new()
	badge.text = caption.replace("\n", " ")
	badge.pressed.connect(show_condition.bind(full, badge), CONNECT_DEFERRED)
	badge.flat = true
	badge.alignment = HORIZONTAL_ALIGNMENT_LEFT
	badge.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	badge.custom_minimum_size.x = width
	badge.tooltip_text = full
	badge.accessibility_name = "Show full condition: " + caption
	badge.add_theme_font_override("font", condition_font())
	badge.add_theme_color_override("font_color", foreground)
	overlay.add_child(badge)
	badge.resized.connect(func(): dirty = true)
	badge.reset_size()
	return badge

func add_wire(from: GraphNode, to: GraphNode, port: int, badge: Button = null) -> void:
	var on_route: bool = route_edges.get(from.get_meta("story_label"), {}).has(to.get_meta("story_label"))
	wires.append({"from": from, "to": to, "port": port, "badge": badge, "on_route": on_route})
	if on_route and badge: badge.add_theme_color_override("font_color", data_color)
	graph.connect_node(from.name, 0, to.name, port)
	if on_route or is_live_edge(from, to): graph.set_connection_activity(from.name, 0, to.name, port, 1.0)
	if badge:
		for event in [&"mouse_entered", &"mouse_exited", &"focus_entered", &"focus_exited"]:
			badge.connect(event, func(): dirty = true)

func show_condition(text: String, anchor: Button) -> void:
	if not is_instance_valid(anchor): return
	if is_instance_valid(condition_popup): condition_popup.queue_free()
	condition_popup = PopupPanel.new()
	condition_popup.add_theme_stylebox_override("panel", board_style(surface, surface.lerp(foreground, 0.24), 8))
	var body := RichTextLabel.new()
	body.text = text
	body.selection_enabled = true
	body.context_menu_enabled = true
	body.focus_mode = Control.FOCUS_ALL
	body.custom_minimum_size = Vector2(px(410), px(120))
	condition_popup.add_child(body)
	add_child(condition_popup)
	var at := anchor.get_global_rect().end
	condition_popup.popup_on_parent(Rect2i(Vector2i(at.x - anchor.size.x * anchor.scale.x, at.y + px(6)), Vector2i(px(430), px(150))))
	body.grab_focus()

func _process(_delta: float) -> void:
	poll_check()
	if not is_visible_in_tree() or graph == null: return
	var view := Vector3(graph.scroll_offset.x, graph.scroll_offset.y, graph.zoom)
	if not dirty and view == last_view: return
	if view != last_view:
		grid_material.set_shader_parameter("grid_view", Vector4(view.x, view.y, graph.snapping_distance * view.z, clampf(view.z - 0.4, 0.0, 1.0)))
	last_view = view
	dirty = false
	position_wires()

func position_wires() -> void:
	arrows.clear()
	caption_stems.clear()
	highlighted_paths.clear()
	var zoom := graph.zoom
	var scroll := graph.scroll_offset
	var viewport := Rect2(Vector2.ZERO, graph.size)
	var arrow_bounds := viewport.grow(px(14) * zoom)
	for wire in wires:
		var to: GraphNode = wire.to
		var finish := (to.position_offset + to.get_input_port_position(wire.port)) * zoom - scroll
		var color := coverage_color if is_live_edge(wire.from, to) else data_color if wire.on_route else story_color
		if arrow_bounds.has_point(finish):
			arrows.append({"tip": finish - Vector2.RIGHT * px(6) * zoom, "color": color})
		var badge: Button = wire.badge
		if not badge: continue
		var extent := badge.size * zoom
		var anchor := finish - Vector2.RIGHT * (extent.x / 2.0 + px(12) * zoom)
		var position := anchor - Vector2(extent.x / 2.0, extent.y + px(5) * zoom)
		badge.visible = position.y > px(35) and viewport.intersects(Rect2(position, extent))
		if badge.visible:
			badge.scale = Vector2.ONE * zoom
			badge.position = position
			caption_stems.append({"anchor": anchor, "color": color})
			if badge.is_hovered() or badge.has_focus():
				var from: GraphNode = wire.from
				var start := (from.position_offset + from.get_output_port_position(0)) * zoom - scroll
				highlighted_paths.append(graph.get_connection_line(start, finish))
	overlay.queue_redraw()

func draw_arrows() -> void:
	for path in highlighted_paths:
		overlay.draw_polyline(path, story_color.lightened(0.35), px(2), true)
	for stem in caption_stems:
		overlay.draw_line(stem.anchor - Vector2.DOWN * px(5) * graph.zoom, stem.anchor, stem.color, px(1), true)
	var offset := Vector2.LEFT * px(8) * graph.zoom
	var side := Vector2.DOWN * px(3) * graph.zoom
	for arrow in arrows:
		var tip: Vector2 = arrow.tip
		var base: Vector2 = tip + offset
		overlay.draw_colored_polygon(PackedVector2Array([tip, base + side, base - side]), arrow.color)
