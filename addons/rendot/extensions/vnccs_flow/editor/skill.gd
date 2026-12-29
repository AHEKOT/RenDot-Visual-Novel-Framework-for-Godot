@tool
extends RefCounted

const NAME := "rendot-flow-character-create"
const SOURCE := "res://addons/rendot/extensions/vnccs_flow/skills/" + NAME
const FILES := ["SKILL.md", "agents/openai.yaml", "references/rendot.md", "references/rig.md", "references/wardrobe.md"]

static func install(root := "res://.agents/skills") -> String:
	var target := root.path_join(NAME)
	if DirAccess.dir_exists_absolute(target):
		for file in FILES:
			if FileAccess.get_sha256(target.path_join(file)) != FileAccess.get_sha256(SOURCE.path_join(file)):
				return "A different skill already exists at %s. Your files were left unchanged." % target
		return "Already installed in this project."
	var staging := target + ".tmp-" + str(Time.get_ticks_usec())
	var status := DirAccess.make_dir_recursive_absolute(staging)
	if status != OK: return "Cannot create the skills directory. " + error_string(status)
	for file in FILES:
		var path := staging.path_join(file)
		status = DirAccess.make_dir_recursive_absolute(path.get_base_dir())
		if status == OK: status = DirAccess.copy_absolute(SOURCE.path_join(file), path)
		if status != OK: break
	if status == OK: status = DirAccess.rename_absolute(staging, target)
	if status == OK: return "Installed in %s. Start a new chat and use $%s." % [target, NAME]
	for file in FILES:
		if FileAccess.file_exists(staging.path_join(file)): DirAccess.remove_absolute(staging.path_join(file))
	for dir in ["agents", "references", ""]:
		if DirAccess.dir_exists_absolute(staging.path_join(dir)): DirAccess.remove_absolute(staging.path_join(dir))
	return "Cannot install the skill. " + error_string(status)
