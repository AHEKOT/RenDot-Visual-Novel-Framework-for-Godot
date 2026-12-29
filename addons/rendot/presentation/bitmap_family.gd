@tool
extends FontVariation
## Native font family with bitmap faces labeled by style and nominal size.
@export var faces: Array[Dictionary] = []

func select(size: int, bold := false, italic := false, underline := false) -> Font:
	var selected := base_font
	var best := INF
	for entry in faces:
		var difference := 0
		if entry.bold != bold: difference += 1
		if entry.italics != italic: difference += 1
		if entry.underline != underline: difference += 1
		var distance := difference * 65536.0 + absf(entry.size - size)
		if distance < best:
			selected = entry.font
			best = distance
	return selected

func styled(props: Dictionary, prefix := "", size := 22) -> Font:
	return select(int(props.get(prefix + "size",size)), props.get(prefix + "bold",false),
		props.get(prefix + "italic",false), props.get(prefix + "underline",false))

static func bind(control: Control, font: Font, props: Dictionary, prefix := "") -> void:
	if font != null:
		control.set_meta("rendot_bitmap", {"family":font, "b":props.get(prefix+"bold",false),
			"i":props.get(prefix+"italic",false), "u":props.get(prefix+"underline",false)})
	elif control.has_meta("rendot_bitmap"): control.remove_meta("rendot_bitmap")
