@abstract
extends RefCounted
## Serializable execution state. Rendering, clocks and UI do not own story flow.
const MAX_ROLLBACK_LIMIT := 10000
const StoryProgramResource = preload("res://addons/rendot/runtime/story_program.gd")
const SaveHistory = preload("res://addons/rendot/runtime/save_history.gd")

signal presented(wait: Dictionary)
signal finished
signal failed(message: String)
## Root keys changed since the previous completed story or UI transaction.
signal state_changed(roots: Array)

var program: Dictionary
var variables: Dictionary = {}
var stage: Dictionary = {"background": "black", "sprites": {}}
var audio: Dictionary = {}
var audio_revision := 0
var history: Array = []
var history_journal := SaveHistory.Journal.new()
var history_journal_dirty := false
var checkpoints: Array = []
var future: Array = []
var stack: Array = []
var waiting: Dictionary = {}
var seen: Dictionary = {}
var instruction_address := Vector2i.ZERO
var ip: int:
	get: return StoryProgramResource.global_address(program, instruction_address)
	set(value): instruction_address = StoryProgramResource.local_address(program, value, instruction_address)
var running := false
var error := ""
var transitions: Array = []
var rollback_limit := 128:
	set(value): rollback_limit = clampi(value, 1, MAX_ROLLBACK_LIMIT)

func label_address(label) -> int:
	return int(program.labels.get(label, -1)) if label is String else -1

func start(compiled: Dictionary, label := "start") -> void:
	prepare_entry(compiled, label)
	if running: pump()

func prepare_entry(compiled: Dictionary, label: String) -> void:
	program = compiled
	reset_execution_state()
	if not program.errors.is_empty() or label_address(label) < 0:
		abort("Cannot start invalid program or unknown label.")
		return
	ip = label_address(label)
	running = true

func reset_execution_state() -> void:
	stage = {"background": "black", "sprites": {}}
	audio = {}
	audio_revision = 0
	history = []
	history_journal = SaveHistory.Journal.new()
	history_journal_dirty = false
	checkpoints = []
	future = []
	stack = []
	waiting = {}
	transitions = []
	error = ""

@abstract func pump() -> void

func advance() -> void:
	if not running or waiting.get("op", "") == "menu":
		return
	future.clear()
	pump()

func choose(index: int) -> bool:
	if not running or waiting.get("op", "") != "menu" or index < 0 or index >= waiting.choices.size():
		return false
	ip = int(waiting.choices[index].target)
	future.clear()
	pump()
	return true

func rollback() -> bool:
	return rollback_to_checkpoint(checkpoints.size() - 2)

func rollback_to_checkpoint(index: int) -> bool:
	if index < 0 or index >= checkpoints.size() - 1:
		return false
	while checkpoints.size() > index + 1: future.append(checkpoints.pop_back())
	restore(checkpoints.back())
	transitions = []
	presented.emit(waiting)
	return true

func rollforward() -> bool:
	if future.is_empty():
		return false
	var state: Dictionary = future.pop_back()
	checkpoints.append(state)
	restore(state)
	transitions = []
	presented.emit(waiting)
	return true

func snapshot(share_history := false) -> Dictionary:
	if share_history: sync_history_journal()
	var previous: Variant = null
	if share_history: previous = {} if checkpoints.is_empty() else checkpoints.back().variables
	return {"ip": ip, "variables": snapshot_variables(previous), "stage": stage.duplicate(true), "audio": audio.duplicate(true), "audio_revision": audio_revision, "history": history_journal.fork() if share_history else history.duplicate(true), "stack": stack.duplicate(), "waiting": waiting.duplicate(true)}

func sync_history_journal() -> void:
	if history_journal_dirty:
		history_journal = SaveHistory.Journal.new()
		for entry: Dictionary in history: history_journal.append(entry)
		history_journal_dirty = false
	elif not history.is_empty():
		# The active caption can collect substitutions after its checkpoint.
		history_journal.refresh_last(history.back())

func append_history(entry: Dictionary, limit: int) -> void:
	sync_history_journal()
	history.append(entry)
	history_journal.append(entry)
	if limit >= 0 and history.size() > limit:
		var discarded := history.size() - limit
		history = history.slice(discarded)
		history_journal.drop(discarded)

func pop_history() -> void:
	sync_history_journal()
	history.pop_back()
	history_journal.pop_back()

func snapshot_variables(_previous: Variant = null) -> Dictionary:
	return variables.duplicate(true)

func restore(state: Dictionary) -> void:
	ip = int(state.ip)
	variables = state.variables.duplicate(true)
	stage = state.stage.duplicate(true)
	audio = state.audio.duplicate(true)
	audio_revision = int(state.get("audio_revision", 0))
	history = SaveHistory.records(state).duplicate(true)
	history_journal_dirty = not state.history is SaveHistory.Journal
	history_journal = SaveHistory.Journal.new() if history_journal_dirty else state.history.fork()
	stack = state.stack.duplicate()
	waiting = state.waiting.duplicate(true)
	running = true
	error = ""

func capture_save(detach_checkpoints := true) -> Dictionary:
	return {"schema": 1, "program_hash": program.hash, "state": snapshot(), "checkpoints": capture_timeline(checkpoints, detach_checkpoints), "future": capture_timeline(future, detach_checkpoints), "saved_at": Time.get_unix_time_from_system(), "saved_at_offset": Time.get_time_zone_from_system().bias}

func capture_timeline(timeline: Array, detach: bool) -> Array:
	# The save worker only reads the detached checkpoint rows and immutable journal pages.
	if not detach:
		return timeline.map(func(state: Dictionary): return state.duplicate())
	var result := timeline.duplicate(true)
	for state: Dictionary in result:
		if state.history is SaveHistory.Journal: state.history = SaveHistory.records(state).duplicate(true)
	return result

func export_save() -> Dictionary:
	return capture_save()

func save_validator() -> RefCounted:
	var validator = get_script().new()
	validator.program = program.duplicate()
	validator.rollback_limit = rollback_limit
	return validator

@abstract func valid_state(state) -> bool

func timeline_error(data: Dictionary) -> String:
	if not data.get("checkpoints") is Array or not data.get("future") is Array:
		return "Invalid rollback history."
	if data.checkpoints.size() + data.future.size() > MAX_ROLLBACK_LIMIT:
		return "Rollback history exceeds the supported %d checkpoints." % MAX_ROLLBACK_LIMIT
	return ""

func decode_save(data: Dictionary) -> String:
	if data.get("schema") != 1:
		return "Unsupported save version."
	if data.get("program_hash") != program.hash:
		return "This save belongs to a different revision of the story."
	if not valid_state(data.get("state")):
		return "The save contains invalid story state."
	var problem := timeline_error(data)
	if not problem.is_empty(): return problem
	for cp in data.checkpoints + data.future:
		if not valid_state(cp):
			return "Invalid rollback checkpoint."
	if data.state.get("fixed_rollback", false):
		if data.future.is_empty(): return "The fixed rollback continuation is missing."
		var needed := 1 + SaveHistory.fixed_future_count(data)
		if needed > rollback_limit:
			return preload("res://addons/rendot/runtime/save_continuations.gd").INCOMPATIBLE + "Fixed rollback needs a rollback limit of at least %d." % needed
	return ""

func import_save(data: Dictionary) -> String:
	var decoded := data.duplicate(true)
	var problem := decode_save(decoded)
	if not problem.is_empty(): return problem
	return request_load(apply_save.bind(decoded))

# Only a validated, committed load may enter a story hook. Probes stop at decode_save.
func request_load(apply: Callable) -> String:
	apply.call()
	return ""

func apply_save(data: Dictionary) -> void:
	var capacity := rollback_limit - SaveHistory.fixed_future_count(data)
	checkpoints = data.checkpoints.slice(maxi(0, data.checkpoints.size() - capacity))
	if checkpoints.is_empty(): checkpoints.append(data.state.duplicate(true))
	else: checkpoints[-1] = data.state.duplicate(true)
	var remaining := rollback_limit - checkpoints.size()
	future = data.future.slice(maxi(0, data.future.size() - remaining))
	restore(data.state)
	transitions = []
	present_loaded()

func present_loaded() -> void:
	presented.emit(waiting)

func end() -> void:
	running = false
	waiting = {}
	finished.emit()

var failure_revision := 0

func abort(message: String) -> void:
	failure_revision += 1
	error = message
	running = false
	failed.emit(message)
