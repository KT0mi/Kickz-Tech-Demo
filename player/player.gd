class_name Player
extends CharacterBody2D
## The player character: hands tied, legs do everything.
##
## Two state machines run side by side:
##   * Body (locomotion): velocity, gravity, landing. GROUNDED / AIRBORNE for now;
##     STUMBLE / FACEPLANT arrive with the footing milestone.
##   * Legs (action): the kick. READY -> STARTUP -> ACTIVE -> RECOVERY -> READY.
## They're separate so a kick never stops you walking. The legs only change
## the body's velocity when a kick connects with something.
##
## Core rule: every kick pushes against whatever it hits.
##   floor   -> launched up (that's the jump; aim diagonally for a long jump)
##   wall    -> launched away from the wall
##   ceiling -> launched down
##   nothing -> whiff (on the ground it's just an attack; movement continues)

signal landed(impact_speed: float)
signal kick_started(aim: Vector2)
signal kick_connected(kind: KickKind, point: Vector2, normal: Vector2)
signal kick_whiffed(aim: Vector2)

enum Body { GROUNDED, AIRBORNE }
enum Legs { READY, STARTUP, ACTIVE, RECOVERY }
enum KickKind { NONE, FLOOR, WALL, CEILING }

@export var tuning: PlayerTuning

@onready var hip: Marker2D = $Hip
@onready var surface_cast: ShapeCast2D = $Hip/SurfaceCast

var body_state: Body = Body.AIRBORNE
var legs_state: Legs = Legs.READY

## Direction the current/last kick was aimed (unit vector).
var kick_aim: Vector2 = Vector2.RIGHT
## What the current kick connected with (NONE until it connects).
var kick_result: KickKind = KickKind.NONE
## Which leg is kicking (0 or 1). Alternates, which the procedural legs use.
var kick_leg: int = 0
## Frames left in the current legs phase, and how long that phase was.
var legs_frames_left: int = 0
var legs_phase_length: int = 1
## +1 facing right, -1 facing left.
var facing: int = 1

# Timers, counted down in seconds. Counters instead of Timer nodes: exact, and visible in the debugger.
var coyote_timer: float = 0.0
var kick_buffer_timer: float = 0.0
var jump_buffer_timer: float = 0.0
var air_control_lock: float = 0.0

## True after a floor kick, until the apex. While true, releasing the button cuts the jump short.
var _jump_cut_allowed: bool = false

## Last kick contact, for the debug drawing.
var last_contact_point: Vector2 = Vector2.ZERO
var last_contact_normal: Vector2 = Vector2.ZERO


func _ready() -> void:
	if tuning == null:
		tuning = PlayerTuning.new()
	# The surface cast is updated by hand (force_shapecast_update) only on the frames that need it.
	surface_cast.enabled = false


func _physics_process(delta: float) -> void:
	_tick_timers(delta)
	_read_buffered_input()

	var input_x := Input.get_axis("move_left", "move_right")

	_update_legs()
	_apply_horizontal(input_x, delta)
	_apply_gravity(delta)
	_apply_corner_correction(delta)

	var was_on_floor := is_on_floor()
	var fall_speed := velocity.y
	move_and_slide()
	_update_body_state(was_on_floor, fall_speed)

	_update_facing(input_x)


# --- Input -------------------------------------------------------------------

func _tick_timers(delta: float) -> void:
	coyote_timer = maxf(coyote_timer - delta, 0.0)
	kick_buffer_timer = maxf(kick_buffer_timer - delta, 0.0)
	jump_buffer_timer = maxf(jump_buffer_timer - delta, 0.0)
	air_control_lock = maxf(air_control_lock - delta, 0.0)


## Presses are stored in buffers instead of handled straight away.
## Pressing slightly too early (just before landing, during recovery) still works.
func _read_buffered_input() -> void:
	if Input.is_action_just_pressed("kick"):
		kick_buffer_timer = tuning.input_buffer_time
	if Input.is_action_just_pressed("jump"):
		jump_buffer_timer = tuning.input_buffer_time


## Aim direction from the hip: right stick if it's pushed, otherwise toward the mouse.
func get_aim() -> Vector2:
	var stick := Input.get_vector("aim_left", "aim_right", "aim_up", "aim_down")
	if stick.length() > 0.3:
		return stick.normalized()
	var to_mouse := get_global_mouse_position() - hip.global_position
	if to_mouse.length_squared() < 1.0:
		return Vector2(facing, 0.0)
	return to_mouse.normalized()


func can_floor_kick() -> bool:
	return is_on_floor() or coyote_timer > 0.0


## Jump/kick button still held: needed for variable jump height.
func _launch_button_held() -> bool:
	return Input.is_action_pressed("jump") or Input.is_action_pressed("kick")


# --- Legs (kick) state machine -------------------------------------------------

func _update_legs() -> void:
	# 1. Jump button = shortcut for "kick straight down at the floor".
	#    Floor kicks may cancel the recovery of an earlier kick, so attacking
	#    never makes your jump late.
	if jump_buffer_timer > 0.0 and can_floor_kick() and legs_state in [Legs.READY, Legs.RECOVERY]:
		jump_buffer_timer = 0.0
		_start_floor_kick(Vector2.DOWN)
		return

	# 2. Mouse/trigger kick.
	if kick_buffer_timer > 0.0 and legs_state in [Legs.READY, Legs.RECOVERY]:
		var aim := get_aim()
		if can_floor_kick() and aim.y >= tuning.floor_kick_min_aim_y:
			# Aimed at the floor while standing: instant jump, no startup frames.
			kick_buffer_timer = 0.0
			_start_floor_kick(aim)
			return
		if legs_state == Legs.READY:
			kick_buffer_timer = 0.0
			_start_kick(aim)
			return

	# 3. Advance the current phase.
	match legs_state:
		Legs.STARTUP:
			legs_frames_left -= 1
			if legs_frames_left <= 0:
				_enter_legs(Legs.ACTIVE, tuning.kick_active_frames)
				_try_connect()  # The first active frame can connect straight away.
		Legs.ACTIVE:
			if kick_result == KickKind.NONE:
				_try_connect()
			legs_frames_left -= 1
			if legs_frames_left <= 0:
				if kick_result == KickKind.NONE:
					kick_whiffed.emit(kick_aim)
					_enter_legs(Legs.RECOVERY, tuning.kick_recovery_frames_whiff)
				else:
					_enter_legs(Legs.RECOVERY, tuning.kick_recovery_frames_hit)
		Legs.RECOVERY:
			legs_frames_left -= 1
			if legs_frames_left <= 0:
				_enter_legs(Legs.READY, 0)


func _enter_legs(state: Legs, frames: int) -> void:
	legs_state = state
	legs_frames_left = frames
	legs_phase_length = maxi(frames, 1)


## Progress through the current legs phase, 0 → 1. Used by the procedural legs.
func get_legs_phase_progress() -> float:
	return 1.0 - float(legs_frames_left) / float(legs_phase_length)


func _start_kick(aim: Vector2) -> void:
	kick_aim = aim
	kick_result = KickKind.NONE
	kick_leg = 1 - kick_leg
	_enter_legs(Legs.STARTUP, tuning.kick_startup_frames)
	kick_started.emit(aim)


## Floor kicks skip startup: a jump that waits even 2 frames feels laggy.
## The legs still go through ACTIVE/RECOVERY so the visuals (and later the footing
## rules) see a kick.
func _start_floor_kick(aim: Vector2) -> void:
	kick_aim = aim
	kick_leg = 1 - kick_leg
	kick_started.emit(aim)
	_enter_legs(Legs.ACTIVE, tuning.kick_active_frames)
	_kick_off_floor(aim)
	_register_contact(KickKind.FLOOR, global_position, Vector2.UP)


## Sweep the kick shape along the aim and see what it touches.
func _try_connect() -> void:
	surface_cast.target_position = kick_aim * tuning.kick_reach
	surface_cast.force_shapecast_update()
	if not surface_cast.is_colliding():
		return

	var normal := surface_cast.get_collision_normal(0)
	var point := surface_cast.get_collision_point(0)
	if normal.y < -0.7:
		_kick_off_floor(kick_aim)
		_register_contact(KickKind.FLOOR, point, normal)
	elif absf(normal.x) > 0.7:
		_kick_off_wall(normal, kick_aim)
		_register_contact(KickKind.WALL, point, normal)
	elif normal.y > 0.7:
		_kick_off_ceiling()
		_register_contact(KickKind.CEILING, point, normal)
	# Steep slopes / corners (normals in between) don't count, for now.


func _register_contact(kind: KickKind, point: Vector2, normal: Vector2) -> void:
	kick_result = kind
	last_contact_point = point
	last_contact_normal = normal
	kick_connected.emit(kind, point, normal)


# --- Launches: the actual "push against what you hit" -------------------------

func _kick_off_floor(aim: Vector2) -> void:
	velocity.y = -tuning.floor_kick_speed
	# Aiming diagonally adds horizontal speed in the opposite direction:
	# kick down-left → long jump to the right.
	var push_x := -aim.x * tuning.floor_kick_horizontal
	velocity.x = clampf(velocity.x + push_x, -tuning.floor_kick_max_x, tuning.floor_kick_max_x)
	coyote_timer = 0.0
	_jump_cut_allowed = true
	_set_airborne()


func _kick_off_wall(normal: Vector2, aim: Vector2) -> void:
	# A fixed vector you tune (reliable) blended with the opposite of the aim (expressive).
	var away := signf(normal.x)
	var authored := Vector2(away * tuning.wallkick_speed.x, -tuning.wallkick_speed.y)
	var physical := -aim * tuning.wallkick_speed.length()
	var launch := authored.lerp(physical, tuning.wallkick_aim_influence)
	# Always leave the wall, however odd the aim was.
	if signf(launch.x) != away:
		launch.x = away * tuning.wallkick_speed.x * 0.5
	velocity = launch
	air_control_lock = tuning.wallkick_control_lock
	_jump_cut_allowed = false
	_set_airborne()


func _kick_off_ceiling() -> void:
	velocity.y = tuning.ceiling_kick_speed
	_jump_cut_allowed = false


# --- Body (locomotion) -----------------------------------------------------------

func _apply_horizontal(input_x: float, delta: float) -> void:
	var target := input_x * tuning.run_speed
	var rate: float

	if is_on_floor():
		rate = tuning.ground_accel if input_x != 0.0 else tuning.ground_decel
		if input_x != 0.0 and velocity.x != 0.0 and signf(input_x) != signf(velocity.x):
			rate = tuning.turn_accel
	else:
		rate = tuning.air_accel if input_x != 0.0 else tuning.air_decel
		# Keep momentum: if a kick sent you faster than run speed and you're holding
		# the same direction, don't slow down to run speed.
		if absf(velocity.x) > tuning.run_speed and input_x != 0.0 and signf(input_x) == signf(velocity.x):
			rate = 0.0
		if air_control_lock > 0.0:
			rate *= tuning.locked_air_control

	velocity.x = move_toward(velocity.x, target, rate * delta)


func _apply_gravity(delta: float) -> void:
	if is_on_floor():
		return

	var g := tuning.gravity
	if legs_state in [Legs.STARTUP, Legs.ACTIVE] and kick_result == KickKind.NONE:
		g *= tuning.air_kick_gravity_mult      # mid-air kick: slight hang
	elif velocity.y < 0.0 and _jump_cut_allowed and not _launch_button_held():
		g *= tuning.jump_cut_gravity_mult      # button released early: short hop
	elif absf(velocity.y) < tuning.apex_threshold:
		g *= tuning.apex_gravity_mult          # top of the arc: hang time
	elif velocity.y > 0.0:
		g *= tuning.fall_gravity_mult          # falling: heavier

	if velocity.y >= 0.0:
		_jump_cut_allowed = false

	velocity.y = minf(velocity.y + g * delta, tuning.max_fall_speed)


## If the head is about to clip a ceiling corner by a few pixels, slide sideways instead of stopping.
func _apply_corner_correction(delta: float) -> void:
	if velocity.y >= 0.0:
		return
	var motion := Vector2(0.0, velocity.y * delta)
	if not test_move(global_transform, motion):
		return
	for offset in range(1, tuning.corner_correction_px + 1):
		for dir: int in [-1, 1]:
			var shifted := global_transform.translated(Vector2(dir * offset, 0.0))
			if not test_move(global_transform, Vector2(dir * offset, 0.0)) and not test_move(shifted, motion):
				global_position.x += dir * offset
				return


func _update_body_state(was_on_floor: bool, fall_speed: float) -> void:
	if is_on_floor():
		if body_state == Body.AIRBORNE:
			body_state = Body.GROUNDED
			_jump_cut_allowed = false
			air_control_lock = 0.0
			landed.emit(fall_speed)
	elif body_state == Body.GROUNDED:
		# Left the ground without kicking (walked off a ledge): start coyote time.
		_set_airborne()
		if was_on_floor:
			coyote_timer = tuning.coyote_time


func _set_airborne() -> void:
	body_state = Body.AIRBORNE


func _update_facing(input_x: float) -> void:
	if legs_state != Legs.READY and absf(kick_aim.x) > 0.1:
		facing = 1 if kick_aim.x > 0.0 else -1
	elif input_x != 0.0:
		facing = 1 if input_x > 0.0 else -1
