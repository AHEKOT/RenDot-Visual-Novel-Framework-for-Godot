@tool
extends RefCounted
## Run the bundled measurement recipe without touching an interactive Blender session.
const Files = preload("sprite_replacement.gd")
const SCRIPT := "res://addons/rendot/extensions/vnccs_sprites/skills/rendot-backgrounds-3d/scripts/blockout.py"
const POINT := {"type":"array", "items":{"type":"number"}, "minItems":2, "maxItems":2}
const VECTOR := {"type":"array", "items":{"type":"number"}, "minItems":3, "maxItems":3}
const POSITIVE := {"type":"number", "exclusiveMinimum":0}
const PART := {"type":"object", "additionalProperties":false,
	"required":["name","outline","origin","normal","thickness","color"], "properties":{
	"name":{"type":"string","minLength":1},
	"outline":{"type":"array","items":POINT,"minItems":3,"maxItems":512,"description":"Simple contour in primary source pixels, top left origin."},
	"origin":VECTOR, "normal":VECTOR, "thickness":POSITIVE,
	"color":{"type":"string","pattern":"^[0-9A-Fa-f]{6}$","description":"Base sRGB color without #."},
	"paint":{"type":"boolean","description":"Project the primary image on an unobstructed front face. Defaults to false."}
}}
const PLAN := {"type":"object","additionalProperties":false,"required":["eye","target","focal_px","parts"],
	"description":"Required for blockout. Use Blender Z-up metres and full-resolution pixels. Each part uses a point (origin) on its front plane, its world normal and thickness behind it.",
	"properties":{"eye":VECTOR,"target":VECTOR,"focal_px":POSITIVE,"principal":POINT,
	"parts":{"type":"array","minItems":1,"maxItems":256,"items":PART}}}

static func vector(value: Variant, count: int) -> bool:
	if not value is Array or value.size() != count: return false
	for item in value:
		if typeof(item) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(item): return false
	return true

static func positive(value: Variant) -> bool:
	return typeof(value) in [TYPE_INT,TYPE_FLOAT] and is_finite(value) and value > 0

static func validate(plan: Variant, image: Dictionary) -> String:
	if not plan is Dictionary or not vector(plan.get("eye"),3) or not vector(plan.get("target"),3) \
			or plan.eye == plan.target or not positive(plan.get("focal_px")) \
			or (plan.has("principal") and not vector(plan.principal,2)):
		return "Supply distinct eye and target points and a positive focal_px."
	if not plan.get("parts") is Array or plan.parts.is_empty() or plan.parts.size() > 256: return "Supply 1 to 256 parts."
	var names := {}
	for part in plan.parts:
		if not part is Dictionary or not part.get("name") is String or part.name.strip_edges().is_empty() or names.has(part.name):
			return "Give each part a distinct name."
		names[part.name] = true
		if not vector(part.get("origin"),3) or not vector(part.get("normal"),3) or Vector3(part.normal[0],part.normal[1],part.normal[2]).is_zero_approx() \
				or not positive(part.get("thickness")): return "Check the plane and thickness of " + part.name
		if not part.get("color") is String or part.color.length() != 6 or not part.color.is_valid_html_color() or not part.get("paint",false) is bool:
			return "Use a six-digit sRGB color and boolean paint for " + part.name
		if not part.get("outline") is Array or part.outline.size() < 3 or part.outline.size() > 512: return "Use 3 to 512 corners per part."
		for point in part.outline:
			if not vector(point,2) or point[0] < 0 or point[1] < 0 or point[0] > image.width or point[1] > image.height:
				return "Use original image pixels for " + part.name
	return ""

static func executable() -> String:
	var binary := "blender.exe" if OS.get_name() == "Windows" else "blender"
	if Engine.is_editor_hint():
		var settings := EditorInterface.get_editor_settings()
		var key := "filesystem/import/blender/blender_path"
		if settings.has_setting(key):
			var configured := str(settings.get_setting(key))
			if configured.is_absolute_path():
				if DirAccess.dir_exists_absolute(configured): configured = configured.path_join(binary)
				if FileAccess.file_exists(configured): return configured
	var mac := "/Applications/Blender.app/Contents/MacOS/Blender"
	if OS.get_name() == "macOS" and FileAccess.file_exists(mac): return mac
	for directory in OS.get_environment("PATH").split(";" if OS.get_name() == "Windows" else ":", false):
		if directory.is_absolute_path() and FileAccess.file_exists(directory.path_join(binary)): return directory.path_join(binary)
	return ""

static func build(tree: SceneTree, manifest: String, data: Dictionary, plan: Variant) -> Dictionary:
	var issue := validate(plan, data.images[0])
	if not issue.is_empty(): return {"error":issue}
	var blender := executable()
	if blender.is_empty() or not FileAccess.file_exists(SCRIPT):
		return {"error":"Locate Blender in Godot editor settings and check the bundled reconstruction skill."}
	var folder := manifest.get_base_dir()
	for name in ["blockout.json","blockout.blend","candidate.glb","exporting.glb","blockout-error.txt"]:
		var path := folder.path_join(name)
		if not Files.safe_directory(path) or FileAccess.file_exists(path):
			return {"error":"A build already started or files exist. Inspect this draft or prepare another one."}
	for index in data.images.size():
		var path := folder.path_join("source_%d.png" % index)
		if not Files.safe_directory(path) or not FileAccess.file_exists(path): return {"error":"Missing or unsafe source image."}
	var record := FileAccess.open(folder.path_join("blockout.json"),FileAccess.WRITE)
	if not record or not record.store_string(JSON.stringify(plan,"",true,true)): return {"error":"Cannot write blockout measurements."}
	record.close()
	var pid := OS.create_process(blender, ["--background","--factory-startup","--disable-autoexec","--python-exit-code","1",
		"--python",ProjectSettings.globalize_path(SCRIPT),"--",ProjectSettings.globalize_path(manifest)])
	if pid < 0: return {"error":"Cannot start Blender. Check the editor's Blender path."}
	var deadline := Time.get_ticks_msec() + 150000
	while OS.is_process_running(pid):
		if Time.get_ticks_msec() > deadline: return {"error":"Blender is still running. Inspect this draft later."}
		await tree.create_timer(0.2).timeout
	var error := folder.path_join("blockout-error.txt")
	if Files.safe_directory(error) and FileAccess.file_exists(error): return {"error":FileAccess.get_file_as_string(error).left(500)}
	if not FileAccess.file_exists(folder.path_join("candidate.glb")): return {"error":"Blender did not produce a candidate. Check the editor output."}
	return {}
