@tool
extends LineEdit
## Retained native input; store targets resolve again after load or rollback.
const State = preload("res://addons/rendot/runtime/state_actions.gd")
var host
var descriptor
var changed_action
var _initialized := false
var _page := ""
var allowed_characters = null
var excluded_characters := ""
var _interaction_id := ""
var story_player
var length_limit = null
var pixel_width_limit = null
var copy_paste_enabled := true
var _accepted_text := ""
var _filtered_caret := 0
var _draft_value := ""
var _draft_revision := -1

func _ready() -> void:
	text_changed.connect(write_value)
	text_submitted.connect(submit_value)

func update_option(property: String, value) -> void:
	# A system input call supplies the final widget options. Do not briefly
	# reapply lower-priority source limits: LineEdit can reset its caret or
	# truncate a saved draft when max_length changes, even within one refresh.
	if host != null and host.player != null and host.state.get("system", false) and get_meta("rendot_id", "") == "input" and host.player.vm.waiting.get("op") == "input" and host.screen_name == host.player.system_screens.route("input"):
		return
	if property == "excluded_characters" and value == null: value = ""
	if get(property) != value: set(property, value)

func configure(value, initial, changed, owner_screen) -> void:
	host = owner_screen
	changed_action = changed
	var first: bool = not _initialized or descriptor != value
	descriptor = value
	if first: _draft_revision = -1
	_initialized = true
	if host.player == null or host.editor_preview:
		if first:
			text = str(initial)
			if host.editor_preview and host.player != null and descriptor is Dictionary and descriptor.get("constructor") == "FilePageNameInputValue":
				var page := str(host.service("FilePageName", [], {}))
				text = str(descriptor.kwargs.get("pattern", "Page {}")).replace("{}", page)
		_accepted_text = text
		return
	if get_meta("rendot_id", "") == "input" and host.state.get("system", false) and host.screen_name == host.player.system_screens.route("input") and host.player.vm.waiting.get("op") == "input":
		descriptor = {"constructor": "StoryInputValue"}
		configure_story(host.player)
		return
	story_player = null
	if descriptor == null:
		if first: text = str(initial)
		_accepted_text = text
		return
	if not descriptor is Dictionary or descriptor.get("constructor") not in ["StateInputValue", "FilePageNameInputValue"]:
		host.binding_failure("Input value requires a registered native binding."); return
	set_meta("rendot_value", descriptor)
	var desired := ""
	if descriptor.constructor == "StateInputValue":
		var kind: String = descriptor.get("binding", "VariableInputValue")
		var locals := State.binding_locals(kind, descriptor, host)
		if kind == "ScreenVariableInputValue" and not locals.has(descriptor.args[0]) and host.player.vm.variables.get(descriptor.args[0]) is String:
			locals[descriptor.args[0]] = host.player.vm.variables[descriptor.args[0]]
		var target := State.binding_location(kind, descriptor.args, host.player, locals)
		if target.has("error"): host.binding_failure(target.error); return
		desired = str(target.owner[target.key])
		# An unrelated binding refresh must not discard an incomplete number.
		if _draft_revision == host.player.vm.restore_revision and _draft_value == desired: return
		_draft_revision = -1
		if first: host.player.input_values.set_enabled(self, descriptor.get("enabled", true))
	else:
		desired = host.player.file_actions.page_name(descriptor)
		if first or _page != host.player.page: editable = false; mouse_filter = Control.MOUSE_FILTER_IGNORE
		_page = host.player.page
	if text != desired:
		var caret := caret_column
		text = desired
		caret_column = mini(caret, text.length())
	_accepted_text = text

func configure_story(player) -> void:
	story_player = player
	var wait: Dictionary = player.vm.waiting
	var request: Dictionary = wait.get("input_request", {})
	if not request.is_empty():
		allowed_characters = request.allow
		excluded_characters = "" if request.exclude == null else request.exclude
		length_limit = request.length
		if max_length != 0: max_length = 0 # The call's limit is enforced by filtered_text.
		pixel_width_limit = request.pixel_width
		if secret != (request.mask != null): secret = request.mask != null
		var mask_character: String = "*" if request.mask == null else request.mask
		if secret_character != mask_character: secret_character = mask_character
		copy_paste_enabled = request.copypaste
		context_menu_enabled = copy_paste_enabled
		shortcut_keys_enabled = copy_paste_enabled
		middle_mouse_paste_enabled = copy_paste_enabled
		drag_and_drop_selection_enabled = copy_paste_enabled
	var desired: String = player.vm.interaction_state.get("input_text", request.get("default", ""))
	player.vm.interaction_state["input_text"] = desired
	if request.get("multiline", false):
		_accepted_text = desired
		return
	if text != desired: text = desired
	_accepted_text = text
	if _interaction_id != wait.id:
		_interaction_id = wait.id
		grab_focus.call_deferred()
		set_caret_column.call_deferred(text.length())

func filtered_text(value: String) -> String:
	# Filter the inserted portion, preserving existing text on both sides of
	# a selection. Truncating the whole candidate would delete the tail when
	# the player inserts at the beginning of an input already at its limit.
	var prefix := 0
	while prefix < mini(value.length(), _accepted_text.length()) and value[prefix] == _accepted_text[prefix]: prefix += 1
	var suffix := 0
	while suffix < mini(value.length() - prefix, _accepted_text.length() - prefix) and value[value.length() - 1 - suffix] == _accepted_text[_accepted_text.length() - 1 - suffix]: suffix += 1
	var before := value.left(prefix)
	var after := value.right(suffix) if suffix > 0 else ""
	var inserted := value.substr(prefix, value.length() - prefix - suffix)
	var filtered := ""
	for character in inserted:
		if allowed_characters != null and not allowed_characters.is_empty() and character not in allowed_characters or character in excluded_characters: continue
		if length_limit != null and length_limit > 0 and before.length() + filtered.length() + after.length() >= length_limit: break
		filtered += character
	var candidate := before + filtered + after
	_filtered_caret = prefix + filtered.length()
	if not filtered.is_empty() and pixel_width_limit != null and pixel_width_limit > 0:
		var displayed := secret_character.repeat(candidate.length()) if secret else candidate
		for row in displayed.split("\n"):
			if get_theme_font("font").get_string_size(row, HORIZONTAL_ALIGNMENT_LEFT, -1, get_theme_font_size("font_size")).x > pixel_width_limit:
				_filtered_caret = _accepted_text.length() - suffix
				return _accepted_text
	return candidate

func accept_multiline(editor: TextEdit) -> void:
	var filtered := filtered_text(editor.text)
	if editor.text != filtered:
		editor.text = filtered
		var prefix := filtered.left(_filtered_caret)
		editor.set_caret_line(prefix.count("\n"))
		editor.set_caret_column(prefix.length() - prefix.rfind("\n") - 1)
	_accepted_text = filtered
	story_player.vm.interaction_state["input_text"] = filtered

func write_value(value: String) -> void:
	var filtered := filtered_text(value)
	if value != filtered:
		text = filtered
		caret_column = mini(_filtered_caret, text.length())
	_accepted_text = filtered
	if is_instance_valid(story_player) and story_player.vm.waiting.get("op") == "input":
		story_player.vm.interaction_state["input_text"] = filtered
		return
	if host == null or host.player == null or host.preview: return
	if descriptor is Dictionary:
		if descriptor.get("constructor") == "StoryInputValue":
			host.player.vm.interaction_state["input_text"] = filtered
		elif descriptor.get("constructor") == "StateInputValue":
			var kind: String = descriptor.get("binding", "VariableInputValue")
			_draft_revision = -1
			if not State.update_binding(kind, descriptor.args, host.player, State.binding_locals(kind, descriptor, host), filtered).is_empty():
				var target := State.binding_location(kind, descriptor.args, host.player, State.binding_locals(kind, descriptor, host))
				if not target.has("error"):
					_draft_value = str(target.owner[target.key])
					_draft_revision = host.player.vm.restore_revision
				return
			if descriptor.has("binding"): host.player.invalidate_ui()
			else: host.player.publish_native_story_write()
		elif descriptor.get("constructor") == "FilePageNameInputValue" and host.player.page not in ["auto", "quick"]:
			host.player.page_names[host.player.page] = filtered
			host.player.save_profile()
	if changed_action != null: host.player.screen_action(changed_action, host.screen_name, filtered)

func submit_value(_value: String) -> void:
	if is_instance_valid(story_player) and story_player.vm.waiting.get("op") == "input":
		get_viewport().set_input_as_handled()
		write_value(text)
		story_player.vm.submit(story_player.vm.interaction_state.get("input_text", ""))
		return
	if host == null or host.player == null or host.preview or not descriptor is Dictionary: return
	if descriptor.get("constructor") == "StoryInputValue":
		get_viewport().set_input_as_handled()
		write_value(text)
		host.player.vm.submit(host.player.vm.interaction_state.get("input_text", ""))
		return
	if descriptor.get("constructor") == "StateInputValue":
		var kind: String = descriptor.get("binding", "VariableInputValue")
		if not State.update_binding(kind, descriptor.args, host.player, State.binding_locals(kind, descriptor, host), text).is_empty(): return
		if descriptor.get("returnable", false):
			get_viewport().set_input_as_handled()
			host.player.screen_action({"constructor": "Return", "args": [text], "kwargs": {}}, host.screen_name)
			return
	if descriptor.get("constructor") == "FilePageNameInputValue" or descriptor.get("enter_disables", false): host.player.input_values.set_enabled(self, false)
