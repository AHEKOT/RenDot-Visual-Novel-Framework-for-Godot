extends RefCounted
## Refresh each small NativeScreen with one complete set of preview inputs.
const Demo := preload("res://control_samples.gd")
const Binding := preload("res://addons/rendot/presentation/native_ui/control_binding.gd")
const Preview := preload("res://addons/rendot/editor/gui_preview_host.gd")

static func attach(control: Control, field: String, source: String) -> void:
	var binding := Binding.new()
	binding.set(field,source)
	control.add_child(binding)

static func place(host, sample: Dictionary) -> void:
	var slot := Demo.slot(host,"left" if sample.at == "right" else "right")
	var data := {}
	match sample.target:
		"text":
			var sign := Demo.pane(slot,Demo.paper(Color("#1b3642"),10,30),398)
			var stack := Demo.stack(sign)
			Demo.label(stack,"09:45   •   Seaside",30,Color("#dfebe5"))
			attach(Demo.label(stack,"",54,Color("#ffd277")),"text_expression",'"Platform " + str(track)')
			data.track = int(sample.track)
		"visible":
			var stack := Demo.stack(Demo.pane(slot,Demo.paper(Demo.PAPER),368))
			Demo.label(stack,"Teacher’s desk",36,Demo.INK)
			host.make_button(stack,"Read the note")
			attach(host.make_button(stack,"Unlock drawer"),"visible_expression","has_key")
			host.make_button(stack,"Step away")
			data.has_key = sample.has_key == "True"
		"enabled":
			var stack := Demo.stack(Demo.pane(slot,Demo.paper(Color("#ffeed0"),24),388),20)
			Demo.label(stack,"Two tokens each",34,Color("#744134"))
			attach(host.make_button(stack,"Buy a bun"),"enabled_expression","tokens >= 2")
			data.tokens = int(sample.tokens)
		"selected":
			var stack := Demo.stack(Demo.pane(slot,Demo.paper(Color("#e8f5ff")),356))
			Demo.label(stack,"My kite",40,Color("#203556"))
			for shape in ["Diamond","Bird"]:
				attach(host.make_button(stack,shape),"selected_expression",'kite == "' + shape + '"')
			data.kite = sample.kite
		"items":
			var stack := Demo.stack(Demo.pane(slot,Demo.paper(Demo.PAPER,8),368))
			Demo.label(stack,"Library bag",42,Demo.INK)
			stack.add_child(HSeparator.new())
			var list := preload("res://addons/rendot/presentation/native_ui/repeater.gd").new()
			list.item_scene = preload("res://item.tscn")
			list.sibling_items = true
			list.hide()
			stack.add_child(list)
			attach(list,"items_expression","inventory")
			data.inventory = JSON.parse_string(sample.inventory)
		"shells":
			var stack := Demo.stack(Demo.pane(slot,Demo.paper(Demo.PAPER),434),17)
			Demo.label(stack,"Shell collection",40,Demo.INK)
			var meter := ProgressBar.new()
			meter.max_value = 12
			meter.custom_minimum_size.y = 68
			meter.add_theme_font_override("font",Demo.FONT)
			meter.add_theme_font_size_override("font_size",34)
			meter.add_theme_stylebox_override("background",Demo.paper(Color("#25495c"),10,0))
			meter.add_theme_stylebox_override("fill",Demo.paper(Color("#ad4930"),10,0))
			stack.add_child(meter)
			attach(meter,"value_expression","shells")
			attach(Demo.label(stack,"",34,Demo.INK),"text_expression",'str(shells) + " of 12"')
			data.shells = int(sample.shells)
		"level":
			var stack := Demo.stack(Demo.pane(slot,Demo.paper(Color("#fffcee"),20),414),21)
			Demo.label(stack,"Water tank",38,Demo.INK)
			var meter := ProgressBar.new()
			meter.max_value = 10
			meter.custom_minimum_size.y = 68
			meter.add_theme_font_size_override("font_size",32)
			meter.add_theme_stylebox_override("background",Demo.paper(Color("#284555"),10,0))
			meter.add_theme_stylebox_override("fill",Demo.paper(Color("#117d8c"),10,0))
			stack.add_child(meter)
			attach(meter,"value_expression","water")
			data.water = int(sample.water)
	host.preview = true
	host.player = Preview.new()
	host.player.design_size = host.size
	host.player.vm.variables = data
	host.state = {"preview":true}
	host.refresh(data)
	host.issue = host.player.vm.error
