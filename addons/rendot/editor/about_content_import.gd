@tool
extends RefCounted
## Recognize a title, description, heading and identically styled credit rows.
## Different contents across screen variants stay authored in their own scenes.
static func extract(definitions: Array) -> Dictionary:
	var blocks: Array[Dictionary] = []
	for definition in definitions: collect_blocks(definition, blocks)
	if blocks.is_empty(): return {}
	var content := {}
	for block in blocks:
		if block.is_empty(): return {}
		if not content.is_empty() and content != block.content: return {}
		content = block.content
	for block in blocks:
		block.description.about_field = "about_description"
		block.heading.about_field = "about_team_heading"
		block.team.about_field = "about_team"
		block.team.children.resize(1)
		block.team.children[0].args = [{"type": "Constant", "value": ""}]
	return content

static func collect_blocks(node: Dictionary, blocks: Array[Dictionary]) -> void:
	var children: Array = node.get("children", [])
	if node.get("widget") == "vbox" and not children.is_empty() and children[0].get("widget") == "label" and caption(children[0]) in ["[config.name]", "[config.name!t]"]:
		blocks.append(credit_block(children))
		return
	for child in children: collect_blocks(child, blocks)
	for branch in node.get("entries", []): collect_blocks(branch[1], blocks)

static func credit_block(children: Array) -> Dictionary:
	var items := children.filter(func(item): return not (item.get("widget") == "text" and caption(item) == ""))
	if items.size() != 4 or items[1].get("widget") != "text" or items[2].get("widget") != "text" or items[3].get("widget") != "vbox": return {}
	var description = caption(items[1])
	var heading = caption(items[2])
	var team: Array = items[3].get("children", [])
	if not plain_text(description) or not plain_text(heading) or team.is_empty(): return {}
	var members := PackedStringArray()
	for row in team:
		var name = caption(row)
		if row.get("widget") != "text" or not plain_text(name) or row.properties != team[0].properties or row.get("style") != team[0].get("style"): return {}
		if not row.children.is_empty() or row.get("atl") != null or row.properties.has("id") or row.properties.has("substitute"): return {}
		if not row.properties.values().all(func(value): return value.get("type") == "Constant"): return {}
		members.append(name)
	return {"description": items[1], "heading": items[2], "team": items[3], "content": {"about_description": description, "about_team_heading": heading, "about_team": members}}

static func caption(node: Dictionary) -> Variant:
	var args: Array = node.get("args", [])
	if args.size() != 1: return null
	var value: Dictionary = args[0]
	if value.get("type") == "Call" and value.func.get("id") in ["_", "__", "_p"] and value.args.size() == 1 and value.keywords.is_empty(): value = value.args[0]
	return value.get("value") if value.get("type") == "Constant" else null

static func plain_text(value) -> bool:
	return value is String and not value.is_empty() and not value.contains("[") and not value.contains("{")
