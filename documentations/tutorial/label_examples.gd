extends RefCounted
## All wrapping, trimming and markup are rendered by the displayed Godot Control.
const Demo = preload("res://control_samples.gd")

static func place(host: Control, sample: Dictionary) -> void:
	var slot := Demo.slot(host,"left" if sample.at == "right" else "right")
	match sample.target:
		"wrap_note":
			var page := Demo.pane(slot,Demo.paper(Demo.PAPER))
			var note := Demo.label(page,sample.line,35,Demo.INK)
			note.custom_minimum_size.x = int(sample.width)
			note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			note.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		"ellipsis":
			var tag := Demo.pane(slot,Demo.paper(Color("#293850"),12))
			var lines := Demo.stack(tag)
			Demo.label(lines,"Lost and found",30,Color("#ffda90"))
			var item := Demo.label(lines,sample.line,37,Color.WHITE)
			item.custom_minimum_size.x = 316
			item.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			item.clip_text = true
			item.text_overrun_behavior = {
				"Trim Characters":TextServer.OVERRUN_TRIM_CHAR,
				"Ellipsis (Always)":TextServer.OVERRUN_TRIM_ELLIPSIS_FORCE,
				"Word Ellipsis (Always)":TextServer.OVERRUN_TRIM_WORD_ELLIPSIS_FORCE
			}[sample.overrun]
		"accent_word":
			var page := Demo.pane(slot,Demo.paper(Color("#fff8e4"),22,30))
			var line := RichTextLabel.new()
			line.custom_minimum_size.x = 363
			line.bbcode_enabled = true
			line.fit_content = true
			line.scroll_active = false
			line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			line.add_theme_font_override("normal_font",Demo.FONT)
			line.add_theme_font_size_override("normal_font_size",44)
			line.add_theme_color_override("default_color",Color("#252f35"))
			line.text = "Light the [color=%s]lantern[/color] before dark." % sample.ink
			page.add_child(line)
		"verse":
			var page := Demo.pane(slot,Demo.paper(Color("#fcf8ef"),18,23))
			var verse := Demo.label(page,sample.line,33,Color("#283950"))
			verse.add_theme_constant_override("line_spacing",int(sample.gap))
