extends Control
const MINT := Color("55f7d9")
const CORAL := Color("ff886e")
const PALE := Color("c5d4f5")
const WHITE := Color("f7fcff")
@onready var game = $"../.."
var bold := FontVariation.new()

func _ready() -> void:
	bold.base_font = ThemeDB.fallback_font
	bold.variation_embolden = 0.9

func text(x: float, y: float, label: String, height: int, color: Color, width: float, align := HORIZONTAL_ALIGNMENT_CENTER) -> void:
	draw_string(bold, Vector2(x, y), label, align, width, height, color)

func paddle(x: float, y: float, color: Color) -> void:
	var a := Vector2(x, y - game.HALF + 9)
	var b := Vector2(x, y + game.HALF - 9)
	for radius in [29, 20, 14, 9, 4]:
		var shade := Color(color, 0.065) if radius > 9 else color if radius == 9 else color.lerp(WHITE, 0.75)
		draw_line(a, b, shade, radius * 2, true)
		draw_circle(a, radius, shade, true, -1, true)
		draw_circle(b, radius, shade, true, -1, true)

func _draw() -> void:
	if not game.started: return
	var playing: bool = game.phase == game.Phase.PLAY
	for side in [0, 1]:
		var tint := MINT if side == 0 else CORAL
		var x := 60 if side == 0 else 900
		var label: String = tr("YOU") if side == 0 else game.rival.to_upper()
		text(x, 61, label, 24, tint, 320, HORIZONTAL_ALIGNMENT_LEFT if side == 0 else HORIZONTAL_ALIGNMENT_RIGHT)
		var points: int = game.score.x if side == 0 else game.score.y
		for i in game.target:
			var pos := Vector2(529 - i * 24 if side == 0 else 751 + i * 24, 52)
			draw_circle(pos, 6, tint if i < points else Color("303956"), true, -1, true)
		text(553 + side * 96, 72, str(points), 55, WHITE, 78)
		if playing: draw_dashed_line(Vector2(game.LEFT if side == 0 else game.RIGHT, game.TOP), Vector2(game.LEFT if side == 0 else game.RIGHT, game.BOTTOM), Color(tint, 0.18), 2, 6)
	draw_line(Vector2(647, 33), Vector2(633, 71), Color("434e77"), 3, true)
	paddle(game.LEFT, game.player_y, MINT)
	paddle(game.RIGHT, game.rival_y, CORAL)
	if playing:
		for i in game.trail.size():
			var t: float = (i + 1.0) / game.trail.size()
			draw_circle(game.trail[i], 9 * t, Color("a5ceff", t * 0.38), true, -1, true)
		for r in [35, 23, 16]: draw_circle(game.ball, r, Color("fff6ac", 0.09))
		draw_circle(game.ball, game.RADIUS, Color("fff8c5"), true, -1, true)
		draw_circle(game.ball, game.RADIUS - 3, WHITE, true, -1, true)
		if game.flash > 0:
			var life: float = game.flash / 0.22
			draw_arc(game.spark, 12 + 44 * (1 - life), 0, TAU, 48, Color(WHITE, life), 3, true)
		text(60, 686, tr("Move   /   Mouse   ·   Touch   ·   W S   ·   ↑ ↓"), 18, PALE, 790, HORIZONTAL_ALIGNMENT_LEFT)
		text(530, 686, tr("RALLY   %02d") % game.hits, 19, MINT, 220)
	else:
		draw_rect(Rect2(0, 106, 1280, 520), Color("090d24", 0.33))
		if game.phase == game.Phase.POINT:
			var yours: bool = game.ball.x > game.CENTER.x
			text(0, 385, tr("YOUR POINT") if yours else tr("RIVAL POINT"), 54, MINT if yours else CORAL, 1280)
		else:
			# Two offset arcs form the orbit insignia.
			draw_set_transform(Vector2(640, 215), -0.45)
			draw_arc(Vector2.ZERO, 23, 0, PI - 0.2, 40, MINT, 6, true)
			draw_arc(Vector2.ZERO, 23, PI, TAU - 0.2, 40, CORAL, 6, true)
			draw_line(Vector2(-40, 0), Vector2(40, 0), WHITE, 4, true)
			draw_circle(Vector2.ZERO, 10, WHITE, true, -1, true)
			draw_set_transform(Vector2.ZERO)
			text(0, 687, tr("Mouse or touch to move    /    W S or ↑ ↓    /    Space to confirm"), 19, PALE, 1280)
