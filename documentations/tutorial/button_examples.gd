extends RefCounted
## The scene owns the state. Replay input through BaseButton so signals,
## disabled state and textures all belong to the same native controls.
const Demo = preload("res://control_samples.gd")

const TARGETS := ["letter","starlight","souvenir"]

static func enabled(sample: Dictionary, presses: int) -> bool:
	return sample.target != "letter" or (sample.locked == "false" and presses == 0)

static func accepts(sample: Dictionary, events: Array) -> bool:
	for i in events.size():
		var index = events[i]
		if not (index is int or index is float) or index != 0 or not enabled(sample,i): return false
	return true

static func picture(host: Control, texture: Texture2D, area: Rect2) -> TextureRect:
	var art := TextureRect.new()
	art.texture = texture
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.position = area.position
	art.size = area.size
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	host.add_child(art)
	return art

static func place(host, sample: Dictionary, art: Dictionary) -> void:
	var x := 256.0 if sample.at == "right" else 768.0
	match sample.target:
		"letter":
			var envelope := picture(host,art.envelope,Rect2(x-200,82,400,320))
			envelope.name = "Envelope"
			var paper := PanelContainer.new()
			paper.name = "Note"
			paper.add_theme_stylebox_override("panel",Demo.paper(Demo.PAPER))
			paper.position = Vector2(x-217,93)
			paper.size = Vector2(434,292)
			paper.hide()
			host.add_child(paper)
			var words := Demo.label(paper,sample.line,34,Demo.INK)
			words.name = "Message"
			words.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			words.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			var open: Button = host.make_button(host,"Open letter")
			open.name = "Open"
			open.disabled = not enabled(sample,0)
			open.position = Vector2(x-157,422)
			open.size = Vector2(314,96)
			open.pressed.connect(func():
				envelope.hide()
				paper.show()
				open.disabled = true)
			host.example_buttons.append(open)
		"starlight":
			var stars := Control.new()
			stars.name = "Stars"
			stars.mouse_filter = Control.MOUSE_FILTER_IGNORE
			host.add_child(stars)
			picture(stars,art.spark,Rect2(x-109,159,224,224))
			picture(stars,art.spark,Rect2(x-192,109,113,113))
			picture(stars,art.spark,Rect2(x+88,85,107,107))
			var light: Button = host.make_button(host,"Starlight")
			light.name = "Light"
			light.size = Vector2(310,98)
			light.position = Vector2(x-155,425)
			light.toggle_mode = true
			light.button_pressed = sample.initial == "true"
			stars.visible = light.button_pressed
			light.toggled.connect(stars.set_visible)
			host.example_buttons.append(light)
		"souvenir":
			var token := TextureButton.new()
			token.name = "Souvenir"
			token.position = Vector2(x-188,148)
			token.ignore_texture_size = true
			token.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
			token.size = Vector2(376,376)
			token.texture_normal = art[sample.picture]
			token.texture_pressed = art.postcard
			token.toggle_mode = true
			token.tooltip_text = "Turn over the souvenir"
			host.add_child(token)
			host.example_buttons.append(token)
