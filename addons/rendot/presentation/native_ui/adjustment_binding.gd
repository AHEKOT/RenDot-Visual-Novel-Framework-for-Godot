@tool
extends Node
## Binds editable native ranges and viewport geometry to one saved adjustment handle.
const SegmentedBar = preload("res://addons/rendot/presentation/native_ui/segmented_bar.gd")
const Adjustments = preload("res://addons/rendot/runtime/ui_adjustments.gd")
@export var viewport_axis := -1
var host
var reference
var control: Range
var updating := false
var connected := false
var enabled := true
var key_step := 1.0
var geometry_pending := false

func configure(value, owner_screen, sensitive := true) -> void:
	host = owner_screen
	reference = value
	enabled = bool(sensitive)
	control = get_parent() as Range if viewport_axis < 0 else get_parent().get_h_scroll_bar() if viewport_axis == 0 else get_parent().get_v_scroll_bar()
	if not connected:
		control.value_changed.connect(changed)
		if viewport_axis >= 0: control.changed.connect(geometry_changed)
		control.set_meta("rendot_adjustment_focus", control.focus_mode)
		connected = true
	if host.player == null: return
	var record: Dictionary = host.player.vm.ui_adjustments.model(reference)
	if record.is_empty(): host.binding_failure("Range binding requires an available native adjustment."); return
	if viewport_axis >= 0:
		if get_parent().initialized: geometry_changed()
		else: return
	apply_model(record)

func apply_model(record: Dictionary) -> void:
	updating = true
	if viewport_axis < 0:
		control.min_value = 0.0
		control.max_value = float(record.range) + Adjustments.page(record)
		control.page = Adjustments.page(record)
	control.step = Adjustments.step(record) if record.force_step else 0.0
	if control is ScrollBar: control.custom_step = Adjustments.step(record)
	if viewport_axis >= 0: control.value = float(record.value)
	else: control.set_value_no_signal(float(record.value))
	var adjustable: bool = enabled and Adjustments.editable(record) and record.range > 0
	if control is SegmentedBar:
		key_step = Adjustments.step(record)
		control.editable = adjustable
	control.mouse_filter = Control.MOUSE_FILTER_STOP if adjustable else Control.MOUSE_FILTER_IGNORE
	control.focus_mode = control.get_meta("rendot_adjustment_focus", Control.FOCUS_ALL) if adjustable else Control.FOCUS_NONE
	updating = false

func geometry_changed() -> void:
	if updating or geometry_pending or host == null or host.player == null or reference == null or not get_parent().initialized: return
	# ScrollContainer changes max/page separately while sorting. Read their final pair.
	geometry_pending = true
	call_deferred("sync_geometry")

func sync_geometry() -> void:
	geometry_pending = false
	if updating or host == null or host.player == null or reference == null or not get_parent().initialized: return
	var models = host.player.vm.ui_adjustments
	updating = true
	var altered: bool = models.geometry(reference, roundi(control.max_value - control.page), roundi(control.page))
	updating = false
	var record: Dictionary = models.model(reference)
	if record.is_empty(): host.binding_failure("Viewport adjustment became unavailable."); return
	apply_model(record)
	if altered: host.player.invalidate_ui()

func changed(amount: float) -> void:
	if updating or host == null or host.player == null or reference == null or not host.player.vm.error.is_empty(): return
	if viewport_axis >= 0 and not get_parent().initialized: return
	var models = host.player.vm.ui_adjustments
	var record: Dictionary = models.model(reference)
	if record.is_empty(): host.binding_failure("Range adjustment became unavailable."); return
	if not enabled or not Adjustments.editable(record): apply_model(record); return
	var result: Dictionary = models.change(reference, amount)
	if result.has("error"): host.binding_failure(result.error)
	else: host.player.invalidate_ui()

func _input(event: InputEvent) -> void:
	if host == null or host.preview or control == null or control is SegmentedBar or not control.has_focus() or not control.is_visible_in_tree(): return
	if not event is InputEventKey or not event.pressed: return
	var record: Dictionary = host.player.vm.ui_adjustments.model(reference)
	if record.is_empty() or not enabled or not Adjustments.editable(record): return
	var direction := -1 if event.keycode in [KEY_LEFT, KEY_UP] else 1 if event.keycode in [KEY_RIGHT, KEY_DOWN] else 0
	if direction == 0: return
	control.value += Adjustments.step(record) * direction
	get_viewport().set_input_as_handled()
