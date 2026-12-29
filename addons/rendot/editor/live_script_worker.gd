extends SceneTree

const ProjectService = preload("res://addons/rendot/editor/project_service.gd")

func _initialize() -> void:
	var arguments := OS.get_cmdline_user_args()
	if arguments.size() != 1:
		quit(1)
		return
	var job := arguments[0]
	var input := FileAccess.open(job + ".request", FileAccess.READ)
	var request = input.get_var() if input != null else null
	if input != null: input.close()
	var error := "Cannot read the live preview request."
	if request is Dictionary and request.get("config") is String and request.get("edits") is Dictionary and request.get("hashes") is Dictionary:
		error = compile_preview(job, request)
	var status := preload("res://addons/rendot/runtime/file_output.gd").publish(job + ".result", JSON.stringify({"error": error}).to_utf8_buffer())
	if status != OK: push_error("Cannot write live preview result: " + error_string(status))
	quit(0 if error.is_empty() and status == OK else 1)

func compile_preview(job: String, request: Dictionary) -> String:
	var result := ProjectService.new().build_registration(request.config, ProjectService.BuildMode.LIVE, {"edits": request.edits, "hashes": request.hashes})
	if not result.success: return result.message
	var file := FileAccess.open(job, FileAccess.WRITE)
	if file == null: return "Cannot write the compiled script: " + error_string(FileAccess.get_open_error())
	var stored := file.store_var({"program": result.program, "edits": request.edits})
	file.flush()
	var status := file.get_error() if stored else ERR_FILE_CANT_WRITE
	file.close()
	return "" if status == OK else "Cannot write the compiled script: " + error_string(status)
