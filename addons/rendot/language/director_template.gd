@tool
extends "res://addons/rendot/language/source_pattern.gd"
## Resolve a Director working copy from scanned text only. The native player
## already supplies director_readonly for editor and exported builds.
const Document = preload("res://addons/rendot/language/source_document.gd")

func recognize(block: Dictionary) -> bool:
	rows = Document.rows(block.text)
	literal_slots = ["_template", "_target"]
	if not take(0, "python early hide:") or not take(1, "import shutil"): return false
	if not take(1, "_src = os.path.join(renpy.config.gamedir, _template)"): return false
	if not take(1, "_dst = os.path.join(renpy.config.gamedir, _target)"): return false
	if not take(1, "try:") or not take(2, 'if not renpy.session.get("director", False):'): return false
	if not take(3, "shutil.copy(_src, _dst)"): return false
	if not take(2, "store.director_readonly = False"): return false
	if not take(1, "except Exception:") or not take(2, "store.director_readonly = True"): return false
	for name in [bindings._src, bindings._dst]:
		if name in ["os", "shutil", "store", "Exception"]: return false
	return cursor == rows.size()

func convert(scripts: Dictionary) -> Dictionary:
	var owner := ""
	var start := 0
	for path: String in scripts:
		if not path.ends_with(".rpy") or path.begins_with("tl/") or "director_readonly" not in scripts[path]: continue
		for block in Document.blocks(scripts[path]):
			if block.header != "python early hide:" or "director_readonly" not in block.text: continue
			if not owner.is_empty() or not recognize(block): return {}
			owner = path
			start = block.line - 1
	if owner.is_empty(): return {}
	var source: String = bindings._template
	var target: String = bindings._target
	if not target.ends_with(".rpy") or source != target + "m" or not scripts.has(source): return {}
	if target.is_absolute_path() or target != target.simplify_path() or ".." in target.split("/"): return {}
	if target.begins_with("tl/") or not Document.has_script_payload(scripts[source]): return {}
	# Never replace differing edits or introduce a second copy of the same label.
	if scripts.get(target, scripts[source]) != scripts[source]: return {}
	var lines: PackedStringArray = scripts[owner].split("\n")
	for i in range(start, start + rows.back().end): lines[i] = ""
	scripts[owner] = "\n".join(lines)
	var origin := target if scripts.has(target) else source
	scripts[target] = scripts[source]
	scripts.erase(source)
	return {target: origin}
