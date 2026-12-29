@tool
extends RefCounted
## Adapter for an already initialized GodotSteam singleton.

var steam: Object
var dirty := false

func _init(backend: Object = null) -> void:
	steam = backend

func available() -> bool:
	if not is_instance_valid(steam): return false
	for method in ["loggedOn", "getAchievement", "setAchievement", "clearAchievement", "getStatInt", "setStatInt", "storeStats"]:
		if not steam.has_method(method): return false
	return steam.loggedOn() == true

func read(entry: Resource) -> Dictionary:
	var result := {}
	if not entry.steam_achievement.is_empty():
		var status = steam.getAchievement(entry.steam_achievement)
		if status is Dictionary and status.get("retrieved", status.get("ret", false)) == true and status.get("achieved") is bool:
			result["unlocked"] = status.achieved
	if not entry.steam_stat.is_empty():
		var progress = steam.getStatInt(entry.steam_stat)
		if progress is int and progress >= 0: result["progress"] = progress
	return result

func write(entry: Resource, local: Dictionary, remote: Dictionary) -> bool:
	var success := true
	if not entry.steam_achievement.is_empty():
		if local.get("steam_reset", false) and not local.unlocked:
			success = steam.clearAchievement(entry.steam_achievement) == true
			dirty = dirty or success
		elif local.unlocked and not remote.get("unlocked", false):
			success = steam.setAchievement(entry.steam_achievement) == true
			dirty = dirty or success
		elif not remote.has("unlocked"):
			return false
	if not entry.steam_stat.is_empty() and not remote.has("progress") and not local.get("steam_reset", false):
		return false
	if not entry.steam_stat.is_empty() and (local.get("steam_reset", false) or local.progress > remote.progress):
		var written: bool = steam.setStatInt(entry.steam_stat, local.progress) == true
		dirty = dirty or written
		success = written and success
	return success

func store() -> bool:
	if not dirty: return true
	if steam.storeStats() != true: return false
	dirty = false
	return true
