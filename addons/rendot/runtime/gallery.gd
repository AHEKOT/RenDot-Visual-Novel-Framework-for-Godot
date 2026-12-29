@tool
extends RefCounted
## Serializable image-gallery definitions; unlocks use the independent seen-image store.
const BUTTON_PLACEMENT := ["xalign", "yalign", "align", "pos", "xpos", "ypos", "anchor", "xanchor", "yanchor", "offset", "xoffset", "yoffset", "xycenter", "xcenter", "ycenter"]
const QUERIES := ["make_button", "get_sensitive", "get_fraction", "Action"]
# Next and Previous are also MusicRoom actions. Dispatch by owner without
# changing other receivers' expression and screen bindings.
const NAVIGATION := ["Next", "Previous", "ToggleSlideshow", "Return"]
const METHODS := ["button", "image", "display", "unlock_image", "unlock", "condition", "allprior", "transform"] + QUERIES
const FLAGS := ["navigation", "unlocked_advance", "span_buttons"]
const TRANSITIONS := ["transition", "enter_transition", "intra_transition", "exit_transition"]
const PROPERTIES := ["locked_button", "hover_border", "idle_border", "slideshow_delay", "image_screen"] + FLAGS + TRANSITIONS
static func create() -> Dictionary:
	return {"constructor": "Gallery", "navigation": false, "span_buttons": false, "unlocked_advance": false, "slideshow": false, "slideshow_delay": 5.0, "transition": null, "image_screen": "_gallery", "buttons": {}, "current": "", "gates": {}, "locked_button": null, "idle_border": null, "hover_border": null, "args": [], "kwargs": {}}

static func property_error(key: String, value) -> String:
	if key in FLAGS and not value is bool: return "Gallery." + key + " requires a Boolean."
	if key == "slideshow_delay" and (not (value is float or value is int) or not is_finite(value) or value <= 0):
		return "Gallery.slideshow_delay requires a positive number of seconds."
	if key == "image_screen" and (not value is String or value.is_empty()): return "Gallery.image_screen requires a screen name."
	return ""

static func action_error(method: String, count: int, keywords: Array) -> String:
	if method in ["Next", "Previous"]:
		if count + keywords.size() > 1 or not keywords.is_empty() and keywords != ["unlocked"]: return "Gallery." + method + " takes an optional unlocked flag."
	elif count > 0 or not keywords.is_empty(): return "Gallery." + method + " takes no arguments."
	return ""

static func navigation(method: String, args: Array, kwargs: Dictionary, runner):
	var problem := action_error(method, args.size(), kwargs.keys())
	var unlocked_only = args[0] if not args.is_empty() else kwargs.get("unlocked", false)
	if not problem.is_empty(): runner.abort(problem); return null
	if not unlocked_only is bool: runner.abort("Gallery navigation requires a Boolean unlocked flag."); return null
	return {"constructor": "NativeGalleryNavigation", "args": [method, unlocked_only], "kwargs": {}}

static func invoke(method: String, gallery: Dictionary, args: Array, kwargs: Dictionary, runner, screen := false):
	if method in ["button", "Action", "get_sensitive", "make_button"] and args.is_empty() and kwargs.has("name"):
		kwargs = kwargs.duplicate()
		args = [kwargs.name]
		kwargs.erase("name")
	if method == "button":
		if args.size() != 1 or not kwargs.is_empty(): runner.abort("Gallery.button requires one name."); return null
		gallery.current = str(args[0])
		gallery.buttons[gallery.current] = []
		gallery.get_or_add("gates", {})[gallery.current] = {"seen": [], "conditions": []}
		return null
	if method == "get_fraction": return fraction(gallery, args, kwargs, runner)
	if method in ["make_button", "get_sensitive", "Action"]:
		if method in ["get_sensitive", "Action"] and (args.size() != 1 or not kwargs.is_empty()): runner.abort("Gallery." + method + " requires one name."); return null
		if method == "make_button":
			if args.size() == 1 and kwargs.has("unlocked"):
				kwargs = kwargs.duplicate()
				args = [args[0], kwargs.unlocked]
				kwargs.erase("unlocked")
			for key in kwargs:
				if key not in BUTTON_PLACEMENT and key not in ["hover", "locked", "hover_border", "idle_border"]: runner.abort("Gallery button property requires a native adapter: " + key); return null
			var problem := preload("res://addons/rendot/presentation/stage_placement.gd").properties_error(kwargs)
			if not problem.is_empty(): runner.abort("Gallery.make_button: " + problem); return null
			if args.size() == 3 and kwargs.has("hover"): runner.abort("Gallery hover thumbnail was specified twice."); return null
		var name := str(args[0]) if not args.is_empty() else ""
		if not gallery.buttons.has(name): runner.abort("Unknown gallery button: " + name); return null
		var available := unlocked(gallery, name, runner)
		if method == "get_sensitive": return not available.is_empty()
		if method == "Action":
			if available.is_empty() and not screen: return null
			return {"constructor": "NativeGalleryAction", "args": [gallery, name], "kwargs": {}, "available": not available.is_empty()}
		if args.size() < 2 or args.size() > 3: runner.abort("Gallery.make_button requires name and thumbnail."); return null
		return {"constructor": "NativeGalleryButton", "args": [gallery, name, args[1], args[2] if args.size() > 2 else kwargs.get("hover")], "kwargs": kwargs, "available": not available.is_empty()}
	if gallery.current.is_empty() or not gallery.buttons.has(gallery.current): runner.abort("Create a gallery button before adding images."); return null
	var entries: Array = gallery.buttons[gallery.current]
	var target: Dictionary = entries.back() if not entries.is_empty() else gallery.get_or_add("gates", {}).get_or_add(gallery.current, {"seen": [], "conditions": []})
	if method in ["image", "display", "unlock_image"]:
		if args.is_empty(): runner.abort("Gallery image declarations require displayables."); return null
		var extra := {}
		for field in kwargs:
			if field == "movie" and kwargs[field] is bool: continue
			var key: String = field.trim_prefix("show_")
			if key == field or key in ["", "locked", "displayables", "index", "count", "gallery"]:
				runner.abort("Unsupported gallery image argument: " + field); return null
			extra[key] = kwargs[field]
		var entry := {"displayables": args.duplicate(true), "seen": args.duplicate() if method == "unlock_image" else [], "conditions": []}
		if not extra.is_empty(): entry.properties = extra
		if kwargs.get("movie", false): entry.movie = true
		entries.append(entry)
	elif method == "transform":
		if entries.is_empty() or args.size() != target.displayables.size() or not kwargs.is_empty():
			runner.abort("Gallery.transform requires one transform per displayable on the last image."); return null
		for item in args:
			if item != null and not (item is Dictionary and (item.has("transform") or item.get("constructor") in ["Transform", "Position"] and item.get("args", []).is_empty())):
				runner.abort("Gallery.transform requires a placement, named transform or None."); return null
		target.transforms = args.duplicate(true)
	elif method == "allprior" and args.is_empty() and kwargs.is_empty(): target.all_prior = true
	elif method == "unlock" and not args.is_empty() and kwargs.is_empty(): target.seen.append_array(args)
	elif method == "condition" and args.size() == 1 and kwargs.is_empty():
		var parser := preload("res://addons/rendot/language/expression_parser.gd").new()
		var expression := parser.parse(str(args[0]))
		if parser.error.is_empty(): target.conditions.append(expression)
		else: runner.abort("Invalid gallery condition: " + parser.error)
	else: runner.abort("Unsupported gallery declaration: " + method)
	return null

static func matches(rule: Dictionary, all_prior: bool, runner) -> bool:
	if rule.get("all_prior", false) and not all_prior: return false
	var seen: Dictionary = runner.persistent.get("_rendot_seen_images", {})
	if not rule.seen.all(func(image): return seen.get(str(image), false)): return false
	return rule.conditions.all(func(condition): return runner.expressions.truth(runner.value(condition)))

static func available_images(entries: Array, runner) -> Array:
	var result := []
	var all_prior := true
	for entry in entries:
		if matches(entry, all_prior, runner): result.append(entry.displayables)
		else: all_prior = false
	return result

static func unlocked(gallery: Dictionary, name: String, runner) -> Array:
	var gate: Dictionary = gallery.get("gates", {}).get(name, {})
	if not gate.is_empty() and not matches(gate, true, runner): return []
	return available_images(gallery.buttons.get(name, []), runner)

# Snapshot the sequence on entry. Button conditions gate opening, while
# per-image conditions determine the lock state within each button.
static func viewer(gallery: Dictionary, name: String, runner) -> Dictionary:
	for key in FLAGS + ["slideshow_delay", "image_screen"]:
		if not gallery.has(key): continue
		var problem := property_error(key, gallery[key])
		if not problem.is_empty(): runner.abort(problem); return {}
	if not gallery.buttons.has(name): return {}
	var gate: Dictionary = gallery.get("gates", {}).get(name, {})
	if not gate.is_empty() and not matches(gate, true, runner): return {}
	var entries := []
	var pages := []
	var start := -1
	var accessible := false
	for button in gallery.buttons:
		if button != name and not gallery.get("span_buttons", false): continue
		var group: Array = gallery.buttons[button]
		var prior := true
		for i in group.size():
			var entry: Dictionary = group[i]
			var locked := not matches(entry, prior, runner)
			if locked:
				prior = false
				if gallery.get("unlocked_advance", false): continue
			elif button == name: accessible = true
			if button == name and start < 0: start = entries.size()
			entries.append([] if locked else entry.displayables)
			pages.append({"button": button, "index": i + 1, "count": group.size(), "locked": locked,
				"transforms": entry.get("transforms", []), "properties": entry.get("properties", {}), "movie": entry.get("movie", false)})
	if not accessible or start < 0 or not runner.error.is_empty(): return {}
	var session := gallery.duplicate()
	session.slideshow = false
	return {"gallery": session, "entries": entries, "pages": pages, "start": start}

static func fraction(gallery: Dictionary, args: Array, kwargs: Dictionary, runner) -> String:
	var fields := ["name", "format"]
	if args.size() > 2 or args.is_empty() and not kwargs.has("name") or kwargs.keys().any(func(key): return fields.find(key) < args.size()):
		runner.abort("Use Gallery.get_fraction(name, format).")
		return ""
	var name = args[0] if not args.is_empty() else kwargs.name
	var pattern = args[1] if args.size() > 1 else kwargs.get("format", "{seen}/{total}")
	if not pattern is String:
		runner.abort("Gallery.get_fraction requires a format string.")
		return ""
	# A button gate controls access to the viewer. The fraction counts image conditions only.
	var entries := []
	if name == null:
		for items in gallery.buttons.values(): entries.append_array(items)
	elif gallery.buttons.has(str(name)): entries = gallery.buttons[str(name)]
	else:
		runner.abort("Unknown gallery button: " + str(name))
		return ""
	var seen := available_images(entries, runner).size()
	var counts := {"seen": seen, "total": entries.size(), "locked": entries.size() - seen}
	var formatted := preload("res://addons/rendot/language/value_operations.gd").value_method(pattern, "format", [], counts)
	if formatted.has("error"): runner.abort("Gallery.get_fraction: " + formatted.error)
	return formatted.get("value", "")
