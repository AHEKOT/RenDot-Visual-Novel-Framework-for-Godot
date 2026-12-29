extends RefCounted
const Demo := preload("res://control_samples.gd")
const STARTER := preload("res://addons/rendot/templates/game/gui/theme.tres")

static func place(host: Control, sample: Dictionary) -> void:
	match sample.target:
		"poster":
			var card := Demo.paper(Demo.PAPER,5,30)
			card.set_border_width_all(6)
			card.border_color = Color("#995130")
			var lines := Demo.stack(Demo.pane(Demo.slot(host,"right"),card,412))
			var title := Demo.label(lines,"Wet paint",int(sample.font),Color(sample.ink))
			title.name = "Warning"
			Demo.label(lines,"Studio 2",32,Demo.INK).name = "Room"
		"headings":
			var sheet := Demo.pane(Demo.slot(host,"left"),Demo.paper(Color("#17283d"),20,32),394)
			var theme := STARTER.duplicate() as Theme
			theme.set_color("font_color","MenuHeading",Color(sample.tone))
			sheet.theme = theme
			var lines := Demo.stack(sheet,6)
			for pair in [["Hot drinks","Cocoa · Tea"],["Pastries","Buns · Pie"]]:
				var heading := Demo.label(lines,pair[0])
				heading.theme_type_variation = "MenuHeading"
				Demo.label(lines,pair[1],34)
		"badge":
			var fill := Demo.paper(Color("#7d3148"),int(sample.corner),36)
			fill.set_border_width_all(int(sample.border))
			fill.border_color = Demo.PAPER
			var badge := Demo.pane(Demo.slot(host,"right"),fill,376)
			var lines := Demo.stack(badge,0)
			Demo.label(lines,"Admit one",48,Demo.PAPER)
			Demo.label(lines,"Ferris wheel",30,Demo.PAPER)
		"counter":
			var corner := Demo.pane(host,Demo.paper(Color("#11223dea"),16,16))
			Demo.label(corner,"Stars   4 / 7",36,Demo.PAPER)
			var left: bool = sample.edge == "Left"
			corner.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT if left else Control.PRESET_TOP_RIGHT)
			corner.grow_horizontal = Control.GROW_DIRECTION_END if left else Control.GROW_DIRECTION_BEGIN
			corner.position += Vector2(36 if left else -36,106)
