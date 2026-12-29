@tool
extends Control
## Static vector backdrop. Godot caches the draw commands between rallies.
const CENTER := Vector2(640, 366)

func _draw() -> void:
	draw_rect(Rect2(0, 0, 1280, 720), Color("090f22"))
	var rng := RandomNumberGenerator.new()
	rng.seed = 3722
	for i in 90:
		var t := i / 90.0
		draw_circle(Vector2(640, 530), 855 - i * 8, Color("10142b").lerp(Color("513685"), t * t))
	for i in 540:
		var point := Vector2(rng.randf_range(0, 1280), rng.randf_range(0, 630))
		var star := Color("c5daff", rng.randf_range(0.1, 0.72))
		draw_circle(point, rng.randf_range(0.4, 1.5), star, true, -1, true)
		if i % 26 == 0:
			draw_line(point - Vector2(4, 0), point + Vector2(4, 0), star, 1, true)
			draw_line(point - Vector2(0, 5), point + Vector2(0, 5), star, 1, true)
	# The orbit dips behind the planet, then crosses the near hemisphere.
	draw_set_transform(CENTER, -0.29, Vector2(1, 0.29))
	for radius in [407, 461, 477]:
		draw_arc(Vector2.ZERO, radius, PI, TAU, 128, Color("736acc", 0.50), 3, true)
	draw_set_transform(Vector2.ZERO)
	for i in 22:
		draw_circle(CENTER, 200 - i, Color("8083ff", 0.018))
	draw_circle(CENTER, 175, Color("161b3e"), true, -1, true)
	for i in 96:
		var t := i / 96.0
		var y := -174 + t * 348
		var x := sqrt(175 * 175 - y * y)
		var shade := Color("5550a7").lerp(Color("171732"), sqrt(t))
		draw_line(CENTER + Vector2(-x, y), CENTER + Vector2(x, y), shade, 4)
	draw_arc(CENTER, 175, 2.9, 5.85, 128, Color("928dff"), 2.5, true)
	draw_set_transform(CENTER, -0.29, Vector2(1, 0.29))
	for radius in [407, 461, 477]:
		draw_arc(Vector2.ZERO, radius, 0, PI, 128, Color("968adf", 0.45), 3, true)
	draw_arc(Vector2.ZERO, 435, 0, PI, 128, Color("857fda", 0.15), 37, true)
	draw_set_transform(Vector2.ZERO)
	for moon in [Vector2(940, 182), Vector2(286, 480)]:
		draw_circle(moon, 22, Color("988be3"), true, -1, true)
		draw_circle(moon + Vector2(3, 3), 20, Color("383666"), true, -1, true)
	for i in 3:
		var points := PackedVector2Array([Vector2(0, 630)])
		for x in range(0, 1297, 24):
			points.append(Vector2(x, 535 + 28 * i + rng.randf_range(-47, 20) + sin(x / 110.0 + i) * 14))
		points.append(Vector2(1296, 630))
		draw_colored_polygon(points, [Color("26214c"), Color("181d3d"), Color("10162f")][i])
	draw_rect(Rect2(0, 0, 1280, 104), Color("080e20"))
	draw_rect(Rect2(0, 628, 1280, 92), Color("080e20"))
	for y in [104, 628]:
		for side in [0, 1]:
			var c := Color("55f7d9") if side == 0 else Color("ff886e")
			var a := Vector2(side * 640, y)
			for w in [18, 10, 3]:
				draw_line(a, a + Vector2(640, 0), Color(c, 0.6 if w == 3 else 0.045), w)
