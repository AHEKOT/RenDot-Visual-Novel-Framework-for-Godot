@tool
extends RefCounted
## Resolve installed families in the editor. Saved resources contain font data.
const FontGroup = preload("res://addons/rendot/presentation/font_group.gd")
const Model = preload("res://addons/rendot/editor/project_model.gd")

static func game_for_path(path: String) -> Resource:
	for registration: String in Model.registrations():
		if path.begins_with(registration.get_base_dir() + "/"): return load(registration)
	return null

static func package_family(family: String, directory: String) -> Dictionary:
	var source := OS.get_system_font_path(family)
	if source.is_empty(): return {"error": "The system did not provide a font file for " + family + "."}
	var system := SystemFont.new()
	system.font_names = [family]
	system.allow_system_fallback = false
	var rids := system.get_rids()
	var server := TextServerManager.get_primary_interface()
	if rids.is_empty() or server.font_get_name(rids[0]).is_empty():
		return {"error": "Godot cannot read this installed font. Choose its TTF or OTF file."}
	var file := FontFile.new()
	file.data = FileAccess.get_file_as_bytes(source)
	file.allow_system_fallback = false
	if file.data.is_empty() or file.get_font_name().is_empty(): return {"error": "Cannot copy font data from " + source}
	var selected: Font = file
	var index := server.font_get_face_index(rids[0])
	var axes := server.font_get_variation_coordinates(rids[0])
	if index != 0 or not axes.is_empty():
		var variation := FontVariation.new()
		variation.base_font = file
		variation.variation_face_index = index
		variation.variation_opentype = axes
		selected = variation
	var path := directory.path_join("%s-%s.res" % [family.validate_filename(), FileAccess.get_sha256(source).left(12)])
	if FileAccess.file_exists(path):
		var existing := ResourceLoader.load(path) as Font
		if existing == null or not font_error(existing).is_empty(): return {"error": "Invalid bundled font at " + path}
		return {"font": existing}
	var err := DirAccess.make_dir_recursive_absolute(directory)
	if err == OK: err = ResourceSaver.save(selected, path, ResourceSaver.FLAG_COMPRESS)
	if err != OK: return {"error": "Cannot save bundled font: " + error_string(err)}
	selected.take_over_path(path)
	return {"font": selected}

static func font_error(font: Font, seen := {}) -> String:
	if font == null or seen.has(font): return ""
	seen[font] = true
	if font is SystemFont: return "Choose a bundled font or copy an installed family using the font selector."
	if not font.resource_path.is_empty() and not font.resource_path.begins_with("res://"): return "Font must be saved inside the project."
	if font is FontFile and font.allow_system_fallback: return "Turn off Allow System Fallback and assign bundled fallback fonts where needed."
	if font is FontGroup and not font.error.is_empty(): return font.error
	if font is FontVariation:
		if font.base_font == null: return "Choose a bundled base font for the font variation."
		var problem := font_error(font.base_font, seen)
		if not problem.is_empty(): return problem
	for fallback in font.fallbacks:
		var problem := font_error(fallback, seen)
		if not problem.is_empty(): return problem
	return ""

static func configure_import(path: String) -> Error:
	var metadata := ConfigFile.new()
	var sidecar := path + ".import"
	if FileAccess.file_exists(sidecar):
		var err := metadata.load(sidecar)
		if err != OK: return err
	else:
		metadata.set_value("remap", "importer", "font_data_dynamic")
		metadata.set_value("remap", "type", "FontFile")
	metadata.set_value("params", "allow_system_fallback", false)
	return metadata.save(sidecar)

# Traversing scene states also covers inactive variants and instanced components.
static func audit(resource: Resource, owner_path: String, seen: Dictionary, issues: Array) -> void:
	if resource == null or seen.has(resource): return
	if not (resource is Font or resource is Theme or resource is PackedScene): return
	seen[resource] = true
	if resource is Font:
		var problem := font_error(resource)
		if not problem.is_empty(): issues.append({"file": owner_path, "line": 1, "code": "bundled-font", "severity": "error", "message": problem + " " + resource.resource_path})
	elif resource is Theme:
		audit(resource.default_font, owner_path, seen, issues)
		for type in resource.get_font_type_list():
			for key in resource.get_font_list(type):
				audit(resource.get_font(key, type), owner_path, seen, issues)
	else:
		var state: SceneState = resource.get_state()
		for i in state.get_node_count():
			audit(state.get_node_instance(i), resource.resource_path, seen, issues)
			for j in state.get_node_property_count(i):
				var value = state.get_node_property_value(i, j)
				if value is Resource: audit(value, resource.resource_path, seen, issues)
