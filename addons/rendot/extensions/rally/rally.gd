extends "res://addons/rendot/presentation/story_interaction.gd"
## A one-player arcade match. All gameplay coordinates are in board space.
enum Phase { READY, PLAY, POINT, PAUSED, RESULT }
const CENTER := Vector2(640, 366)
const TOP := 104.0
const BOTTOM := 628.0
const LEFT := 78.0
const RIGHT := 1202.0
const HALF := 58.0
const RADIUS := 11.0
const HIT_X := RADIUS + 9.0
var phase := Phase.READY
var player_y := CENTER.y
var rival_y := CENTER.y
var ball := CENTER
var velocity := Vector2.ZERO
var score := Vector2i.ZERO
var delay := 0.0
var target := 3
var rival := "CPU"
var winner := ""
var hits := 0
var pointer_y := -1.0
var axis := 0.0
var up := false
var down := false
var trail := PackedVector2Array()
var spark := Vector2.ZERO
var flash := 0.0
var started := false

@onready var board: Control = $Board
@onready var court: Control = $Board/Court
@onready var panel: Control = $Board/Panel
@onready var action: Button = $Board/Panel/Action
@onready var pause: Button = $Board/Pause

func _ready() -> void:
	resized.connect(fit_board)
	visibility_changed.connect(reset_input)
	action.pressed.connect(confirm)
	pause.pressed.connect(toggle_pause)
	fit_board()
	get_window().focus_exited.connect(reset_input)
	if get_tree().current_scene == self: begin({}, {})

func fit_board() -> void:
	var ratio := minf(size.x / board.size.x, size.y / board.size.y)
	board.scale = Vector2.ONE * ratio
	board.position = (size - board.size * ratio) / 2

func begin(payload: Dictionary, state: Dictionary) -> void:
	super.begin(payload, state)
	target = clampi(int(payload.get("points", 3)), 1, 9)
	rival = str(payload.get("opponent", "CPU")).left(16)
	started = true
	if not state.is_empty():
		phase = int(state.phase) as Phase
		score = Vector2i(state.left, state.right)
		player_y = state.player_y
		rival_y = state.rival_y
		ball = Vector2(state.x, state.y)
		velocity = Vector2(state.vx, state.vy)
		delay = state.delay
		hits = state.hits
		winner = state.winner
	refresh()

func capture_state() -> Dictionary:
	return {"phase":phase, "left":score.x, "right":score.y, "player_y":player_y,
		"rival_y":rival_y, "x":ball.x, "y":ball.y, "vx":velocity.x, "vy":velocity.y,
		"delay":delay, "hits":hits, "winner":winner}

func reset_input() -> void:
	up = false
	down = false
	axis = 0
	pointer_y = -1

func refresh() -> void:
	panel.visible = phase in [Phase.READY, Phase.PAUSED, Phase.RESULT]
	pause.visible = phase == Phase.PLAY
	if panel.visible:
		reset_input()
		var title := "ORBIT RALLY"
		var hint := tr("Guard the left side. First to %d wins.") % target
		var button := "Start match"
		if phase == Phase.PAUSED:
			title = "PAUSED"
			hint = tr("Resume when you're ready.")
			button = "Resume"
		elif phase == Phase.RESULT:
			title = "VICTORY" if score.x > score.y else "DEFEAT"
			hint = "%d    /    %d" % [score.x, score.y]
			button = "Continue" if get_tree().current_scene != self else "Play again"
		$Board/Panel/Title.text = title
		$Board/Panel/Hint.text = hint
		action.text = button
		action.grab_focus()
	court.queue_redraw()

func confirm() -> void:
	match phase:
		Phase.READY: serve()
		Phase.PAUSED: toggle_pause()
		Phase.RESULT:
			if get_tree().current_scene == self:
				score = Vector2i.ZERO
				winner = ""
				serve()
			elif started:
				started = false
				completed.emit(winner)

func toggle_pause() -> void:
	if phase not in [Phase.PLAY, Phase.PAUSED]: return
	phase = Phase.PAUSED if phase == Phase.PLAY else Phase.PLAY
	refresh()

func serve() -> void:
	player_y = CENTER.y
	rival_y = CENTER.y
	ball = CENTER
	trail.clear()
	hits = 0
	flash = 0
	var round_number := score.x + score.y
	velocity = Vector2(510 if round_number % 2 == 0 else -510, 170 if round_number % 3 else -195)
	phase = Phase.PLAY
	refresh()

func goal(player_scored: bool) -> void:
	if player_scored: score.x += 1
	else: score.y += 1
	if maxi(score.x, score.y) >= target:
		phase = Phase.RESULT
		winner = "player" if player_scored else str(request.get("opponent_id", "cpu"))
	else:
		phase = Phase.POINT
		delay = 1.0
	refresh()

func rebound(side: float, paddle_y: float) -> void:
	var offset := clampf((ball.y - paddle_y) / (HALF + RADIUS), -1, 1)
	var speed := minf(1050, velocity.length() * 1.065)
	velocity = Vector2(side * cos(offset), sin(offset)) * speed
	spark = ball
	flash = 0.22
	hits += 1

func _physics_process(delta: float) -> void:
	if not started or not is_visible_in_tree(): return
	if phase == Phase.POINT:
		delay -= delta
		if delay <= 0: serve()
		return
	if phase != Phase.PLAY: return
	# Bound each sweep even in projects with a low physics tick rate.
	var steps := maxi(1, ceili(delta * 90))
	for i in steps:
		step(delta / steps)
		if phase != Phase.PLAY: break
	trail.append(ball)
	if trail.size() > 16: trail.remove_at(0)
	court.queue_redraw()

func step(dt: float) -> void:
	flash = maxf(0, flash - dt)
	var direction := axis if axis != 0 else float(down) - float(up)
	if pointer_y >= 0: player_y = move_toward(player_y, pointer_y, 1120 * dt)
	else: player_y += direction * 680 * dt
	player_y = clampf(player_y, TOP + HALF, BOTTOM - HALF)
	# Aim off centre to vary the return without random state on save/load.
	var slice_y := 35.0 * sin((hits + 1) * 1.8 + score.x + score.y)
	var aim := ball.y + slice_y if velocity.x > 0 else CENTER.y
	rival_y = move_toward(rival_y, clampf(aim, TOP + HALF, BOTTOM - HALF), dt * maxf(190, 310 - hits * 12))
	var previous := ball
	ball += velocity * dt
	if ball.y < TOP + RADIUS or ball.y > BOTTOM - RADIUS:
		ball.y = 2 * clampf(ball.y, TOP + RADIUS, BOTTOM - RADIUS) - ball.y
		velocity.y *= -1
	var heading_left := velocity.x < 0
	var face := LEFT + HIT_X if heading_left else RIGHT - HIT_X
	var paddle := player_y if heading_left else rival_y
	if (previous.x - face) * (ball.x - face) <= 0 and absf(ball.y - paddle) <= HALF + RADIUS:
		ball.x = 2 * face - ball.x
		rebound(1 if heading_left else -1, paddle)
	if ball.x < -RADIUS or ball.x > board.size.x + RADIUS: goal(ball.x > CENTER.x)

func _input(event: InputEvent) -> void:
	if not started or not is_visible_in_tree(): return
	var accept := false
	var hold := false
	if event is InputEventKey:
		match event.keycode:
			KEY_W, KEY_UP: up = event.pressed
			KEY_S, KEY_DOWN: down = event.pressed
			KEY_SPACE, KEY_ENTER, KEY_KP_ENTER: accept = event.pressed and not event.echo
			KEY_P: hold = event.pressed and not event.echo
			_: return
	elif event is InputEventJoypadButton:
		match event.button_index:
			JOY_BUTTON_DPAD_UP: up = event.pressed
			JOY_BUTTON_DPAD_DOWN: down = event.pressed
			JOY_BUTTON_A: accept = event.pressed
			JOY_BUTTON_START: hold = event.pressed
			_: return
	elif event is InputEventJoypadMotion and event.axis == JOY_AXIS_LEFT_Y:
		axis = event.axis_value if absf(event.axis_value) > 0.2 else 0.0
	else: return
	get_viewport().set_input_as_handled()
	if axis or up or down: pointer_y = -1
	if hold: toggle_pause()
	elif accept: confirm()

func _gui_input(event: InputEvent) -> void:
	if not started: return
	if event is InputEventMouseMotion or event is InputEventScreenDrag or event is InputEventScreenTouch or event is InputEventMouseButton:
		var point: Vector2 = board.get_transform().affine_inverse() * event.position
		if phase == Phase.PLAY:
			pointer_y = clampf(point.y, TOP + HALF, BOTTOM - HALF)
		elif phase == Phase.READY and (event is InputEventScreenTouch and event.pressed or event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT):
			confirm()
