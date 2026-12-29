extends RefCounted
## Stock Godot containers own the positions of all the children shown here.
const Demo = preload("res://control_samples.gd")

static func place(host, sample: Dictionary) -> void:
	var slot := Demo.slot(host,"left" if sample.at == "right" else "right")
	match sample.target:
		"boxes":
			var panel := Demo.pane(slot,Demo.paper(Demo.PAPER,14,18))
			var column := Demo.stack(panel,20)
			Demo.label(column,"Trail stops",38,Demo.INK)
			var box: BoxContainer = VBoxContainer.new() if sample.layout == "VBoxContainer" else HBoxContainer.new()
			box.add_theme_constant_override("separation",int(sample.gap))
			column.add_child(box)
			for stop in ["Pond","Mill","Shop"]:
				var sign: Button = host.make_button(box,stop)
				sign.custom_minimum_size.x = 108
				sign.add_theme_font_size_override("font_size",31)
		"grid":
			var panel := Demo.pane(slot,Demo.paper(Color("#fff1d6"),16))
			var column := Demo.stack(panel,20)
			Demo.label(column,"Seats",38,Color("#782e25"))
			var seats := GridContainer.new()
			seats.columns = int(sample.columns)
			seats.add_theme_constant_override("h_separation",14)
			seats.add_theme_constant_override("v_separation",14)
			column.add_child(seats)
			for i in 6:
				var seat: Button = host.make_button(seats,str(i+1))
				seat.custom_minimum_size = Vector2(86,78)
				seat.add_theme_stylebox_override("normal",Demo.paper(Color("#8a3823"),12,0))
		"margins":
			var panel := Demo.pane(slot,Demo.paper(Color("#fff8e1"),12,0),422)
			var note := MarginContainer.new()
			panel.add_child(note)
			note.add_theme_constant_override("margin_top",24)
			note.add_theme_constant_override("margin_bottom",24)
			note.add_theme_constant_override("margin_left",int(sample.left))
			note.add_theme_constant_override("margin_right",16)
			var column := Demo.stack(note,8)
			for caption in ["Tea at six","Bring two cups."]:
				var label := Demo.label(column,caption,34 if caption=="Tea at six" else 30,Demo.INK)
				label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		"wrap":
			var panel := Demo.pane(slot,Demo.paper(Color("#fffdf5"),16,18))
			var rack := HFlowContainer.new()
			rack.custom_minimum_size.x = int(sample.width)
			rack.add_theme_constant_override("h_separation",10)
			rack.add_theme_constant_override("v_separation",10)
			panel.add_child(rack)
			for swatch in [["Red","#9f332b"],["Mint","#206555"],["Blue","#205493"],["Gold","#915a0f"],["Plum","#6d3f74"]]:
				var tile := Demo.pane(rack,Demo.paper(Color(swatch[1]),8,0),93)
				tile.custom_minimum_size.y = 76
				Demo.label(tile,swatch[0],29,Color.WHITE)
