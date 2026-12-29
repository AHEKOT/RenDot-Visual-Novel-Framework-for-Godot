extends Node2D
## A hand-drawn star breaks loose, then lands in a shower of ink.
var pose := ""
var elapsed := 0.0
var quiet := false

func show_pose(next: String, still: bool) -> void:
	if next != pose: elapsed = 0.0
	pose = next
	quiet = still
	visible = not pose.is_empty()
	set_process(visible and not quiet)
	queue_redraw()

func _process(delta: float) -> void:
	elapsed += delta
	queue_redraw()

func star(point: Vector2, radius: float, angle: float, tint: Color) -> void:
	if radius < 0.5: return
	var shape := PackedVector2Array()
	for i in 10:
		var ray := Vector2.UP.rotated(angle + i*PI/5)
		shape.append(point + ray*radius*(1.0 if i%2 == 0 else 0.45))
	draw_colored_polygon(shape,tint)

func _draw() -> void:
	var t := elapsed
	var center := Vector2(334 + 32*sin(t*0.72), 223 + 18*cos(t*1.6))
	if pose == "spark runaway":
		var u := 0.85 if quiet else minf(t*0.6,1.0)
		center = Vector2(334+870*u, 237-172*sin(u*PI)-50*u)
		for i in 30:
			var v := maxf(0,u-i*0.013)
			star(Vector2(334+870*v,237-172*sin(v*PI)-50*v+8*sin(i)),6-i*0.17,t,Color("ffe9a2"))
	elif pose == "spark caught":
		center = Vector2(330,217)
		for i in 42:
			var k := minf(t*0.71,1)
			var offset := Vector2.RIGHT.rotated(i*2.4) * (115+51*(i%4)) * (1-(1-k)**3)
			star(center + offset + Vector2.DOWN*131*k*k, (1-k)*14,t+i,Color("fff6ab"))
	else:
		for i in 17:
			var phase := t*0.44+i*2.4
			var offset := Vector2(151*cos(phase),98*sin(phase))*(0.55+0.18*(i%4))
			star(center+offset, 3.5+3*sin(2*phase),phase, Color("ffe69d"))
	for i in 13:
		draw_circle(center,106-i*5,Color(1,0.76,0.16,0.038))
	star(center,62,0.17*sin(t*1.7),Color("ec982a"))
	star(center,55,0.17*sin(t*1.7),Color("ffdb55"))
	star(center+Vector2(-3,-3),42,0.17*sin(t*1.7),Color("fff3a3"))
	for x in [-10,10]:
		draw_circle(center+Vector2(x,1),3.5,Color("67392b"))
