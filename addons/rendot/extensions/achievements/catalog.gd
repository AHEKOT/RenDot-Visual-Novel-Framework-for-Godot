@tool
class_name RenDotAchievements
extends Resource

const Entry = preload("res://addons/rendot/extensions/achievements/achievement.gd")
const MAX_PROGRESS := 2147483647

@export var entries: Array[Entry] = []
@export var notifications := true
@export var steam_sync := false

func catalog() -> Dictionary:
	var by_id := {}
	var steam_ids := {}
	var steam_stats := {}
	var ordered: Array[Entry] = []
	for entry in entries:
		if entry == null or not entry.id.is_valid_ascii_identifier() or entry.title.strip_edges().is_empty():
			return {"error": "Achievements require an ID and a title."}
		if by_id.has(entry.id): return {"error": "Duplicate achievement ID: " + entry.id}
		if entry.target < 1 or entry.target > MAX_PROGRESS:
			return {"error": "Invalid achievement target: " + entry.id}
		if not entry.steam_achievement.is_empty() and steam_ids.has(entry.steam_achievement):
			return {"error": "Duplicate Steam achievement: " + entry.steam_achievement}
		if not entry.steam_stat.is_empty() and steam_stats.has(entry.steam_stat):
			return {"error": "Duplicate Steam stat: " + entry.steam_stat}
		steam_ids[entry.steam_achievement] = true
		steam_stats[entry.steam_stat] = true
		by_id[entry.id] = entry
	for entry in entries:
		for requirement in entry.requires:
			if not by_id.has(requirement): return {"error": "Unknown prerequisite for %s: %s" % [entry.id, requirement]}
	var resolved := {}
	while ordered.size() < entries.size():
		var count := ordered.size()
		for entry in entries:
			if not resolved.has(entry.id) and Array(entry.requires).all(func(id): return resolved.has(id)):
				ordered.append(entry)
				resolved[entry.id] = true
		if ordered.size() == count: return {"error": "Achievement prerequisites contain a cycle."}
	return {"entries": by_id, "ordered": ordered}
