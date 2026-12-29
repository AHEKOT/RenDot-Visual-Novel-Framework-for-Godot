@tool
extends Node

const Server = preload("res://addons/rendot/extensions/localization_mcp/mcp_server.gd")
const Agent = preload("res://addons/rendot/extensions/localization_mcp/agent.gd")
const Dialog = preload("res://addons/rendot/extensions/localization_mcp/dialog.gd")
const Progress = preload("res://addons/rendot/extensions/localization_mcp/progress_dialog.gd")
const SpriteBatch = preload("res://addons/rendot/extensions/vnccs_sprites/batch.gd")
const SpriteSetup = preload("res://addons/rendot/extensions/vnccs_sprites/mcp_setup.gd")
const SpriteSides = preload("../vnccs_sprites/mcp_sides.gd")
const Backgrounds = preload("../vnccs_sprites/mcp_backgrounds.gd")
const Scenes = preload("../vnccs_sprites/mcp_scenes.gd")
const Backgrounds3D = preload("../vnccs_sprites/mcp_backgrounds_3d.gd")
const SpritePose = preload("res://addons/rendot/extensions/vnccs_sprites/mcp_pose.gd")
const Retag = preload("res://addons/rendot/extensions/vnccs_sprites/retag.gd")
const Flow = preload("res://addons/rendot/extensions/vnccs_flow/editor/tools.gd")
const KanbanTools = preload("res://addons/rendot/extensions/kanban/mcp_tools.gd")
const Connection = preload("res://addons/rendot/extensions/localization_mcp/connection.gd")
const Development = preload("res://addons/rendot/extensions/development_mcp/tools.gd")

var panel: Control
var sprite_batch: SpriteBatch
var sprite_setup := SpriteSetup.new()
var sprite_pose := SpritePose.new()
var sprite_sides := SpriteSides.new()
var backgrounds := Backgrounds.new()
var scenes := Scenes.new()
var backgrounds_3d := Backgrounds3D.new()
var retag := Retag.new()
var kanban: KanbanTools
var connection := Connection.new(ProjectSettings.globalize_path("res://"))
var connection_dialog: AcceptDialog
var development: Development
var connection_status := "Open the project in the graphical Godot editor to use RenDot MCP."

func _init(localization: Control, sprites: SpriteBatch, board: KanbanTools.Board) -> void:
	panel = localization
	sprite_batch = sprites
	kanban = KanbanTools.new(board)
	sprite_setup.batch = sprites
	add_child(sprite_setup)

static func catalog(with_development := true) -> Dictionary:
	var definitions := Agent.definitions() + SpriteBatch.tools() + KanbanTools.definitions() + Flow.definitions()
	definitions.append(SpriteSetup.tool())
	definitions.append(SpritePose.tool())
	definitions.append(SpriteSides.tool())
	definitions.append_array(Backgrounds.tools())
	definitions.append(Backgrounds3D.tool())
	definitions.append_array(Scenes.tools())
	definitions.append(Retag.tool())
	var instructions := "\n\n".join([Agent.INSTRUCTIONS, SpriteSides.INSTRUCTIONS, Backgrounds.INSTRUCTIONS, Backgrounds3D.INSTRUCTIONS, Scenes.INSTRUCTIONS, SpritePose.INSTRUCTIONS, SpriteSetup.INSTRUCTIONS, SpriteBatch.INSTRUCTIONS, Retag.INSTRUCTIONS, KanbanTools.INSTRUCTIONS, Flow.INSTRUCTIONS])
	if with_development:
		definitions.append_array(Development.definitions())
		instructions += "\n\n" + Development.INSTRUCTIONS
	return {"tools": definitions, "instructions": instructions}

static func create_server(with_development: bool) -> Server:
	var listener := Server.new()
	var published := catalog(with_development)
	listener.tools = published.tools
	for tool in listener.tools:
		if Development.supports(tool.name): listener.tool_timeouts[tool.name] = 180000
	listener.tool_timeouts[SpriteSetup.TOOL] = 180000
	listener.tool_timeouts[SpritePose.TOOL] = 180000
	listener.tool_timeouts[SpriteSides.TOOL] = 180000
	listener.tool_timeouts[Backgrounds.TOOL] = 180000
	listener.tool_timeouts[Backgrounds3D.TOOL] = 180000
	for tool in Scenes.tools(): listener.tool_timeouts[tool.name] = Connection.SCENE_TIMEOUT_SEC * 1000
	for tool in Flow.definitions(): listener.tool_timeouts[tool.name] = 180000
	listener.instructions = published.instructions
	return listener

func _ready() -> void:
	var agent := Agent.new(panel)
	var dialog := Dialog.new()
	dialog.setup(panel, agent)
	add_child(dialog)
	var progress := Progress.new()
	progress.setup(panel, agent)
	add_child(progress)
	panel.set_localization_agent(agent, dialog.open)
	var refresh := Timer.new()
	refresh.wait_time = 1.0
	refresh.autostart = true
	refresh.timeout.connect(func():
		if not panel.is_visible_in_tree() and not progress.visible: return
		var catalog: Translation = panel.catalog()
		var changed := catalog != null and agent.refresh_from_disk(catalog.locale)
		if progress.visible and (catalog == null or catalog.locale != progress.locale):
			changed = agent.refresh_from_disk(progress.locale) or changed
		if changed: panel.agent_changed())
	add_child(refresh)

	if DisplayServer.get_name() == "headless": return
	var listener := create_server(development != null)
	listener.dispatch = func(name: String, args: Dictionary) -> Dictionary:
		if development != null and Development.supports(name): return await development.dispatch(name, args)
		if name.begins_with(Flow.PREFIX):
			if name == Flow.PREFIX + "preview": return await Flow.preview(get_tree(), panel.config, args)
			var result := Flow.dispatch(panel.config, name, args)
			if not result.has("error") and name != Flow.PREFIX + "inspect": EditorInterface.get_resource_filesystem().scan()
			return result
		if name == Retag.TOOL: return retag.dispatch(panel.config, args)
		if name == SpriteSides.TOOL: return await sprite_sides.dispatch(panel.config, args)
		if name in [Backgrounds.TOOL, Backgrounds.STYLES]: return await backgrounds.dispatch(panel.config, name, args)
		if name.begins_with(Scenes.PREFIX): return await scenes.dispatch(panel.config,name,args)
		if name == Backgrounds3D.TOOL: return await backgrounds_3d.dispatch(panel.config, args)
		if name == SpritePose.TOOL:
			return await sprite_pose.route(panel.config, args)
		if name == SpriteSetup.TOOL: return await sprite_setup.dispatch(panel.config, args)
		if name.begins_with("rendot_sprites_"): return sprite_batch.dispatch(name, args)
		if name.begins_with(KanbanTools.PREFIX): return kanban.dispatch(name, args)
		return await agent.dispatch(name, args)
	add_child(listener)
	var error := await connection.start(listener)
	if not is_inside_tree(): return
	if error != OK:
		connection_status = "RenDot MCP is already running in another editor for this project." if connection.already_running else "RenDot MCP could not start on localhost. " + error_string(error)
		push_warning(connection_status)
		return
	connection_status = "Use the URL and bearer token to add a Streamable HTTP connection in your local MCP client."
	if connection.address_changed:
		connection_status += " The previous port was unavailable. Update any saved connection with the new URL and token."
		push_warning("RenDot MCP started on a new port. Update the client connection from Project → Tools → RenDot MCP Connection.")
	if connection.storage_error != OK:
		connection_status += " This connection could not be fully saved to the project cache. " + error_string(connection.storage_error)
		push_warning("RenDot MCP could not save its connection information. " + error_string(connection.storage_error))

func show_connection() -> void:
	var scale := EditorInterface.get_editor_scale()
	if not is_instance_valid(connection_dialog):
		connection_dialog = AcceptDialog.new()
		connection_dialog.title = "RenDot MCP Connection"
		connection_dialog.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		connection_dialog.get_ok_button().text = "Close"
		var body := VBoxContainer.new()
		connection_dialog.add_child(body)
		var status := Label.new()
		status.custom_minimum_size.x = 460 * scale
		status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		status.text = connection_status
		body.add_child(status)
		if not connection.record.is_empty():
			var url := LineEdit.new()
			url.editable = false
			url.text = connection.record.url
			body.add_child(url)
			connection_dialog.add_button("Copy URL", true, "url")
			connection_dialog.add_button("Copy Token", true, "token")
			connection_dialog.add_button("Copy Codex Config", true, "codex")
			connection_dialog.custom_action.connect(func(action: StringName):
				var copied: String = connection.codex_config() if action == &"codex" else connection.record[action]
				DisplayServer.clipboard_set(copied)
				var message := "Codex config copied. Paste it into your private user config." if action == &"codex" else "Connection %s copied." % action
				EditorInterface.get_editor_toaster().push_toast(message))
		EditorInterface.get_base_control().add_child(connection_dialog)
	connection_dialog.popup_centered()

func _exit_tree() -> void:
	if is_instance_valid(connection_dialog): connection_dialog.queue_free()
	if development != null: development.playtests.clear_request()
	connection.close()
