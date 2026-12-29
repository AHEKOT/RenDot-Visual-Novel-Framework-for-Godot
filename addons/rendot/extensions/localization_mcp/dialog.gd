@tool
extends AcceptDialog

const Agent = preload("res://addons/rendot/extensions/localization_mcp/agent.gd")

var panel: Control
var agent: RefCounted
var heading: Label
var scroll: ScrollContainer
var glossary: VBoxContainer
var save_changes: Button
var approval: Button
var feedback: Label
var locale := ""
var terms: Array = []
var approved := false
var dirty := false
var version := ""

func setup(localization: Control, backend: RefCounted) -> void:
	panel = localization
	agent = backend

func _ready() -> void:
	title = "Translation Glossary"
	get_ok_button().text = "Close"
	var glossary_tab := VBoxContainer.new()
	glossary_tab.add_theme_constant_override("separation", panel.px(10))
	add_child(glossary_tab)
	heading = label(glossary_tab, "")
	scroll = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.follow_focus = true
	glossary_tab.add_child(scroll)
	var inset := MarginContainer.new()
	inset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inset.add_theme_constant_override("margin_left", panel.px(6))
	inset.add_theme_constant_override("margin_right", panel.px(12))
	scroll.add_child(inset)
	glossary = VBoxContainer.new()
	glossary.add_theme_constant_override("separation", panel.px(12))
	inset.add_child(glossary)
	save_changes = add_button("Save Changes", false, "save")
	approval = add_button("Approve Glossary", true, "approve")
	feedback = label(glossary_tab, "")
	feedback.hide()
	custom_action.connect(func(action: StringName): save(action == &"approve"))
	panel.localization_agent_changed.connect(refresh_if_clean)
	confirmed.connect(finish)
	canceled.connect(finish)

func open() -> void:
	var catalog: Translation = panel.catalog()
	if catalog != null: agent.refresh_from_disk(catalog.locale)
	refresh_glossary()
	popup_centered_clamped(Vector2i(panel.px(880), panel.px(650)), 0.9)

func refresh_if_clean() -> void:
	if visible and not dirty: refresh_glossary()

func refresh_glossary() -> void:
	var previous_locale := locale
	locale = str(panel.catalog().locale) if panel.catalog() != null else ""
	var state: Dictionary = agent.load_state(locale) if not locale.is_empty() else {}
	var incoming_terms: Array = state.get("glossary", [])
	var incoming_approval: bool = state.get("approved", false)
	var incoming_version := Agent.digest([incoming_terms, incoming_approval])
	if locale != previous_locale or incoming_version != version:
		if locale != previous_locale or terms != incoming_terms:
			terms = incoming_terms.duplicate(true)
			dirty = false
			for child in glossary.get_children():
				glossary.remove_child(child)
				child.queue_free()
			for term: Dictionary in terms:
				if glossary.get_child_count() > 0: glossary.add_child(HSeparator.new())
				add_term(term)
			scroll.scroll_vertical = 0
		version = incoming_version
	approved = incoming_approval
	heading.text = "Choose a target language in Localization." if locale.is_empty() else "%s · %s" % [
		TranslationServer.get_locale_name(locale), "Approved" if approved else "Awaiting approval" if state.has("glossary") else "Awaiting a glossary proposal"]
	save_changes.disabled = not dirty
	approval.disabled = not state.has("glossary")
	approval.text = "Request Changes" if approved else "Approve Glossary"
	show_feedback(state.get("error", ""))

func add_term(term: Dictionary) -> void:
	var entry := VBoxContainer.new()
	entry.add_theme_constant_override("separation", panel.px(6))
	glossary.add_child(entry)
	var pair := HBoxContainer.new()
	pair.add_theme_constant_override("separation", panel.px(10))
	entry.add_child(pair)
	var original := label(pair, term.source)
	original.add_theme_font_size_override("font_size", panel.px(16))
	var arrow := Label.new()
	arrow.text = "→"
	pair.add_child(arrow)
	var translated := label(pair, term.translation)
	translated.add_theme_font_size_override("font_size", panel.px(16))
	var edit := Button.new()
	edit.text = "Edit"
	edit.flat = true
	edit.toggle_mode = true
	edit.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	edit.accessibility_name = "Edit " + term.source
	pair.add_child(edit)
	var guidance := label(entry, term.get("note", ""))
	guidance.visible = not guidance.text.is_empty()
	var form := VBoxContainer.new()
	form.hide()
	entry.add_child(form)
	var excerpts := label(entry, "\n".join(term.get("examples", [])))
	excerpts.visible = not excerpts.text.is_empty()
	excerpts.modulate.a = 0.82
	edit.toggled.connect(func(editing: bool):
		edit.text = "Done" if editing else "Edit"
		form.visible = editing
		guidance.visible = not editing and not guidance.text.is_empty()
		if not editing: return
		if form.get_child_count() == 0: add_editors(form, term, translated, guidance)
		form.get_child(0).grab_focus())

func add_editors(form: VBoxContainer, term: Dictionary, translated: Label, guidance: Label) -> void:
	var translation := LineEdit.new()
	translation.text = term.translation
	translation.placeholder_text = "Translation"
	translation.accessibility_name = "Translation for " + term.source
	form.add_child(translation)
	var note := TextEdit.new()
	note.text = guidance.text
	note.custom_minimum_size.y = panel.px(52)
	note.placeholder_text = "Meaning or translation guidance"
	note.accessibility_name = "Guidance for " + term.source
	note.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	note.scroll_fit_content_height = true
	form.add_child(note)
	translation.text_changed.connect(func(value: String):
		term.translation = value
		translated.text = value
		mark_dirty())
	note.text_changed.connect(func():
		term.note = note.text
		guidance.text = note.text
		mark_dirty())

func mark_dirty() -> void:
	dirty = true
	save_changes.disabled = false
	show_feedback("")

func save(toggle_approval: bool) -> void:
	if locale.is_empty() or (terms.is_empty() and approval.disabled): return
	var result: String = agent.review_glossary(locale, terms, not approved if toggle_approval else approved, version)
	if not result.is_empty():
		show_feedback(result)
		return
	dirty = false
	panel.agent_changed()
	if not visible: refresh_glossary()
	show_feedback("Saved.")

func finish() -> void:
	if dirty: save(false)

func show_feedback(message: String) -> void:
	feedback.text = message
	feedback.visible = not message.is_empty()

func label(parent: Node, value: String) -> Label:
	var result := Label.new()
	result.text = value
	result.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	result.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(result)
	return result
