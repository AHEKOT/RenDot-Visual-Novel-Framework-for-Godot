extends RefCounted
## Source save-screen functions backed by the same native Storage as the GUI scenes.
const CALLS := ["Continue", "FileLoadable", "FileJson", "FileNewest", "FileUsedSlots", "FileCurrentPage", "FilePageName", "FileSlotName", "FileAction", "FileSave", "FileLoad", "FileDelete", "FileScreenshot", "FileCurrentScreenshot", "FileTakeScreenshot", "FileTime", "FileSaveName", "FilePage", "FilePageNext", "FilePagePrevious", "FilePageNameInputValue", "CurrentScreenName"]
var player
var slot_cache: Variant

func with_slot_cache(refresh: Callable) -> void:
	if slot_cache != null:
		refresh.call()
		return
	slot_cache = {}
	refresh.call()
	slot_cache = null

func slot_info(key: String, allow_preview := false) -> Dictionary:
	if key.is_empty(): return {}
	if slot_cache == null: return player.slot_info(key)
	# Keep previews separate from validated queries such as FileLoadable.
	var cache_key := [key, allow_preview]
	if slot_cache.has(cache_key): return slot_cache[cache_key]
	var info: Dictionary = player.request_slot_info(key, allow_preview)
	slot_cache[cache_key] = info
	return info

func menu() -> String:
	for name in player.vm.screens:
		if name in ["save", "load"]: return name
	return player.menu_name

# Page and raw-slot arguments occupy different positions in the file helpers.
const SLOT_ARGUMENTS := {
	"FileAction": [1, -1], "FileSave": [3, 5], "FileLoad": [2, 5], "FileDelete": [2, 3],
	"FileJson": [4, 5], "FileNewest": [1, 2], "FileLoadable": [1, 2],
	"FileTime": [3, 4], "FileScreenshot": [2, 3], "FileSaveName": [2, 3],
}

func slot(args: Array, kwargs: Dictionary, operation := "") -> String:
	if args.is_empty() != kwargs.has("name"): return ""
	var indices: Array = SLOT_ARGUMENTS.get(operation, [-1, -1])
	var page_index: int = indices[0]
	var slot_index: int = indices[1]
	if page_index >= 0 and args.size() > page_index and kwargs.has("page"): return ""
	if slot_index >= 0 and args.size() > slot_index and kwargs.has("slot"): return ""
	var number := str(argument(args, kwargs, 0, "name"))
	var raw = argument(args, kwargs, slot_index, "slot", false)
	if raw: return number if valid_name(number) else ""
	var requested = argument(args, kwargs, page_index, "page")
	var page := str(player.page if requested == null else requested)
	if not number.is_valid_int() or int(number) < 1 or (page not in ["auto", "quick"] and (not page.is_valid_int() or int(page) < 1)):
		player.vm.abort("Save slots require a positive number and a valid page.")
		return ""
	return page + "-" + number

static func valid_name(key) -> bool:
	return preload("res://addons/rendot/runtime/storage.gd").valid_slot(key)

static func argument(args: Array, kwargs: Dictionary, index: int, key: String, fallback = null):
	return args[index] if index >= 0 and args.size() > index else kwargs.get(key, fallback)

static func metadata(info: Dictionary):
	if info.is_empty(): return null
	var result := {"_save_name": info.get("save_name", ""), "_ctime": info.saved_at}
	if info.get("extra_json") is Dictionary: result.merge(info.extra_json.duplicate(true))
	if info.has("game_version"): result["_version"] = info.game_version
	return result

func matching_slots(pattern) -> Dictionary:
	var regex: RegEx
	if pattern != null:
		regex = RegEx.new()
		if not pattern is String or regex.compile("^(?:" + pattern + ")", false) != OK:
			player.vm.abort("Invalid save slot pattern.")
			return {}
	# A new slot may not have a filename yet. Screen refreshes stay asynchronous.
	if slot_cache == null:
		player.finish_manual_save()
		player.finish_autosave()
	var result := {}
	for key in player.storage.slot_names():
		if not valid_name(key) or (regex != null and not regex.search(key)): continue
		var info := slot_info(key)
		if not info.is_empty(): result[key] = info
	return result

func newest(pattern):
	var latest = null
	var stamp := -INF
	var slots := matching_slots(pattern)
	for key in slots:
		var saved := float(slots[key].saved_at)
		if saved > stamp:
			stamp = saved
			latest = key
	return latest

func invoke(name: String, args: Array, kwargs: Dictionary) -> Dictionary:
	if name == "storage.slot_screenshot":
		var key: String = argument(args, kwargs, 0, "slotname")
		var info := slot_info(key) if valid_name(key) else {}
		var value = null
		if not str(info.get("thumbnail_sha256", "")).is_empty() and player.storage.thumbnail("slot-" + key, info) != null:
			value = {"constructor": "NativeSaveScreenshot", "args": [key], "kwargs": {}, "revision": [info.saved_at, info.thumbnail_sha256]}
		return {"handled": true, "value": value}
	if name == "storage.get_save_data":
		var data: Dictionary = player.storage.read("slot-" + args[0], player.vm.inspect_save) if valid_name(args[0]) else {}
		return {"handled": true, "value": data.state.variables.duplicate(true) if not data.is_empty() else null}
	if name == "storage.list_saved_games":
		var slots := matching_slots(argument(args, kwargs, 0, "regexp"))
		if argument(args, kwargs, 1, "fast", false): return {"handled": true, "value": slots.keys()}
		var rows := []
		for key in slots:
			var info: Dictionary = slots[key]
			var image = null
			if not str(info.get("thumbnail_sha256", "")).is_empty():
				image = {"constructor": "NativeSaveScreenshot", "args": [key], "kwargs": {}, "revision": [info.saved_at, info.thumbnail_sha256]}
			rows.append([key, info.get("save_name", ""), image, info.saved_at])
		return {"handled": true, "value": rows}
	if name in ["storage.list_slots", "storage.newest_slot"]:
		var pattern = argument(args, kwargs, 0, "regexp")
		return {"handled": true, "value": matching_slots(pattern).keys() if name == "storage.list_slots" else newest(pattern)}
	if name in ["storage.can_load", "storage.slot_json", "storage.slot_mtime"]:
		var info := slot_info(args[0]) if not args.is_empty() and valid_name(args[0]) else {}
		if name == "storage.can_load": return {"handled": true, "value": not info.is_empty()}
		return {"handled": true, "value": metadata(info) if name == "storage.slot_json" else info.get("saved_at")}
	if name not in CALLS: return {"handled": false}
	var value
	match name:
		"CurrentScreenName": value = player.current_menu_screen()
		"FileCurrentPage": value = player.page
		"FilePageName", "FileSlotName":
			var offset := 2 if name == "FileSlotName" else 0
			var prefix := ""
			if player.page == "auto": prefix = str(argument(args, kwargs, offset, "auto", "a"))
			elif player.page == "quick": prefix = str(argument(args, kwargs, offset + 1, "quick", "q"))
			if name == "FilePageName": value = player.page if player.page.is_valid_int() else prefix
			elif args.size() >= 2:
				var number := int(args[0]) + maxi(0, int(player.page) - 1) * int(args[1])
				var pattern := str(argument(args, kwargs, 4, "format", "%s%d"))
				value = pattern % [prefix, number]
		"FileUsedSlots":
			var page = argument(args, kwargs, 0, "page")
			var prefix := str(player.page if page == null else page) + "-"
			value = []
			for key in matching_slots(null):
				var number := str(key).trim_prefix(prefix)
				if key.begins_with(prefix) and number.is_valid_int(): value.append(int(number))
			value.sort()
			if argument(args, kwargs, 1, "highest_first", true): value.reverse()
		"FileJson", "FileLoadable", "FileNewest":
			var key := slot(args, kwargs, name)
			var info := slot_info(key)
			if name == "FileNewest": value = not info.is_empty() and key == newest("[0-9]+")
			elif name == "FileLoadable": value = not info.is_empty()
			elif info.is_empty(): value = argument(args, kwargs, 2, "empty")
			else:
				var field = argument(args, kwargs, 1, "key")
				value = metadata(info) if field == null else metadata(info).get(field, argument(args, kwargs, 3, "missing"))
		"FileCurrentScreenshot":
			var image: Image = player.last_game_image
			value = {"constructor": "NativeSaveScreenshot", "args": [], "kwargs": {"empty": argument(args, kwargs, 0, "empty")},
				"revision": image.get_instance_id() if image != null else 0}
		"FileScreenshot":
			var key := slot(args, kwargs, name)
			var info := slot_info(key, true)
			# A retained visual must reload when the contents of this slot change.
			value = {"constructor": "NativeSaveScreenshot", "args": [key], "kwargs": kwargs,
				"revision": [info.get("saved_at"), info.get("thumbnail_sha256")]}
		"FileTime", "FileSaveName":
			var data := slot_info(slot(args, kwargs, name), true)
			if name == "FileSaveName": value = data.get("save_name", kwargs.get("empty", ""))
			else: value = format_time(data, str(kwargs.get("format", "%b %d, %H:%M")), player.vm.abort) if not data.is_empty() else str(kwargs.get("empty", ""))
		_:
			value = {"constructor": name, "args": args, "kwargs": kwargs}
	return {"handled": true, "value": value}

static func format_time(data: Dictionary, pattern: String, invalid := Callable()) -> String:
	pattern = RegEx.create_from_string("\\{#[^}]*\\}").sub(pattern, "", true)
	var offset = data.get("saved_at_offset")
	if not (offset is int or offset is float) or not is_finite(float(offset)) or absf(offset) > 1440:
		offset = Time.get_time_zone_from_system().bias
	var date := Time.get_datetime_dict_from_unix_time(int(data.get("saved_at", 0)) + int(offset) * 60)
	var days := ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
	var months := ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
	var values := {"A": days[date.weekday], "a": days[date.weekday].left(3), "B": months[date.month - 1], "b": months[date.month - 1].left(3), "d": "%02d" % date.day, "m": "%02d" % date.month, "Y": str(date.year), "y": "%02d" % (date.year % 100), "H": "%02d" % date.hour, "M": "%02d" % date.minute, "S": "%02d" % date.second, "%": "%"}
	var result := ""
	var index := 0
	while index < pattern.length():
		if pattern[index] != "%": result += pattern[index]
		else:
			index += 1
			if index >= pattern.length() or not values.has(pattern[index]):
				if invalid.is_valid(): invalid.call("Unsupported save timestamp format: " + pattern)
				return ""
			result += str(values[pattern[index]])
		index += 1
	return result

func page_name(descriptor: Dictionary) -> String:
	if player.page in ["auto", "quick"]: return str(descriptor.kwargs.get(player.page, "Automatic saves" if player.page == "auto" else "Quick saves"))
	return str(player.page_names.get(player.page, str(descriptor.kwargs.get("pattern", "Page {}")).replace("{}", player.page)))

func screenshot(descriptor: Dictionary) -> Control:
	var image: Image
	if descriptor.args.is_empty():
		if player.last_game_image != null:
			image = player.last_game_image.duplicate()
			var size: Vector2i = player.thumbnail_size()
			image.resize(size.x, size.y, Image.INTERPOLATE_LANCZOS)
	else:
		var key := str(descriptor.args[0])
		if valid_name(key): image = player.storage.thumbnail("slot-" + key, slot_info(key, true))
	if image != null and not image.is_empty():
		var view := TextureRect.new()
		view.texture = ImageTexture.create_from_image(image)
		view.size = image.get_size()
		view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		view.mouse_filter = Control.MOUSE_FILTER_IGNORE
		return view
	var empty = player.displayable(descriptor.kwargs.get("empty"))
	return empty if empty != null else Control.new()

func sensitive(action: Dictionary) -> bool:
	var operation := file_operation(action)
	if not operation_enabled(operation, action): return false
	# A visible slot accepts the first click. load_slot validates the selected file itself.
	return operation != "FileLoad" or not slot_info(slot(action.args, action.kwargs, action.constructor), true).is_empty()

func file_operation(action: Dictionary) -> String:
	if action.constructor != "FileAction": return action.constructor
	match menu():
		"save": return "FileSave"
		"load": return "FileLoad"
	return ""

func operation_enabled(operation: String, action: Dictionary) -> bool:
	if operation.is_empty(): return false
	if operation == "Continue": return not player.replay.active() and newest(argument(action.args, action.kwargs, 0, "regexp", "[^_]")) != null
	if operation == "FileSave":
		return player.can_save_story() and not slot(action.args, action.kwargs, action.constructor).is_empty()
	if operation == "FileDelete":
		var key := slot(action.args, action.kwargs, action.constructor)
		return not key.is_empty() and player.can_delete_slot(key)
	if operation == "FileLoad":
		return not player.replay.active()
	return true

func perform(action: Dictionary) -> bool:
	var args: Array = action.args
	var kwargs: Dictionary = action.kwargs
	if action.constructor == "FileTakeScreenshot":
		player.capture_save_screenshot()
		player.invalidate_ui()
		return true
	if action.constructor == "Continue":
		if player.replay.active(): return true
		var latest = newest(argument(args, kwargs, 0, "regexp", "[^_]"))
		if latest != null:
			var resume: Callable = player.load_slot.bind(latest)
			if not player.main_menu and argument(args, kwargs, 1, "confirm", true): player.confirm("Continue from the latest save?", resume)
			else: resume.call()
		return true
	if action.constructor in ["FilePage", "FilePageNext", "FilePagePrevious"]:
		if action.constructor == "FilePage":
			var target := str(args[0])
			if target not in ["auto", "quick"] and (not target.is_valid_int() or int(target) < 1):
				player.vm.abort("Invalid save page: " + target)
				return false
			player.page = target
		else:
			var sequence: Array[String] = []
			if kwargs.get("auto", true) and player.automatic_slot_count("auto") > 0: sequence.append("auto")
			if kwargs.get("quick", true) and player.automatic_slot_count("quick") > 0: sequence.append("quick")
			sequence.append("1")
			var current: int = sequence.find(player.page)
			if action.constructor == "FilePageNext": player.page = sequence[current + 1] if current >= 0 and current + 1 < sequence.size() else str(maxi(1, int(player.page) + 1))
			else: player.page = sequence[current - 1] if current > 0 else player.page if current == 0 else str(maxi(1, int(player.page) - 1))
		player.refresh_screens()
		return true
	var operation := file_operation(action)
	if not operation_enabled(operation, action): return true
	var key := slot(args, kwargs, action.constructor)
	if key.is_empty() or player.slot_save_pending(key): return true
	var operation_call: Callable
	match operation:
		"FileSave": operation_call = player.request_story_save.bind(key)
		"FileLoad": operation_call = func(): player.load_slot(key)
		"FileDelete": operation_call = func():
			player.delete_slot(key)
			player.refresh_screens()
		_: return false
	var ask = kwargs.get("confirm", true) if action.constructor == "FileAction" else argument(args, kwargs, 1, "confirm", true)
	if ask and (operation != "FileLoad" or not player.main_menu) and player.storage.slot_exists("slot-" + key):
		player.confirm({"FileSave": "Overwrite this save?", "FileLoad": "Load this save and replace the current progress?", "FileDelete": "Delete this save?"}[operation], operation_call)
	else: operation_call.call()
	return true
