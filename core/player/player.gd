class_name Player
extends CharacterBody2D

## Two state machines run side by side:
##   * Body (locomotion): velocity, gravity, landing.
##     GROUNDED / AIRBORNE, plus STUMBLE / FACEPLANT after a bad landing.
##   * Legs (action): the kick. READY -> STARTUP -> ACTIVE -> RECOVERY -> READY,
##     or FLAIL when you try to kick with no footing.
## They're separate so a kick never stops you walking. The legs only change
## the body's velocity when a kick connects with something.
##
## Core rule: every kick pushes against whatever it hits.
##   floor   -> launched up (that's the jump; aim diagonally for a long jump)
##   wall    -> launched away from the wall
##   ceiling -> launched down
##   nothing -> whiff (on the ground it's just an attack; movement continues)
##
## Footing: a few charges. Air kicks spend them; landing on your feet, wall
## kicks and floor kicks refill them. Land with none left and you faceplant.
## Land while a mid-air kick is still going and you stumble.

signal landed(impact_speed: float, quality: Landing)
signal kick_started(aim: Vector2)
signal kick_connected(kind: KickKind, point: Vector2, normal: Vector2)
signal kick_whiffed(aim: Vector2)
signal kick_flailed(aim: Vector2)
signal footing_changed(footing: int, max_footing: int)

enum Body { GROUNDED, AIRBORNE, STUMBLE, FACEPLANT }
enum Legs { READY, STARTUP, ACTIVE, RECOVERY, FLAIL }
enum KickKind { NONE, FLOOR, WALL, CEILING }
enum Landing { CLEAN, STUMBLE, FACEPLANT }

@export var tuning : PlayerTuning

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

## Footing charges left. Use set_footing() / gain_footing() so footing_changed fires.
var footing: int = 0
## Was the current kick started in the air? Only air kicks cause a stumble when you land mid-kick.
var kick_from_air: bool = false
## A kick started at 0 footing: it may only connect with surfaces that give footing back.
var _desperation_kick: bool = false
## Time left in STUMBLE / FACEPLANT, and how long that state lasts in total.
var body_timer: float = 0.0
var body_state_length: float = 1.0
## Quality of the most recent landing, for the visuals and the debug overlay.
var last_landing: Landing = Landing.CLEAN

## Last kick contact, for the debug drawing.
var last_contact_point: Vector2 = Vector2.ZERO
var last_contact_normal: Vector2 = Vector2.ZERO


func _ready() -> void:
	if tuning == null:
		tuning = PlayerTuning.new()
	# The surface cast is updated by hand (force_shapecast_update) only on the frames that need it.
	surface_cast.enabled = false
	set_footing(tuning.max_footing)

func _physics_process(delta: float) -> void:
	_tick_timers(delta)
	_read_buffered_input()
	_update_recovery_states(delta)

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
	# 0. Stumbling or on your face: the legs can't do anything. Presses stay
	#    in the buffer, so one made just before you recover still comes out.
	if not can_act():
		return

	# 1. Jump button = shortcut for "kick straight down at the floor".
	#    Floor kicks may cancel the recovery of an earlier kick, so attacking
	#    never makes your jump late.
	if jump_buffer_timer > 0.0 and can_floor_kick() and legs_state in [Legs.READY, Legs.RECOVERY]:
		jump_buffer_timer = 0.0
		_start_floor_kick(Vector2.DOWN)
		return

	# 2. Mouse/trigger kick.
	if kick_buffer_timer > 0.0 and legs_state in [Legs.READY, Legs.ACTIVE, Legs.RECOVERY]:
		var aim := get_aim()
		if can_floor_kick() and aim.y >= tuning.floor_kick_min_aim_y and legs_state != Legs.ACTIVE:
			# Aimed at the floor while standing: instant jump, no startup frames.
			kick_buffer_timer = 0.0
			_start_floor_kick(aim)
			return
		# Kick-cancel: once a kick has connected (floor, wall, ceiling), the rest of its
		# animation can be cut short by a new kick. That's what lets you kick straight
		# out of a jump or a wall kick. A whiff has to play out its full recovery.
		if legs_state == Legs.READY or kick_result != KickKind.NONE:
			kick_buffer_timer = 0.0
			_try_start_kick(aim)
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
		Legs.RECOVERY, Legs.FLAIL:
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


## Decide whether a kick (not a ground floor kick) can come out, and pay for it.
##   * On the ground: free.
##   * In the air with footing: costs air_kick_cost.
##   * In the air with no footing: only if a surface that gives footing back is in
##     reach right now (a "desperation kick"). Otherwise the legs flail.
func _try_start_kick(aim: Vector2) -> void:
	var in_air := not is_on_floor()
	if not in_air:
		_start_kick(aim, false)
		return
	if footing > 0:
		set_footing(footing - tuning.air_kick_cost)
		_start_kick(aim, true)
		return
	if restores_footing(probe_surface(aim, _fall_lookahead())):
		_start_kick(aim, true)
		_desperation_kick = true
		return
	_start_flail(aim)


func _start_kick(aim: Vector2, from_air: bool) -> void:
	kick_aim = aim
	kick_result = KickKind.NONE
	kick_from_air = from_air
	_desperation_kick = false
	kick_leg = 1 - kick_leg
	_enter_legs(Legs.STARTUP, tuning.kick_startup_frames)
	kick_started.emit(aim)


func _start_flail(aim: Vector2) -> void:
	kick_aim = aim
	kick_result = KickKind.NONE
	kick_from_air = true
	_enter_legs(Legs.FLAIL, tuning.flail_frames)
	kick_flailed.emit(aim)


## Floor kicks skip startup: a jump that waits even 2 frames feels laggy.
## The legs still go through ACTIVE/RECOVERY so the visuals see a kick.
## They're always started from the ground (or coyote time), so they're free.
func _start_floor_kick(aim: Vector2) -> void:
	kick_aim = aim
	kick_from_air = false
	_desperation_kick = false
	kick_leg = 1 - kick_leg
	kick_started.emit(aim)
	_enter_legs(Legs.ACTIVE, tuning.kick_active_frames)
	_kick_off_floor(aim)
	_register_contact(KickKind.FLOOR, global_position, Vector2.UP)


## What would a kick in this direction touch? Also used by the debug drawing
## to show whether a kick at 0 footing would come out.
## `extra` lengthens the sweep, e.g. by how far you'll fall before the kick ends.
func probe_surface(aim: Vector2, extra: Vector2 = Vector2.ZERO) -> KickKind:
	surface_cast.target_position = aim * tuning.kick_reach + extra
	surface_cast.force_shapecast_update()
	if not surface_cast.is_colliding():
		return KickKind.NONE
	return _classify_normal(surface_cast.get_collision_normal(0))


static func _classify_normal(normal: Vector2) -> KickKind:
	if normal.y < -0.7:
		return KickKind.FLOOR
	if absf(normal.x) > 0.7:
		return KickKind.WALL
	if normal.y > 0.7:
		return KickKind.CEILING
	return KickKind.NONE  # steep slopes / corners don't count, for now


## Sweep the kick shape along the aim and see what it touches.
func _try_connect() -> void:
	var kind := probe_surface(kick_aim)
	if kind == KickKind.NONE:
		return
	if _desperation_kick and not restores_footing(kind):
		return  # with no footing you can only push off things that give it back

	var normal := surface_cast.get_collision_normal(0)
	var point := surface_cast.get_collision_point(0)
	match kind:
		KickKind.FLOOR:
			_kick_off_floor(kick_aim)
		KickKind.WALL:
			_kick_off_wall(normal, kick_aim)
		KickKind.CEILING:
			_kick_off_ceiling()
	_register_contact(kind, point, normal)
	if restores_footing(kind):
		set_footing(tuning.max_footing)


## How far you'll fall during a kick's startup + active frames. A kick at 0 footing
## checks this much further down, so "the floor will be there in time" counts.
func _fall_lookahead() -> Vector2:
	var kick_time := float(tuning.kick_startup_frames + tuning.kick_active_frames) / Engine.physics_ticks_per_second
	return Vector2(0.0, maxf(velocity.y, 0.0) * kick_time)


## Is a kick aimed at the floor still winding up or active? If you land now,
## the foot hits the floor first: that's a floor kick, not a landing.
func _kick_meets_floor_on_landing() -> bool:
	return kick_from_air \
		and legs_state in [Legs.STARTUP, Legs.ACTIVE] \
		and kick_result == KickKind.NONE \
		and kick_aim.y >= tuning.floor_kick_min_aim_y


func restores_footing(kind: KickKind) -> bool:
	match kind:
		KickKind.WALL:
			return tuning.wall_kick_restores
		KickKind.FLOOR:
			return tuning.floor_kick_restores
	return false


# --- Footing -----------------------------------------------------------------------

func set_footing(value: int) -> void:
	value = clampi(value, 0, tuning.max_footing)
	if value == footing:
		return
	footing = value
	footing_changed.emit(footing, tuning.max_footing)


## For later: kicking an enemy or a prop gives footing back (milestone 4).
func gain_footing(amount: int) -> void:
	set_footing(footing + amount)


## False while stumbling or lying on your face.
func can_act() -> bool:
	return body_state == Body.GROUNDED or body_state == Body.AIRBORNE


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

	if body_state == Body.FACEPLANT:
		# Sliding along on your face: no control, friction brings you to a stop.
		velocity.x = move_toward(velocity.x, 0.0, tuning.faceplant_friction * delta)
		return
	if body_state == Body.STUMBLE:
		target *= tuning.stumble_speed_mult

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
			_jump_cut_allowed = false
			air_control_lock = 0.0
			_land(fall_speed)
	elif body_state == Body.GROUNDED:
		# Left the ground without kicking (walked off a ledge): start coyote time.
		_set_airborne()
		if was_on_floor:
			coyote_timer = tuning.coyote_time
	elif body_state == Body.STUMBLE or body_state == Body.FACEPLANT:
		# Slid off a ledge while down: falling again (footing stays as it is).
		_set_airborne()


## Touchdown: were your legs under you?
func _land(fall_speed: float) -> void:
	# Kicked at the floor just before touching down: bounce off it instead of landing.
	# This is the "save a bad landing" move, with a window of startup + active frames.
	if _kick_meets_floor_on_landing():
		if legs_state == Legs.STARTUP:
			_enter_legs(Legs.ACTIVE, tuning.kick_active_frames)
		_kick_off_floor(kick_aim)
		_register_contact(KickKind.FLOOR, global_position, Vector2.UP)
		if restores_footing(KickKind.FLOOR):
			set_footing(tuning.max_footing)
		return

	var quality := evaluate_landing()
	last_landing = quality
	match quality:
		Landing.CLEAN:
			_enter_grounded()
		Landing.STUMBLE:
			_enter_down_state(Body.STUMBLE, tuning.stumble_time)
		Landing.FACEPLANT:
			_enter_down_state(Body.FACEPLANT, tuning.faceplant_time)
	landed.emit(fall_speed, quality)


## The landing rules, in order of severity:
##   no footing left               → FACEPLANT
##   a mid-air kick still going    → STUMBLE (legs are out, not under you)
##   otherwise                     → CLEAN
func evaluate_landing() -> Landing:
	if footing <= 0:
		return Landing.FACEPLANT
	if kick_from_air and legs_state != Legs.READY:
		return Landing.STUMBLE
	return Landing.CLEAN


func _enter_grounded() -> void:
	body_state = Body.GROUNDED
	set_footing(tuning.max_footing)


## STUMBLE / FACEPLANT: the current kick is cancelled and the body is busy for a while.
func _enter_down_state(state: Body, duration: float) -> void:
	body_state = state
	body_timer = duration
	body_state_length = maxf(duration, 0.001)
	_enter_legs(Legs.READY, 0)


func _update_recovery_states(delta: float) -> void:
	if body_state != Body.STUMBLE and body_state != Body.FACEPLANT:
		return
	body_timer -= delta
	if body_timer <= 0.0:
		if is_on_floor():
			_enter_grounded()  # back on your feet: footing refills
		else:
			_set_airborne()


## Progress through STUMBLE / FACEPLANT, 0 → 1. Used by the visuals (getting-up animation).
func get_body_state_progress() -> float:
	return clampf(1.0 - body_timer / body_state_length, 0.0, 1.0)


func _set_airborne() -> void:
	body_state = Body.AIRBORNE


func _update_facing(input_x: float) -> void:
	if not can_act():
		return  # don't spin around while lying on your face
	if legs_state != Legs.READY and absf(kick_aim.x) > 0.1:
		facing = 1 if kick_aim.x > 0.0 else -1
	elif input_x != 0.0:
		facing = 1 if input_x > 0.0 else -1
